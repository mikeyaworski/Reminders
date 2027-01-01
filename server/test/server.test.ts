// Runs the real server against a database that is emptied first:
// docker compose run --rm --build test
import assert from 'node:assert/strict';
import { spawn, type ChildProcess } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { once } from 'node:events';
import { after, before, test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import pg from 'pg';

const url = process.env.TEST_DATABASE_URL;
if (!url) throw new Error('Set TEST_DATABASE_URL to an empty database.');
const env = { ...process.env, DATABASE_URL: url, PORT: '4199', HOST: '127.0.0.1' };
const root = 'http://127.0.0.1:4199/api';
const db = new pg.Pool({ connectionString: url });
let server: ChildProcess;
let token = '';

async function start() {
  server = spawn(process.execPath, ['src/index.ts'], { env, stdio: ['ignore', 'pipe', 'inherit'] });
  await new Promise<void>((resolve, reject) => {
    server.stdout!.on('data', data => String(data).includes('Listening') && resolve());
    server.on('exit', code => reject(new Error(`The server stopped with code ${code}`)));
  });
}
async function stop() {
  server.kill();
  await once(server, 'exit');
}
async function invite() {
  const child = spawn(process.execPath, ['src/invite.ts'], { env, stdio: ['ignore', 'pipe', 'inherit'] });
  return String((await once(child.stdout, 'data'))[0]).match(/[0-9a-f-]{23}/)![0];
}
// Stands in for the keys and encryption of the devices.
const keyOf = (password: string) => createHash('sha256').update(password).digest('base64');
const wrapped = randomBytes(60).toString('base64');
const seal = (text: string) => Buffer.from(`${'\0'.repeat(28)}${text}`).toString('base64');
const unseal = (message: string) => Buffer.from(message, 'base64').subarray(28).toString();
async function call(method: string, path: string, body?: unknown, auth = token) {
  const res = await fetch(root + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...auth && { Authorization: `Bearer ${auth}` } },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() as any, headers: res.headers };
}
const login = async (username: string, password: string) =>
  (await call('POST', '/login', { username, login_key: keyOf(password) }, '')).body.token as string;
const now = () => Math.floor(Date.now() / 1000);
const messages = async () => (await call('GET', '/notifications')).body.map((n: any) => unseal(n.message));
async function until(check: () => Promise<boolean>, ms = 15_000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) if (await check()) return;
  assert.fail('Timed out');
}

before(async () => {
  await db.query('DROP SCHEMA IF EXISTS reminders_app CASCADE');
  await start();
  for (const [username, password] of [['me', 'correct horse'], ['other', 'battery staple']]) {
    assert.equal((await call('POST', '/signup', {
      invite: await invite(), username, login_key: keyOf(password), wrapped_key: wrapped,
    }, '')).status, 200);
  }
  token = await login('me', 'correct horse');
});
after(async () => {
  await stop();
  await db.end();
});

test('needs a login', async () => {
  assert.equal((await call('GET', '/reminders', undefined, '')).status, 401);
  assert.equal((await call('GET', '/reminders', undefined, 'wrong')).status, 401);
  assert.equal((await call('POST', '/login', { username: 'me', login_key: keyOf('wrong') }, '')).status, 401);
  const res = await call('POST', '/login', { username: 'me', login_key: keyOf('correct horse'), cookie: true }, '');
  assert.deepEqual(res.body, { wrapped_key: wrapped });
  const cookie = res.headers.get('set-cookie')!;
  assert.match(cookie, /HttpOnly; SameSite=Strict/);
  const me = await fetch(`${root}/me`, { headers: { Cookie: cookie.split(';')[0] } });
  assert.deepEqual(await me.json(), { username: 'me', wrapped_key: wrapped });
});

test('signs up with an invite that works once', async () => {
  const code = await invite();
  const account = { username: 'new', login_key: keyOf('a'), wrapped_key: wrapped };
  const signUp = async (body: object) => (await call('POST', '/signup', { ...account, ...body }, '')).status;
  assert.equal(await signUp({ invite: 'wrong' }), 403);
  assert.equal(await signUp({ invite: code, username: 'Not ok' }), 400);
  assert.equal(await signUp({ invite: code, login_key: 'my password' }), 400);
  // Doesn't use up the code.
  assert.equal(await signUp({ invite: code, username: 'me' }), 409);
  assert.equal(await signUp({ invite: code }), 200);
  assert.equal(await signUp({ invite: code, username: 'another' }), 403);
  await db.query(`INSERT INTO reminders_app.invites VALUES ($1, now() - interval '8 days')`,
    [createHash('sha256').update('old').digest('hex')]);
  assert.equal(await signUp({ invite: 'old', username: 'another' }), 403);
});

