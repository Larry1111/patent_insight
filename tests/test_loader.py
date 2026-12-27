"""Run with: pytest. Database tests need TEST_DATABASE_URL, an empty database they may wipe."""
import os
import zipfile
from datetime import date

import psycopg
import pytest

from loader import __main__ as cli
from loader import companies, db, parse, topics, uspto

FIELDS = {"batteries": ["H01M"]}


def patent(number="12000001", kind="B2", cls="01", subclass="M", application="17000001", claims=None, root="us-patent-grant"):
    claims = claims or '<claim num="1"><claim-text>1. A battery.</claim-text></claim>'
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
<abstract><p>An  abstract.</p></abstract>
<description><heading>CROSS-REFERENCE TO RELATED APPLICATIONS</heading><p>Claims priority.</p><heading>BACKGROUND</heading><p>Cells overheat.</p><heading>SUMMARY</heading><p>We fixed it.</p></description>
<claims>{claims}</claims></{root}>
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


def test_reads_the_fields(tmp_path):
    doc = read(tmp_path, patent("09000001"))[1][0]
    assert doc["id"] == "US9000001B2"
    assert (doc["filed_on"], doc["published_on"]) == (date(2023, 1, 2), date(2026, 6, 16))
    assert (doc["abstract"], doc["cpc"]) == ("An abstract.", ["H01M10/0525"])
    assert doc["parties"] == [("assignee", "Cell Co.", "KR"), ("applicant", "Ann Li", "US")]


def test_only_independent_claims_are_kept(tmp_path):
    xml = "".join(f"<claim><claim-text>{t}</claim-text></claim>" for t in (
        "1. A battery.", "2. The battery of <claim-ref>claim 1</claim-ref>.",
        "3. The battery according to claim 1.", "4. (canceled)", "5-9. (Cancelled)", "10. A pack that can cancel noise."))
    doc = read(tmp_path, patent(claims=xml))[1][0]
    assert doc["claims"] == [(1, "1. A battery."), (4, "10. A pack that can cancel noise.")]


def test_first_claim_is_kept_when_all_refer_to_others(tmp_path):
    xml = "<claim><claim-text>1. The battery of claim 1.</claim-text></claim><claim><claim-text>2. That of claim 1.</claim-text></claim>"
    assert read(tmp_path, patent(claims=xml))[1][0]["claims"] == [(1, "1. The battery of claim 1.")]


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
def conn():
    url = os.environ.get("TEST_DATABASE_URL")
    if not url:
        pytest.skip("TEST_DATABASE_URL is not set")
    with psycopg.connect(url, autocommit=True) as c:
        c.execute("drop schema public cascade; create schema public")
        db.create_tables(c)
        yield c


def counts(conn):
    return [conn.execute(f"select count(*) from {t}").fetchone()[0]
            for t in ("documents", "document_fields", "claims", "parties", "source_files")]


FILE = uspto.WeeklyFile("ipg260616.zip", "grant", date(2026, 6, 16), 0, "u", 1)


def test_loading_a_week_twice_changes_nothing(conn, tmp_path):
    total, docs = read(tmp_path, patent(), patent("12000002"))
    for _ in range(2):
        db.save_week(conn, FILE, FIELDS, total, docs)
        assert counts(conn) == [2, 2, 2, 4, 1]


def test_reissued_week_replaces_the_old_one(conn, tmp_path):
    db.save_week(conn, FILE, FIELDS, *read(tmp_path, patent(), patent("12000002")))
    newer = FILE._replace(name="ipg260616_r1.zip", revision=1)
    assert db.files_to_load(conn, [FILE], FIELDS) == []
    assert db.files_to_load(conn, [newer], FIELDS) == [newer]
    db.save_week(conn, newer, FIELDS, *read(tmp_path, patent()))
    assert counts(conn) == [1, 1, 1, 2, 1]
    assert db.files_to_load(conn, [newer], FIELDS) == []


def test_new_field_makes_old_weeks_load_again(conn, tmp_path):
    db.save_week(conn, FILE, FIELDS, *read(tmp_path, patent()))
    assert db.files_to_load(conn, [FILE], FIELDS | {"chips": ["H01L"]}) == [FILE]


