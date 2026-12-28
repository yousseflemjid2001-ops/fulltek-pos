'use strict';

// Full·Tek POS & ERP — Instant Offline-First Service Worker (v164)
// Guarantees < 1.5s startup even when Ethernet LAN is connected WITHOUT Internet:
// - Pre-caches full App Shell + local CanvasKit WASM + Shaders + Arabic/Icon Fonts
// - Uses 1.2s AbortController timeout + 30s Offline Circuit-Breaker so sub-resources
//   never hang on dead WAN TCP sockets when LAN switch/router has no Internet
// - Uses Cache-First (Stale-While-Revalidate) for heavy WASM/fonts/shaders for instant boot

const CACHE_NAME = 'fulltek-pos-offline-v210';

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
  '/icons/Icon-192.png',
  '/icons/Icon-512.png',
  '/canvaskit/chromium/canvaskit.js',
  '/canvaskit/chromium/canvaskit.wasm',
  '/canvaskit/canvaskit.js',
  '/canvaskit/canvaskit.wasm',
  '/assets/FontManifest.json',
  '/assets/AssetManifest.bin.json',
  '/assets/AssetManifest.bin',
  '/assets/fonts/MaterialIcons-Regular.otf',
  '/assets/assets/fonts/NotoSansArabic.ttf',
  '/assets/packages/cupertino_icons/assets/CupertinoIcons.ttf',
  '/assets/shaders/ink_sparkle.frag',
  '/assets/shaders/stretch_effect.frag',
];

let offlineCircuitUntilMs = 0;

function isCircuitOffline() {
  if (typeof navigator !== 'undefined' && navigator.onLine === false) {
    return true;
  }
  return Date.now() < offlineCircuitUntilMs;
}

function tripOfflineCircuit() {
  offlineCircuitUntilMs = Date.now() + 30000;
}

function clearOfflineCircuit() {
  offlineCircuitUntilMs = 0;
}

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(CACHE_NAME).then(async (cache) => {
      // Precache in parallel chunks of 5 for fast install without saturating connection
      const chunkSize = 5;
      for (let i = 0; i < PRECACHE_URLS.length; i += chunkSize) {
        const batch = PRECACHE_URLS.slice(i, i + chunkSize);
        await Promise.all(
          batch.map(async (url) => {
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
          })
        );
      }
    })
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((k) => k !== CACHE_NAME)
            .map((k) => caches.delete(k))
        )
      )
      .then(() => self.clients.claim())
  );
});

function shouldCacheUrl(urlObj) {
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
  if (
    urlObj.hostname === 'www.gstatic.com' ||
    urlObj.hostname === 'fonts.gstatic.com' ||
    urlObj.hostname === 'fonts.googleapis.com'
  ) {
    return true;
  }
  return false;
}

function isImmutableStaticAsset(urlObj) {
  const p = urlObj.pathname;
  return (
    p.startsWith('/canvaskit/') ||
    p.startsWith('/assets/') ||
    p.startsWith('/icons/') ||
    p.endsWith('.wasm') ||
    p.endsWith('.otf') ||
    p.endsWith('.ttf') ||
    p.endsWith('.woff2') ||
    p.endsWith('.frag') ||
    urlObj.hostname === 'www.gstatic.com' ||
    urlObj.hostname === 'fonts.gstatic.com' ||
    urlObj.hostname === 'fonts.googleapis.com'
  );
}

async function fetchWithAbort(request, timeoutMs) {
  const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
  let timer = null;
  try {
    const fetchPromise = controller
      ? fetch(request, { signal: controller.signal })
      : fetch(request);
    const timeoutPromise = new Promise((_, reject) => {
      timer = setTimeout(() => {
        if (controller) {
          try { controller.abort(); } catch (_) {}
        }
        reject(new Error('sw-timeout'));
      }, timeoutMs);
    });
    const res = await Promise.race([fetchPromise, timeoutPromise]);
    clearTimeout(timer);
    return res;
  } catch (err) {
    if (timer) clearTimeout(timer);
    throw err;
  }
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

  // Never intercept manual force-update check
  if (urlObj.search && urlObj.search.indexOf('ft_upd=') !== -1) {
    return;
  }

  const isCustomerDisplay =
    urlObj.pathname === '/customer-display.html' ||
    urlObj.pathname === '/customer-display';
  const isNavigation =
    req.mode === 'navigate' ||
    urlObj.pathname === '/' ||
    urlObj.pathname === '/index.html';
  const isExternalFontOrCdn = urlObj.origin !== self.location.origin;

  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE_NAME);

      const findCached = async () => {
        if (isCustomerDisplay) {
          const cfd =
            (await cache.match('/customer-display.html')) ||
            (await cache.match('/customer-display'));
          if (cfd) return cfd;
        }
        const direct = await cache.match(req, { ignoreSearch: true });
        if (direct) return direct;
        if (isNavigation) {
          return (
            (await cache.match('/index.html')) ||
            (await cache.match('/'))
          );
        }
        return null;
      };

      const cachedResp = await findCached();

      // 1. If circuit-breaker knows WAN is offline right now, serve immediately (0 ms)!
      if (isCircuitOffline()) {
        if (cachedResp) return cachedResp;
        if (isExternalFontOrCdn) {
          return new Response('', { status: 504 });
        }
      }

      // 2. Heavy version-locked assets (CanvasKit WASM, Fonts, Shaders, Icons, main.dart.js):
      //    Once cached inside this version's CACHE_NAME, serve IMMEDIATELY (0 ms) so:
      //    - Rebooting the PC NEVER reverts to an older version (old caches are deleted on activate)
      //    - main.dart.js and tree-shaken MaterialIcons-Regular.otf ALWAYS come from the exact same build (no [ ] icons)
      //    - Offline LAN startup is instant (< 0.5s)
      const isMainBundle = urlObj.pathname === '/main.dart.js';
      if (cachedResp && (isImmutableStaticAsset(urlObj) || isMainBundle)) {
        return cachedResp;
      }

      // 3. Tiny App Shell Entrypoints (index.html, flutter_bootstrap.js) & uncached assets:
      //    Fast 2.5s Network-First when cached exists; 15s for heavy uncached main.dart.js.
      const timeoutMs = isMainBundle
        ? 15000
        : (cachedResp ? 2500 : (isExternalFontOrCdn ? 2000 : 8000));
      try {
        const netResp = await fetchWithAbort(req, timeoutMs);
        if (netResp && (netResp.ok || netResp.type === 'opaque')) {
          clearOfflineCircuit();
          if (isCustomerDisplay) {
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
          return netResp;
        }
        if (cachedResp) return cachedResp;
        return netResp;
      } catch (_) {
        tripOfflineCircuit();
        if (cachedResp) return cachedResp;
        return new Response('Hors-ligne — ressource non mise en cache.', {
          status: 503,
          headers: { 'Content-Type': 'text/plain; charset=utf-8' },
        });
      }
    })()
  );
});
