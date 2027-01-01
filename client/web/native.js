// The browser's side of lib/native_web.dart.
window.reminders = {
  load: () => localStorage.getItem('reminders'),
  save: text => localStorage.setItem('reminders', text),

  // Returns the subscription, or why there is none.
  async subscribe(key, ask) {
    if (!('serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window)) {
      return 'unsupported';
    }
    if (ask) await Notification.requestPermission();
    if (Notification.permission !== 'granted') return Notification.permission;
    await navigator.serviceWorker.register('push.js');
    const { pushManager } = await navigator.serviceWorker.ready;
    const wanted = Uint8Array.from(
      atob(key.replaceAll('-', '+').replaceAll('_', '/')), c => c.charCodeAt(0));
    let subscription = await pushManager.getSubscription();
    const current = subscription && new Uint8Array(subscription.options.applicationServerKey);
    if (current && String(current) !== String(wanted)) {
      await subscription.unsubscribe();
      subscription = null;
    }
    subscription ??= await pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: wanted });
    return JSON.stringify(subscription);
  },
};
