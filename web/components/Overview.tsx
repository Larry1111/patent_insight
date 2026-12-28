import { useState, type ReactNode } from "react";
import {
  FILING_LAG_MONTHS, byGrowth, count, filingsCompleteUntil, formatDate, growth, signed, weekly, years,
} from "../lib/stats";
import type { Count, DocType, Overview as Data, Recent, Scope, Topic } from "../lib/types";
import { InstallButton, InstallHint, OfflineNote } from "./App";
import { Choice, TimeChart, YearChart } from "./charts";

type View = "weekly" | "yearly" | "filed";
const COLOR: Record<DocType, string> = { application: "var(--applications)", grant: "var(--grants)" };
const PLURAL: Record<DocType, string> = { application: "Applications", grant: "Grants" };
const PAGE = 8;
const TOP = 10;

const upDown = (percent: number | null) =>
  percent === null ? "have too little history to compare" :
  Math.round(percent) === 0 ? "are level with last year" :
  `are ${percent > 0 ? "up" : "down"} ${Math.abs(Math.round(percent))}% in a year`;

export function Overview({ data, app }: { data: Data; app?: boolean }) {
  const [type, setType] = useState<DocType>("application");
  const [wide, setWide] = useState(false);
  const [view, setView] = useState<View>("weekly");
  const [topic, setTopic] = useState("");
  const scope: Scope = wide ? "all" : "core";
  const singular = (name: string) => name.toLowerCase().replace(/ies$/, "y").replace(/s$/, "");
  const field = singular(data.field.name) + (wide && data.field.outside ? ` and ${singular(data.field.outside)}` : "");
  const what = type === "application" ? "applications" : "grants";

  const totals = { application: years(data, "application", scope), grant: years(data, "grant", scope) };
  const last = (t: DocType) => totals[t].at(-1)?.value ?? 0;
  const prior = (t: DocType) => totals[t].at(-2)?.value ?? 0;
  const total = growth(last(type), prior(type));
  const lines = { application: weekly(data, "application", scope), grant: weekly(data, "grant", scope) };
  const share = (100 * last(type)) / data.us[type].now;
  const shareBefore = (100 * prior(type)) / data.us[type].before;
  const newest = lines[type].at(-1)!;

  const topics = byGrowth(data.topics[`${type}:${scope}`].filter((t) => t.kind === "topic"));
  const uses = byGrowth(data.topics[`${type}:${scope}`].filter((t) => t.kind === "use"));
  const companies = data.companies[`${type}:${scope}`];
  const entrants = data.entrants[scope];
  const newestPatents = data.recent.filter((r) => r.type === type && (wide || r.core));

  return (
    <main>
      <header className="band" id="trend">
        <div className="inner">
          {app && <OfflineNote />}
          <div className="top">
            <h1>US {field} patent {what} {upDown(total)}</h1>
            <div className="controls">
              <Choice label="Kind of patent" value={type} onChange={setType} options={[["application", "Applications"], ["grant", "Grants"]]} />
              {data.field.outside && (
                <label className="tick">
                  <input id="wide" type="checkbox" checked={wide} onChange={(e) => setWide(e.target.checked)} />
                  Include {data.field.outside.toLowerCase()}
                </label>
              )}
              {app && <InstallButton />}
            </div>
          </div>
          <dl className="figures">
            <div><dt>{PLURAL[type]} in the last 52 weeks</dt><dd>{count(last(type))}</dd><p>{count(prior(type))} the year before</p></div>
            <div><dt>Newest week, {formatDate(newest.week, { day: "numeric", month: "short" })}</dt><dd>{count(newest.value)}</dd><p>{count(Math.round(newest.average ?? 0))} is the 13-week average</p></div>
            <div><dt>Share of all US {what}</dt><dd>{share.toFixed(1)}%</dd><p>{shareBefore.toFixed(1)}% the year before</p></div>
          </dl>
          <div className="charthead">
            <h2>{view === "filed" ? "Applications by US filing month" : view === "yearly" ? "Published in each 52-week year" : "Published each week, 13-week average"}</h2>
            <Choice label="Chart view" value={view} onChange={setView} options={[["weekly", "Weekly"], ["yearly", "Yearly"], ["filed", "By filing date"]]} />
          </div>
          <Volume data={data} view={view} type={type} scope={scope} lines={lines} totals={totals} />
        </div>
      </header>

      <section className="inner" id="topics">
        <h2>{topics[0] ? `Fastest growing: ${topics[0].name.toLowerCase()}` : "Topics"}</h2>
        <p className="lead">
          {PLURAL[type]} in the last 52 weeks against the 52 before. Anything above the {field} total is taking a bigger share of
          the field. A patent can be in several topics. Open a topic to see who leads it and its newest patents.
        </p>
        <Growth items={topics} total={{ name: `All ${field} ${what}`, now: last(type), before: prior(type) }}
          detail={(t) => (
            <Detail topic={t} what={what} years={totals[type].map((y) => y.to.slice(0, 4))}
              patents={newestPatents.filter((r) => r.topics.includes(t.name))}
              showAll={() => { setTopic(t.name); document.getElementById("newest")?.scrollIntoView(); }} />
          )} />
        {uses.length > 0 && (
          <>
            <h3>By stated use</h3>
            <Growth items={uses} />
          </>
        )}
      </section>

      <section className="pale" id="companies">
        <div className="inner two">
          <div>
            <h2>{companies[0]?.name} published the most {what}</h2>
            <p className="lead">Top {companies.length} owners in the last 52 weeks. Patents with joint owners count once for each.</p>
            <Companies items={companies} />
          </div>
          <div>
            <h2>New to the field</h2>
            <p className="lead">First {field} patent published in the last 18 months, with at least eight since. Applications and grants together.</p>
            <ul className="entrants">
              {entrants.map((e) => (
                <li key={e.name}><b>{e.name}</b><span>{e.patents} since {formatDate(e.first, { month: "short", year: "numeric" })}</span></li>
              ))}
            </ul>
            {entrants.length === 0 && <p>No company meets this yet.</p>}
          </div>
        </div>
      </section>

      <Latest data={data} type={type} patents={newestPatents} topic={topic} setTopic={setTopic} />

      <footer className="band">
        <div className="inner notes">
          {app && <InstallHint />}
          <h2>About these numbers</h2>
          <p>
            US patents only, from USPTO weekly files, {formatDate(data.first)} to {formatDate(data.latest.application)}.
            {" "}An application shows what a company wants to
            protect; a grant shows what it got. The same invention can appear as both.
          </p>
          <p>
            Topics and uses come from the patent office's classification codes. The code for a use is optional, so those counts are low.
            Company names are merged by rule, and businesses run separately, such as LG Chem and LG Energy Solution, are kept apart.
            This is research information, not legal advice.
          </p>
        </div>
      </footer>
      <nav className="jump" aria-label="Sections">
        <a href="#trend">Trend</a><a href="#topics">Topics</a><a href="#companies">Companies</a><a href="#newest">Newest</a>
      </nav>
    </main>
  );
}

