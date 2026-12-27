"""Load US patents for our fields into Postgres.

    python -m loader update             load every new or reissued week (default: the last 5 years)
    python -m loader update --since 2026-12-01
    python -m loader status             show what is loaded
    python -m loader refresh            redo company names and topics after editing their rules

Needs DATABASE_URL, and USPTO_API_KEY for update.
"""
import argparse
import os
import sys
import tomllib
from concurrent.futures import FIRST_COMPLETED, ProcessPoolExecutor, wait
from datetime import date, timedelta
from pathlib import Path

import psycopg

from . import companies, db, parse, topics, uspto

ROOT = Path(__file__).parent.parent


class DatabaseFull(Exception):
    pass


def read_config():
    return tomllib.loads((ROOT / "fields.toml").read_text())


def read_fields():
    return {slug: f["cpc"] for slug, f in read_config().items()}


def fetch_and_read(file, folder, fields):
    path = uspto.download(file, folder)
    return path, *parse.read_weekly_file(path, file.doc_type, fields)


def problem_with(conn, file, total, documents):
    """A truncated or changed file must not silently replace good data."""
    usual = db.usual_total(conn, file.doc_type)
    if not total or (usual and total < usual / 2):
        return f"only {total} patents in the file, usually about {usual or 'thousands'}"
    if any(d["published_on"] is None or not d["application_number"] or not d["claims"] for d in documents):
        return "some patents have no date, application number or claims"


def update(conn, args):
    fields = read_fields()
    files = [f for t in uspto.PRODUCTS for f in uspto.list_files(t, args.since)]
    todo = db.files_to_load(conn, files, fields)
    print(f"{len(files)} weekly files since {args.since}, {len(todo)} to load", flush=True)

    # Make room first, so the space is used again.
    dropped = db.drop_before(conn, args.since) if args.drop_older else 0
    if dropped:
        print(f"Dropped {dropped:,} patents from before {args.since}")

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
                path, total, documents = job.result()
                problem = problem_with(conn, file, total, documents)
                if problem:
                    raise parse.BadFile(problem)
                if args.max_mb and db.size_mb(conn) > args.max_mb:
                    raise DatabaseFull(f"The database has reached its limit of {args.max_mb} MB.")
                db.save_week(conn, file, fields, total, documents)
            except (uspto.RateLimited, DatabaseFull) as error:
                limited = error  # let running files finish, start no more
            except Exception as error:  # one bad week must not stop the others
                if conn.closed:
                    raise
                failed.append(file.name)
                print(f"FAILED {file.name}: {type(error).__name__}: {error}", flush=True)
            else:
                done += 1
                print(f"[{done}/{len(todo)}] {file.name}: {len(documents)} of {total}", flush=True)
                if not args.keep_files:
                    path.unlink()

    if done or dropped:
        refresh(conn)
    print(f"Database size: {db.size_mb(conn):.0f} MB")
    if limited:
        print(f"Stopped early. {limited} Loaded weeks are skipped when you run update again.")
    if failed:
        print(f"{len(failed)} files failed: {', '.join(sorted(failed))}. Run update again to retry them.")
    for doc_type in uspto.PRODUCTS:
        latest = max((f.week for f in files if f.doc_type == doc_type), default=None)
        if not latest or date.today() - latest > timedelta(days=10):
            print(f"WARNING: no new {doc_type} file from the USPTO since {latest}")
            failed.append(doc_type)
    return 1 if failed or limited else 0


def refresh(conn, args=None):
    printed, merged = companies.rebuild(conn)
    topics.rebuild(conn, read_config())
    conn.execute("analyze")
    print(f"{printed:,} printed names belong to {merged:,} companies")
    return 0


def status(conn, args):
    rows = conn.execute("""select f.field, d.doc_type, count(*), min(d.published_on), max(d.published_on)
                           from documents d join document_fields f on f.document_id = d.id
                           group by 1, 2 order by 1, 2""").fetchall()
    for field, doc_type, count, first, last in rows:
        print(f"{field}: {count:,} {doc_type}s, {first} to {last}")
    if not rows:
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
    up.add_argument("--drop-older", action="store_true", help="delete weeks before --since, to keep a rolling window")
    up.add_argument("--max-mb", type=int, help="stop loading when the database is larger than this")
    commands.add_parser("status")
    commands.add_parser("refresh")
    args = parser.parse_args()
    for name in ["DATABASE_URL"] + ["USPTO_API_KEY"] * (args.command == "update"):
        if not os.environ.get(name):
            sys.exit(f"{name} is not set. See README.md.")
    # Shared poolers can't keep prepared statements, and hosted databases cut off long statements.
    with psycopg.connect(os.environ["DATABASE_URL"], autocommit=True, prepare_threshold=None) as conn:
        conn.execute("set statement_timeout = 0")
        db.create_tables(conn)
        sys.exit({"update": update, "status": status, "refresh": refresh}[args.command](conn, args))


if __name__ == "__main__":
    main()
