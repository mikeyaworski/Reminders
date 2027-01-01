import { createSign } from 'node:crypto';
import { setTimeout as sleep } from 'node:timers/promises';
import * as webPush from 'web-push';
import { pool } from './db.ts';
import { emit, type Notification } from './events.ts';
import { open, seal } from './vault.ts';

// The files from Firebase, as Base64.
const readJson = (base64: string | undefined) => base64 ? JSON.parse(Buffer.from(base64, 'base64').toString()) : null;

const serviceAccount = readJson(process.env.FIREBASE_SERVICE_ACCOUNT);
const googleServices = readJson(process.env.GOOGLE_SERVICES);
const PACKAGE = 'com.mikeyaworski.reminders';

/** What the Android app needs to register with Firebase. None of it is secret. */
function getFirebaseOptions() {
  if (!serviceAccount || !googleServices) return null;
  const client = googleServices.client.find((c: any) =>
    c.client_info.android_client_info?.package_name === PACKAGE);
  if (!client) throw new Error(`GOOGLE_SERVICES has no Android app named ${PACKAGE}`);
  return {
    projectId: googleServices.project_info.project_id,
    senderId: googleServices.project_info.project_number,
    appId: client.client_info.mobilesdk_app_id,
    apiKey: client.api_key[0].current_key,
  };
}

let vapid: { publicKey: string, privateKey: string };
export let pushConfig: { vapidPublicKey: string, firebase: ReturnType<typeof getFirebaseOptions> };

export async function setUpPush(): Promise<void> {
  // Made once. Browsers only accept pushes signed with the key they signed up with.
  await pool.query(
    `INSERT INTO reminders_app.settings (key, value) VALUES ('vapid', $1) ON CONFLICT DO NOTHING`,
    [seal(webPush.generateVAPIDKeys())]);
  const { rows } = await pool.query(`SELECT value FROM reminders_app.settings WHERE key = 'vapid'`);
  try {
    vapid = open(rows[0].value);
  } catch {
    throw new Error('DATA_KEY is not the one this database was encrypted with.');
  }
  pushConfig = { vapidPublicKey: vapid.publicKey, firebase: getFirebaseOptions() };
  if (!pushConfig.firebase) console.log('Firebase is not set up, so Android gets no push notifications.');
}

let accessToken = { value: '', expires: 0 };

