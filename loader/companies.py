"""Decide which company each printed name belongs to.

1. Names are compared without capitals, accents, punctuation or legal endings ("Co., Ltd.").
2. companies.toml joins names that still differ but are the same company.
"""
import re
import tomllib
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path

LEGAL = set("""CO LTD LIMITED LTDA INC INCORPORATED CORP CORPORATION COMPANY LLC LP LLP PLC GMBH AG KG KGAA SE SA SAS SARL
    SRL SPA BV NV AB AS ASA OY OYJ KK KABUSHIKI KAISHA AKTIENGESELLSCHAFT PTE PTY PVT PRIVATE JOINT STOCK CV GP
    AKTIEBOLAG ULC""".split())
ORGANISATION = re.compile(r"universi|institut|college|hochschule|academy|research|laborator|foundation|agency|centre|center|"
                          r"technolog|energ|batter|power|electr|material|motor|group|system|industr|national|commissariat", re.I)
JOINERS = {"AND", "THE", "OF", "DE"}
KEEP_CAPITALS = 4  # longer all-capital words are shown as Capitalised


def key(name):
    """'LG ENERGY SOLUTION, LTD.' and 'LG Energy Solution Ltd' both become 'LG ENERGY SOLUTION'."""
    plain = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode().upper().replace("&", " AND ")
    plain = re.sub(r"\b((?:[A-Z]\.\s*){2,})", lambda m: re.sub(r"[.\s]", "", m[1]) + " ", plain)  # S.P.A. -> SPA
    words = re.sub(r"[^A-Z0-9]+", " ", plain.replace("'", "")).split()
    if words and words[0] == "THE":
        words = words[1:]
    core = list(words)
    while len(core) > 1 and (core[-1] in LEGAL or core[-1] == "AND"):
        core.pop()
    while len(core) > 1 and core[0] in {"KABUSHIKI", "KAISHA"}:
        core.pop(0)
    return " ".join(core) or name.upper()


def bare(name):
    """The words of a printed name without its legal ending."""
    words = name.replace(",", " ").split()
    while len(words) > 1 and re.sub(r"[^A-Z]", "", words[-1].upper()) in LEGAL | {""}:
        words.pop()
    while len(words) > 2 and words[0].upper() in {"KABUSHIKI", "KAISHA"}:
        words.pop(0)
    return words


def tidy(name):
    """A readable form of a name, with long words in capitals turned to Capitalised."""
    words = bare(name)
    if any(w.upper() != w for w in words):
        return " ".join(words)
    return " ".join(w.lower() if w in JOINERS and i else w if len(w.strip("(),")) < KEEP_CAPITALS else re.sub(r"[A-Z]+[A-Z']*", lambda m: m[0].capitalize(), w)
                    for i, w in enumerate(words))


def read_rules(path=Path(__file__).with_name("companies.toml")):
    """Return {key: company}, and a list of (prefix, company) for entries ending in *."""
    exact, prefixes = {}, []
    for company, names in tomllib.loads(path.read_text()).items():
        for name in names:
            known = exact.setdefault(key(name.rstrip("*")), company)
            if known != company:
                raise ValueError(f"companies.toml: {name} is listed for both {known} and {company}")
            if name.endswith("*"):
                prefixes.append((key(name[:-1]), company))
    return exact, prefixes


def is_organisation(name):
    """People can apply for patents too. Organisations nearly always print a legal ending or a telling word."""
    words = set(re.sub(r"[^A-Z0-9 ]+", "", name.upper().replace(".", "").replace(",", " ")).split())
    return bool(words & LEGAL or ORGANISATION.search(name))


def assign(names, rules=None):
    """`names` maps each printed name to how often it appears. Return {printed name: company}."""
    exact, prefixes = rules or read_rules()
    groups = defaultdict(Counter)
    for name, count in names.items():
        groups[key(name)][name] += count
    result = {}
    for k, variants in groups.items():
        company = exact.get(k) or next((c for p, c in prefixes if k.startswith(p + " ")), None)
        if not company:
            # Prefer a mixed-case spelling, then the commonest one.
            mixed = [n for n in variants if any(w != w.upper() for w in bare(n))]
            company = tidy(max(mixed or variants, key=lambda n: (variants[n], n)))
        result.update(dict.fromkeys(variants, company))
    return result


def rebuild(conn):
    """Recompute owners for every patent. Assignees count; without one, applicants do."""
    names = dict(conn.execute("select name, count(*) from parties group by 1"))
    companies = assign(names)
    with conn.transaction(), conn.cursor() as cur:
        cur.execute("truncate document_companies, company_names")
        with cur.copy("copy company_names (name, company, organisation) from stdin") as copy:
            for name, company in companies.items():
                copy.write_row((name, company, is_organisation(name)))
        cur.execute("""
            insert into document_companies (document_id, company)
            select distinct p.document_id, c.company
            from parties p join company_names c using (name)
            where p.role = 'assignee' or not exists (
                select 1 from parties a where a.document_id = p.document_id and a.role = 'assignee')""")
    return len(names), len(set(companies.values()))
