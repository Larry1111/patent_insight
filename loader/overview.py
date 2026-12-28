"""Work out every number on the overview page from the weekly files. No AI is involved."""
from collections import Counter, defaultdict
from datetime import timedelta

from . import companies
from .topics import matcher

TYPES = ("application", "grant")
SCOPES = ("core", "all")  # "core" leaves out patents on the edge of the field, such as fuel cells
COMPANIES = 25
LEADERS = 5
YEAR = timedelta(weeks=52)
# A company is new when its first patent in the field is at most this old and it has at least this many.
ENTRANT_AGE = timedelta(weeks=78)
ENTRANT_PATENTS = 8
# Companies need this many patents in the field to be listed for comparison.
COMPARED_PATENTS = 10


def read_patents(store, slug, settings):
    """Every patent in the field, with its companies and topics."""
    outside = matcher(settings.get("outside", {}).get("cpc", []))
    kinds = {name: kind[:-1] for kind in ("topics", "uses") for name in settings.get(kind, {})}
    tests = [(name, matcher(rules)) for kind in ("topics", "uses") for name, rules in settings.get(kind, {}).items()]
    found = []
    for week in store.weeks():
        if slug not in week["fields"]:
            continue
        for p in store.patents(week["week"], week["type"]):
            codes = [c for c in p["codes"] if c.startswith(tuple(settings["cpc"]))]
            if codes:
                found.append(p | {"week": week["week"], "type": week["type"], "core": not all(map(outside, codes)),
                                  "topics": [name for name, matches in tests if any(map(matches, codes))]})
    names = Counter(name for p in found for name in p["owners"])
    company = companies.assign(names)
    for p in found:
        p["companies"] = sorted({company[name] for name in p["owners"]})
    organisations = {company[name] for name in names if companies.is_organisation(name)}
    return found, kinds, organisations


