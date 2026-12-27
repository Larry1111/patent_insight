"""Store weekly files in Postgres."""
from pathlib import Path


def create_tables(conn):
    with conn.transaction():
        conn.execute(Path(__file__).with_name("schema.sql").read_text())


def files_to_load(conn, files, fields):
    """Files that are new, reissued since the last load, or not yet read for every field."""
    loaded = {(t, w): (r, set(f)) for t, w, r, f in
              conn.execute("select doc_type, week, revision, fields from source_files")}
    def current(file):
        revision, done = loaded.get((file.doc_type, file.week), (-1, set()))
        return revision >= file.revision and done >= set(fields)
    return [f for f in files if not current(f)]


def usual_total(conn, doc_type):
    return conn.execute("select percentile_cont(0.5) within group (order by total_documents) "
                        "from source_files where doc_type = %s", [doc_type]).fetchone()[0]


def size_mb(conn):
    return conn.execute("select pg_database_size(current_database())").fetchone()[0] / 1_000_000


def drop_before(conn, week):
    """Forget weeks before this date. Returns how many patents went."""
    with conn.transaction():
        conn.execute("delete from source_files where week < %s", [week])
        return conn.execute("delete from documents where source_week < %s", [week]).rowcount


def save_week(conn, file, fields, total, documents):
    """Replace one week in a single transaction, so loading it twice changes nothing."""
    ids = [d["id"] for d in documents]
    with conn.transaction(), conn.cursor() as cur:
        # Reissued files can drop patents. Rows that stay are updated in place, not deleted,
        # so anything that later refers to them survives.
        cur.execute("delete from documents where doc_type = %s and source_week = %s and id <> all(%s)",
                    [file.doc_type, file.week, ids])
        for table in ("document_fields", "claims", "parties"):
            cur.execute(f"delete from {table} where document_id = any(%s)", [ids])
        cur.executemany(
            """insert into documents (id, doc_type, kind, application_number, filed_on, published_on,
                                      source_week, title, abstract, cpc)
               values (%(id)s, %(doc_type)s, %(kind)s, %(application_number)s, %(filed_on)s, %(published_on)s,
                       %(week)s, %(title)s, %(abstract)s, %(cpc)s)
               on conflict (id) do update set
                   doc_type = excluded.doc_type, kind = excluded.kind,
                   application_number = excluded.application_number, filed_on = excluded.filed_on,
                   published_on = excluded.published_on, source_week = excluded.source_week,
                   title = excluded.title, abstract = excluded.abstract, cpc = excluded.cpc""",
            [{k: v for k, v in d.items() if k not in ("claims", "parties", "fields")} | {"week": file.week}
             for d in documents])
        with cur.copy("copy document_fields (document_id, field) from stdin") as copy:
            for d in documents:
                for field in d["fields"]:
                    copy.write_row((d["id"], field))
        with cur.copy("copy claims (document_id, position, text) from stdin") as copy:
            for d in documents:
                for position, body in d["claims"]:
                    copy.write_row((d["id"], position, body))
        with cur.copy("copy parties (document_id, role, position, name, country) from stdin") as copy:
            for d in documents:
                for position, (role, name, country) in enumerate(d["parties"], 1):
                    copy.write_row((d["id"], role, position, name, country))
        cur.execute(
            """insert into source_files (name, doc_type, week, revision, fields, total_documents, field_documents)
               values (%s, %s, %s, %s, %s, %s, %s)
               on conflict (doc_type, week) do update set
                   name = excluded.name, revision = excluded.revision, fields = excluded.fields,
                   total_documents = excluded.total_documents, field_documents = excluded.field_documents,
                   loaded_at = now()""",
            [file.name, file.doc_type, file.week, file.revision, sorted(fields), total, len(documents)])
