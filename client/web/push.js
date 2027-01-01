// Service worker that decrypts and shows pushed reminders while the page is closed.
importScripts('crypto.js');

addEventListener('install', () => skipWaiting());
addEventListener('activate', event => event.waitUntil(clients.claim()));

addEventListener('push', event => {
  const { id, message, time, sensitive, silent } = event.data.json();
  // Browsers don't say whether the screen is locked, so this always hides it.
  const text = box.getHideText().then(
    async hide => hide || sensitive ? 'Open the app to read it.' : (await box.open([message]))[0]).catch(() => null);
  event.waitUntil(text.then(text => registration.showNotification('Reminder', {
    body: text ?? 'Open the app to read it.',
    tag: `reminder-${id}`,
    timestamp: time * 1000,
    icon: 'icons/Icon-192.png',
    // Browsers can't do without the pop-up, but this one leaves by itself.
    requireInteraction: !silent,
    silent: silent || null,
  })));
});

addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const [page] = await clients.matchAll({ type: 'window' });
    return page ? page.focus() : clients.openWindow('./');
  })());
});
