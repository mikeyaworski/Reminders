// The browser's side of lib/native_web.dart.
window.reminders = {
  load: () => localStorage.getItem('reminders'),
  save: text => localStorage.setItem('reminders', text),

  // Through JSON, as Dart can't easily read JavaScript's objects.
  async derive(username, password) {
    if (!crypto.subtle) throw new Error('needs HTTPS');
    return JSON.stringify(await box.derive(username, password));
  },
  newWrappedKey: box.newWrappedKey,
  rewrap: box.rewrap,
  unlock: box.unlock,
  forget: box.forget,
  hasKey: box.hasKey,
  hideText: box.setHideText,
  seal: box.seal,
  open: async list => JSON.stringify(await box.open(JSON.parse(list))),

  // Takes away the notifications up to the given one, apart from those to keep.
  async clearRead(keep, through) {
    const registration = await navigator.serviceWorker?.getRegistration();
    for (const notification of await registration?.getNotifications() ?? []) {
      const id = Number(notification.tag.match(/^reminder-(\d+)$/)?.[1]);
      if (id <= through && !JSON.parse(keep).includes(id)) notification.close();
    }
  },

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
