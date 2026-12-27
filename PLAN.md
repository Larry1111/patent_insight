# Patent Insight: plan

Status: draft for review, 2026-12-27. No code has been written yet.

## 1. What we're building

A dashboard and MCP server that show where invention in a technical field is heading: what is being filed, what is being claimed, who is driving it, and what changed recently.

It is not another patent search tool. Search is well covered, including by existing MCP servers. The value here is the trend and claims analysis on top, with every insight linked to the patents behind it.

**First version:** one field, US patents only, about five years of history. This plan assumes batteries (CPC class H01M), but the field is a setting, not something built into the code (see [Decisions needed](#10-decisions-needed)).

**Not in the first version:** non-US patents, legal advice or freedom-to-operate opinions, patent drafting, public sign-up, billing.

## 2. Questions it must answer

| Question | Where it's answered |
|---|---|
| How much is being filed and published? | Volume chart by day, week or month, with applications and grants separate |
| What's the trend in this field? | Field overview: growth over time and fastest-growing subtopics |
| What's being filed? | Recent publications, filterable by company and subtopic |
| What's being claimed? | Claim themes: the problems and approaches in independent claims |
| Who's driving it? | Top companies and new entrants |
| Where is it heading? | Emerging themes and the weekly "what changed" digest |
| Can I ask my own questions? | MCP server, usable from Claude and other MCP clients |

## 3. Facts about patent data that shape the design

- **Recent filings are invisible.** Most applications publish about 18 months after filing. A chart by filing date always appears to collapse at the end, so the app leads with publication date and shades the last 18 months of any filing-date chart as incomplete.
- **Publication is weekly.** US grants issue on Tuesdays and applications publish on Thursdays. A daily publication chart is a row of spikes, so weekly is the default. Daily stays available and is more useful for filing dates.
- **One invention can appear twice,** first as an application and later as a grant. The two are linked by application number so totals don't double count.
- **Applications and grants mean different things.** Application claims show what a company wants; granted claims show what it got.
- **Company names are messy.** Variants and subsidiaries must be merged before any ranking is trustworthy. Applications may also list an applicant but no assignee.

## 4. Data sources

| Source | Use | Known | Still to check |
|---|---|---|---|
| USPTO Open Data Portal: `PTGRXML` (grants) and `APPXML` (applications) | Weekly updates | Full-text XML without images. Grants from 2002, applications from 2001. Free API key required. | Official rate limits. One third-party tool reports a cap on repeat downloads of the same file, so every file is saved on first download. |
| Google Patents Public Data on BigQuery | Five-year history | Worldwide basic records; claims text appears to be US-only | How current it is, licence terms, and the cost of scanning claims text |
| PatentsView, now on the Open Data Portal | Cleaned-up company names | Moved to the portal in March 2026; the Q4 2025 release covers data through 2025-12-31 | Release schedule |

If BigQuery turns out to be stale or expensive, the fallback is to load history from the same weekly USPTO files. That means about 520 files, but no second format to support.

## 5. How it fits together

```text
USPTO weekly files --+
BigQuery history ----+--> Ingestion (Python) --> Postgres + pgvector
PatentsView names ---+         |                      |
                               v                      v
                     Claude labels claims      Shared SQL queries
                                                 |           |
                                                 v           v
                                             Dashboard   MCP server
```

| Piece | Choice | Why |
|---|---|---|
| Ingestion | Python job, run weekly | Good XML and data tooling |
| Database | Postgres with pgvector | One field over five years is small; one database covers records, text search and similarity |
| Dashboard and MCP server | One TypeScript app (Next.js) | Both call the same query functions, so their numbers always match |
| Claim labelling | Claude through the Batch API | Half price, and weekly data doesn't need instant answers |
| Embeddings | Open-source model run in the ingestion job | No per-call cost; only used to group similar claims and search them |

**Rule: trend numbers come from SQL, never from a model.** Claude labels claims and writes summaries of numbers it is given.

### Main tables

| Table | Holds |
|---|---|
| `fields` | Field name and the CPC codes that define it |
| `documents` | One row per publication: number, application number, type, filing and publication dates, title, abstract, CPC codes |
| `claims` | Claim text, claim number, whether it is independent |
| `companies`, `company_aliases` | Merged company names and the raw variants that map to them |
| `claim_labels` | Problem, approach, key elements, plus the model and prompt version used |
| `themes`, `theme_members` | Groups of similar claims |
| `weekly_metrics` | Precomputed counts by field, theme, company and type |

## 6. How insights are produced

1. **Label.** For each independent claim, Claude returns fixed fields: problem, approach, key elements and application area.
2. **Group.** Similar labels are clustered into themes, and Claude names each theme from its members.
3. **Measure.** SQL calculates each theme's share of the field over the last 12 months against the 12 months before. Using share instead of raw count avoids mistaking overall growth for a trend.
4. **Flag as emerging** when share is rising, the theme has enough patents to be meaningful, and several companies are active in it. Starting thresholds are set in Milestone 3 and shown in the app.
5. **Explain.** Each insight shows its counts, date range and source patents.

Theme definitions stay fixed between scheduled refreshes. Otherwise a trend line could move because the grouping changed, not the patents.

## 7. Product surface

**Dashboard**

- **Overview:** volume chart, headline numbers, growing subtopics, top companies, new entrants
- **Claims:** themes with trend, example claims and companies; application or grant toggle
- **Company:** activity over time and theme mix, with side-by-side comparison
- **What changed:** weekly digest
- **Patent:** claims, labels and a link to the official record

**MCP tools** (all read-only)

| Tool | Returns |
|---|---|
| `field_trend` | Volume over time for a field, by filing or publication date |
| `emerging_topics` | Rising themes with evidence |
| `compare_companies` | Activity and theme mix for chosen companies |
| `search_claims` | Matching claims with patent numbers |

Every response includes the date range, how fresh the data is, source patent numbers, and a warning when the period is incomplete.

## 8. Milestones

Each one has to pass its check before the next begins.

| # | Milestone | Done when |
|---|---|---|
| 0 | **Check the data.** Get an API key, download one grant file and one application file, dry-run the BigQuery query. | Number of patents in the field, history source and real costs are known |
| 1 | **Load the field.** Parser, database, five-year history, weekly update. | Counts for sample weeks match the source files; rerunning a week creates no duplicates |
| 2 | **Overview page.** Volume, companies, subtopics. | The top 25 companies are checked by hand for bad merges |
| 3 | **Claim insights.** Labels, themes, emerging flags. | At least 85% of 100 hand-checked labels are right, and someone who knows the field finds the themes useful |
| 4 | **MCP server.** The four tools above. | Answers match the dashboard for the same question |
| 5 | **Weekly digest and deployment.** | Two weekly updates in a row run without help |

**Milestone 3 is the go/no-go point.** If the claim insights aren't useful, change the approach before adding fields. A 100-patent trial of the labelling can run as soon as Milestone 0 is done, to find out early.

## 9. Costs and risks

**Claim labelling estimate.** Assumes 2,000 input and 600 output tokens per patent at December 2026 list prices with the 50% batch discount. The 50,000-patent total is a placeholder until Milestone 0.

| Claude tier | Per 1,000 patents | 50,000 patents |
|---|---|---|
| Opus | $10.00 | $500 |
| Sonnet | $5.00 | $250 |
| Haiku | $0.25 | $12.50 |

Run the 100-patent trial on all three and use the cheapest one that meets the 85% bar. Hosting and BigQuery costs are not estimated yet.

| Risk | Response |
|---|---|
| Claim insights are generic or wrong | Early 100-patent trial; hand-checked sample; source patents always shown |
| Company rankings are wrong | Start from PatentsView names; hand-check the top companies; keep raw names |
| Users read incomplete data as a decline | Shading in charts and warnings in MCP responses |
| Source formats or limits change | Save raw files; alert when a weekly load is missing or unusually small |
| Users treat output as legal advice | State clearly that it is research information |
| MCP server is exposed publicly | Require a token from the start; add OAuth and usage limits before opening it to others |

## 10. Decisions needed

| Decision | Recommendation |
|---|---|
| Which field first? | Batteries, because H01M is a fairly clean definition. A field you know well is better still, since you'll spot bad insights faster. |
| Who is it for first? | You, as a private tool. R&D and strategy teams are the likely next audience. This affects wording and sign-in, not the data work. |
| Where is it hosted? | Decide at Milestone 1. Any managed Postgres with pgvector works. |

**Next step after approval:** Milestone 0. It needs a free USPTO Open Data Portal API key, and a Google Cloud project for the BigQuery check.

## Sources

- [PatentsView move to the Open Data Portal](https://www.uspto.gov/subscription-center/2026/patentsview-migrating-uspto-open-data-portal-march-20)
- [PatentsView Q4 2025 release](https://www.uspto.gov/subscription-center/2026/patentsview-releases-q4-2025-data-update)
- [USPTO bulk data to Open Data Portal mapping](https://data.uspto.gov/documents/documents/BDSS-to-ODP-API-Mapping.pdf)
- [Patent application full text, 2001 to present](https://catalog.data.gov/dataset/patent-application-full-text-2001-present)
- [Google Patents Public Data](https://github.com/google/patents-public-data)
- [CPC definition of H01M](https://www.uspto.gov/web/patents/classification/cpc/html/defH01M.html)
- [Example of an existing patent MCP server](https://cdn.jsdelivr.net/npm/patents-mcp-server@1.0.4/README.md)
