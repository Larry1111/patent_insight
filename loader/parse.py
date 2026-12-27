"""Read a weekly USPTO full-text file and return the patents that belong to our fields."""
import re
import xml.etree.ElementTree as ET
import zipfile
from datetime import date

ROOT = re.compile(rb"<us-patent-(?:grant|application)[ >]")
CPC_BLOCK = re.compile(rb"<classifications-cpc>.*?</classifications-cpc>", re.S)
CPC_CLASS = re.compile(rb"<section>(\w)</section>\s*<class>(\w+)</class>\s*<subclass>(\w)</subclass>")

REFERS_TO_CLAIM = re.compile(r"\bclaims?\s+\d", re.I)
CANCELLED = re.compile(r"^[\d\s.,\-–]*\(?\s*cancel", re.I)


class BadFile(Exception):
    pass


def split_documents(stream):
    """A weekly file is thousands of XML documents joined end to end."""
    lines = []
    for line in stream:
        # A new document usually starts on its own line, but can follow the last one directly.
        before, start, rest = line.partition(b"<?xml ")
        if start:
            if before.strip():
                lines.append(before)
            if lines:
                yield b"".join(lines)
            lines = [start + rest]
        else:
            lines.append(line)
    if lines:
        yield b"".join(lines)


def text(element):
    return "" if element is None else " ".join("".join(element.itertext()).split())


def day(value):
    try:
        return date(int(value[:4]), int(value[4:6]), int(value[6:8]))
    except (TypeError, ValueError):
        return None


def cpc_codes(root):
    codes = []
    for part in ("main-cpc", "further-cpc"):
        for c in root.findall(f".//classifications-cpc/{part}/classification-cpc"):
            get = lambda tag: (c.findtext(tag) or "").strip()
            codes.append(f"{get('section')}{get('class')}{get('subclass')}{get('main-group')}/{get('subgroup')}")
    return list(dict.fromkeys(codes))


def claims(root):
    """The independent claims, as (position, text). They define the invention; the others only narrow it."""
    found = []
    for claim in root.findall(".//claims/claim"):
        body = text(claim)
        if body and not CANCELLED.match(body):
            # Some references to other claims are not marked up, so the text is checked too.
            independent = claim.find(".//claim-ref") is None and not REFERS_TO_CLAIM.search(body)
            found.append((independent, body))
    kept = [(position, body) for position, (independent, body) in enumerate(found, 1) if independent]
    # A few patents have a slip in the numbering that makes every claim refer to another.
    return kept or [(1, body) for _, body in found[:1]]


def parties(root):
    found = []
    for role, path in (("assignee", ".//assignees/assignee"), ("applicant", ".//us-applicants/us-applicant")):
        for party in root.findall(path):
            person = " ".join(filter(None, (party.findtext(".//first-name"), party.findtext(".//last-name"))))
            name = " ".join((party.findtext(".//orgname") or person).split())
            if name:
                found.append((role, name, party.findtext(".//address/country")))
    return found


def parse_document(raw, doc_type):
    root = ET.fromstring(raw)
    published = root.find(".//publication-reference/document-id")
    applied = root.find(".//application-reference/document-id")
    number, kind = published.findtext("doc-number"), published.findtext("kind")
    return {
        "id": f"US{re.sub(r'^([A-Z]*)0+', r'\1', number)}{kind}",
        "doc_type": doc_type,
        "kind": kind,
        "application_number": applied.findtext("doc-number"),
        "filed_on": day(applied.findtext("date")),
        "published_on": day(published.findtext("date")),
        "title": text(root.find(".//invention-title")),
        "abstract": text(root.find("abstract")),
        "cpc": cpc_codes(root),
        "claims": claims(root),
        "parties": parties(root),
    }


def read_weekly_file(path, doc_type, fields):
    """Return (total patents in the file, [patents in our fields]). `fields` maps field -> CPC classes."""
    total, documents = 0, []
    with zipfile.ZipFile(path) as archive:
        names = [n for n in archive.namelist() if n.lower().endswith(".xml")]
        if len(names) != 1:
            raise BadFile(f"{path}: expected one XML file, found {names}")
        with archive.open(names[0]) as stream:
            for raw in split_documents(stream):
                if not ROOT.search(raw):
                    continue  # sequence listings
                total += 1
                block = CPC_BLOCK.search(raw)
                classes = {b"".join(m).decode() for m in CPC_CLASS.findall(block.group())} if block else set()
                matched = [f for f, wanted in fields.items() if classes & set(wanted)]
                if matched:
                    documents.append(parse_document(raw, doc_type) | {"fields": matched})
    return total, documents
