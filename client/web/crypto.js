// The encryption of reminders, with what browsers have built in. Every platform
// does the same; docs/security.md describes it. Keys and encrypted data are
// Base64. Also used by push.js, the service worker.
const box = (() => {
  const encode = bytes => btoa(Array.from(new Uint8Array(bytes), b => String.fromCharCode(b)).join(''));
  const decode = text => Uint8Array.from(atob(text), c => c.charCodeAt(0));
  const utf8 = text => new TextEncoder().encode(text);
  const aes = key => crypto.subtle.importKey('raw', decode(key), 'AES-GCM', false, ['encrypt', 'decrypt']);

  async function encrypt(key, bytes) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const data = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, key, bytes));
    return encode([...iv, ...data]);
  }
  /** Fails if the key is wrong or the data was changed. */
  function decrypt(key, sealed) {
    const all = decode(sealed);
    return crypto.subtle.decrypt({ name: 'AES-GCM', iv: all.subarray(0, 12) }, key, all.subarray(12));
  }

  /** Runs one request on the place where the key of the messages is kept. */
  const storage = (mode, run) => new Promise((resolve, reject) => {
    const opening = indexedDB.open('reminders', 1);
    opening.onupgradeneeded = () => opening.result.createObjectStore('keys');
    opening.onerror = () => reject(opening.error);
    opening.onsuccess = () => {
      const db = opening.result;
      const transaction = db.transaction('keys', mode);
      const request = run(transaction.objectStore('keys'));
      transaction.oncomplete = () => { db.close(); resolve(request.result); };
      transaction.onerror = transaction.onabort = () => { db.close(); reject(transaction.error); };
    };
  });
  const getKey = () => storage('readonly', keys => keys.get('messages'));

  return {
    async derive(username, password) {
      const secret = await crypto.subtle.importKey('raw', utf8(password), 'PBKDF2', false, ['deriveBits']);
      const master = await crypto.subtle.deriveBits(
        { name: 'PBKDF2', hash: 'SHA-256', salt: utf8(`reminders:${username}`), iterations: 600000 }, secret, 256);
      const mac = await crypto.subtle.importKey('raw', master, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
      const [login, wrap] = await Promise.all(
        ['login', 'wrap'].map(name => crypto.subtle.sign('HMAC', mac, utf8(name))));
      return { login: encode(login), wrap: encode(wrap) };
    },
    newWrappedKey: async wrapKey => encrypt(await aes(wrapKey), crypto.getRandomValues(new Uint8Array(32))),
    rewrap: async (oldKey, newKey, wrapped) => encrypt(await aes(newKey), await decrypt(await aes(oldKey), wrapped)),
    /** Keeps the key in a form that scripts can use, but not read. */
    async unlock(wrapKey, wrapped) {
      const key = await aes(encode(await decrypt(await aes(wrapKey), wrapped)));
      await storage('readwrite', keys => keys.put(key, 'messages'));
    },
    forget: () => storage('readwrite', keys => keys.delete('messages')),
    /** Next to the key, as it is the only storage that push.js can read too. */
    setHideText: on => storage('readwrite', keys => keys.put(on, 'hideText')),
    getHideText: () => storage('readonly', keys => keys.get('hideText')),
    hasKey: async () => !!await getKey(),
    seal: async text => encrypt(await getKey(), utf8(text)),
    /** Gives null for what can't be decrypted. */
    async open(list) {
      const key = await getKey();
      return Promise.all(list.map(async sealed => {
        try {
          return new TextDecoder().decode(await decrypt(key, sealed));
        } catch {
          return null;
        }
      }));
    },
  };
})();
