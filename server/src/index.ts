import express, { type Request, type Response } from 'express';
import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { changePassword, getAccount, login, logout, requireAuth, signUp } from './auth.ts';
import { migrate, pool } from './db.ts';
import { disconnect, emit, readNotification, streamEvents } from './events.ts';
import { clearNotifications, pushConfig, setUpPush } from './push.ts';
import {
  getNextInvocation, loadReminders, MIN_REMINDER_INTERVAL, readReminder, setReminder, stopReminder, type Reminder,
} from './scheduler.ts';
import { seal } from './vault.ts';

const app = express();
app.disable('x-powered-by');
app.set('trust proxy', Number(process.env.TRUST_PROXY) || false);

app.use((_req, res, next) => {
  res.set({
    // The web app draws with WebAssembly and gets fallback fonts from Google.
    'Content-Security-Policy': [
      "default-src 'self'", "script-src 'self' 'wasm-unsafe-eval'", "style-src 'self' 'unsafe-inline'",
      "connect-src 'self' https://fonts.gstatic.com", "font-src 'self' https://fonts.gstatic.com",
      "img-src 'self' data: blob:", "worker-src 'self' blob:",
      "object-src 'none'", "base-uri 'self'", "form-action 'self'", "frame-ancestors 'none'",
    ].join('; '),
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
  });
  next();
});

const api = express.Router();
app.use('/api', (_req, res, next) => {
  res.set('Cache-Control', 'no-store');
  next();
}, express.json({ limit: '20kb' }), api);

api.get('/health', (_req, res) => void res.json({ status: 'ok' }));
api.post('/login', login);
api.post('/signup', signUp);
api.use(requireAuth);

api.post('/logout', async (req, res) => {
  await logout(req, res);
  disconnect(res.locals.session.id);
});
api.get('/me', getAccount);
api.post('/password', async (req, res) => {
  for (const id of await changePassword(req, res)) disconnect(id);
});
api.get('/events', streamEvents);

type Flags = Pick<Reminder, 'sensitive' | 'silent'>;
type Fields = Omit<Reminder, 'id' | 'owner_id' | 'created' | keyof Flags> & Partial<Flags>;

/**
 * Returns what is wrong with the reminder, or its fields. Older apps don't send the
 * flags, which are then missing.
 */
function parseReminder(body: any): string | Fields {
  const { time, end_time = null, max_occurrences = null, interval = null, message, sensitive, silent } = body ?? {};
  const isInt = (n: unknown, min: number, max: number) => Number.isInteger(n) && n as number >= min && n as number <= max;
  const MAX_TIME = 1e11;
  // Encrypted: a nonce, the text and a tag, as Base64. Push services take no more
  // than 4 KB.
  if (typeof message !== 'string' || !/^[A-Za-z0-9+/]{38,2800}={0,2}$/.test(message)) {
    return 'The message is missing, too long or not encrypted.';
  }
  if (!isInt(time, 0, MAX_TIME)) return 'That time is not valid.';
  if (interval !== null && !isInt(interval, MIN_REMINDER_INTERVAL, 1e10)) {
    return `The interval must be at least ${MIN_REMINDER_INTERVAL} seconds.`;
  }
  if (end_time !== null && !isInt(end_time, time, MAX_TIME)) return 'The end must be later than the first time.';
  if (max_occurrences !== null && !isInt(max_occurrences, 1, 1e9)) return 'The number of times must be at least 1.';
  for (const flag of [sensitive, silent]) {
    if (flag !== undefined && typeof flag !== 'boolean') return 'The options are not valid.';
  }
  return {
    time, end_time, max_occurrences, interval, message,
    ...sensitive !== undefined && { sensitive }, ...silent !== undefined && { silent },
  };
}

const toResponse = ({ owner_id, created, ...reminder }: Reminder) =>
  ({ ...reminder, created: created ?? null, next_time: getNextInvocation(reminder.id) });

api.get('/reminders', async (_req, res) => {
  const { rows } = await pool.query(
    'SELECT * FROM reminders_app.reminders WHERE owner_id = $1', [res.locals.session.user_id]);
  res.json(rows.map(row => toResponse(readReminder(row))));
});

