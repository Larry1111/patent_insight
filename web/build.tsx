/** Turn data/batteries-overview.json into one self-contained web page: npm run build */
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { build } from "esbuild";
import { renderToString } from "react-dom/server";
import { Overview } from "./components/Overview";
import type { Overview as Data } from "./lib/types";

const data: Data = JSON.parse(await readFile("../data/batteries-overview.json", "utf8"));
const css = await readFile("styles.css", "utf8");
const bundle = await build({
  stdin: {
    contents: `import { hydrateRoot } from "react-dom/client";
      import { Overview } from "./components/Overview";
      const data = JSON.parse(document.getElementById("data").textContent);
      hydrateRoot(document.getElementById("root"), <Overview data={data} />);`,
    resolveDir: process.cwd(), loader: "tsx",
  },
  bundle: true, minify: true, write: false, format: "iife", jsx: "automatic",
  define: { "process.env.NODE_ENV": '"production"' },
});
// "<" is escaped so that no title or script text can end its own tag.
const json = JSON.stringify(data).replace(/</g, "\\u003c");
const script = bundle.outputFiles[0].text.replace(/<\/script/gi, "<\\/script");

await mkdir("dist", { recursive: true });
await writeFile("dist/index.html", `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<title>Battery patent overview</title>
<meta name="claude:search" content="A dashboard of US battery patents over five years. Switch between applications and grants, see weekly and yearly volume, the fastest-growing topics with their leading companies and newest patents, the top 25 companies and new entrants, and search the newest week. Navy band with a large line chart, white panels below. Also: patent trends, patent landscape.">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Red+Hat+Display:wght@700&family=Red+Hat+Text:wght@400;600&display=swap">
<style>${css}</style></head>
<body><div id="root">${renderToString(<Overview data={data} />)}</div>
<script id="data" type="application/json">${json}</script>
<script>${script}</script></body></html>
`);
console.log("Wrote dist/index.html");
