'use strict';

// Full·Tek Resto POS — True Offline-First Service Worker (Network-First + Offline Fallback)
// Guarantees that turning off the PC at night and booting 3+ days WITHOUT Internet
// still opens https://app.full-tek.com/ immediately from local cache, while staying
// automatically up-to-date whenever Internet is available.

const CACHE_NAME = 'fulltek-pos-offline-v147';
const PRECACHE_URLS = [
  '/',
  '/index.html',
  '/customer-display',
  '/customer-display.html',
  '/flutter_bootstrap.js',
  '/main.dart.js',
  '/manifest.json',
  '/favicon.png',
  '/favicon.svg',
  '/assets/FontManifest.json',
  '/assets/AssetManifest.bin.json',
  '/assets/AssetManifest.bin',
  '/assets/fonts/MaterialIcons-Regular.otf',
  '/assets/packages/cupertino_icons/assets/CupertinoIcons.ttf',
];

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(CACHE_NAME).then(async (cache) => {
      for (const url of PRECACHE_URLS) {
        try {
          const resp = await fetch(new Request(url, { cache: 'reload', redirect: 'follow' }));
          if (resp && resp.ok) {
            let toStore = resp.clone();
            if (resp.redirected) {
              const ct = resp.headers.get('Content-Type') || 'text/html; charset=utf-8';
              toStore = new Response(await resp.arrayBuffer(), {
                status: 200,
                headers: { 'Content-Type': ct },
              });
            }
            await cache.put(url, toStore.clone());
            if (url === '/customer-display.html' || url === '/customer-display') {
              await cache.put('/customer-display', toStore.clone());
              await cache.put('/customer-display.html', toStore.clone());
            }
          }
        } catch (_) {
          // Ignore individual precache miss; runtime fetch will still cache it
        }
      }
    })
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((k) => k !== CACHE_NAME)
          .map((k) => caches.delete(k))
      )
    ).then(() => self.clients.claim())
  );
});

function shouldCacheUrl(urlObj) {
  // Never cache API calls or local Print Bridge / LAN Relay calls
  if (
    urlObj.hostname === 'api.full-tek.com' ||
    urlObj.hostname === '127.0.0.1' ||
    urlObj.hostname === 'localhost' ||
    urlObj.hostname.startsWith('192.168.') ||
    urlObj.hostname.startsWith('10.') ||
    urlObj.pathname.startsWith('/api/')
  ) {
    return false;
  }
  if (urlObj.origin === self.location.origin) return true;
  // Also cache Flutter CanvasKit / Google Fonts if ever requested
  if (
    urlObj.hostname === 'www.gstatic.com' ||
    urlObj.hostname === 'fonts.gstatic.com' ||
    urlObj.hostname === 'fonts.googleapis.com'
  ) {
    return true;
  }
  return false;
}

function fetchWithTimeout(request, timeoutMs) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const timer = setTimeout(() => {
      if (!settled) {
        settled = true;
        reject(new Error('timeout'));
      }
    }, timeoutMs);
    fetch(request)
      .then((res) => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          resolve(res);
        }
      })
      .catch((err) => {
        if (!settled) {
          settled = true;
          clearTimeout(timer);
          reject(err);
        }
      });
  });
}

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;

  let urlObj;
  try {
    urlObj = new URL(req.url);
  } catch (_) {
    return;
  }
  if (!shouldCacheUrl(urlObj)) return;

  const isCustomerDisplay =
    urlObj.pathname === '/customer-display.html' ||
    urlObj.pathname === '/customer-display';
  const isNavigation =
    req.mode === 'navigate' || urlObj.pathname === '/' || urlObj.pathname === '/index.html';

  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE_NAME);
      try {
        // Network-First (short timeout on navigation so offline boot is fast!)
        const netResp = isNavigation
          ? await fetchWithTimeout(req, 3500)
          : await fetch(req);
        if (netResp && (netResp.ok || netResp.type === 'opaque')) {
          if (isCustomerDisplay) {
            // Avoid caching redirect responses; store clean 200 HTML under both URLs
            if (!netResp.redirected) {
              cache.put('/customer-display.html', netResp.clone()).catch(() => {});
              cache.put('/customer-display', netResp.clone()).catch(() => {});
            } else {
              const cleanResp = new Response(await netResp.clone().arrayBuffer(), {
                status: 200,
                headers: { 'Content-Type': 'text/html; charset=utf-8' },
              });
              cache.put('/customer-display.html', cleanResp.clone()).catch(() => {});
              cache.put('/customer-display', cleanResp.clone()).catch(() => {});
              return cleanResp;
            }
          } else {
            cache.put(req, netResp.clone()).catch(() => {});
            if (isNavigation) {
              cache.put('/', netResp.clone()).catch(() => {});
              cache.put('/index.html', netResp.clone()).catch(() => {});
            }
          }
        }
        return netResp;
      } catch (_) {
        // OFFLINE FALLBACK: serve from CacheStorage immediately!
        if (isCustomerDisplay) {
          const cfdCached =
            (await cache.match('/customer-display.html')) ||
            (await cache.match('/customer-display'));
          if (cfdCached) return cfdCached;
        }
        const cached = await cache.match(req, { ignoreSearch: true });
        if (cached) return cached;
        if (isNavigation) {
          const indexCached =
            (await cache.match('/index.html')) ||
            (await cache.match('/'));
          if (indexCached) return indexCached;
        }
        return new Response('Hors-ligne — ressource non mise en cache.', {
          status: 503,
          headers: { 'Content-Type': 'text/plain; charset=utf-8' },
        });
      }
    })()
  );
});
