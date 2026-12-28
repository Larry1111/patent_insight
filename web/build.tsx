/**
 * Turn data/batteries-overview.json into web pages: npm run build
 * dist/index.html  one self-contained page
 * ../site/         the installable app, served by mcp/worker.js
 */
import { createHash } from "node:crypto";
import { cp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { build } from "esbuild";
import { renderToString } from "react-dom/server";
import { Overview } from "./components/Overview";
import type { Overview as Data } from "./lib/types";

const data: Data = JSON.parse(await readFile("../data/batteries-overview.json", "utf8"));
const css = await readFile("styles.css", "utf8");
// "<" is escaped so that no title or script text can end its own tag.
const json = JSON.stringify(data).replace(/</g, "\\u003c");

async function page(head: string, app: boolean) {
  const bundle = await build({
    stdin: {
      contents: `import { hydrateRoot } from "react-dom/client";
        import { Overview } from "./components/Overview";
        import { startApp } from "./components/App";
        const data = JSON.parse(document.getElementById("data").textContent);
        ${app ? "startApp();" : ""}
        hydrateRoot(document.getElementById("root"), <Overview data={data} app={${app}} />);`,
      resolveDir: process.cwd(), loader: "tsx",
    },
    bundle: true, minify: true, write: false, format: "iife", jsx: "automatic",
    define: { "process.env.NODE_ENV": '"production"' },
  });
  const script = bundle.outputFiles[0].text.replace(/<\/script/gi, "<\\/script");
  // Only this exact script may run in the app.
  const policy = `default-src 'none'; script-src 'sha256-${createHash("sha256").update(script).digest("base64")}'; style-src 'unsafe-inline'; `
    + "img-src 'self'; font-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'none'";
  return `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
${app ? `<meta http-equiv="Content-Security-Policy" content="${policy}">\n` : ""}<title>Battery patent overview</title>
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
${head}
<style>${css}</style></head>
<body><div id="root">${renderToString(<Overview data={data} app={app} />)}</div>
<script id="data" type="application/json">${json}</script>
<script>${script}</script></body></html>
`;
}

await mkdir("dist", { recursive: true });
await writeFile("dist/index.html", await page(`<meta name="claude:search" content="A dashboard of US battery patents over five years. Switch between applications and grants, see weekly and yearly volume, the fastest-growing topics with their leading companies and newest patents, the top 25 companies and new entrants, and search the newest week. Navy band with a large line chart, white panels below. Also: patent trends, patent landscape.">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Red+Hat+Display:wght@700&family=Red+Hat+Text:wght@400;600&display=swap">`, false));

const fonts = [["Red Hat Display", "display", 700], ["Red Hat Text", "text", 400], ["Red Hat Text", "text", 600]] as const;
const faces = fonts.map(([family, short, weight]) =>
  `@font-face { font-family: "${family}"; font-weight: ${weight}; font-display: swap; src: url(/${short}-${weight}.woff2) format("woff2"); }`).join("\n");
await rm("../site", { recursive: true, force: true });
await cp("public", "../site", { recursive: true });
for (const [, short, weight] of fonts)
  await cp(`node_modules/@fontsource/red-hat-${short}/files/red-hat-${short}-latin-${weight}-normal.woff2`, `../site/${short}-${weight}.woff2`);
await writeFile("../site/index.html", await page(`<meta name="description" content="Where battery invention is heading, from US patents. Updated weekly.">
<meta name="robots" content="noindex">
<meta name="theme-color" content="#0b1f4b">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="Patents">
<link rel="manifest" href="/manifest.webmanifest">
<link rel="icon" href="/icon-192.png">
<link rel="apple-touch-icon" href="/apple-touch-icon.png">
<style>${faces}</style>`, true));
console.log("Wrote dist/index.html and ../site");
