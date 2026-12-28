# Patent Insight

Shows where invention in a technical field is heading, starting with batteries: how much is being filed, which topics are growing, and who is driving them. Every patent links to its full text on Google Patents. See [PLAN.md](PLAN.md) for the design.

There is no database. The repository holds a few facts about each patent (number, dates, owner and topic codes), about 11 MB for five years.

## Update the data

You need Python 3.12 or newer and a free [USPTO Open Data Portal](https://data.uspto.gov/apis/getting-started) API key.

```bash
pip install -r requirements.txt
```

```bash
export USPTO_API_KEY=your-key
```

```bash
python -m loader update
```

This downloads only the weeks that are new, about 300 MB a week, keeps the facts we need and deletes the download. It is safe to stop and run again.

## Build the page

You need Node 22 or newer.

```bash
cd web && npm install && npm run build
```

Then open `web/dist/index.html`. It is one file and needs no server.

## The phone app

[app/](app/) is the Flutter app meant for the App Store. It is built and tested, but not in the store yet.

## Use the web page as an app

Open <https://battery-patents.patent-insight.workers.dev> on a phone or computer.

- iPhone and iPad: in Safari, tap Share, then Add to Home Screen.
- Android and computers: use Install app, on the page or in the browser menu.

It opens offline with the last numbers it loaded. `npm run build` in `web/` writes the app to `site/`, and the Worker below serves those files from GitHub, so pushing `site/` updates the app.

## Ask Claude about it

[mcp/worker.js](mcp/worker.js) is a small Cloudflare Worker with a read-only MCP server. It also serves the app. It answers from the JSON files in `data/` on GitHub, so it is up to date as soon as new data is pushed.

| Tool | Answers |
|---|---|
| `battery_trends` | What's growing overall, and who leads? |
| `topic_detail` | What's happening in one topic? |
| `compare_companies` | How do up to five companies compare? |
| `newest_patents` | What came out in the newest week? |

To use it, add this address as a custom connector in Claude:

```text
https://battery-patents.patent-insight.workers.dev/mcp
```

It has no sign-in: it only repeats public patent data that is already in this repository. New data needs no redeploy. After changing `worker.js`, run `npx wrangler deploy` in `mcp/`.

## How it works

- Every Tuesday (grants) and Thursday (applications) the USPTO publishes one file with every US patent of the week. When it reissues a week, the loader replaces that week.
- A file that looks cut off is reported and not loaded, so it can't overwrite good data.
- If the USPTO download limit is reached, the run stops. Run it again later to continue.
- The command exits with an error if a week failed or no new file has appeared for 10 days.

| File | Holds |
|---|---|
| `data/patents/` | One small file per week, one line per patent |
| `data/weeks.csv` | Which weeks are loaded, and how many US patents each had in total |
| `data/titles.csv` | Titles for the newest week only |
| `data/batteries-overview.json` | Every number on the page, worked out by [loader/overview.py](loader/overview.py) |
| `data/batteries-companies.json` | Yearly counts and topics for every company with at least 10 patents, for comparisons |
| [fields.toml](fields.toml) | The field and its topics, as patent office codes |
| [loader/companies.toml](loader/companies.toml) | Names that belong to one company but differ by more than spelling |

After editing either `.toml` file, redo the numbers without downloading anything:

```bash
python -m loader overview
```

Adding a new field needs five years of files to be read again (83 GB of downloads, not kept).

## Test

```bash
pip install pytest && pytest
```

```bash
cd web && npm test && npm run check
```

```bash
cd mcp && npm install && npm test
```
