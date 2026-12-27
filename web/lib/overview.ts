import { readFile } from "node:fs/promises";
import path from "node:path";
import { parse } from "smol-toml";
import { rows } from "./db";
import type { Count, DocType, Entrant, Overview, Recent, Scope, Slice, Topic } from "./types";

const COMPANIES = 25;
/** A company is new when its first patent in the field is at most this old... */
const ENTRANT_WEEKS = 78;
/** ...and it has at least this many. */
const ENTRANT_PATENTS = 8;

/**
 * "Now" is the last 52 weekly files up to the newest one, "before" is the 52 files before that.
 * $1 is the field and $2 the newest week.
 */
const WINDOWED = `
  with windowed as (
    select d.id, d.doc_type, f.core, d.published_on > $2::date - 364 as now
    from documents d join document_fields f on f.document_id = d.id
    where f.field = $1 and d.published_on > $2::date - 728
  )`;

type Split = { name: string; type: DocType; now_core: number; before_core: number; now_all: number; before_all: number };
const SPLIT = `
  (count(*) filter (where now and core))::int as now_core,
  (count(*) filter (where not now and core))::int as before_core,
  (count(*) filter (where now))::int as now_all,
  (count(*) filter (where not now))::int as before_all`;

function slices<T extends Split, R extends Count>(found: T[], limit: number, extra: (row: T) => Omit<R, keyof Count>) {
  const result = {} as Record<Slice, R[]>;
  for (const type of ["application", "grant"] as const)
    for (const scope of ["core", "all"] as const)
      result[`${type}:${scope}`] = found
        .filter((r) => r.type === type)
        .map((r) => ({ name: r.name, now: r[`now_${scope}`], before: r[`before_${scope}`], ...extra(r) }) as R)
        .filter((r) => r.now + r.before > 0)
        .sort((a, b) => b.now - a.now || b.before - a.before || a.name.localeCompare(b.name))
        .slice(0, limit);
  return result;
}

async function fieldSettings(slug: string) {
  const config = parse(await readFile(path.join(process.cwd(), "..", "fields.toml"), "utf8")) as Record<
    string, { name: string; outside?: { name: string } }>;
  if (!config[slug]) throw new Error(`fields.toml has no field called ${slug}`);
  return { slug, name: config[slug].name, outside: config[slug].outside?.name ?? null };
}

export async function getOverview(slug: string): Promise<Overview> {
  const field = await fieldSettings(slug);
  const files = await rows<{ type: DocType; latest: string; first: string }>(
    `select doc_type as type, max(week)::text as latest, min(week)::text as first
     from source_files where $1 = any(fields) group by 1`, [slug]);
  const latest = Object.fromEntries(files.map((f) => [f.type, f.latest])) as Record<DocType, string>;
  if (!latest.application || !latest.grant) throw new Error(`Nothing is loaded for ${slug}. Run: python -m loader update`);
  const newest = latest.application > latest.grant ? latest.application : latest.grant;

  const [weeks, filings, us, topics, companies, entrants, recent] = await Promise.all([
    rows<Overview["weeks"][number]>(`
      select d.published_on::text as week, d.doc_type as type,
             (count(*) filter (where f.core))::int as core, count(*)::int as all
      from documents d join document_fields f on f.document_id = d.id
      where f.field = $1 group by 1, 2 order by 1`, [slug]),
    rows<Overview["filings"][number]>(`
      select to_char(filed, 'YYYY-MM') as month, (count(*) filter (where core))::int as core, count(*)::int as all
      from (select d.application_number, min(d.filed_on) as filed, bool_or(f.core) as core
            from documents d join document_fields f on f.document_id = d.id
            where f.field = $1 group by 1) a
      where filed >= (select min(week) from source_files) group by 1 order by 1`, [slug]),
    rows<{ type: DocType; now: number; before: number }>(`
      select doc_type as type, (sum(total_documents) filter (where week > $1::date - 364))::int as now,
             coalesce(sum(total_documents) filter (where week <= $1::date - 364), 0)::int as before
      from source_files where week > $1::date - 728 group by 1`, [newest]),
    rows<Split & { kind: Topic["kind"] }>(`${WINDOWED}
      select t.name, t.kind, w.doc_type as type, ${SPLIT}
      from windowed w join document_topics x on x.document_id = w.id and x.field = $1
      join topics t on t.field = x.field and t.name = x.topic
      group by 1, 2, 3`, [slug, newest]),
    rows<Split>(`${WINDOWED}
      select c.company as name, w.doc_type as type, ${SPLIT}
      from windowed w join document_companies c on c.document_id = w.id
      group by 1, 2`, [slug, newest]),
    rows<Entrant & { scope: Scope }>(`
      with owned as (
        select c.company as name, d.published_on, f.core
        from document_companies c join documents d on d.id = c.document_id
        join document_fields f on f.document_id = d.id where f.field = $1)
      select scope, name, min(published_on)::text as first, count(*)::int as patents
      from owned join (values ('core'), ('all')) s(scope) on core or scope = 'all'
      where exists (select 1 from company_names n where n.company = owned.name and n.organisation)
      group by 1, 2 having min(published_on) > $2::date - $3 * 7 and count(*) >= $4
      order by patents desc, name`, [slug, newest, ENTRANT_WEEKS, ENTRANT_PATENTS]),
    rows<Recent>(`
      select d.id, d.doc_type as type, d.title, d.published_on::text as published, f.core,
             array(select company from document_companies c where c.document_id = d.id order by 1) as companies,
             array(select x.topic from document_topics x join topics t on t.field = x.field and t.name = x.topic
                   where x.document_id = d.id and x.field = $1 and t.kind = 'topic' order by t.position) as topics
      from documents d join document_fields f on f.document_id = d.id
      where f.field = $1 and ((d.doc_type = 'application' and d.published_on = $2)
                           or (d.doc_type = 'grant' and d.published_on = $3))
      order by d.published_on desc, d.id`, [slug, latest.application, latest.grant]),
  ]);

  const entrantsIn = (scope: Scope) =>
    entrants.filter((e) => e.scope === scope).map(({ name, first, patents }) => ({ name, first, patents }));
  return {
    field, latest, weeks, filings, recent,
    first: files.map((f) => f.first).sort()[0],
    us: Object.fromEntries(us.map((u) => [u.type, { now: u.now, before: u.before }])) as Overview["us"],
    topics: slices<Split & { kind: Topic["kind"] }, Topic>(topics, Infinity, (r) => ({ kind: r.kind })),
    companies: slices<Split, Count>(companies, COMPANIES, () => ({})),
    entrants: { core: entrantsIn("core"), all: entrantsIn("all") },
  };
}
