"""Read a weekly USPTO full-text file and return the patents that belong to our fields."""
import re
import xml.etree.ElementTree as ET
import zipfile
from datetime import date

ROOT = re.compile(rb"<us-patent-(?:grant|application)[ >]")
CPC_BLOCK = re.compile(rb"<classifications-cpc>.*?</classifications-cpc>", re.S)
CPC_CLASS = re.compile(rb"<section>(\w)</section>\s*<class>(\w+)</class>\s*<subclass>(\w)</subclass>")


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


def owners(root):
    """Names as printed. Assignees own the patent; without one, the applicants do."""
    for path in (".//assignees/assignee", ".//us-applicants/us-applicant"):
        found = []
        for party in root.findall(path):
            person = " ".join(filter(None, (party.findtext(".//first-name"), party.findtext(".//last-name"))))
            found.append(" ".join((party.findtext(".//orgname") or person).replace("|", " ").split()))
        if any(found):
            return list(dict.fromkeys(filter(None, found)))
    return []


def parse_document(raw, classes):
    root = ET.fromstring(raw)
    published = root.find(".//publication-reference/document-id")
    applied = root.find(".//application-reference/document-id")
    number, kind = published.findtext("doc-number"), published.findtext("kind")
    return {
        "id": f"US{re.sub(r'^([A-Z]*)0+', r'\1', number)}{kind}",
        "application": applied.findtext("doc-number"),
        "filed": str(day(applied.findtext("date")) or "")[:7],  # the month is enough
        "published": day(published.findtext("date")),
        "title": text(root.find(".//invention-title")),
        "owners": owners(root),
        "codes": [c for c in cpc_codes(root) if c.startswith(classes)],
    }


def read_weekly_file(path, doc_type, fields):
    """Return (total patents in the file, [patents in our fields]). `fields` maps field -> CPC classes."""
    total, documents = 0, []
    ours = tuple({c for wanted in fields.values() for c in wanted})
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
                if classes & set(ours):
                    document = parse_document(raw, ours)
                    if document["codes"]:  # a class can also appear only in a combination, which isn't a topic
                        documents.append(document)
    return total, documents
