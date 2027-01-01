import type { Request, Response } from 'express';
import { pool } from './db.ts';
import { open } from './vault.ts';

/** The message is encrypted; devices decrypt it. */
export type Notification = {
  id: number, time: number, message: string, sensitive: boolean, silent: boolean, state: 'new' | 'unread' | 'read',
};

export const readNotification = (
  { id, data, state }: Pick<Notification, 'id' | 'state'> & { data: string },
): Notification => 
  ({ id, sensitive: false, silent: false, ...open(data), state });

// Everything that is connected right now, with the events that have to wait
// until the missed ones were sent.
type Client = { ownerId: number, sessionId: number, res: Response, waiting: string[] | null };
const clients = new Set<Client>();

const format = (event: string, data: unknown) => `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;

export function emit(ownerId: number, event: 'changed' | 'fired', data: unknown = {}): void {
  for (const client of clients) {
    if (client.ownerId !== ownerId) continue;
    if (client.waiting) client.waiting.push(format(event, data));
    else client.res.write(format(event, data));
  }
}

export function disconnect(sessionId: number): void {
  for (const client of clients) if (client.sessionId === sessionId) client.res.end();
}

/**
 * GET /api/events?after=12: a stream of server-sent events, which starts with the
 * notifications that came after the given one.
 */
export async function streamEvents(req: Request, res: Response): Promise<void> {
  const { user_id: ownerId, id: sessionId } = res.locals.session;
  const client: Client = { ownerId, sessionId, res, waiting: [] };
  clients.add(client);
  // Shows both ends that the connection is still alive.
  const ping = setInterval(() => res.write(': ping\n\n'), 20_000);
  res.on('close', () => {
    clearInterval(ping);
    clients.delete(client);
  });
  res.writeHead(200, {
    'Content-Type': 'text/event-stream',
    'Cache-Control': 'no-store',
    'X-Accel-Buffering': 'no',
  });

  const after = Number(req.query.after);
  const { rows: [{ last }] } = await pool.query(
    'SELECT coalesce(max(id), 0) AS last FROM reminders_app.notifications WHERE owner_id = $1', [ownerId]);
  const { rows: missed } = Number.isSafeInteger(after) && after >= 0
    ? await pool.query(
      `SELECT id, data, state FROM reminders_app.notifications
       WHERE owner_id = $1 AND id > $2 AND id <= $3 ORDER BY id`, [ownerId, after, last])
    : { rows: [] };
  res.write(format('hello', { last }));
  for (const row of missed) res.write(format('fired', readNotification(row)));
  for (const event of client.waiting!) res.write(event);
  client.waiting = null;
}
