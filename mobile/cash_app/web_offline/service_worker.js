// Lets the web app open without a connection. Flutter no longer ships a service worker that does.
// install.sh puts this file in a finished web build.
// It asks the network first, so a new version is never hidden by an old copy. API calls do not go through it.
const CACHE = 'cash-app-v1';
const START = ['./', 'flutter_bootstrap.js'];

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(START)));
});

self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('fetch', (event) => {
  const { request } = event;
  const url = new URL(request.url);
  const isApp = url.href.startsWith(self.registration.scope);
  const isFont = url.hostname === 'fonts.gstatic.com';
  if (request.method !== 'GET' || !(isApp || isFont)) return;

  // An invitation link opens the same page, and its code must not stay in the cache.
  const key = request.mode === 'navigate' ? self.registration.scope : request;
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      const response = await fetch(request);
      if (response.ok) await cache.put(key, response.clone());
      return response;
    } catch (error) {
      const saved = await cache.match(key);
      if (saved) return saved;
      throw error;
    }
  })());
});