test('changes the password and logs out other devices', async () => {
  const [here, there] = [await login('new', 'a'), await login('new', 'a')];
  const other = randomBytes(60).toString('base64');
  const body = { login_key: keyOf('wrong'), new_login_key: keyOf('b'), wrapped_key: other };
  assert.equal((await call('POST', '/password', body, here)).status, 403);
  assert.equal((await call('POST', '/password', { ...body, login_key: keyOf('a') }, here)).status, 200);
  assert.deepEqual((await call('GET', '/me', undefined, here)).body, { username: 'new', wrapped_key: other });
  assert.equal((await call('GET', '/me', undefined, there)).status, 401);
  assert.equal(await login('new', 'a'), undefined);
  assert.ok(await login('new', 'b'));
});

test('checks reminders', async () => {
  const ok = { time: now() + 100, message: seal('x') };
  for (const bad of [{ message: '' }, { message: 'not encrypted' }, { time: 1.5 }, { time: 'x' }, { interval: 4 }, { end_time: now() }, { max_occurrences: 0 }, { silent: 1 }, { sensitive: null }]) {
    assert.equal((await call('POST', '/reminders', { ...ok, ...bad })).status, 400, JSON.stringify(bad));
  }
});

test('creates, changes and deletes, for the owner only', async () => {
  const { body } = await call('POST', '/reminders', { time: now() + 2, message: seal('first') });
  const other = await login('other', 'battery staple');
  assert.deepEqual((await call('GET', '/reminders', undefined, other)).body, []);
  assert.equal((await call('PUT', `/reminders/${body.id}`, { time: now(), message: seal('x') }, other)).status, 404);
  await call('DELETE', `/reminders/${body.id}`, undefined, other);
  assert.equal((await call('GET', '/reminders')).body.length, 1);

  const changed = await call('PUT', `/reminders/${body.id}`, { time: now() + 3, message: seal('changed') });
  assert.equal(unseal(changed.body.message), 'changed');
  assert.ok(body.created >= now() - 5 && body.created <= now());
  assert.equal(changed.body.created, body.created);
  const { body: deleted } = await call('POST', '/reminders', { time: now() + 2, message: seal('deleted') });
  await call('DELETE', `/reminders/${deleted.id}`);
  await until(async () => (await messages()).includes('changed'));
  await sleep(1000);
  assert.deepEqual(await messages(), ['changed']);
  assert.deepEqual((await call('GET', '/reminders')).body, []);
});

test('keeps the flags, also when an older app changes the reminder', async () => {
  const fields = { time: now() + 100, message: seal('flags') };
  const plain = (await call('POST', '/reminders', fields)).body;
  assert.deepEqual([plain.sensitive, plain.silent], [false, false]);
  await call('DELETE', `/reminders/${plain.id}`);

  const { body } = await call('POST', '/reminders', { ...fields, sensitive: true, silent: true });
  assert.deepEqual([body.sensitive, body.silent], [true, true]);
  await call('PUT', `/reminders/${body.id}`, { ...fields, silent: false });
  const [changed] = (await call('GET', '/reminders')).body;
  assert.deepEqual([changed.sensitive, changed.silent], [true, false]);
  await call('PUT', `/reminders/${body.id}`, { ...fields, time: now() });
  let fired: any;
  await until(async () => {
    fired = (await call('GET', '/notifications')).body.find((n: any) => unseal(n.message) === 'flags');
    return !!fired;
  });
  assert.deepEqual([fired.sensitive, fired.silent], [true, false]);
  await call('DELETE', `/notifications?ids=${fired.id}`);
});

test('repeats until the maximum', async () => {
  await call('POST', '/reminders', { time: now() + 1, interval: 5, max_occurrences: 2, message: seal('twice') });
  await until(async () => (await call('GET', '/reminders')).body.length === 0, 20_000);
  await sleep(6000);
  assert.equal((await messages()).filter((m: string) => m === 'twice').length, 2);
});

test('keeps nothing readable in the database', async () => {
  const time = now() + 7777;
  const { body } = await call('POST', '/reminders', { time, interval: 86400, message: seal('secret') });
  assert.equal(body.next_time - 1, time);
  const { rows } = await db.query('SELECT * FROM reminders_app.reminders');
  assert.deepEqual(Object.keys(rows[0]), ['id', 'owner_id', 'data']);
  const raw = Buffer.from(rows[0].data, 'base64').toString('latin1');
  for (const text of [String(time), '86400', 'secret', seal('secret')]) assert.ok(!raw.includes(text));
  await call('DELETE', `/reminders/${body.id}`);

  await stop();
  const wrongKey = spawn(process.execPath, ['src/index.ts'],
    { env: { ...env, DATA_KEY: randomBytes(32).toString('base64') }, stdio: ['ignore', 'ignore', 'pipe'] });
  let error = '';
  wrongKey.stderr.on('data', data => { error += data; });
  assert.equal((await once(wrongKey, 'exit'))[0], 1);
  assert.match(error, /DATA_KEY is not the one/);
  await start();
});

