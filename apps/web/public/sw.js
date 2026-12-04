/* Final version of the old web app's service worker. The website no longer
   registers new workers or sends browser notifications. Native FCM is separate. */
self.addEventListener('install', (event) => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    try {
      const subscription = await self.registration.pushManager.getSubscription();
      if (subscription) await subscription.unsubscribe();
    } catch { /* still unregister if the browser already revoked push */ }
    try {
      const notifications = await self.registration.getNotifications();
      for (const notification of notifications) notification.close();
    } finally {
      await self.registration.unregister();
    }
  })());
});
