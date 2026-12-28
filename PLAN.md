# Patent Insight: plan

## 1. What we're building

A page that shows the overall trend in a technical field: how much is being filed, which topics are growing, who is driving them and who is new. Anyone who wants the details opens the full patent through its link.

**First version:** batteries (CPC class H01M), US patents, five years of history. The field is a setting, so others can be added.

**We don't store patent text.** Abstracts, descriptions and claims stay at the patent office and Google Patents.

**Not planned:** patent search, claim analysis, legal advice, non-US patents.

## 2. How it fits together

```text
USPTO weekly files --> loader (Python) --> small files in data/ --> overview.json --> one web page
                                                                          |
                                                                          +--> MCP server
```

- **No database, server or AI.** The numbers are plain counts, so running it costs nothing.
- **Topics come from the patent office's own codes,** listed in `fields.toml`.
- **The page and the MCP server read the same file,** so their numbers will always match.

## 3. Facts about patent data that shape the design

- **Recent filings are partly invisible.** Applications generally publish 18 months after their earliest filing. Measured from the US filing date, 10% of the sampled battery applications took more than 30 months. The page leads with publication date and shades the last 30 months of the filing-date chart.
- **Publication is weekly:** grants on Tuesdays, applications on Thursdays.
- **One invention can appear twice,** as an application and later as a grant. The page keeps them apart.
- **Company names are messy.** Variants are merged by rules in `loader/companies.toml`. Only 46% of sampled applications list an assignee, so the applicant is the fallback.
- **H01M also covers fuel cells.** About 9% of patents are only about them. The page leaves them out unless asked.
- **Weekly files get revised** as `_r1` or `_r2`. The highest revision replaces the week.

## 4. Status

| Step | Status |
|---|---|
| Five years of data | Done: 522 weekly files, none missing |
| Overview page | Done, with leaders and newest patents for each topic |
| Weekly update | A Claude scheduled task runs it every Friday, saves the data here and refreshes the page |
| MCP server | Online on Cloudflare's free plan: `https://battery-patents.patent-insight.workers.dev/mcp` |
| Phone and computer app | An installable web page at `https://battery-patents.patent-insight.workers.dev`, updated by the same Friday refresh |
| App Store app | [Flutter app](app/) built. Publishing needs an Apple developer account ($99 a year). |
| More fields | Later |

## 5. Decisions

| Date | Decision |
|---|---|
| 2026-12-27 | Start with batteries |
| 2026-12-28 | **Keep it small.** Store facts for trends only, not patent text. This took five years of data from 862 MB to 11 MB and removed the need for a database, so the Supabase project is no longer used. |
| 2026-12-28 | Claim analysis is dropped from the plan. The [labelling trial](trials/labelling/README.md) stays for reference. |
| 2026-12-28 | Make the page installable instead of building in Flutter: one link for every device, with much less to build. |
| 2026-12-28 | Build a real App Store app in Flutter too. It reads the same files, so there is still no server or database. |

## 6. Checks

- **Same numbers after shrinking:** every figure on the page matches the earlier database version, except for two spacecraft patents that have no battery code of their own and are now left out.
- **Sample weeks:** 12 weekly files read again gave exactly the stored rows.
- **Completeness:** total applications per week, across all fields, match PatentsView in 208 of 209 weeks through 2025. PatentsView has no 2026 data yet.
- **Top 25 companies:** all 373 printed names behind them were read by Claude, not by a person, and none was merged wrongly. Rare misspellings are still separate, and a renamed company looks new until a rule is added.
- **Not confirmed:** the official USPTO download limits.

## Sources

- [PatentsView move to the Open Data Portal](https://www.uspto.gov/subscription-center/2026/patentsview-migrating-uspto-open-data-portal-march-20)
- [PatentsView Q4 2025 release](https://www.uspto.gov/subscription-center/2026/patentsview-releases-q4-2025-data-update)
- [USPTO bulk data to Open Data Portal mapping](https://data.uspto.gov/documents/documents/BDSS-to-ODP-API-Mapping.pdf)
- [Patent application full text, 2001 to present](https://catalog.data.gov/dataset/patent-application-full-text-2001-present)
- [CPC definition of H01M](https://www.uspto.gov/web/patents/classification/cpc/html/defH01M.html)
- [Example of an existing patent MCP server](https://cdn.jsdelivr.net/npm/patents-mcp-server@1.0.4/README.md)
