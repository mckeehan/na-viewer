// Keeps the page itself on the phone, so that it opens without a connection. What is in the lists is kept by app.js.
// The first line, which names the version, is added by the Mac.
const files = ['./', 'app.js?v=' + version, 'app.css?v=' + version, 'app.webmanifest', 'icon-180.png', 'icon-512.png']

addEventListener('install', event => {
  event.waitUntil((async () => {
    const cache = await caches.open(version)
    // All of one version, or none.
    await cache.addAll(files.map(file => new Request(file, { cache: 'reload' })))
    await skipWaiting()
  })())
})

addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const name of await caches.keys()) if (name !== version) await caches.delete(name)
    await clients.claim()
  })())
})

addEventListener('fetch', event => {
  const url = new URL(event.request.url)
  if (event.request.method !== 'GET' || url.origin !== location.origin || url.pathname.includes('/api/')) return
  event.respondWith((async () => {
    const cache = await caches.open(version)
    return await cache.match(event.request.mode === 'navigate' ? './' : event.request, { ignoreSearch: true }) || fetch(event.request)
  })())
})
