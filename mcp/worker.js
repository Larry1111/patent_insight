// The installable web app at /, the numbers for the phone app at /data, and a read-only MCP server at /mcp. One Cloudflare Worker, no database:
// both come from files in the GitHub repository, so pushing new data there updates them.
const REPO = "https://raw.githubusercontent.com/larry1111/patent_insight/HEAD/";
const DATA = `${REPO}data/batteries-`;
const FRESH_MS = 60 * 60 * 1000;
const VERSIONS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"];

const kind = { type: "string", enum: ["application", "grant"], description: "Applications show what companies want to protect; grants show what they got. Default: application." };
const topic = { type: "string", description: "A topic name as listed by battery_trends, such as 'Silicon anodes'." };
const tool = (name, title, description, properties, required = []) => ({
  name, title, description, inputSchema: { type: "object", properties, required, additionalProperties: false },
  annotations: { readOnlyHint: true, openWorldHint: false },
});
const TOOLS = [
  tool("battery_trends", "Battery patent trends", "The overall picture of US battery patents: yearly volume, growth, share of all US patents, how fast each topic is growing, the top 25 companies, and companies new to the field. Start here.",
    { type: kind, include_fuel_cells: { type: "boolean", description: "Also count patents that are only about fuel cells. Default: false." } }),
  tool("topic_detail", "One battery topic", "One topic in depth: patents per year, growth, leading companies and the newest patents with links to the full text.", { topic, type: kind }, ["topic"]),
  tool("compare_companies", "Compare companies", "Battery patents per year, growth and main topics for up to five companies, side by side. Covers companies with at least 10 battery patents in five years.",
    { companies: { type: "array", items: { type: "string" }, minItems: 1, maxItems: 5, description: "Company names, such as ['CATL', 'Samsung SDI']." }, type: kind }, ["companies"]),
  tool("newest_patents", "Newest battery patents", "Patents from the newest weekly publication, with links to the full text. Filter by words in the title or company, or by topic.",
    { search: { type: "string", description: "Words that must all appear in the title or company name." }, topic, type: kind, limit: { type: "integer", minimum: 1, maximum: 50, description: "Default: 10." } }),
];

class Problem extends Error {}

const cache = new Map(); // parsed files only, shared between requests
async function load(name) {
  const known = cache.get(name);
  if (known && Date.now() - known.at < FRESH_MS) return known.data;
  try {
    const reply = await fetch(`${DATA}${name}.json`, { cf: { cacheEverything: true, cacheTtlByStatus: { "200-299": 3600, "300-599": 0 } }, signal: AbortSignal.timeout(10_000) });
    if (!reply.ok) throw new Error(`HTTP ${reply.status}`);
    const data = await reply.json();
    cache.set(name, { data, at: Date.now() });
    return data;
  } catch (error) {
    console.error(JSON.stringify({ message: "could not load data", name, error: String(error) }));
    if (known) return known.data; // last week's numbers are better than none
    throw new Problem("The patent data can't be reached right now. Try again in a few minutes.");
  }
}

const growth = (now, before) => before < 20 ? null : Math.round((100 * (now - before)) / before);
const plain = (text) => text.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
const yearly = (ends, counts) => counts.map((patents, i) => ({ year_ending: ends[i], patents }));
const patent = (p) => ({ title: p.title, companies: p.companies, topics: p.topics, published: p.published, number: p.id, link: `https://patents.google.com/patent/${p.id}/en` });
const about = (data) => ({
  covers: `US patents published ${data.first} to ${data.latest.application}, from USPTO weekly files`,
  reading_notes: "Years are 52-week periods ending on the date shown. Growth compares the last 52 weeks with the 52 before; null means too few patents to compare. Topics come from patent office codes and a patent can be in several.",
});

function findTopic(data, type, name, scope = "core") {
  const topics = data.topics[`${type}:${scope}`], wanted = plain(name);
  const found = topics.find((t) => plain(t.name) === wanted) ?? topics.filter((t) => wanted && plain(t.name).includes(wanted));
  if (!Array.isArray(found)) return found;
  if (found.length === 1) return found[0];
  throw new Problem(`${found.length ? "Several topics match" : "No topic called"} "${name}". Topics: ${topics.map((t) => t.name).join("; ")}.`);
}