async function getAccessToken(): Promise<string> {
  if (accessToken.expires > Date.now()) return accessToken.value;
  const now = Math.floor(Date.now() / 1000);
  const encode = (data: unknown) => Buffer.from(JSON.stringify(data)).toString('base64url');
  const unsigned = `${encode({ alg: 'RS256', typ: 'JWT' })}.${encode({
    iss: serviceAccount.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  })}`;
  const signature = createSign('RSA-SHA256').update(unsigned).sign(serviceAccount.private_key, 'base64url');
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${unsigned}.${signature}`,
    }),
    signal: AbortSignal.timeout(15_000),
  });
  if (!res.ok) throw new Error(`Google login failed: ${res.status} ${await res.text()}`);
  const body = await res.json() as { access_token: string, expires_in: number };
  accessToken = { value: body.access_token, expires: Date.now() + (body.expires_in - 300) * 1000 };
  return accessToken.value;
}

type Result = 'sent' | 'gone' | 'retry';

async function sendFcm(token: string, priority: 'HIGH' | 'NORMAL', data: Record<string, string>): Promise<Result> {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await getAccessToken()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      message: {
        token,
        android: { priority },
        data,
      },
    }),
    signal: AbortSignal.timeout(15_000),
  });
  if (res.ok) return 'sent';
  const text = await res.text();
  if (text.includes('UNREGISTERED')) return 'gone';
  console.error(`Firebase refused a notification: ${res.status} ${text}`);
  return res.status === 429 || res.status >= 500 ? 'retry' : 'sent';
}

async function sendWeb(subscription: string, notification: Notification): Promise<Result> {
  try {
    await webPush.sendNotification(JSON.parse(subscription), JSON.stringify(notification), {
      vapidDetails: { subject: process.env.VAPID_SUBJECT || 'mailto:reminders@example.com', ...vapid },
      urgency: 'high',
      timeout: 15_000,
    });
    return 'sent';
  } catch (err: any) {
    if (err.statusCode === 404 || err.statusCode === 410) return 'gone';
    console.error('A browser push failed:', err.statusCode ?? '', err.body ?? err.message);
    return !err.statusCode || err.statusCode === 429 || err.statusCode >= 500 ? 'retry' : 'sent';
  }
}

/** Tries a few times, for as long as it is still wanted. */
async function sendToDevice(
  token: string, send: () => Promise<Result>, isWanted: () => Promise<boolean> = async () => true,
): Promise<void> {
  for (const wait of [5_000, 30_000, 120_000, 0]) {
    let result: Result = 'retry';
    try {
      result = await send();
    } catch (err) {
      console.error('A push failed:', err);
    }
    if (result === 'gone') await pool.query('DELETE FROM reminders_app.devices WHERE token = $1', [token]);
    if (result !== 'retry') return;
    if (wait) await sleep(wait);
    if (!await isWanted()) return;
  }
}

/** Whether it was neither read nor deleted. If the database doesn't answer, it counts as unread. */
async function isUnread(id: number): Promise<boolean> {
  try {
    const { rows } = await pool.query(
      `SELECT 1 FROM reminders_app.notifications WHERE id = $1 AND state <> 'read'`, [id]);
    return rows.length > 0;
  } catch {
    return true;
  }
}

/**
 * Takes notifications that were read or deleted off the user's other phones. The
 * session that did it has done so itself. Computers and open pages notice by the event
 * "changed", and browsers can't get a push without showing something.
 */
export async function clearNotifications(ownerId: number, sessionId: number, ids: number[]): Promise<void> {
  if (!serviceAccount || !ids.length) return;
  const { rows: devices } = await pool.query<{ token: string }>(
    `SELECT d.token FROM reminders_app.devices d JOIN reminders_app.sessions s ON s.id = d.session_id
     WHERE s.user_id = $1 AND s.id <> $2 AND d.kind = 'fcm'`, [ownerId, sessionId]);
  // Firebase takes no more than 4 KB. Only about the last 100 are kept anyway.
  const read = [...ids].sort((a, b) => b - a).slice(0, 200).join(',');
  for (const { token } of devices) {
    // Google slows down apps that get urgent pushes without showing anything.
    sendToDevice(token, () => sendFcm(token, 'NORMAL', { read }))
      .catch(err => console.error('A push failed:', err));
  }
}

/** Keeps trying, so that a reminder isn't lost while the internet is down. */
async function store(ownerId: number, data: string): Promise<number> {
  for (;;) {
    try {
      const { rows: [{ id }] } = await pool.query(
        'INSERT INTO reminders_app.notifications (owner_id, data, state) VALUES ($1, $2, \'new\') RETURNING id', [ownerId, data]);
      return id;
    } catch (err: any) {
      // The user was deleted, or the data is wrong: that won't change.
      if (/^2[23]/.test(err.code)) throw err;
      console.error('A reminder waits for the database:', err.message);
      await sleep(15_000);
    }
  }
}

/** Takes the place of sending a Discord message. */
export async function sendNotification(
  ownerId: number, { message, sensitive, silent }: Pick<Notification, 'message' | 'sensitive' | 'silent'>,
): Promise<void> {
  const content = { time: Math.floor(Date.now() / 1000), message, sensitive, silent };
  const id = await store(ownerId, seal(content));
  const notification: Notification = { id, ...content, state: 'new' };
  emit(ownerId, 'fired', notification);
  const { rows: devices } = await pool.query<{ token: string, kind: string }>(
    `SELECT d.token, d.kind FROM reminders_app.devices d
     JOIN reminders_app.sessions s ON s.id = d.session_id WHERE s.user_id = $1`, [ownerId]);
  // Firebase only takes text.
  const data = {
    id: String(id), time: String(content.time), message, sensitive: String(sensitive), silent: String(silent),
  };
  for (const { token, kind } of devices) {
    if (kind === 'fcm' && !serviceAccount) continue;
    // High priority gets through while the phone sleeps.
    const send = () => kind === 'fcm' ? sendFcm(token, 'HIGH', data) : sendWeb(token, notification);
    // Not awaited: a slow device must not hold up the reminder.
    sendToDevice(token, send, () => isUnread(id)).catch(err => console.error('A push failed:', err));
  }
}
