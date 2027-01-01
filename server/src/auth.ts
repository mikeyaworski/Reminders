// Accounts. The password never gets here: devices derive two keys from it, and
// send only the one for logging in. See docs/security.md.
import type { NextFunction, Request, Response } from 'express';
import { createHash, randomBytes } from 'node:crypto';
import { pool } from './db.ts';

export type Session = { id: number, user_id: number, username: string };

const COOKIE = 'session';
const YEAR_MS = 365 * 24 * 60 * 60 * 1000;
const WRONG_LOGIN = 'Wrong username or password.';

// Enough for the secrets below: none of them can be guessed any faster by
// guessing their hash. Passwords were already made slow to guess on the device.
const hash = (secret: string) => createHash('sha256').update(secret).digest('hex');

const isBase64 = (value: unknown, bytes: number): value is string =>
  typeof value === 'string' && /^[A-Za-z0-9+/]+=*$/.test(value) && Buffer.from(value, 'base64').length === bytes;
/** What a device logs in with: 32 bytes derived from the password. */
const isLoginKey = (value: unknown) => isBase64(value, 32);
/** The key of the messages, encrypted: a nonce, 32 bytes and a tag. */
const isWrappedKey = (value: unknown) => isBase64(value, 12 + 32 + 16);

const MAX_FAILURES = 10;
const FAILURE_WINDOW_MS = 15 * 60 * 1000;
const failures = new Map<string, { count: number, until: number }>();

/**
 * Limits how often secrets can be tried from one address. Counts every try, so
 * that parallel ones can't get around it; call forgive() after a right one.
 */
function limitTries(req: Request, res: Response): boolean {
  const ip = req.ip ?? '';
  const now = Date.now();
  for (const [key, { until }] of failures) if (until < now) failures.delete(key);
  const tries = failures.get(ip) ?? { count: 0, until: now + FAILURE_WINDOW_MS };
  if (tries.count >= MAX_FAILURES) {
    res.status(429).json({ error: 'Too many attempts. Try again in 15 minutes.' });
    return false;
  }
  tries.count++;
  failures.set(ip, tries);
  return true;
}
const forgive = (req: Request) => failures.delete(req.ip ?? '');

/** Makes a code that lets one person sign up within a week. */
export async function createInvite(): Promise<string> {
  const code = randomBytes(10).toString('hex').match(/.{5}/g)!.join('-');
  await pool.query('INSERT INTO reminders_app.invites (code_hash) VALUES ($1)', [hash(code)]);
  return code;
}

/** POST /api/signup */
export async function signUp(req: Request, res: Response): Promise<void> {
  const { invite, username, login_key: loginKey, wrapped_key: wrappedKey } = req.body ?? {};
  if (typeof username !== 'string' || !/^[a-z0-9_.-]{2,32}$/.test(username)) {
    res.status(400).json({ error: 'Usernames have 2 to 32 letters, digits, dots, dashes or underscores.' });
    return;
  }
  if (typeof invite !== 'string' || !isLoginKey(loginKey) || !isWrappedKey(wrappedKey)) {
    res.status(400).json({ error: 'Enter an invite code and a password.' });
    return;
  }
  if (!limitTries(req, res)) return;

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const { rowCount: invited } = await client.query(
      `DELETE FROM reminders_app.invites WHERE code_hash = $1 AND created > now() - interval '7 days'`,
      [hash(invite.trim().toLowerCase())]);
    if (!invited) {
      res.status(403).json({ error: 'That invite code is wrong, used or older than a week.' });
      return;
    }
    const { rowCount: created } = await client.query(
      `INSERT INTO reminders_app.users (username, login_hash, wrapped_key) VALUES ($1, $2, $3)
       ON CONFLICT DO NOTHING`, [username, hash(loginKey), wrappedKey]);
    if (!created) {
      res.status(409).json({ error: 'That username is taken.' });
      return;
    }
    await client.query('COMMIT');
  } finally {
    // Does nothing after the commit; otherwise it keeps the invite usable.
    await client.query('ROLLBACK').catch(() => {});
    client.release();
  }
  forgive(req);
  res.json({});
}

