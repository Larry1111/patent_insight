# Patent Insight

Shows where invention in a technical field is heading. The first field is batteries. See [PLAN.md](PLAN.md) for the design and progress.

So far this repository has the data loader and the dashboard's overview page. Claim insights and the MCP server come next.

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

## Hosted database

The hosted copy is the Supabase project `patent-insight`, on the free plan. [A GitHub Actions job](.github/workflows/update.yml) updates it every Wednesday and Friday and keeps the last five years. It needs two repository secrets:

| Secret | Value |
|---|---|
| `DATABASE_URL` | Supabase's **Session pooler** connection string, with the database password filled in |
| `USPTO_API_KEY` | Your USPTO key |

- The free plan allows 500 MB for all projects in the account together. Five years take about 355 MB, because only independent claims are stored. The job stops loading once the database passes 420 MB.
- Tables are closed to Supabase's public web API. Only the database password opens them.

## Open the dashboard

You need Node 22 or newer and a loaded database.

```bash
cd web && npm install
```

```bash
npm run dev
```

Then open http://localhost:3000. It reads `DATABASE_URL`, the same as the loader.

To save the page as one HTML file that works without the database:

```bash
npm run snapshot -- snapshot/index.html
```

## How it works

- Every Tuesday (grants) and Thursday (applications) the USPTO publishes one file with every US patent of the week. The loader keeps the patents in our fields and deletes the file.
- When the USPTO reissues a week, the loader replaces that week.
- A file that looks cut off is reported and not loaded, so it can't overwrite good data.
- If the USPTO download limit is reached, the run stops. Run it again later to continue.
- The command exits with an error if a week failed or no new file has appeared for 10 days, so a scheduler can alert you.

- Fields and their topics are defined in [fields.toml](fields.toml). Adding a field makes the next update download every week again. Changing topics only needs `python -m loader refresh`.
- [loader/companies.toml](loader/companies.toml) lists names that belong to one company but differ by more than spelling. Run `python -m loader refresh` after editing it.
- The queries behind the page are in [web/lib/overview.ts](web/lib/overview.ts). The MCP server will use the same ones.

| Table | Holds |
|---|---|
| `documents` | One row per publication, with dates, title, abstract, background and CPC codes |
| `claims` | Every claim, marked independent or not |
| `parties` | Assignees and applicants as printed |
| `document_fields` | Which fields a patent belongs to |
| `source_files` | Which weekly files are loaded |
| `company_names`, `document_companies` | Which company each printed name belongs to, and who owns each patent |
| `topics`, `document_topics` | Topics from CPC codes, and the patents in them |

An application and its later grant are two rows with the same `application_number`.

## Test

```bash
TEST_DATABASE_URL=postgresql://user:password@localhost/patents_test pytest
```

The test database is wiped on every run. Without `TEST_DATABASE_URL`, the database tests are skipped.

```bash
cd web && npm test && npm run check
```
