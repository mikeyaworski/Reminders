// Runs the real server against a database that is emptied first:
// docker compose run --rm --build test
import assert from 'node:assert/strict';
import { spawn, type ChildProcess } from 'node:child_process';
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
async function setPassword(name: string, password: string) {
  const child = spawn(process.execPath, ['src/set-password.ts', name], { env, stdio: ['pipe', 'ignore', 'inherit'] });
  child.stdin.end(`${password}\n`);
  assert.equal((await once(child, 'exit'))[0], 0);
}
async function call(method: string, path: string, body?: unknown, auth = token) {
  const res = await fetch(root + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...auth && { Authorization: `Bearer ${auth}` } },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() as any, headers: res.headers };
}
const login = async (username: string, password: string) =>
  (await call('POST', '/login', { username, password }, '')).body.token as string;
const now = () => Math.floor(Date.now() / 1000);
const messages = async () => (await call('GET', '/notifications')).body.map((n: any) => n.message);
async function until(check: () => Promise<boolean>, ms = 15_000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(100)) if (await check()) return;
  assert.fail('Timed out');
}

before(async () => {
  await db.query('DROP SCHEMA IF EXISTS reminders_app CASCADE');
  await setPassword('me', 'correct horse');
  await setPassword('other', 'battery staple');
  await start();
  token = await login('me', 'correct horse');
});
after(async () => {
  await stop();
  await db.end();
});

test('needs a login', async () => {
  assert.equal((await call('GET', '/reminders', undefined, '')).status, 401);
  assert.equal((await call('GET', '/reminders', undefined, 'wrong')).status, 401);
  assert.equal((await call('POST', '/login', { username: 'me', password: 'wrong' }, '')).status, 401);
  const res = await call('POST', '/login', { username: 'me', password: 'correct horse', cookie: true }, '');
  assert.deepEqual(res.body, {});
  const cookie = res.headers.get('set-cookie')!;
  assert.match(cookie, /HttpOnly; SameSite=Strict/);
  const me = await fetch(`${root}/me`, { headers: { Cookie: cookie.split(';')[0] } });
  assert.deepEqual(await me.json(), { username: 'me' });
});

test('checks reminders', async () => {
  const ok = { time: now() + 100, message: 'x' };
  for (const bad of [{ message: '' }, { time: 1.5 }, { time: 'x' }, { interval: 4 }, { end_time: now() }, { max_occurrences: 0 }]) {
    assert.equal((await call('POST', '/reminders', { ...ok, ...bad })).status, 400, JSON.stringify(bad));
  }
});

test('creates, changes and deletes, for the owner only', async () => {
  const { body } = await call('POST', '/reminders', { time: now() + 2, message: 'first' });
  const other = await login('other', 'battery staple');
  assert.deepEqual((await call('GET', '/reminders', undefined, other)).body, []);
  assert.equal((await call('PUT', `/reminders/${body.id}`, { time: now(), message: 'x' }, other)).status, 404);
  await call('DELETE', `/reminders/${body.id}`, undefined, other);
  assert.equal((await call('GET', '/reminders')).body.length, 1);

  const changed = await call('PUT', `/reminders/${body.id}`, { time: now() + 3, message: 'changed' });
  assert.equal(changed.body.message, 'changed');
  const { body: deleted } = await call('POST', '/reminders', { time: now() + 2, message: 'deleted' });
  await call('DELETE', `/reminders/${deleted.id}`);
  await until(async () => (await messages()).includes('changed'));
  await sleep(1000);
  assert.deepEqual(await messages(), ['changed']);
  assert.deepEqual((await call('GET', '/reminders')).body, []);
});

test('repeats until the maximum', async () => {
  await call('POST', '/reminders', { time: now() + 1, interval: 5, max_occurrences: 2, message: 'twice' });
  await until(async () => (await call('GET', '/reminders')).body.length === 0, 20_000);
  await sleep(6000);
  assert.equal((await messages()).filter((m: string) => m === 'twice').length, 2);
});

test('catches up after being down', async () => {
  await call('POST', '/reminders', { time: now() + 2, message: 'missed' });
  await call('POST', '/reminders', { time: now() + 2, interval: 3600, message: 'hourly' });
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
  await call('POST', '/reminders', { time: now() - 5, message: 'live' });
  await until(async () => text.includes('"live"') && text.includes('event: changed'));
  await call('POST', '/logout', undefined, session);
  await done;
  assert.equal((await call('GET', '/me', undefined, session)).status, 401);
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
    statuses.push((await call('POST', '/login', { username: 'nobody', password: 'x' }, '')).status);
  }
  assert.deepEqual(statuses, [...Array(10).fill(401), 429]);
});