function findCompany(list, name) {
  const wanted = plain(name);
  const names = (c) => [c.name, ...c.also].map(plain);
  const exact = list.find((c) => names(c).includes(wanted));
  if (exact) return exact;
  const near = wanted.length < 2 ? [] : list.filter((c) => names(c).some((n) => ` ${n} `.includes(` ${wanted} `) || ` ${wanted} `.includes(` ${n} `)));
  if (near.length === 1) return near[0];
  throw new Problem(near.length ? `"${name}" could be: ${near.slice(0, 10).map((c) => c.name).join("; ")}. Ask for one of these.`
    : `No company called "${name}" with at least 10 battery patents in five years.`);
}

const RUN = {
  async battery_trends({ type, include_fuel_cells }) {
    const data = await load("overview"), scope = include_fuel_cells ? "all" : "core", slice = `${type}:${scope}`;
    const weeks = data.weeks.filter((w) => w.type === type), years = [];
    for (let end = weeks.length; end >= 52; end -= 52)
      years.unshift({ year_ending: weeks[end - 1].week, patents: weeks.slice(end - 52, end).reduce((n, w) => n + w[scope], 0) });
    const [before, now] = years.slice(-2).map((y) => y.patents);
    const row = (t) => ({ name: t.name, last_52_weeks: t.now, year_before: t.before, growth_percent: growth(t.now, t.before) });
    const ranked = (wanted) => data.topics[slice].filter((t) => t.kind === wanted).map(row).sort((a, b) => (b.growth_percent ?? -999) - (a.growth_percent ?? -999));
    return {
      type, fuel_cells: include_fuel_cells ? "included" : "left out", ...about(data),
      by_year: years, growth_percent: growth(now, before),
      share_of_all_us_patents_percent: { last_52_weeks: +(100 * now / data.us[type].now).toFixed(2), year_before: +(100 * before / data.us[type].before).toFixed(2) },
      newest_week: { published: weeks.at(-1).week, patents: weeks.at(-1)[scope] },
      topics: ranked("topic"), stated_uses: ranked("use"), top_companies: data.companies[slice].map(row),
      new_to_the_field: data.entrants[scope].map((e) => ({ name: e.name, first_patent: e.first, patents_since: e.patents })),
    };
  },
  async topic_detail({ topic, type }) {
    const data = await load("overview"), t = findTopic(data, type, topic);
    const weeks = data.weeks.filter((w) => w.type === type);
    const ends = t.years.map((_, i) => weeks.at(-1 - 52 * (t.years.length - 1 - i)).week);
    const newest = data.recent.filter((p) => p.type === type && p.core && p.topics.includes(t.name));
    return {
      topic: t.name, type, ...about(data), by_year: yearly(ends, t.years), growth_percent: growth(t.now, t.before),
      leading_companies: t.leaders.map((c) => ({ name: c.name, last_52_weeks: c.now })),
      newest_week: { patents: newest.length, examples: newest.slice(0, 5).map(patent) },
    };
  },
  async compare_companies({ companies, type }) {
    const [data, all] = await Promise.all([load("overview"), load("companies")]);
    return {
      type, ...about(data), fuel_cells: "left out",
      companies: companies.map((name) => {
        const c = findCompany(all.companies, name), [before, now] = c[type].years.slice(-2);
        return {
          name: c.name, by_year: yearly(all.year_ends[type], c[type].years), growth_percent: growth(now, before),
          topics: Object.entries(c[type].topics).sort((a, b) => b[1][0] - a[1][0])
            .map(([topic, [last, prior]]) => ({ topic, last_52_weeks: last, year_before: prior })),
        };
      }),
    };
  },
  async newest_patents({ search = "", topic, type, limit = 10 }) {
    const data = await load("overview"), name = topic && findTopic(data, type, topic).name;
    const words = plain(search).split(" ").filter(Boolean);
    const found = data.recent.filter((p) => p.type === type && p.core && (!name || p.topics.includes(name))
      && words.every((w) => plain(`${p.title} ${p.companies.join(" ")}`).includes(w)));
    return { type, week: data.latest[type], found: found.length, patents: found.slice(0, limit).map(patent), note: "Only the newest weekly publication is searched." };
  },
};

function check(schema, args) {
  const bad = (text) => { throw new Problem(text); };
  for (const name of schema.required) if (args[name] === undefined) bad(`"${name}" is missing.`);
  for (const [name, value] of Object.entries(args)) {
    const rule = Object.hasOwn(schema.properties, name) ? schema.properties[name] : bad(`Unknown argument "${name}".`);
    const right = rule.type === "array" ? Array.isArray(value) && value.length >= rule.minItems && value.length <= rule.maxItems && value.every((v) => typeof v === "string")
      : rule.type === "integer" ? Number.isInteger(value) && value >= rule.minimum && value <= rule.maximum
      : typeof value === rule.type && (!rule.enum || rule.enum.includes(value));
    if (!right) bad(`"${name}" is not valid. ${rule.description}`);
  }
}

