# Patent Insight

Shows where invention in a technical field is heading. The first field is batteries. See [PLAN.md](PLAN.md) for the design and progress.

So far this repository has the data loader. The dashboard and MCP server come next.

## Load the data

You need Python 3.12 or newer, Postgres 14 or newer, and a free [USPTO Open Data Portal](https://data.uspto.gov/apis/getting-started) API key.

```bash
pip install -r requirements.txt
```

```bash
export DATABASE_URL=postgresql://user:password@localhost/patents
```

```bash
export USPTO_API_KEY=your-key
```

```bash
python -m loader update
```

The first run loads five years, about 520 weekly files. After that, the same command loads only what's new, so run it weekly. It is safe to stop and run again.

```bash
python -m loader status
```

## How it works

- Every Tuesday (grants) and Thursday (applications) the USPTO publishes one file with every US patent of the week. The loader keeps the patents in our fields and deletes the file.
- When the USPTO reissues a week, the loader replaces that week.
- A file that looks cut off is reported and not loaded, so it can't overwrite good data.
- If the USPTO download limit is reached, the run stops. Run it again later to continue.
- The command exits with an error if a week failed or no new file has appeared for 10 days, so a scheduler can alert you.

Fields are defined in [fields.toml](fields.toml). Adding one makes the next update download every week again.

| Table | Holds |
|---|---|
| `documents` | One row per publication, with dates, title, abstract, background and CPC codes |
| `claims` | Every claim, marked independent or not |
| `parties` | Assignees and applicants as printed. Names are not merged yet. |
| `document_fields` | Which fields a patent belongs to |
| `source_files` | Which weekly files are loaded |

An application and its later grant are two rows with the same `application_number`.

## Test

```bash
TEST_DATABASE_URL=postgresql://user:password@localhost/patents_test pytest
```

The test database is wiped on every run. Without `TEST_DATABASE_URL`, the database tests are skipped.
