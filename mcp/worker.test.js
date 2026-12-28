// Runs the Worker in Cloudflare's own engine and talks to it with the official MCP client.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { after, before, test } from "node:test";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js";
import { Miniflare, Response } from "miniflare";

const file = (path) => readFileSync(new URL(path, import.meta.url));
const read = (path) => file(path).toString();
const overview = JSON.parse(read("../data/batteries-overview.json"));
const start = (outboundService) => new Miniflare({ modules: true, script: read("worker.js"), compatibilityDate: "2026-08-01", outboundService });
let server, client, url, fetches = 0;

before(async () => {
  server = start((request) => { fetches++; return new Response(file(`..${request.url.split("/HEAD")[1]}`)); });
  url = new URL("/mcp", await server.ready);
  client = new Client({ name: "test", version: "1" });
  await client.connect(new StreamableHTTPClientTransport(url));
});
after(async () => { await client.close(); await server.dispose(); });

async function run(name, args = {}) {
  const { content, isError } = await client.callTool({ name, arguments: args });
  return isError ? content[0].text : JSON.parse(content[0].text);
}

test("lists four read-only tools", async () => {
  const { tools } = await client.listTools();
  assert.deepEqual(tools.map((t) => t.name), ["battery_trends", "topic_detail", "compare_companies", "newest_patents"]);
  assert(tools.every((t) => t.annotations.readOnlyHint));
});

test("trends match the page", async () => {
  for (const type of ["application", "grant"]) for (const [wide, scope] of [[false, "core"], [true, "all"]]) {
    const result = await run("battery_trends", { type, include_fuel_cells: wide });
    const total = overview.weeks.filter((w) => w.type === type).slice(-52).reduce((n, w) => n + w[scope], 0);
    assert.equal(result.by_year.at(-1).patents, total);
    assert.deepEqual(result.top_companies.map((c) => [c.name, c.last_52_weeks]), overview.companies[`${type}:${scope}`].map((c) => [c.name, c.now]));
  }
});

test("a topic shows its years, leaders and linked patents", async () => {
  const known = overview.topics["application:core"].find((t) => t.name === "Silicon anodes");
  const result = await run("topic_detail", { topic: "silicon" });
  assert.deepEqual(result.by_year.map((y) => y.patents), known.years);
  assert.equal(result.by_year.at(-1).year_ending, overview.latest.application);
  assert.match(result.newest_week.examples[0].link, /^https:\/\/patents\.google\.com\/patent\/US\d+A1\/en$/);
});

test("companies are found by other names and compared with the page's numbers", async () => {
  const { companies } = await run("compare_companies", { companies: ["Contemporary Amperex", "samsung sdi"] });
  assert.deepEqual(companies.map((c) => c.name), ["CATL", "Samsung SDI"]);
  for (const c of companies) assert.equal(c.by_year.at(-1).patents, overview.companies["application:core"].find((o) => o.name === c.name).now);
  assert.match(await run("compare_companies", { companies: ["LG"] }), /could be: .*LG Chem/);
});

test("newest patents can be searched", async () => {
  const result = await run("newest_patents", { search: "samsung", limit: 2 });
  assert(result.found > 2 && result.patents.length === 2 && result.patents.every((p) => p.companies.join().includes("Samsung")));
});

test("mistakes get a useful answer", async () => {
  assert.match(await run("topic_detail"), /"topic" is missing/);
  assert.match(await run("topic_detail", { topic: "constructor" }), /No topic called .* Topics: Cathodes/);
  assert.match(await run("newest_patents", { limit: 500 }), /"limit" is not valid/);
  assert.match(await run("battery_trends", { toString: 1 }), /Unknown argument/);
  assert.equal((await server.dispatchFetch(url, { method: "POST", body: "{" })).status, 400);
  assert.equal((await server.dispatchFetch(url)).status, 405);
});

test("the data is fetched once, and a failure is explained", async () => {
  fetches = 0;
  await run("battery_trends");
  assert.equal(fetches, 0);
  const broken = start(() => new Response("no", { status: 503 }));
  const body = JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "battery_trends" } });
  const reply = await (await broken.dispatchFetch("http://x/mcp", { method: "POST", body })).json();
  assert.match(reply.result.content[0].text, /can't be reached/);
  await broken.dispose();
});

test("the app's files are served, and nothing else", async () => {
  const get = (path, method = "GET") => server.dispatchFetch(new URL(path, url), { method });
  const page = await get("/");
  assert.equal(page.headers.get("content-type"), "text/html; charset=utf-8");
  assert.equal(await page.text(), read("../site/index.html"));
  const files = [...readFileSync(new URL("../site/sw.js", import.meta.url), "utf8").matchAll(/"(\/[\w.-]+)"/g)].map((m) => m[1])
    .concat(JSON.parse(read("../site/manifest.webmanifest")).icons.map((i) => i.src), "/apple-touch-icon.png", "/sw.js");
  for (const path of files) {
    const reply = await get(path);
    assert.equal(reply.status, 200, path);
    assert.deepEqual(Buffer.from(await reply.arrayBuffer()), file(`../site${path}`));
  }
  for (const name of ["overview", "companies"]) {
    const reply = await get(`/data/batteries-${name}.json`);
    assert.equal(reply.headers.get("content-type"), "application/json");
    assert.equal(await reply.text(), read(`../data/batteries-${name}.json`));
  }
  assert.match(await (await get("/privacy.html")).text(), /Privacy/);
  for (const path of ["/data", "/data/weeks.csv", "/data/../README.md", "/../README.md", "/%2e%2e/README.md", "/constructor", "/site/index.html"]) {
    const reply = await get(path);
    assert.equal(reply.status, 404, path);
    await reply.text();
  }
  assert.equal((await get("/", "POST")).status, 405);
});
