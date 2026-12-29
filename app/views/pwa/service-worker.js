/*
  Network only: every page is signed-in admin data, so nothing is cached
  that could outlive the session.
*/
const OFFLINE_PAGE = `<!doctype html><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Offline</title>
<body style="font-family:system-ui;display:grid;place-items:center;min-height:100vh;margin:0;background:#f8fafc;color:#0f172a;text-align:center">
<div><h1>You're offline</h1><p>Reconnect and try again.</p></div>`

self.addEventListener("install", () => self.skipWaiting())
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()))

self.addEventListener("fetch", (event) => {
  if (event.request.mode !== "navigate") return

  event.respondWith(
    fetch(event.request).catch(() =>
      new Response(OFFLINE_PAGE, {status: 503, headers: {"Content-Type": "text/html; charset=utf-8"}})
    )
  )
})

// So a failed sync is seen as it happens, not a day later in the digest.
self.addEventListener("push", (event) => {
  const data = event.data?.json() ?? {}

  event.waitUntil(
    self.registration.showNotification(data.title ?? "Blog Admin", {
      body: data.body,
      icon: "/icon-192.png",
      tag: data.tag,
      data: {path: data.path ?? "/"}
    })
  )
})

// An admin window already open is reused, so a click doesn't stack up tabs.
self.addEventListener("notificationclick", (event) => {
  event.notification.close()
  const target = new URL(event.notification.data?.path ?? "/", self.location.origin)
  // Same origin only, so a push can't send the click anywhere else.
  const url = target.origin === self.location.origin ? target.href : self.location.origin

  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({type: "window", includeUncontrolled: true})
    const open = windows.find((client) => new URL(client.url).origin === self.location.origin)
    if (open) {
      try {
        const client = await open.focus()
        return await client.navigate(url)
      } catch {
        // A window the worker doesn't control can't be navigated.
      }
    }
    return self.clients.openWindow(url)
  })())
})
