"""Collect the facts about US patents in our fields and work out the trends.

    python -m loader update             load every new or reissued week (default: the last 5 years)
    python -m loader update --since 2026-12-01
    python -m loader overview           redo the trends after editing fields.toml or companies.toml
    python -m loader status             show what is loaded

update needs USPTO_API_KEY.
"""
import argparse
import json
import os
import sys
import tomllib
from concurrent.futures import FIRST_COMPLETED, ProcessPoolExecutor, wait
from datetime import date, timedelta
from pathlib import Path

from . import overview, parse, uspto
from .store import Store

ROOT = Path(__file__).parent.parent


def read_config():
    return tomllib.loads((ROOT / "fields.toml").read_text())


def fetch_and_read(file, folder, fields):
    path = uspto.download(file, folder)
    return path, *parse.read_weekly_file(path, file.doc_type, fields)


def problem_with(store, file, total, patents):
    """A truncated or changed file must not silently replace good data."""
    usual = store.usual_total(file.doc_type)
    if not total or (usual and total < usual / 2):
        return f"only {total} patents in the file, usually about {usual or 'thousands'}"
    if any(p["published"] != file.week or not p["application"] for p in patents):
        return "some patents have no application number or another week's date"


def update(store, args):
    fields = {slug: f["cpc"] for slug, f in read_config().items()}
    files = [f for t in uspto.PRODUCTS for f in uspto.list_files(t, args.since)]
    todo = store.to_load(files, fields)
    print(f"{len(files)} weekly files since {args.since}, {len(todo)} to load", flush=True)

    failed, limited, done = [], None, 0
    waiting, running = list(reversed(todo)), {}
    with ProcessPoolExecutor(args.workers) as pool:
        while running or (waiting and not limited):
            while waiting and not limited and len(running) < args.workers:
                file = waiting.pop()
                running[pool.submit(fetch_and_read, file, args.folder, fields)] = file
            job = next(iter(wait(running, return_when=FIRST_COMPLETED).done))
            file = running.pop(job)
            try:
                path, total, patents = job.result()
                problem = problem_with(store, file, total, patents)
                if problem:
                    raise parse.BadFile(problem)
                store.save_week(file, list(fields), total, patents)
            except uspto.RateLimited as error:
                limited = error  # let running files finish, start no more
            except Exception as error:  # one bad week must not stop the others
                failed.append(file.name)
                print(f"FAILED {file.name}: {type(error).__name__}: {error}", flush=True)
            else:
                done += 1
                print(f"[{done}/{len(todo)}] {file.name}: {len(patents)} of {total}", flush=True)
                if not args.keep_files:
                    path.unlink()

    if done:
        write_overviews(store)
    if limited:
        print(f"Stopped early. {limited} Run update again later: loaded weeks are skipped.")
    if failed:
        print(f"{len(failed)} files failed: {', '.join(sorted(failed))}. Run update again to retry them.")
    for doc_type in uspto.PRODUCTS:
        latest = max((f.week for f in files if f.doc_type == doc_type), default=None)
        if not latest or date.today() - latest > timedelta(days=10):
            print(f"WARNING: no new {doc_type} file from the USPTO since {latest}")
            failed.append(doc_type)
    return 1 if failed or limited else 0


def write_overviews(store, args=None):
    for slug, settings in read_config().items():
        for name, result in (("overview", overview.build(store, slug, settings)),
                             ("companies", overview.build_companies(store, slug, settings))):
            text = json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n"
            (store.folder / f"{slug}-{name}.json").write_text(text, encoding="utf-8")
        print(f"Wrote the {slug} numbers, up to {store.weeks()[-1]['week']}")
    return 0


def status(store, args):
    for doc_type in uspto.PRODUCTS:
        weeks = [w for w in store.weeks() if w["type"] == doc_type]
        if weeks:
            print(f"{sum(w['ours'] for w in weeks):,} {doc_type}s in {len(weeks)} weeks, {weeks[0]['week']} to {weeks[-1]['week']}")
    if not store.weeks():
        print("Nothing loaded yet.")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="python -m loader", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    up = commands.add_parser("update")
    up.add_argument("--since", type=date.fromisoformat, default=date.today() - timedelta(days=5 * 365 + 1))
    up.add_argument("--workers", type=int, default=2)
    up.add_argument("--folder", default=ROOT / "downloads", type=Path)
    up.add_argument("--keep-files", action="store_true", help="keep the weekly files (about 83 GB for 5 years)")
    commands.add_parser("overview")
    commands.add_parser("status")
    args = parser.parse_args()
    if args.command == "update" and not os.environ.get("USPTO_API_KEY"):
        sys.exit("USPTO_API_KEY is not set. See README.md.")
    sys.exit({"update": update, "overview": write_overviews, "status": status}[args.command](Store(), args))


if __name__ == "__main__":
    main()