def run_update(conn, tmp_path, monkeypatch, files, fetch, since=date(2026, 1, 1), **options):
    """The real update, with the worker processes swapped for threads so they can be faked."""
    from concurrent.futures import ThreadPoolExecutor
    monkeypatch.setattr(cli, "ProcessPoolExecutor", ThreadPoolExecutor)
    monkeypatch.setattr(cli.uspto, "list_files", lambda t, since: [f for f in files if f.doc_type == t])
    monkeypatch.setattr(cli, "fetch_and_read", fetch)
    args = type("A", (), dict(since=since, workers=1, folder=tmp_path, keep_files=False,
                             drop_older=False, max_mb=None) | options)
    return cli.update(conn, args)


def test_bad_week_is_reported_and_good_data_kept(conn, tmp_path, monkeypatch, capsys):
    total, docs = read(tmp_path, patent())
    db.save_week(conn, FILE, FIELDS, 8000, docs)
    small = FILE._replace(name="ipg260616_r1.zip", revision=1)
    good = FILE._replace(name="ipg260623.zip", week=date(2026, 6, 23))
    def fetch(file, folder, fields):
        path = tmp_path / file.name
        path.write_bytes(b"")
        return (path, 12, []) if file == small else (path, 8000, [])
    assert run_update(conn, tmp_path, monkeypatch, [small, good], fetch) == 1
    assert "FAILED ipg260616_r1.zip" in capsys.readouterr().out
    assert counts(conn)[0] == 1 and conn.execute("select count(*) from source_files").fetchone()[0] == 2
    assert not (tmp_path / good.name).exists()


def test_download_limit_stops_the_run(conn, tmp_path, monkeypatch, capsys):
    files = [FILE._replace(name=f"ipg2606{d:02}.zip", week=date(2026, 6, d)) for d in range(1, 9)]
    tried = []
    def fetch(file, folder, fields):
        tried.append(file)
        raise uspto.RateLimited("limit")
    assert run_update(conn, tmp_path, monkeypatch, files, fetch) == 1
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


def test_owners_and_topics_in_the_database(conn, tmp_path):
    fuel = patent("12000002", subclass="M").replace("<main-group>10<", "<main-group>8<")
    db.save_week(conn, FILE, FIELDS, *read(tmp_path, patent(), fuel))
    config = {"batteries": {"cpc": ["H01M"], "outside": {"cpc": ["H01M8"]}, "topics": {"Lithium": ["H01M10/052"]}}}
    for _ in range(2):
        companies.rebuild(conn)
        topics.rebuild(conn, config)
        # The assignee is the owner; the applicant only counts when there is no assignee.
        assert conn.execute("select distinct company from document_companies").fetchall() == [("Cell",)]
        assert conn.execute("select document_id, core from document_fields order by 1").fetchall() == \
            [("US12000001B2", True), ("US12000002B2", False)]
        assert conn.execute("select document_id from document_topics").fetchall() == [("US12000001B2",)]


def fetch_nothing(tmp_path):
    def fetch(file, folder, fields):
        path = tmp_path / file.name
        path.write_bytes(b"")
        return path, 8000, []
    return fetch


def test_full_database_stops_the_run(conn, tmp_path, monkeypatch, capsys):
    assert run_update(conn, tmp_path, monkeypatch, [FILE], fetch_nothing(tmp_path), max_mb=1) == 1
    assert "reached its limit of 1 MB" in capsys.readouterr().out
    assert counts(conn)[4] == 0


def test_older_weeks_are_dropped_only_when_asked(conn, tmp_path, monkeypatch):
    db.save_week(conn, FILE, FIELDS, *read(tmp_path, patent()))
    since = date(2026, 6, 17)
    run_update(conn, tmp_path, monkeypatch, [], None, since=since)
    assert counts(conn) == [1, 1, 1, 2, 1]
    run_update(conn, tmp_path, monkeypatch, [], None, since=since, drop_older=True)
    assert counts(conn) == [0, 0, 0, 0, 0]


def test_tables_are_private(conn):
    assert conn.execute("select count(*) filter (where not relrowsecurity), count(*) from pg_class "
                        "where relkind = 'r' and relnamespace = 'public'::regnamespace").fetchone() == (0, 9)


def test_lost_connection_stops_the_run(tmp_path, monkeypatch, conn):
    lost = psycopg.connect(os.environ["TEST_DATABASE_URL"], autocommit=True)
    def save(*args):
        lost.close()
        raise psycopg.OperationalError("connection lost")
    monkeypatch.setattr(db, "save_week", save)
    with pytest.raises(psycopg.OperationalError, match="connection lost"):
        run_update(lost, tmp_path, monkeypatch, [FILE], fetch_nothing(tmp_path))
