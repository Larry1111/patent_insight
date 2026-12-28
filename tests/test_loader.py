"""Run with: pytest"""
import zipfile
from datetime import date, timedelta

import pytest

from loader import __main__ as cli
from loader import companies, overview, parse, topics, uspto
from loader.store import Store

FIELDS = {"batteries": ["H01M"]}


def patent(number="12000001", kind="B2", cls="01", subclass="M", application="17000001"):
    root = "us-patent-grant"
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE {root} SYSTEM "x.dtd" [ ]>
<{root}><us-bibliographic-data-grant>
<publication-reference><document-id><country>US</country><doc-number>{number}</doc-number><kind>{kind}</kind><date>20260616</date></document-id></publication-reference>
<application-reference><document-id><doc-number>{application}</doc-number><date>20230102</date></document-id></application-reference>
<classifications-cpc><main-cpc><classification-cpc><section>H</section><class>{cls}</class><subclass>{subclass}</subclass><main-group>10</main-group><subgroup>0525</subgroup></classification-cpc></main-cpc></classifications-cpc>
<invention-title>Cell</invention-title>
<us-parties><us-applicants><us-applicant><addressbook><last-name>Li</last-name><first-name>Ann</first-name><address><country>US</country></address></addressbook></us-applicant></us-applicants></us-parties>
<assignees><assignee><addressbook><orgname>Cell  Co.</orgname><address><country>KR</country></address></addressbook></assignee></assignees>
</us-bibliographic-data-grant>
<description><p>Long text we don't keep.</p></description></{root}>
"""


def weekly(tmp_path, *patents, name="ipg260616.zip"):
    path = tmp_path / name
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("x.xml", "".join(patents))
    return path


def read(tmp_path, *patents):
    return parse.read_weekly_file(weekly(tmp_path, *patents), "grant", FIELDS)


def test_keeps_only_our_fields_and_counts_everything(tmp_path):
    listing = '<?xml version="1.0"?>\n<sequence-cwu><x/></sequence-cwu>\n'
    total, docs = read(tmp_path, patent(), listing, patent("12000002", subclass="L"), patent("12000003", cls="02"))
    assert (total, [d["id"] for d in docs]) == (3, ["US12000001B2"])


def test_documents_joined_on_one_line(tmp_path):
    listing = '<?xml version="1.0"?>\r\n<sequence-cwu><x/></sequence-cwu>'
    total, docs = read(tmp_path, listing, patent().strip(), patent("12000002").strip(), listing)
    assert (total, [d["id"] for d in docs]) == (2, ["US12000001B2", "US12000002B2"])


def test_reads_only_the_facts_we_need(tmp_path):
    assert read(tmp_path, patent("09000001"))[1] == [{
        "id": "US9000001B2", "application": "17000001", "filed": "2023-01", "published": date(2026, 6, 16),
        "title": "Cell", "owners": ["Cell Co."], "codes": ["H01M10/0525"]}]


def test_applicants_own_a_patent_without_an_assignee(tmp_path):
    xml = patent()
    start, end = xml.index("<assignees>"), xml.index("</assignees>") + len("</assignees>")
    assert read(tmp_path, xml[:start] + xml[end:])[1][0]["owners"] == ["Ann Li"]


def entry(name):
    return {"fileName": name, "fileDownloadURI": "u", "fileSize": 1}


def test_newest_revision_wins_and_date_comes_from_the_name():
    files = uspto.newest_revisions(
        [entry(n) for n in ("ipg260106_r1.zip", "ipg260106_r2.zip", "ipg260106.zip", "ipg260113.zip", "ipg200107.zip", "x.dtd")],
        "grant", date(2025, 1, 1))
    assert [(f.name, f.week) for f in files] == [("ipg260106_r2.zip", date(2026, 1, 6)), ("ipg260113.zip", date(2026, 1, 13))]


class Reply:
    def __init__(self, status=200, location=None, body=b"abc"):
        self.status_code, self.headers = status, {"Location": location} if location else {}
        self.is_redirect, self.body = bool(location), body

    def raise_for_status(self): pass
    def iter_content(self, size): yield self.body


def test_download_keeps_our_key_off_the_other_host(tmp_path, monkeypatch):
    calls = []
    def get(url, headers=None, **_):
        calls.append((url, headers))
        return Reply(302, "https://files/x") if len(calls) == 1 else Reply()
    monkeypatch.setenv("USPTO_API_KEY", "secret")
    monkeypatch.setattr(uspto.requests, "get", get)
    file = uspto.WeeklyFile("ipg260616.zip", "grant", date(2026, 6, 16), 0, "https://api/x", 3)
    assert uspto.download(file, tmp_path).read_bytes() == b"abc"
    assert calls == [("https://api/x", {"X-API-KEY": "secret"}), ("https://files/x", None)]
    uspto.download(file, tmp_path)
    assert len(calls) == 2  # not downloaded again
    calls.clear()
    with pytest.raises(IOError):  # cut-off download
        uspto.download(file._replace(name="ipg260623.zip", size=99), tmp_path)
    assert not (tmp_path / "ipg260623.zip").exists()


@pytest.fixture
def store(tmp_path):
    return Store(tmp_path / "data")


FILE = uspto.WeeklyFile("ipg260616.zip", "grant", date(2026, 6, 16), 0, "u", 1)


def save(store, tmp_path, *patents, file=FILE):
    store.save_week(file, FIELDS, *read(tmp_path, *patents))


def ids(store):
    return [p["id"] for p in store.patents(FILE.week, "grant")]


def test_loading_a_week_twice_changes_nothing(store, tmp_path):
    for _ in range(2):
        save(store, tmp_path, patent("12000002"), patent())
        assert ids(store) == ["US12000001B2", "US12000002B2"]
        assert [(w["file"], w["us_total"], w["ours"]) for w in store.weeks()] == [("ipg260616.zip", 2, 2)]


def test_reissued_week_replaces_the_old_one(store, tmp_path):
    save(store, tmp_path, patent(), patent("12000002"))
    newer = FILE._replace(name="ipg260616_r1.zip", revision=1)
    assert store.to_load([FILE], FIELDS) == []
    assert store.to_load([newer], FIELDS) == [newer]
    save(store, tmp_path, patent(), file=newer)
    assert ids(store) == ["US12000001B2"] and list(store.titles()) == ["US12000001B2"]
    assert store.to_load([newer], FIELDS) == []


def test_new_field_makes_old_weeks_load_again(store, tmp_path):
    save(store, tmp_path, patent())
    assert store.to_load([FILE], FIELDS | {"chips": ["H01L"]}) == [FILE]


def test_titles_are_kept_for_the_newest_week_of_each_type_only(store, tmp_path):
    save(store, tmp_path, patent("20260000001", "A1"), file=FILE._replace(doc_type="application"))
    save(store, tmp_path, patent())
    save(store, tmp_path, patent("12000009"), file=FILE._replace(week=date(2026, 6, 23)))
    save(store, tmp_path, patent("12000005"), file=FILE._replace(week=date(2026, 6, 9)))  # an older week filled in later
    assert store.titles() == {"US20260000001A1": "Cell", "US12000009B2": "Cell"}


def run_update(store, tmp_path, monkeypatch, files, fetch):
    """The real update, with the worker processes swapped for threads so they can be faked."""
    from concurrent.futures import ThreadPoolExecutor
    monkeypatch.setattr(cli, "ProcessPoolExecutor", ThreadPoolExecutor)
    monkeypatch.setattr(cli, "write_overviews", lambda store: None)
    monkeypatch.setattr(cli.uspto, "list_files", lambda t, since: [f for f in files if f.doc_type == t])
    monkeypatch.setattr(cli, "fetch_and_read", fetch)
    return cli.update(store, type("A", (), dict(since=date(2026, 1, 1), workers=1, folder=tmp_path, keep_files=False)))


def test_bad_weeks_are_reported_and_good_data_kept(store, tmp_path, monkeypatch, capsys):
    store.save_week(FILE, FIELDS, 8000, read(tmp_path, patent())[1])
    small = FILE._replace(name="ipg260616_r1.zip", revision=1)
    good = FILE._replace(name="ipg260623.zip", week=date(2026, 6, 23))
    wrong = FILE._replace(name="ipg260630.zip", week=date(2026, 6, 30))
    def fetch(file, folder, fields):
        path = tmp_path / file.name
        path.write_bytes(b"")
        return (path, 12, []) if file == small else (path, 8000, read(tmp_path, patent())[1] if file == wrong else [])
    assert run_update(store, tmp_path, monkeypatch, [small, good, wrong], fetch) == 1
    printed = capsys.readouterr().out
    assert "FAILED ipg260616_r1.zip" in printed and "FAILED ipg260630.zip" in printed
    assert ids(store) == ["US12000001B2"] and [w["file"] for w in store.weeks()] == [FILE.name, good.name]
    assert not (tmp_path / good.name).exists()


def test_download_limit_stops_the_run(store, tmp_path, monkeypatch, capsys):
    files = [FILE._replace(name=f"ipg2606{d:02}.zip", week=date(2026, 6, d)) for d in range(1, 9)]
    tried = []
    def fetch(file, folder, fields):
        tried.append(file)
        raise uspto.RateLimited("limit")
    assert run_update(store, tmp_path, monkeypatch, files, fetch) == 1
    assert len(tried) < len(files) and "Stopped early" in capsys.readouterr().out


def test_company_names_merge_spellings_and_listed_entities():
    names = {"LG ENERGY SOLUTION, LTD.": 9, "LG Energy Solution Ltd": 1, "LG CHEM, LTD.": 5,
             "CONTEMPORARY AMPEREX TECHNOLOGY (HONK KONG) LIMITED": 1, "Contemporary Amperex Technology Co., Limited": 3,
             "HYUNDAI MOBIS CO., LTD.": 5, "Hyundai Mobis Co., Ltd.": 1, "KABUSHIKI KAISHA TOYOTA JIDOSHOKKI": 1,
             "Solvay Specialty Polymers Italy S.p.A.": 1, "FERRARI S.P.A.": 2, "Kiadis Pharma Ltd": 1}
    assert companies.assign(names) == {
        "LG ENERGY SOLUTION, LTD.": "LG Energy Solution", "LG Energy Solution Ltd": "LG Energy Solution",
        "LG CHEM, LTD.": "LG Chem", "CONTEMPORARY AMPEREX TECHNOLOGY (HONK KONG) LIMITED": "CATL",
        "Contemporary Amperex Technology Co., Limited": "CATL",
        "HYUNDAI MOBIS CO., LTD.": "Hyundai Mobis", "Hyundai Mobis Co., Ltd.": "Hyundai Mobis",
        "KABUSHIKI KAISHA TOYOTA JIDOSHOKKI": "Toyota Industries",
        "Solvay Specialty Polymers Italy S.p.A.": "Syensqo (formerly Solvay Specialty Polymers)",
        "FERRARI S.P.A.": "Ferrari", "Kiadis Pharma Ltd": "Kiadis Pharma"}


def test_people_are_told_apart_from_organisations():
    assert not companies.is_organisation("Zhi Feng Luo")
    assert companies.is_organisation("Kyma Batteries, Inc.") and companies.is_organisation("Tsinghua University")


def test_topic_ranges_follow_cpc_order():
    cooling = topics.matcher(["H01M10/60-10/667"])
    assert [cooling(c) for c in ("H01M10/60", "H01M10/613", "H01M10/6569", "H01M10/667", "H01M10/0525", "H01M10/68", "H01M50/613")] \
        == [True, True, True, True, False, False, False]
    assert topics.matcher(["H01M8"])("H01M8/1004") and not topics.matcher(["H01M4/386"])("H01M4/38")
    assert topics.matcher(["H01M10/054"])("H01M10/054") and not topics.matcher(["H01M10/054"])("H01M10/052")


SETTINGS = {"name": "Batteries", "cpc": ["H01M"], "outside": {"name": "Fuel cells", "cpc": ["H01M8"]},
            "topics": {"Lithium": ["H01M10/052"]}, "uses": {"Vehicles": ["H01M2220/20"]}}


def test_overview_counts(store):
    """One lithium patent a week for two years, two in the newest week, one of them also by a second company."""
    def fact(n, owners=("Cell Co., Ltd.",), codes=("H01M10/0525",)):
        return {"id": f"US{n}B2", "application": str(n), "filed": "2026-01", "title": f"T{n}", "owners": list(owners), "codes": list(codes)}
    newest = date(2026, 6, 16)
    for i in range(104):
        for doc_type, week in (("grant", newest - timedelta(weeks=i)), ("application", newest + timedelta(days=2, weeks=-i))):
            facts = [fact(i)] if doc_type == "grant" else []
            if doc_type == "grant" and i == 0:
                facts += [fact(500, ["CELL CO LTD", "Volt Inc."]), fact(501, ["Volt Inc."], ["H01M8/10"])]
            store.save_week(FILE._replace(doc_type=doc_type, week=week), ["batteries"], 100, facts)
    result = overview.build(store, "batteries", SETTINGS)
    assert result["us"]["grant"] == {"now": 5200, "before": 5200}
    assert result["companies"]["grant:core"] == [{"name": "Cell", "now": 53, "before": 52}, {"name": "Volt", "now": 1, "before": 0}]
    assert result["companies"]["grant:all"][1] == {"name": "Volt", "now": 2, "before": 0}  # fuel cells included
    lithium = result["topics"]["grant:core"][0]
    assert (lithium["now"], lithium["before"], lithium["years"]) == (53, 52, [52, 53])
    assert lithium["leaders"] == [{"name": "Cell", "now": 53}, {"name": "Volt", "now": 1}]
    assert result["weeks"][-2] == {"week": "2026-06-16", "type": "grant", "core": 2, "all": 3}
    assert [(p["id"], p["core"], p["topics"]) for p in result["recent"]] == \
        [("US0B2", True, ["Lithium"]), ("US500B2", True, ["Lithium"]), ("US501B2", False, [])]
    assert result["filings"] == [{"month": "2026-01", "core": 105, "all": 106}]
    compared = overview.build_companies(store, "batteries", SETTINGS)
    assert [c["name"] for c in compared["companies"]] == ["Cell"]  # Volt has too few
    assert compared["companies"][0]["grant"] == {"years": [52, 53], "topics": {"Lithium": [53, 52]}}
    assert compared["year_ends"]["grant"] == ["2025-06-17", "2026-06-16"]