function Volume({ data, view, type, scope, lines, totals }: {
  data: Data; view: View; type: DocType; scope: Scope;
  lines: Record<DocType, ReturnType<typeof weekly>>; totals: Record<DocType, ReturnType<typeof years>>;
}) {
  const kinds: DocType[] = ["application", "grant"];
  if (view === "yearly") {
    const list = totals.application.map((y, i) => ({
      from: y.from, to: y.to,
      values: kinds.map((k) => ({ name: PLURAL[k], color: COLOR[k], value: totals[k][i]?.value ?? 0 })),
    }));
    return (
      <>
        <Legend kinds={kinds} />
        <YearChart label="Applications and grants published in each 52-week year" years={list} />
      </>
    );
  }
  if (view === "filed") {
    const months = data.filings;
    const complete = filingsCompleteUntil(data.latest.application);
    const from = months.findIndex((m) => m.month > complete);
    return (
      <>
        <TimeChart label="Applications by the month they were filed in the US" dates={months.map((m) => `${m.month}-01`)}
          series={[{ name: "Applications filed", color: COLOR.application, strong: true, values: months.map((m) => m[scope]) }]}
          shadeFrom={from < 0 ? undefined : from} shadeText="Still incomplete"
          describe={(i) => ({
            heading: formatDate(`${months[i].month}-01`, { month: "long", year: "numeric" }) + (months[i].month > complete ? ", incomplete" : ""),
            rows: [{ name: "filed", color: COLOR.application, value: count(months[i][scope]) }],
          })} />
        <p className="under">
          The drop at the end isn't real. Applications stay secret until they are published, which can take about {FILING_LAG_MONTHS} months
          from the US filing date.
        </p>
        <Table head={["Month filed", "Applications"]} rows={months.map((m) => [formatDate(`${m.month}-01`, { month: "short", year: "numeric" }), count(m[scope])]).reverse()} />
      </>
    );
  }
  const n = Math.min(lines.application.length, lines.grant.length);
  const cut = { application: lines.application.slice(-n), grant: lines.grant.slice(-n) };
  return (
    <>
      <TimeChart label="Applications and grants published each week, with 13-week averages" dates={cut.application.map((p) => p.week)}
        series={kinds.map((k) => ({
          name: PLURAL[k], color: COLOR[k], strong: k === type, values: cut[k].map((p) => p.average), behind: cut[k].map((p) => p.value),
        }))}
        describe={(i) => ({
          heading: `Week of ${formatDate(cut.grant[i].week)}`,
          rows: kinds.map((k) => ({
            name: `${PLURAL[k].toLowerCase()}, average ${cut[k][i].average === null ? "–" : count(Math.round(cut[k][i].average!))}`,
            color: COLOR[k], value: count(cut[k][i].value),
          })),
        })} />
      <Table head={["Week of", "Applications", "Grants"]}
        rows={cut.grant.map((p, i) => [formatDate(p.week), count(cut.application[i].value), count(p.value)]).reverse()} />
    </>
  );
}