/** POST /api/login. Browsers pass `cookie` and get the token where scripts can't read it. */
export async function login(req: Request, res: Response): Promise<void> {
  const { username, login_key: loginKey, cookie } = req.body ?? {};
  if (typeof username !== 'string' || !isLoginKey(loginKey)) {
    res.status(400).json({ error: 'Enter a username and password.' });
    return;
  }
  if (!limitTries(req, res)) return;
  const { rows: [user] } = await pool.query(
    'SELECT id, wrapped_key FROM reminders_app.users WHERE username = $1 AND login_hash = $2',
    [username, hash(loginKey)]);
  if (!user) {
    res.status(401).json({ error: WRONG_LOGIN });
    return;
  }
  forgive(req);

  const token = randomBytes(32).toString('base64url');
  await pool.query(
    'INSERT INTO reminders_app.sessions (user_id, token_hash) VALUES ($1, $2)', [user.id, hash(token)]);
  if (cookie === true) {
    res.cookie(COOKIE, token, { httpOnly: true, sameSite: 'strict', secure: req.secure, maxAge: YEAR_MS });
    res.json({ wrapped_key: user.wrapped_key });
  } else {
    res.json({ token, wrapped_key: user.wrapped_key });
  }
}

export async function requireAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const token = req.headers.authorization?.match(/^Bearer (\S+)$/)?.[1]
    ?? req.headers.cookie?.match(/(?:^|;\s*)session=([\w-]+)/)?.[1];
  // A session ends once it hasn't been used for a year.
  const { rows: [session] } = token ? await pool.query<Session>(
    `UPDATE reminders_app.sessions s SET last_used = now() FROM reminders_app.users u
     WHERE u.id = s.user_id AND s.token_hash = $1 AND s.last_used > now() - interval '1 year'
     RETURNING s.id, s.user_id, u.username`, [hash(token)]) : { rows: [] };
  if (!session) {
    res.status(401).json({ error: 'Log in first.' });
    return;
  }
  res.locals.session = session;
  next();
}

export async function getAccount(_req: Request, res: Response): Promise<void> {
  const { user_id: id, username } = res.locals.session;
  const { rows: [{ wrapped_key }] } = await pool.query(
    'SELECT wrapped_key FROM reminders_app.users WHERE id = $1', [id]);
  res.json({ username, wrapped_key });
}

/**
 * POST /api/password. The key of the messages stays the same and is only
 * encrypted anew, so reminders don't change. Returns the sessions that ended.
 */
export async function changePassword(req: Request, res: Response): Promise<number[]> {
  const { login_key: old, new_login_key: loginKey, wrapped_key: wrappedKey } = req.body ?? {};
  if (!isLoginKey(old) || !isLoginKey(loginKey) || !isWrappedKey(wrappedKey)) {
    res.status(400).json({ error: 'Enter both passwords.' });
    return [];
  }
  if (!limitTries(req, res)) return [];
  const { id, user_id: userId } = res.locals.session;
  const { rowCount: changed } = await pool.query(
    'UPDATE reminders_app.users SET login_hash = $1, wrapped_key = $2 WHERE id = $3 AND login_hash = $4',
    [hash(loginKey), wrappedKey, userId, hash(old)]);
  if (!changed) {
    res.status(403).json({ error: 'The current password is wrong.' });
    return [];
  }
  forgive(req);
  const { rows } = await pool.query(
    'DELETE FROM reminders_app.sessions WHERE user_id = $1 AND id <> $2 RETURNING id', [userId, id]);
  res.json({});
  return rows.map(row => row.id);
}

export async function logout(_req: Request, res: Response): Promise<void> {
  await pool.query('DELETE FROM reminders_app.sessions WHERE id = $1', [res.locals.session.id]);
  res.clearCookie(COOKIE, { httpOnly: true, sameSite: 'strict' });
  res.json({});
}
