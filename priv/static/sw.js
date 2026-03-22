// Langu Service Worker
// Provides app shell caching and offline fallback

const CACHE_NAME = "langu-v1";
const SHELL_ASSETS = ["/assets/css/app.css", "/assets/js/app.js"];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(SHELL_ASSETS))
  );
  self.skipWaiting();
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))
    )
  );
  self.clients.claim();
});

self.addEventListener("fetch", (event) => {
  const { request } = event;

  // Let LiveView websocket requests pass through
  if (request.url.includes("/live/websocket")) return;

  // Network-first for navigation (HTML pages)
  if (request.mode === "navigate") {
    event.respondWith(
      fetch(request).catch(() =>
        caches.match(request).then(
          (cached) =>
            cached ||
            new Response(
              `<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Langu - Offline</title>
<style>
  body { font-family: system-ui, sans-serif; display: flex; align-items: center; justify-content: center;
    min-height: 100vh; margin: 0; background: #f5f0e8; color: #2d3319; text-align: center; }
  .offline { max-width: 320px; }
  h1 { font-size: 1.5rem; margin-bottom: 0.5rem; }
  p { color: #6b7280; margin-bottom: 1.5rem; }
  button { background: #2f7a3a; color: white; border: none; padding: 0.6rem 1.5rem;
    border-radius: 0.5rem; font-size: 1rem; cursor: pointer; }
</style></head>
<body><div class="offline">
  <h1>You're offline</h1>
  <p>Langu needs an internet connection to work. Please check your connection and try again.</p>
  <button onclick="location.reload()">Retry</button>
</div></body></html>`,
              { headers: { "Content-Type": "text/html" } }
            )
        )
      )
    );
    return;
  }

  // Cache-first for static assets
  if (request.url.includes("/assets/")) {
    event.respondWith(
      caches.match(request).then(
        (cached) =>
          cached ||
          fetch(request).then((response) => {
            const clone = response.clone();
            caches.open(CACHE_NAME).then((cache) => cache.put(request, clone));
            return response;
          })
      )
    );
    return;
  }
});