async function save(req: Request<{ id?: string }>, res: Response) {
  const fields = parseReminder(req.body);
  if (typeof fields === 'string') {
    res.status(400).json({ error: fields });
    return;
  }
  const ownerId = res.locals.session.user_id;
  let row;
  if (req.params.id) {
    const { rows: [old] } = await pool.query(
      'SELECT * FROM reminders_app.reminders WHERE owner_id = $1 AND id = $2', [ownerId, req.params.id]);
    if (old) {
      // Changing a reminder doesn't change when it was made, and older apps don't
      // know the flags.
      const { created, sensitive, silent } = readReminder(old);
      ({ rows: [row] } = await pool.query(
        'UPDATE reminders_app.reminders SET data = $2 WHERE owner_id = $1 AND id = $3 RETURNING *',
        [ownerId, seal({ sensitive, silent, ...fields, created }), req.params.id]));
    }
  } else {
    ({ rows: [row] } = await pool.query(
      'INSERT INTO reminders_app.reminders (owner_id, data) VALUES ($1, $2) RETURNING *',
      [ownerId, seal({ ...fields, created: Math.floor(Date.now() / 1000) })]));
  }
  if (!row) {
    res.status(404).json({ error: 'That reminder no longer exists.' });
    return;
  }
  const reminder = readReminder(row);
  setReminder(reminder);
  emit(reminder.owner_id, 'changed');
  res.json(toResponse(reminder));
}

api.param('id', (_req, res, next, id) => {
  if (/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) next();
  else res.status(404).json({ error: 'That reminder no longer exists.' });
});
api.post('/reminders', save);
api.put('/reminders/:id', save);
api.delete('/reminders/:id', async (req, res) => {
  const { rows: [deleted] } = await pool.query(
    'DELETE FROM reminders_app.reminders WHERE id = $1 AND owner_id = $2 RETURNING *',
    [req.params.id, res.locals.session.user_id]);
  if (deleted) {
    stopReminder(deleted.id);
    emit(deleted.owner_id, 'changed');
  }
  res.json({});
});

api.get('/notifications', async (_req, res) => {
  const { rows } = await pool.query(
    `SELECT id, data, state FROM reminders_app.notifications
     WHERE owner_id = $1 ORDER BY id DESC LIMIT 100`, [res.locals.session.user_id]);
  res.json(rows.map(readNotification));
});

/** Tells the user's other devices about notifications that were read or deleted. */
function announceRead(res: express.Response, ids: number[]): void {
  const { user_id: ownerId, id: sessionId } = res.locals.session;
  if (!ids.length) return;
  emit(ownerId, 'changed');
  clearNotifications(ownerId, sessionId, ids).catch(err => console.error('Clearing notifications failed:', err));
}

// Someone opened the app, and so saw everything up to the given one.
api.post('/notifications/seen', async (req, res) => {
  const { through } = req.body ?? {};
  if (!Number.isSafeInteger(through) || through < 0) {
    res.status(400).json({ error: 'Say which ones were seen.' });
    return;
  }
  const { rows } = await pool.query(
    `UPDATE reminders_app.notifications SET state = 'read'
     WHERE owner_id = $1 AND id <= $2 AND state = 'new' RETURNING id`,
    [res.locals.session.user_id, through]);
  announceRead(res, rows.map(row => row.id));
  res.json({});
});

// Marks some by hand.
api.put('/notifications', async (req, res) => {
  const { ids, unread } = req.body ?? {};
  if (!Array.isArray(ids) || !ids.every(id => Number.isSafeInteger(id) && id >= 0) || typeof unread !== 'boolean') {
    res.status(400).json({ error: 'Say which ones to mark.' });
    return;
  }
  const { rows } = await pool.query(
    'UPDATE reminders_app.notifications SET state = $3 WHERE owner_id = $1 AND id = ANY($2::bigint[]) RETURNING id',
    [res.locals.session.user_id, ids, unread ? 'unread' : 'read']);
  if (!unread) announceRead(res, rows.map(row => row.id));
  else if (rows.length) emit(res.locals.session.user_id, 'changed');
  res.json({});
});