test('catches up after being down', async () => {
  await call('POST', '/reminders', { time: now() + 2, message: seal('missed') });
  await call('POST', '/reminders', { time: now() + 2, interval: 3600, message: seal('hourly') });
  await stop();
  await sleep(3000);
  await start();
  await until(async () => (await messages()).includes('missed'));
  const { body } = await call('GET', '/reminders');
  assert.equal(body.length, 1);
  assert.ok(body[0].next_time > now() + 3500);
  await call('DELETE', `/reminders/${body[0].id}`);
});

test('streams missed and new notifications, until logging out', async () => {
  const session = await login('me', 'correct horse');
  const all = (await call('GET', '/notifications')).body;
  const res = await fetch(`${root}/events?after=${all[1].id}`, { headers: { Authorization: `Bearer ${session}` } });
  let text = '';
  const done = (async () => {
    for await (const chunk of res.body!.pipeThrough(new TextDecoderStream())) text += chunk;
  })();
  await until(async () => text.includes(all[0].message));
  assert.match(text, /^event: hello\n/);
  assert.equal(text.split('event: fired').length, 2);
  await call('POST', '/reminders', { time: now() - 5, message: seal('live') });
  await until(async () => text.includes(seal('live')) && text.includes('event: changed'));
  await call('POST', '/logout', undefined, session);
  await done;
  assert.equal((await call('GET', '/me', undefined, session)).status, 401);
});

test('remembers what is unread, for the owner only', async () => {
  const list = async () => (await call('GET', '/notifications')).body as { id: number, state: string }[];
  const states = async () => (await list()).slice(0, 3).map(n => n.state);
  const [a, b] = (await list()).map(n => n.id);
  const other = await login('other', 'battery staple');
  for (const bad of [{}, { ids: [a] }, { ids: ['x'], unread: true }]) {
    assert.equal((await call('PUT', '/notifications', bad)).status, 400);
  }
  assert.equal((await call('POST', '/notifications/seen', {})).status, 400);
  assert.deepEqual(await states(), ['new', 'new', 'new']);
  await call('PUT', '/notifications', { ids: [a], unread: true }, other);
  await call('POST', '/notifications/seen', { through: a }, other);
  assert.deepEqual(await states(), ['new', 'new', 'new']);
  // Newer ones stay new.
  await call('POST', '/notifications/seen', { through: b });
  assert.deepEqual(await states(), ['new', 'read', 'read']);
  // Opening the app doesn't change what was marked by hand.
  await call('PUT', '/notifications', { ids: [b], unread: true });
  await call('POST', '/notifications/seen', { through: a });
  assert.deepEqual(await states(), ['read', 'unread', 'read']);
  await call('PUT', '/notifications', { ids: [b], unread: false });
  assert.deepEqual(await states(), ['read', 'read', 'read']);
});

test('deletes past reminders, for the owner only', async () => {
  const ids = async (auth = token) =>
    (await call('GET', '/notifications', undefined, auth)).body.map((n: any) => n.id) as number[];
  const other = await login('other', 'battery staple');
  const all = await ids();
  assert.ok(all.length >= 4);
  for (const bad of ['', '?ids=', '?ids=1,x', '?through=-1', '?through=']) {
    assert.equal((await call('DELETE', `/notifications${bad}`)).status, 400, bad);
  }
  await call('DELETE', `/notifications?ids=${all.join(',')}`, undefined, other);
  await call('DELETE', `/notifications?through=${all[0]}`, undefined, other);
  assert.deepEqual(await ids(), all);
  assert.equal((await call('DELETE', `/notifications?ids=${all[0]},${all[2]}`)).status, 200);
  assert.deepEqual(await ids(), all.filter((_, i) => i !== 0 && i !== 2));
  // The newest one stays.
  await call('DELETE', `/notifications?through=${all[3]}`);
  assert.deepEqual(await ids(), [all[1]]);
  await call('DELETE', `/notifications?through=${all[1]}`);
  assert.deepEqual(await ids(), []);
});

test('takes devices and forgets them after logging out', async () => {
  const session = await login('me', 'correct horse');
  assert.equal((await call('POST', '/devices', { kind: 'web', token: '{}' }, session)).status, 400);
  assert.equal((await call('POST', '/devices', { kind: 'fcm', token: 'abc' }, session)).status, 200);
  assert.equal((await db.query('SELECT * FROM reminders_app.devices')).rowCount, 1);
  await call('POST', '/logout', undefined, session);
  assert.equal((await db.query('SELECT * FROM reminders_app.devices')).rowCount, 0);
  assert.equal((await call('GET', '/push')).body.firebase, null);
});

test('limits failed logins', async () => {
  const statuses = [];
  for (let i = 0; i < 11; i++) {
    statuses.push((await call('POST', '/login', { username: 'nobody', login_key: keyOf('x') }, '')).status);
  }
  assert.deepEqual(statuses, [...Array(10).fill(401), 429]);
});