async function call({ name, arguments: args } = {}) {
  const found = TOOLS.find((t) => t.name === name);
  if (!found) return { error: { code: -32602, message: `Unknown tool: ${name}` } };
  try {
    check(found.inputSchema, args ?? {});
    return { result: { content: [{ type: "text", text: JSON.stringify(await RUN[name]({ ...args, type: args?.type ?? "application" })) }] } };
  } catch (error) {
    if (!(error instanceof Problem)) console.error(JSON.stringify({ message: "tool failed", name, error: String(error?.stack ?? error) }));
    return { result: { content: [{ type: "text", text: error instanceof Problem ? error.message : "Something went wrong on the server." }], isError: true } };
  }
}

const TYPES = { json: "application/json", html: "text/html; charset=utf-8", js: "text/javascript; charset=utf-8", webmanifest: "application/manifest+json", png: "image/png", woff2: "font/woff2" };
const SITE = new Set(["index.html", "privacy.html", "sw.js", "manifest.webmanifest", "icon-192.png", "icon-512.png", "icon-maskable.png", "apple-touch-icon.png",
  "display-700.woff2", "text-400.woff2", "text-600.woff2"]);
const NUMBERS = new Set(["data/batteries-overview.json", "data/batteries-companies.json"]); // read by the phone app

async function site(request, name) {
  if (!SITE.has(name) && !NUMBERS.has(name)) return new Response("Not found\n", { status: 404 });
  if (request.method !== "GET" && request.method !== "HEAD") return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
  let reply;
  try { reply = await fetch(`${REPO}${NUMBERS.has(name) ? "" : "site/"}${name}`, { cf: { cacheEverything: true, cacheTtlByStatus: { "200-299": 600, "300-599": 0 } }, signal: AbortSignal.timeout(10_000) }); } catch (error) { reply = { status: String(error) }; }
  if (!reply.ok) {
    console.error(JSON.stringify({ message: "could not load page file", name, status: reply.status }));
    return new Response("The page can't be reached right now. Try again in a few minutes.\n", { status: 502, headers: { "Cache-Control": "no-store" } });
  }
  const type = name.slice(name.lastIndexOf(".") + 1);
  return new Response(request.method === "HEAD" ? null : reply.body, { headers: {
    "Content-Type": TYPES[type], "Cache-Control": type === "png" || type === "woff2" ? "public, max-age=86400" : "no-cache",
    "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY", "Referrer-Policy": "no-referrer",
  } });
}

async function answer({ method, params }) {
  if (method === "initialize") return { result: {
    protocolVersion: VERSIONS.includes(params?.protocolVersion) ? params.protocolVersion : VERSIONS[0],
    capabilities: { tools: {} }, serverInfo: { name: "battery-patents", title: "Battery patents", version: "1.0.0" },
    instructions: "Trends in US battery patents over five years, updated weekly. Say which period the numbers cover, and link to patents you mention. Fuel cells are left out unless asked for.",
  } };
  if (method === "ping") return { result: {} };
  if (method === "tools/list") return { result: { tools: TOOLS } };
  if (method === "tools/call") return call(params);
  return { error: { code: -32601, message: `Method not found: ${method}` } };
}

export default {
  async fetch(request) {
    const { pathname } = new URL(request.url);
    if (pathname !== "/mcp") return site(request, pathname === "/" ? "index.html" : pathname.slice(1));
    if (request.method !== "POST") return new Response(null, { status: 405, headers: { Allow: "POST" } });
    const failed = (code, message) => Response.json({ jsonrpc: "2.0", id: null, error: { code, message } }, { status: 400 });
    if (+request.headers.get("content-length") > 100_000) return failed(-32600, "Request too large");
    let message;
    try { message = await request.json(); } catch { return failed(-32700, "Not valid JSON"); }
    if (message?.jsonrpc !== "2.0" || typeof message.method !== "string") return failed(-32600, "Not a JSON-RPC request");
    if (message.id === undefined) return new Response(null, { status: 202 }); // a notification
    return Response.json({ jsonrpc: "2.0", id: message.id, ...await answer(message) });
  },
};
