// Service worker that shows pushed reminders while the page is closed.
addEventListener('install', () => skipWaiting());
addEventListener('activate', event => event.waitUntil(clients.claim()));

addEventListener('push', event => {
  const { id, message, time } = event.data.json();
  event.waitUntil(registration.showNotification('Reminder', {
    body: message,
    tag: `reminder-${id}`,
    timestamp: time * 1000,
    icon: 'icons/Icon-192.png',
    requireInteraction: true,
  }));
});

addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const [page] = await clients.matchAll({ type: 'window' });
    return page ? page.focus() : clients.openWindow('./');
  })());
});