def build(store, slug, settings):
    weeks = [w for w in store.weeks() if slug in w["fields"]]
    latest = {t: max((w["week"] for w in weeks if w["type"] == t), default=None) for t in TYPES}
    if not all(latest.values()):
        raise ValueError(f"Not enough is loaded for {slug}. Run: python -m loader update")
    first, newest = min(w["week"] for w in weeks), max(latest.values())
    patents, kinds, organisations = read_patents(store, slug, settings)

    # "Now" is the last 52 weekly files up to the newest one, "before" is the 52 files before that.
    now = lambda week: week > newest - YEAR
    recent = lambda week: week > newest - 2 * YEAR
    scopes = lambda p: SCOPES if p["core"] else ("all",)

    weekly = Counter((p["week"], p["type"], s) for p in patents for s in scopes(p))
    filed, filed_core = {}, defaultdict(bool)
    by_topic, by_company, leaders, history = Counter(), Counter(), defaultdict(Counter), Counter()
    first_seen, owned = {}, Counter()
    # Whole 52-week years counted back from the newest week of each type, 0 being the last one.
    order = {t: sorted((w["week"] for w in weeks if w["type"] == t), reverse=True) for t in TYPES}
    year_of = {(t, week): i // 52 for t in TYPES for i, week in enumerate(order[t])}
    for p in patents:
        month = p["filed"][:7]
        if month:
            filed[p["application"]] = min(month, filed.get(p["application"], month))
            filed_core[p["application"]] |= p["core"]
        for s in scopes(p):
            for c in p["companies"]:
                owned[s, c] += 1
                first_seen[s, c] = min(p["week"], first_seen.get((s, c), p["week"]))
            for t in p["topics"]:
                history[p["type"], s, t, year_of[p["type"], p["week"]]] += 1
            if recent(p["week"]):
                for t in p["topics"]:
                    by_topic[p["type"], s, t, now(p["week"])] += 1
                    if now(p["week"]):
                        leaders[p["type"], s, t].update(p["companies"])
                for c in p["companies"]:
                    by_company[p["type"], s, c, now(p["week"])] += 1

    months = Counter()
    for application, month in filed.items():
        for s in SCOPES if filed_core[application] else ("all",):
            months[month, s] += 1

    ranked = lambda counter, n: sorted(counter.items(), key=lambda i: (-i[1], i[0].casefold()))[:n]
    topics, owners = {}, {}
    for t in TYPES:
        full_years = len(order[t]) // 52
        for s in SCOPES:
            topics[f"{t}:{s}"] = [
                {"name": name, "kind": kind, "now": by_topic[t, s, name, True], "before": by_topic[t, s, name, False],
                 "years": [history[t, s, name, y] for y in reversed(range(full_years))],
                 "leaders": [{"name": c, "now": n} for c, n in ranked(leaders[t, s, name], LEADERS)]}
                for name, kind in kinds.items()]
            names = {c for (t2, s2, c, _) in by_company if (t2, s2) == (t, s)}
            rows = [{"name": c, "now": by_company[t, s, c, True], "before": by_company[t, s, c, False]} for c in names]
            owners[f"{t}:{s}"] = sorted(rows, key=lambda r: (-r["now"], -r["before"], r["name"].casefold()))[:COMPANIES]

    us = {t: {"now": sum(w["us_total"] for w in weeks if w["type"] == t and now(w["week"])),
              "before": sum(w["us_total"] for w in weeks if w["type"] == t and recent(w["week"]) and not now(w["week"]))}
          for t in TYPES}
    titles = store.titles()
    return {
        "field": {"slug": slug, "name": settings["name"], "outside": settings.get("outside", {}).get("name")},
        "latest": {t: str(latest[t]) for t in TYPES},
        "first": str(first),
        "weeks": [{"week": str(w["week"]), "type": w["type"]} | {s: weekly[w["week"], w["type"], s] for s in SCOPES} for w in weeks],
        # The first month is only partly covered.
        "filings": [{"month": m} | {s: months[m, s] for s in SCOPES} for m in sorted({m for m, _ in months}) if m > str(first)[:7]],
        "us": us,
        "topics": topics,
        "companies": owners,
        "entrants": {s: [{"name": c, "first": str(first_seen[s, c]), "patents": n}
                         for c, n in ranked({c: n for (s2, c), n in owned.items() if s2 == s and c in organisations
                                             and n >= ENTRANT_PATENTS and first_seen[s, c] > newest - ENTRANT_AGE}, None)]
                     for s in SCOPES},
        "recent": [{"id": p["id"], "type": p["type"], "title": titles.get(p["id"], ""), "published": str(p["week"]),
                    "core": p["core"], "companies": p["companies"], "topics": [t for t in p["topics"] if kinds[t] == "topic"]}
                   for p in sorted(patents, key=lambda p: (-p["week"].toordinal(), p["id"])) if p["week"] == latest[p["type"]]],
    }


def build_companies(store, slug, settings):
    """Yearly counts and topics for every company of some size, for comparing any of them. Leaves out fuel cells."""
    weeks = [w for w in store.weeks() if slug in w["fields"]]
    order = {t: sorted((w["week"] for w in weeks if w["type"] == t), reverse=True) for t in TYPES}
    year_of = {(t, week): i // 52 for t in TYPES for i, week in enumerate(order[t])}
    full_years = min(map(len, order.values())) // 52
    patents, kinds, _ = read_patents(store, slug, settings)
    total, yearly, topics = Counter(), Counter(), Counter()
    for p in patents:
        if p["core"]:
            year = year_of[p["type"], p["week"]]
            for c in p["companies"]:
                total[c] += 1
                yearly[c, p["type"], year] += 1
                for t in p["topics"] if year < 2 else ():
                    topics[c, p["type"], t, year] += 1
    # Printed names from companies.toml, so that "Contemporary Amperex" finds CATL.
    also = defaultdict(set)
    for printed, company in companies.read_rules()[0].items():
        if printed != companies.key(company):
            also[company].add(printed)
    listed = sorted((c for c, n in total.items() if n >= COMPARED_PATENTS), key=lambda c: (-total[c], c.casefold()))
    return {
        "year_ends": {t: [str(order[t][52 * y]) for y in reversed(range(full_years))] for t in TYPES},
        "companies": [{"name": c, "also": sorted(also[c])} | {
            t: {"years": [yearly[c, t, y] for y in reversed(range(full_years))],
                # topic: [last 52 weeks, the 52 weeks before]
                "topics": {k: [topics[c, t, k, 0], topics[c, t, k, 1]] for k in kinds if topics[c, t, k, 0] + topics[c, t, k, 1]}}
            for t in TYPES} for c in listed],
    }