const Legend = ({ kinds }: { kinds: DocType[] }) => (
  <p className="legend">{kinds.map((k) => <span key={k}><i style={{ background: COLOR[k] }} />{PLURAL[k]}</span>)}</p>
);

const Table = ({ head, rows }: { head: string[]; rows: string[][] }) => (
  <details>
    <summary>Show as a table</summary>
    <div className="tall">
      <table>
        <thead><tr>{head.map((h) => <th key={h} scope="col">{h}</th>)}</tr></thead>
        <tbody>{rows.map((r) => <tr key={r[0]}>{r.map((c, i) => <td key={i}>{c}</td>)}</tr>)}</tbody>
      </table>
    </div>
  </details>
);

type Ranked = Topic & { percent: number };
function Growth({ items, total, detail }: { items: Ranked[]; total?: Count; detail?: (topic: Ranked) => ReactNode }) {
  const all = total ? byGrowth([...items, { ...total, kind: "topic" as const, years: [], leaders: [], percent: 0 }], 1) : items;
  const most = Math.max(...all.map((t) => t.percent), 0);
  const least = Math.min(...all.map((t) => t.percent), 0);
  const span = Math.max(most - least, 1);
  return (
    <ol className="growth">
      {all.map((t) => {
        const isTotal = t.name === total?.name;
        const row = (
          <>
            <span className="name">{t.name}</span>
            <span className="track">
              <i style={{
                left: `${(100 * (Math.min(t.percent, 0) - least)) / span}%`,
                width: `${(100 * Math.abs(t.percent)) / span}%`,
              }} className={t.percent < 0 ? "down" : undefined} />
            </span>
            <b>{signed(t.percent)}</b>
            <span className="n">{count(t.before)} to {count(t.now)}</span>
          </>
        );
        return (
          <li key={t.name} className={isTotal ? "total" : undefined}>
            {detail && !isTotal
              ? <details name="topic"><summary className="row">{row}</summary>{detail(t)}</details>
              : <div className="row">{row}</div>}
          </li>
        );
      })}
    </ol>
  );
}

