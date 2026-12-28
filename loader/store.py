"""Keep the few facts we need about each patent in small text files, one per week.

    data/weeks.csv                    every loaded week, and how many US patents it had in total
    data/patents/2026-12-24-application.csv
    data/titles.csv                   titles for the newest weeks only

The patents themselves stay at the patent office: a number is enough to link to the full text.
"""
import csv
import os
from datetime import date
from pathlib import Path
from statistics import median

DATA = Path(__file__).parent.parent / "data"
WEEK_COLUMNS = ["week", "type", "file", "revision", "fields", "us_total", "ours"]
# `owners` are names as printed, joined by "|". `codes` are the patent office's topic codes in our fields.
PATENT_COLUMNS = ["id", "application", "filed", "owners", "codes"]


def _read(path):
    if not path.exists():
        return []
    with path.open(newline="", encoding="utf-8") as file:
        return list(csv.DictReader(file))


def _write(path, columns, rows):
    """Write to a temporary file first, so a stopped run never leaves half a file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    partial = path.with_suffix(".part")
    with partial.open("w", newline="", encoding="utf-8") as file:
        writer = csv.DictWriter(file, columns, extrasaction="ignore", lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    os.replace(partial, path)


class Store:
    def __init__(self, folder=DATA):
        self.folder = Path(folder)

    def weeks(self):
        return [w | {"week": date.fromisoformat(w["week"]), "revision": int(w["revision"]), "us_total": int(w["us_total"]),
                     "ours": int(w["ours"]), "fields": w["fields"].split()} for w in _read(self.folder / "weeks.csv")]

    def _patents(self, week, doc_type):
        return self.folder / "patents" / f"{week}-{doc_type}.csv"

    def patents(self, week, doc_type):
        return [p | {"owners": p["owners"].split("|") if p["owners"] else [], "codes": p["codes"].split()}
                for p in _read(self._patents(week, doc_type))]

    def titles(self):
        return {t["id"]: t["title"] for t in _read(self.folder / "titles.csv")}

    def to_load(self, files, fields):
        """Files that are new, reissued since the last load, or not yet read for every field."""
        loaded = {(w["type"], w["week"]): w for w in self.weeks()}
        def current(file):
            week = loaded.get((file.doc_type, file.week))
            return week and week["revision"] >= file.revision and set(week["fields"]) >= set(fields)
        return [f for f in files if not current(f)]

    def usual_total(self, doc_type):
        totals = [w["us_total"] for w in self.weeks() if w["type"] == doc_type]
        return median(totals) if totals else None

    def save_week(self, file, fields, total, patents):
        """Replace one week. The index is written last, so a week only counts once it is complete."""
        patents = sorted(patents, key=lambda p: p["id"])
        _write(self._patents(file.week, file.doc_type), PATENT_COLUMNS,
               [p | {"owners": "|".join(p["owners"]), "codes": " ".join(p["codes"])} for p in patents])
        others = [w for w in self.weeks() if (w["type"], w["week"]) != (file.doc_type, file.week)]
        newest = max((w["week"] for w in others if w["type"] == file.doc_type), default=date.min)
        if file.week >= newest:
            self._save_titles(patents, others, file.doc_type)
        others.append({"week": file.week, "type": file.doc_type, "file": file.name, "revision": file.revision,
                       "fields": fields, "us_total": total, "ours": len(patents)})
        others.sort(key=lambda w: (w["week"], w["type"]))
        _write(self.folder / "weeks.csv", WEEK_COLUMNS, [w | {"fields": " ".join(sorted(w["fields"]))} for w in others])

    def _save_titles(self, patents, weeks, doc_type):
        """Replace the titles of this type and keep those of the other type's newest week."""
        titles, kept = self.titles(), []
        others = [w["week"] for w in weeks if w["type"] != doc_type]
        if others:
            other = "grant" if doc_type == "application" else "application"
            kept = [{"id": p["id"], "title": titles.get(p["id"], "")} for p in self.patents(max(others), other)]
        _write(self.folder / "titles.csv", ["id", "title"], kept + [{"id": p["id"], "title": p["title"]} for p in patents])
