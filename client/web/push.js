// Service worker that decrypts and shows pushed reminders while the page is closed.
importScripts('crypto.js');

addEventListener('install', () => skipWaiting());
addEventListener('activate', event => event.waitUntil(clients.claim()));

addEventListener('push', event => {
  const { id, message, time } = event.data.json();
  const text = box.open([message]).then(([text]) => text, () => null);
  event.waitUntil(text.then(text => registration.showNotification('Reminder', {
    body: text ?? 'Open the app to read it.',
    tag: `reminder-${id}`,
    timestamp: time * 1000,
    icon: 'icons/Icon-192.png',
    requireInteraction: true,
  })));
});

addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const [page] = await clients.matchAll({ type: 'window' });
    return page ? page.focus() : clients.openWindow('./');
  })());
});