// Either ?ids=1,2,3, or ?through=3 for that one and everything before it. Newer
// ones, which the user may not have seen yet, always stay.
api.delete('/notifications', async (req, res) => {
  const { ids, through } = req.query;
  const isId = (text: string) => /^\d{1,15}$/.test(text);
  let result;
  if (typeof ids === 'string' && ids.split(',').every(isId)) {
    result = await pool.query(
      'DELETE FROM reminders_app.notifications WHERE owner_id = $1 AND id = ANY($2::bigint[]) RETURNING id',
      [res.locals.session.user_id, ids.split(',')]);
  } else if (typeof through === 'string' && isId(through)) {
    result = await pool.query(
      'DELETE FROM reminders_app.notifications WHERE owner_id = $1 AND id <= $2 RETURNING id',
      [res.locals.session.user_id, through]);
  } else {
    res.status(400).json({ error: 'Say which ones to delete.' });
    return;
  }
  announceRead(res, result.rows.map(row => row.id));
  res.json({});
});

api.get('/push', (_req, res) => void res.json(pushConfig));
api.post('/devices', async (req, res) => {
  const { kind, token } = req.body ?? {};
  let valid = typeof token === 'string' && token.length < 4096 && ['fcm', 'web'].includes(kind);
  if (valid && kind === 'web') {
    try {
      const { endpoint, keys } = JSON.parse(token);
      valid = new URL(endpoint).protocol === 'https:' && !!keys.p256dh && !!keys.auth;
    } catch {
      valid = false;
    }
  }
  if (!valid) {
    res.status(400).json({ error: 'That device is not valid.' });
    return;
  }
  // A device has one token at a time.
  await pool.query('DELETE FROM reminders_app.devices WHERE session_id = $1 AND token <> $2',
    [res.locals.session.id, token]);
  await pool.query(
    `INSERT INTO reminders_app.devices (token, session_id, kind) VALUES ($1, $2, $3)
     ON CONFLICT (token) DO UPDATE SET session_id = excluded.session_id`, [token, res.locals.session.id, kind]);
  res.json({});
});
api.use((_req, res) => void res.status(404).json({ error: 'Not found.' }));

const webDir = process.env.WEB_DIR || fileURLToPath(new URL('../../client/build/web', import.meta.url));
if (existsSync(webDir)) {
  // Files keep their names between versions, so browsers have to ask each time.
  app.use(express.static(webDir, { setHeaders: res => void res.setHeader('Cache-Control', 'no-cache') }));
}

app.use((err: any, _req: Request, res: Response, next: (err: unknown) => void) => {
  const status = err.status >= 400 && err.status < 500 ? err.status : 500;
  if (status === 500) console.error(err);
  if (res.headersSent) next(err);
  else res.status(status).json({ error: status === 500 ? 'Something went wrong on the server.' : 'Invalid request.' });
});

async function cleanUp() {
  // Keeps the last 100 of everyone; the database doesn't know how old they are.
  await pool.query(`DELETE FROM reminders_app.notifications n USING (
    SELECT id, row_number() OVER (PARTITION BY owner_id ORDER BY id DESC) AS place FROM reminders_app.notifications
  ) ranked WHERE ranked.id = n.id AND place > 100`);
  await pool.query(`DELETE FROM reminders_app.invites WHERE created < now() - interval '7 days'`);
  await pool.query(`DELETE FROM reminders_app.sessions WHERE last_used < now() - interval '1 year'`);
}

await migrate();
await setUpPush();
await cleanUp();
setInterval(() => cleanUp().catch(err => console.error('Cleaning up failed:', err)), 24 * 60 * 60 * 1000);
await loadReminders();

// A Raspberry Pi has no clock of its own. After a power cut its time is wrong
// until it reaches the internet, and timers set before that would be late.
const clockOffset = () => Date.now() - performance.now();
let offset = clockOffset();
setInterval(async () => {
  const change = clockOffset() - offset;
  if (Math.abs(change) < 2000) return;
  console.log(`The clock changed by ${Math.round(change / 1000)} s; setting all timers again.`);
  try {
    await loadReminders();
    offset += change;
  } catch (err) {
    console.error('Setting the timers failed, and is tried again:', err);
  }
}, 5000);

const port = Number(process.env.PORT) || 4000;
const host = process.env.HOST || '127.0.0.1';
app.listen(port, host, err => {
  if (err) throw err;
  console.log(`Listening on http://${host}:${port}`);
});
