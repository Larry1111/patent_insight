// Keeps the last page that loaded, so the app opens without a connection.
const CACHE = "app-1";
const FILES = ["/", "/manifest.webmanifest", "/icon-192.png", "/display-700.woff2", "/text-400.woff2", "/text-600.woff2"];
const PATIENCE_MS = 4000;

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(FILES)).then(() => self.skipWaiting()));
});

self.addEventListener("activate", (event) => {
  event.waitUntil(caches.keys().then((names) => Promise.all(names.filter((n) => n !== CACHE).map((n) => caches.delete(n))))
    .then(() => self.clients.claim()));
});

async function fetchAndKeep(request, key) {
  const reply = await fetch(request);
  if (reply.ok) await (await caches.open(CACHE)).put(key, reply.clone());
  return reply;
}

// The newest page if it arrives in time, otherwise the saved one.
async function page(event) {
  const fresh = fetchAndKeep(event.request, "/");
  event.waitUntil(fresh.catch(() => {}));
  const late = new Promise((resolve) => setTimeout(resolve, PATIENCE_MS));
  const reply = await Promise.race([fresh.catch(() => undefined), late]);
  return reply?.ok ? reply : (await caches.match("/")) ?? fresh;
}

self.addEventListener("fetch", (event) => {
  const url = new URL(event.request.url);
  if (event.request.method !== "GET" || url.origin !== location.origin) return;
  if (event.request.mode === "navigate" && url.pathname === "/") event.respondWith(page(event));
  else if (FILES.includes(url.pathname)) event.respondWith(caches.match(url.pathname).then((saved) => saved ?? fetchAndKeep(event.request, url.pathname)));
});