function Detail({ topic, what, years, patents, showAll }: {
  topic: Topic; what: string; years: string[]; patents: Recent[]; showAll: () => void;
}) {
  const most = Math.max(...topic.years, 1);
  return (
    <div className="detail">
      <div>
        <h3>{what === "grants" ? "Grants" : "Applications"} a year</h3>
        <ol className="bars">
          {topic.years.map((n, i) => (
            <li key={years[i]}><b>{count(n)}</b><i style={{ height: `${(64 * n) / most}px` }} /><span>{years[i]}</span></li>
          ))}
        </ol>
      </div>
      <div>
        <h3>Who leads</h3>
        <ol className="leaders">{topic.leaders.map((c) => <li key={c.name}><span>{c.name}</span><b>{count(c.now)}</b></li>)}</ol>
      </div>
      <div>
        <h3>Newest patents</h3>
        {patents.length === 0 && <p>None in the newest week.</p>}
        <ul className="examples">
          {patents.slice(0, 3).map((p) => (
            <li key={p.id}><a href={link(p.id)} target="_blank" rel="noreferrer">{p.title}</a><span>{p.companies.join(", ")}</span></li>
          ))}
        </ul>
        {patents.length > 3 && <button type="button" className="more" onClick={showAll}>Show all {patents.length}</button>}
      </div>
    </div>
  );
}

function Companies({ items }: { items: Count[] }) {
  const [all, setAll] = useState(false);
  const most = items[0]?.now ?? 1;
  return (
    <>
    <ol className="companies">
      {(all ? items : items.slice(0, TOP)).map((c, i) => (
        <li key={c.name}>
          <span className="rank">{i + 1}</span>
          <span className="name">{c.name}</span>
          <span className="track"><i style={{ width: `${(100 * c.now) / most}%` }} /></span>
          <b>{count(c.now)}</b>
          <span className="n" title={`${count(c.before)} the year before`}>{signed(growth(c.now, c.before))}</span>
        </li>
      ))}
    </ol>
    {items.length > TOP && <button type="button" className="more" onClick={() => setAll(!all)}>{all ? `Show the top ${TOP}` : `Show all ${items.length}`}</button>}
    </>
  );
}

function Latest({ data, type, patents, topic, setTopic }: {
  data: Data; type: DocType; patents: Recent[]; topic: string; setTopic: (topic: string) => void;
}) {
  const [text, setText] = useState("");
  const [limit, setLimit] = useState(PAGE);
  const words = text.toLowerCase().split(/\s+/).filter(Boolean);
  const found = patents.filter((r) => {
    const all = `${r.title} ${r.companies.join(" ")} ${r.id}`.toLowerCase();
    return (!topic || r.topics.includes(topic)) && words.every((w) => all.includes(w));
  });
  const topics = data.topics[`${type}:all`].filter((t) => t.kind === "topic").map((t) => t.name).sort();
  return (
    <section className="inner" id="newest">
      <h2>Newest {type === "application" ? "applications" : "grants"}</h2>
      <p className="lead">All {count(patents.length)} published on {formatDate(data.latest[type])}. Each title opens the full patent on Google Patents.</p>
      <div className="filters">
        <input id="find" type="search" placeholder="Search titles and companies" aria-label="Search titles and companies"
          value={text} onChange={(e) => { setText(e.target.value); setLimit(PAGE); }} />
        <select id="topic" aria-label="Topic" value={topic} onChange={(e) => { setTopic(e.target.value); setLimit(PAGE); }}>
          <option value="">All topics</option>
          {topics.map((t) => <option key={t}>{t}</option>)}
        </select>
        <span role="status">{count(found.length)} found</span>
      </div>
      <ul className="patents">{found.slice(0, limit).map((r) => <Patent key={r.id} patent={r} />)}</ul>
      {found.length === 0 && <p>Nothing from this week matches. Try fewer words or another topic.</p>}
      {found.length > limit && <button type="button" className="more" onClick={() => setLimit(limit + 24)}>Show more</button>}
    </section>
  );
}

const link = (id: string) => `https://patents.google.com/patent/${id}/en`;

const Patent = ({ patent: p }: { patent: Recent }) => (
  <li>
    <span className="number">{p.id}</span>
    <div><a href={link(p.id)} target="_blank" rel="noreferrer">{p.title}</a><span>{p.companies.join(", ")}</span></div>
    <span className="tags">{p.topics.join(", ")}</span>
  </li>
);
