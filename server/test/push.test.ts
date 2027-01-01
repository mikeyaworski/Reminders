// Sends pushes with Google and the browser's push service replaced.
import assert from 'node:assert/strict';
import { createECDH, createVerify, generateKeyPairSync, randomBytes } from 'node:crypto';
import { EventEmitter } from 'node:events';
import https from 'node:https';
import { after, test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';

const base64 = (data: unknown) => Buffer.from(JSON.stringify(data)).toString('base64');
const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
process.env.DATABASE_URL = process.env.TEST_DATABASE_URL;
process.env.FIREBASE_SERVICE_ACCOUNT = base64({
  project_id: 'p', client_email: 'x@p', private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
});
process.env.GOOGLE_SERVICES = base64({
  project_info: { project_id: 'p', project_number: '12' },
  client: [{
    client_info: { mobilesdk_app_id: 'app', android_client_info: { package_name: 'com.mikeyaworski.reminders' } },
    api_key: [{ current_key: 'key' }],
  }],
});
const { migrate, pool } = await import('../src/db.ts');
const push = await import('../src/push.ts');
after(() => pool.end());

test('pushes to phones and browsers, and forgets the ones that are gone', async () => {
  await pool.query('DROP SCHEMA IF EXISTS reminders_app CASCADE');
  await migrate();
  await push.setUpPush();
  assert.deepEqual(push.pushConfig.firebase, { projectId: 'p', senderId: '12', appId: 'app', apiKey: 'key' });

  const ecdh = createECDH('prime256v1');
  const subscription = JSON.stringify({
    endpoint: 'https://push.example/abc',
    keys: { p256dh: ecdh.generateKeys('base64url'), auth: randomBytes(16).toString('base64url') },
  });
  const user = `INSERT INTO reminders_app.users (username, login_hash, wrapped_key) VALUES ('p', '', '') RETURNING id`;
  const { rows: [{ id }] } = await pool.query(user);
  const { rows: [session] } = await pool.query(
    `INSERT INTO reminders_app.sessions (user_id, token_hash) VALUES ($1, 'p') RETURNING id`, [id]);
  for (const [token, kind] of [['phone', 'fcm'], ['old phone', 'fcm'], [subscription, 'web']]) {
    await pool.query('INSERT INTO reminders_app.devices VALUES ($1, $2, $3)', [token, session.id, kind]);
  }

  const sent: any[] = [];
  globalThis.fetch = (async (url: string, init: any) => {
    if (url === 'https://oauth2.googleapis.com/token') {
      const [head, body, signature] = init.body.get('assertion').split('.');
      assert.ok(createVerify('RSA-SHA256').update(`${head}.${body}`).verify(publicKey, signature, 'base64url'));
      return Response.json({ access_token: 'access', expires_in: 3600 });
    }
    assert.equal(url, 'https://fcm.googleapis.com/v1/projects/p/messages:send');
    assert.equal(init.headers.Authorization, 'Bearer access');
    const { message } = JSON.parse(init.body);
    if (message.token === 'old phone') {
      return Response.json({ error: { details: [{ errorCode: 'UNREGISTERED' }] } }, { status: 404 });
    }
    sent.push(message);
    return Response.json({});
  }) as typeof fetch;
  let browser: any;
  https.request = ((options: any, respond: any) => Object.assign(new EventEmitter(), {
    write: (body: Buffer) => { browser = { options, body }; },
    destroy() {},
    end() {
      const response = Object.assign(new EventEmitter(), { statusCode: 201, headers: {} });
      respond(response);
      response.emit('end');
    },
  })) as any;

  await push.sendNotification(id, { message: 'Hello', sensitive: true, silent: false });
  await sleep(500);
  assert.equal(sent.length, 1);
  assert.equal(sent[0].android.priority, 'HIGH');
  assert.equal(sent[0].data.message, 'Hello');
  assert.equal(sent[0].data.sensitive, 'true');
  assert.equal(sent[0].data.silent, 'false');
  for (const value of Object.values(sent[0].data)) assert.equal(typeof value, 'string');
  assert.equal(browser.options.hostname, 'push.example');
  assert.match(browser.options.headers.Authorization, /^vapid t=/);
  assert.ok(!browser.body.includes('Hello'), 'encrypted');
  const { rows } = await pool.query('SELECT token FROM reminders_app.devices ORDER BY kind');
  assert.deepEqual(rows.map(r => r.token), ['phone', subscription]);

  // Reading it on another device takes it off the phone, but browsers can't be told.
  browser = null;
  await push.clearNotifications(id, session.id, [1]);
  await push.clearNotifications(id, session.id + 1, []);
  await sleep(200);
  assert.equal(sent.length, 1, 'not to the device that did it, or for nothing');
  await push.clearNotifications(id, session.id + 1, [1, 12, 3]);
  await sleep(200);
  assert.equal(sent.length, 2);
  assert.deepEqual(sent[1], { token: 'phone', android: { priority: 'NORMAL' }, data: { read: '12,3,1' } });
  assert.equal(browser, null);
});

test('stops trying to push what was read in the meantime', async () => {
  const { rows: [{ id }] } = await pool.query(`SELECT id FROM reminders_app.users WHERE username = 'p'`);
  await pool.query(`DELETE FROM reminders_app.devices WHERE kind = 'web'`);
  let tries = 0;
  globalThis.fetch = (async () => {
    tries++;
    return Response.json({}, { status: 503 });
  }) as typeof fetch;
  await push.sendNotification(id, { message: 'Hello', sensitive: false, silent: false });
  await sleep(200);
  await pool.query(`UPDATE reminders_app.notifications SET state = 'read'`);
  await sleep(5500);
  assert.equal(tries, 1);
});
