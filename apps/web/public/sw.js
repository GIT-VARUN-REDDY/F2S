/* Final version of the old web app's service worker. The website no longer
   registers new workers or sends browser notifications. Native FCM is separate. */
const retired = /^\/(?:signin|signup|auth|onboarding|discover|pair|profile|admin)(?:\/|$)/;

self.addEventListener('install', (event) => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true }).catch(() => []);
    try {
      const subscription = await self.registration.pushManager.getSubscription();
      if (subscription) await subscription.unsubscribe();
    } catch { /* still unregister if the browser already revoked push */ }
    try {
      const notifications = await self.registration.getNotifications();
      for (const notification of notifications) notification.close();
    } catch { /* don't keep the retired worker because notification cleanup failed */ }

    try {
      await self.registration.unregister();
    } finally {
      // Update the just-retired app shell in already-open, controlled tabs.
      // Keep legal pages and token-only password recovery undisturbed.
      await Promise.allSettled(windows.map(async (client) => {
        const url = new URL(client.url);
        if (url.origin === self.location.origin && (url.pathname === '/' || retired.test(url.pathname))) {
          url.search = '';
          url.hash = '';
          await client.navigate(url.href);
        }
      }));
    }
  })());
});
