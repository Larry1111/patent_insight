# Patent Insight: plan

Status: the data check (Milestone 0) and the data loader (Milestone 1) finished 2026-12-27. The overview page (Milestone 2) was built the same day. Claim insights (Milestone 3) are next. See the results in sections [12](#12-milestone-1-results) and [13](#13-milestone-2-results).

## 1. What we're building

A dashboard and MCP server that show where invention in a technical field is heading: what is being filed, what is being claimed, who is driving it, and what changed recently.

It is not another patent search tool. Search is well covered, including by existing MCP servers. The value here is the trend and claims analysis on top, with every insight linked to the patents behind it.

**First version:** one field, US patents only, about five years of history. The first field is batteries (CPC class H01M). The field is a setting, not something built into the code, so others can be added later.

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

- **Recent filings are partly invisible.** Applications generally publish 18 months after their *earliest* filing, which is often a foreign one. Measured from the US filing date, the sampled battery applications took a median of 7.6 months, but 10% took more than 30. A chart by filing date therefore appears to collapse at the end. The app leads with publication date and shades the last 30 months of any filing-date chart as incomplete.
- **Publication is weekly.** US grants issue on Tuesdays and applications publish on Thursdays. A daily publication chart is a row of spikes, so weekly is the default. Daily stays available and is more useful for filing dates.
- **One invention can appear twice,** first as an application and later as a grant. The two are linked by application number so totals don't double count.
- **Applications and grants mean different things.** Application claims show what a company wants; granted claims show what it got.
- **Company names are messy.** Variants and subsidiaries must be merged before any ranking is trustworthy. Only 46% of sampled battery applications list an assignee, but all list an applicant, so the applicant is the fallback.
- **H01M is not only batteries.** It also covers fuel cells. About 8% of sampled patents have only fuel-cell codes, so fuel cells are labelled as a separate subtopic that can be switched off.
- **Weekly files get revised.** The USPTO sometimes reissues a week as `_r1` or `_r2`. The one checked was a full replacement with 26 grants removed, so the loader uses the highest revision for each week.

## 4. Data sources

| Source | Use | Known | Still to check |
|---|---|---|---|
| USPTO Open Data Portal: `PTGRXML` (grants) and `APPXML` (applications) | Five-year history and weekly updates | Full-text XML without images, current to the week. Free API key required. Five years is 522 files, 83 GB zipped. | Official download limits. Until confirmed, download each file once and keep it. |
| PatentsView files on the same portal (`PVGPATDIS`, `PVPGPUBDIS`) | Cleaned-up company names | Updated quarterly; covers data through 2025-12-31 | How well its names match battery companies |

Google's BigQuery dataset was considered for history and dropped. The USPTO files cover the full period and load quickly, and one source means one parser. Names in patents newer than the latest PatentsView release are matched by our own rules until the next release.

## 5. How it fits together

```text
USPTO weekly files --+
                     +--> Ingestion (Python) --> Postgres + pgvector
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
| `claims` | Independent claims: text and claim number |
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
| 0 | **Check the data.** Done, except for the official download limits. | Number of patents in the field, history source and labelling cost are known |
| 1 | **Load the field.** Done, in a temporary database. Parser, database, five-year history, weekly update. | Counts for sample weeks match the source files; rerunning a week creates no duplicates |
| 2 | **Overview page.** Done. Volume, companies, subtopics. | The top 25 companies are checked for bad merges |
| 3 | **Claim insights.** Labels, themes, emerging flags. | At least 85% of 100 hand-checked labels are right, and someone who knows the field finds the themes useful |
| 4 | **MCP server.** The four tools above. | Answers match the dashboard for the same question |
| 5 | **Weekly digest and deployment.** | Two weekly updates in a row run without help |

**Milestone 3 is the go/no-go point.** If the claim insights aren't useful, change the approach before adding fields. A 100-patent trial has been labelled early to find out sooner, and its hand check is optional and postponed: the labels are promising but unproven until people have used them in the app on a small batch. Results so far are in [trials/labelling](trials/labelling/README.md).

## 9. Costs and risks

**Claim labelling estimate.** Assumes 2,000 input and 600 output tokens per patent at December 2026 list prices with the 50% batch discount. The input figure looks safe: the sampled abstracts and independent claims average roughly 500 to 700 tokens before instructions. The output figure is still a guess until the trial.

| Claude tier | Per 1,000 patents | About 95,000 patents |
|---|---|---|
| Opus | $10.00 | $950 |
| Sonnet | $5.00 | $475 |
| Haiku | $0.25 | $24 |

Run the 100-patent trial on all three and use the cheapest one that meets the 85% bar. Hosting costs are not estimated yet.

| Risk | Response |
|---|---|
| Claim insights are generic or wrong | Early 100-patent trial; hand-checked sample; source patents always shown |
| Company rankings are wrong | Own merge rules in `loader/companies.toml`; check the top companies; keep raw names |
| Users read incomplete data as a decline | Shading in charts and warnings in MCP responses |
| Source formats or limits change | Save raw files; alert when a weekly load is missing or unusually small |
| Users treat output as legal advice | State clearly that it is research information |
| MCP server is exposed publicly | Require a token from the start; add OAuth and usage limits before opening it to others |

## 10. Decisions

| Decision | Status |
|---|---|
| Which field first? | **Decided:** batteries (H01M). |
| Who is it for first? | Open. Recommended: you, as a private tool. R&D and strategy teams are the likely next audience. This affects wording and sign-in, not the data work. |
| Where is the data hosted? | Supabase's free plan, updated twice a week by GitHub Actions. See [section 14](#14-hosting). Where the dashboard itself runs is still open. |

**Next step:** the first hosted load, then Milestone 3 on a small batch.

## 11. Milestone 0 results

Measured on 2026-12-27 from six grant weeks and six application weeks between March 2022 and December 2026. A patent counts as in the field if any of its CPC codes is H01M.

| | Grants | Applications |
|---|---|---|
| Battery patents in the sample | 708 | 1,485 |
| Per week, average (range) | 118 (94 to 147) | 248 (153 to 326) |
| Five-year estimate | about 31,000 | about 65,000 |
| Independent claims per patent | 1.8 | 1.8 |
| Lists an assignee | 98% | 46% |
| Months from US filing to publication, median | 39.5 | 7.6 |

- **Total:** about 95,000 publications over five years. This is a rough estimate from 12 files; the low and high weeks would give 64,000 to 123,000.
- **Data quality:** every sampled battery record parsed and had a filing date, an abstract and at least one independent claim.
- **Speed:** 10 files downloaded in 12 seconds and were read in 28. At that rate the five-year history takes under an hour, unless a download limit applies.
- **Company names:** fixing only capitals and punctuation merged 379 grant names into 342, so real name matching is still needed.
- **Not confirmed:** the official USPTO download limits. The page is https://data.uspto.gov/apis/api-rate-limits, but it did not load from the development environment.

## 12. Milestone 1 results

Loaded on 2026-12-27 with `python -m loader update`: 522 weekly files, none missing.

| Published in | Battery applications | Battery grants |
|---|---|---|
| 2022 | 9,129 | 5,554 |
| 2023 | 10,971 | 5,382 |
| 2024 | 12,717 | 6,101 |
| 2025 | 13,545 | 6,477 |
| 2026 (to 24 December) | 15,676 | 7,430 |
| **Five years, including the last week of 2021** | **62,202** | **31,050** |

- **Total:** 93,252 publications from 74,750 separate applications. An application and its later grant count as two publications.
- **Sample weeks:** all 12 match the Milestone 0 counts, patent for patent. Loading them again created no duplicates.
- **Completeness:** total applications per week, across all fields, match PatentsView in 208 of 209 weeks through 2025. In the other week we have one more. PatentsView has no 2026 data yet, so 2026 is not checked this way.
- **Unused numbers:** about 4,400 application numbers in 2023 appear in neither the weekly files nor PatentsView. They are not a loading error.
- **Known oddities:** 12 records have no abstract, 71 have no background text and 10 have no claim marked independent.
- **Not done yet:** the weekly update is a command, not a schedule. Scheduling needs a permanent database.

## 13. Milestone 2 results

- **Fuel cells are left out by default.** H01M covers fuel cells too, and 9% of the loaded patents are only about them. The page can include them. Counts in section 12 include them, so they are higher than the page's.
- **Battery applications:** 14,601 in the last 52 weeks, up 16% from 12,578. Their share of all US applications rose from 3.2% to 3.5%.
- **Company names:** 12,066 printed names became 8,509 companies, by ignoring spelling differences and applying 63 rules. We used our own rules instead of PatentsView names, because those stop at 2025.
- **Top 25 check:** done by Claude, not by a person. Every printed name behind them was read and none was merged wrongly. Misspelled names with a handful of patents each are still separate. The large jumps (LG Energy Solution, SK On, AESC) also appear when counting raw names.
- **Topics:** 17 topics and three uses, defined by CPC codes. No AI labels are used on this page.
- **New entrants** depend on name rules. A renamed company looks new until a rule is added.

## 14. Hosting

- **Set up on 2026-12-27:** a free Supabase project with empty, private tables, and a GitHub Actions job. The first load waits for the two repository secrets.
- **Trimmed to fit 500 MB:** dependent claims and background text are no longer stored. That took five years from 862 MB to 355 MB. The overview page is identical on the trimmed data. Both can be read again from the USPTO files if a later step needs them.
- **Room left:** the account's other project uses 26 MB. Recent years are larger than old ones, by about 24 MB when a 2022 year is swapped for a 2026 one, so the rolling five years will slowly grow.
- **Free plan limits:** Supabase can pause a project after a week of low activity. The twice-weekly job should prevent that, but it isn't guaranteed. GitHub turns off scheduled jobs in public repositories after 60 days without repository activity.

## Sources

- [PatentsView move to the Open Data Portal](https://www.uspto.gov/subscription-center/2026/patentsview-migrating-uspto-open-data-portal-march-20)
- [PatentsView Q4 2025 release](https://www.uspto.gov/subscription-center/2026/patentsview-releases-q4-2025-data-update)
- [USPTO bulk data to Open Data Portal mapping](https://data.uspto.gov/documents/documents/BDSS-to-ODP-API-Mapping.pdf)
- [Patent application full text, 2001 to present](https://catalog.data.gov/dataset/patent-application-full-text-2001-present)
- [CPC definition of H01M](https://www.uspto.gov/web/patents/classification/cpc/html/defH01M.html)
- [Example of an existing patent MCP server](https://cdn.jsdelivr.net/npm/patents-mcp-server@1.0.4/README.md)
