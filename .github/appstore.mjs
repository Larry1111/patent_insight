// Gets the App Store account ready for an upload: registers the app's ID if needed,
// looks up the team, and checks that the app exists in App Store Connect.
import { createPrivateKey, sign } from "node:crypto";
import { appendFileSync } from "node:fs";

const ID = "com.larry1111.batteryPatents";
const API = process.env.ASC_API ?? "https://api.appstoreconnect.apple.com";
const { ASC_KEY_ID: keyId, ASC_ISSUER_ID: issuer, ASC_KEY: key } = process.env;

function stop(message) {
  console.log(`::error::${message}`);
  process.exit(1);
}

const missing = ["ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY"].filter((n) => !process.env[n]?.trim());
if (missing.length) stop(`Not set in this repository's Actions secrets: ${missing.join(", ")}`);

function token() {
  let secret;
  try { secret = createPrivateKey(key.trim() + "\n"); } catch { stop("ASC_KEY is not a complete .p8 key. Paste the whole file, including the BEGIN and END lines."); }
  const part = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const text = `${part({ alg: "ES256", kid: keyId.trim(), typ: "JWT" })}.${part({ iss: issuer.trim(), iat: now, exp: now + 600, aud: "appstoreconnect-v1" })}`;
  return `${text}.${sign("sha256", Buffer.from(text), { key: secret, dsaEncoding: "ieee-p1363" }).toString("base64url")}`;
}
const bearer = token();

async function apple(path, body) {
  const reply = await fetch(API + path, {
    method: body ? "POST" : "GET", body: body && JSON.stringify(body), signal: AbortSignal.timeout(30_000),
    headers: { Authorization: `Bearer ${bearer}`, "Content-Type": "application/json" },
  });
  const json = await reply.json().catch(() => ({}));
  if (reply.status === 401) stop("Apple did not accept the key. Check that ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY belong together.");
  if (!reply.ok) stop(`Apple answered ${reply.status}: ${(json.errors ?? []).map((e) => e.detail ?? e.title).join(" ") || "no reason given"}`);
  return json.data;
}

const known = await apple(`/v1/bundleIds?filter[identifier]=${ID}&limit=200`);
const app = known.find((b) => b.attributes.identifier === ID)
  ?? await apple("/v1/bundleIds", { data: { type: "bundleIds", attributes: { identifier: ID, name: "Battery Patents", platform: "IOS" } } });
const team = app.attributes.seedId;
if (!/^[A-Z0-9]{10}$/.test(team ?? "")) stop("Apple did not say which team the app's ID belongs to.");

const apps = await apple(`/v1/apps?filter[bundleId]=${ID}&limit=200`);
const ready = apps.some((a) => a.attributes.bundleId === ID);
appendFileSync(process.env.GITHUB_OUTPUT, `team=${team}\nready=${ready}\n`);
console.log(ready ? "::notice::The account is ready for an upload" : "::warning::The app's ID is registered. Next, the app has to be added once in App Store Connect.");
