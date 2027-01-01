// Adapted from src/jobs/reminders.ts of Utility-Discord-Bot. It behaves the
// same, apart from where the message goes. Messages are encrypted, and sent as
// they are.
import { CronJob } from 'cron';
import { pool } from './db.ts';
import { emit } from './events.ts';
import { sendNotification } from './push.ts';
import { open } from './vault.ts';

export const MIN_REMINDER_INTERVAL = 5;

export type Reminder = {
  id: string,
  owner_id: number,
  /** Epoch time in seconds */
  time: number,
  end_time: number | null,
  max_occurrences: number | null,
  /** In seconds */
  interval: number | null,
  /** Encrypted by the device */
  message: string,
  /** Keeps the message off lock screens */
  sensitive: boolean,
  /** Notifies without a sound or a pop-up */
  silent: boolean,
  /** Epoch time in seconds. Missing in reminders from before version 1.1. */
  created?: number,
};

export const readReminder = ({ id, owner_id, data }: { id: string, owner_id: number, data: string }): Reminder =>
  // Older reminders have neither of the two flags.
  ({ id, owner_id, sensitive: false, silent: false, ...open(data) });

const timeouts: { [reminderId: string]: { job: CronJob, date: Date } } = {};

/** Epoch time in seconds */
export function getNextInvocation(id: string): number | null {
  const timeout = timeouts[id];
  return timeout ? Math.floor(timeout.date.getTime() / 1000) : null;
}

export function stopReminder(id: string): void {
  timeouts[id]?.job.stop();
  delete timeouts[id];
}

async function removeReminder({ id, owner_id }: Reminder): Promise<void> {
  stopReminder(id);
  await pool.query('DELETE FROM reminders_app.reminders WHERE id = $1', [id]);
  emit(owner_id, 'changed');
}

const logError = (err: unknown) => console.error('A reminder failed:', err);

async function handleReminder(reminder: Reminder, destroy: boolean) {
  await sendNotification(reminder.owner_id, reminder);
  if (destroy) {
    await removeReminder(reminder);
  }
}

/**
 * Returns a Date if the invocation is at some point in the future,
 * or null if it should be executed immediately.
 */
export function getNextInvocationDate(time: number, interval: number | null): Date | null {
  // Add a 1 second buffer so we don't schedule something in the past for edge cases.
  // The CronJob has problems where create a job at precisely the same time it's scheduled for,
  // then the job will break and never fire.
  // This 1 second buffer is tolerable since reminders cannot be scheduled more frequently than this.
  const buffer = 1000;

  const timeDiff = time * 1000 - Date.now();
  // Time is in the past and there is no interval, so execute immediately
  if (timeDiff < 0 && !interval) {
    return null;
  }
  // Time is in the past, but there is an interval, so add intervals until we reach some time in the future
  if (timeDiff < 0 && interval) {
    const numIntervals = Math.ceil(Math.abs(timeDiff / interval / 1000));
    return new Date(
      time * 1000 + numIntervals * interval * 1000 + buffer,
    );
  }
  // Initial time is in the future, so return that date
  return new Date(time * 1000 + buffer);
}

export function hasReminderExpired(reminder: Reminder): boolean {
  if (!reminder.interval) {
    // A reminder without an interval cannot expire (end_time and max_occurrences have no effect)
    return false;
  }
  // Use MIN_REMINDER_INTERVAL as a buffer since messages may be slightly delayed,
  // and since the interval length has that minimum,
  // we know that another reminder will not be invoked during the buffer
  const bufferTime = (MIN_REMINDER_INTERVAL / 2) * 1000;
  const endDate = reminder.end_time
    ? new Date(reminder.end_time * 1000)
    : reminder.max_occurrences
      ? new Date((reminder.time + reminder.interval * (reminder.max_occurrences - 1)) * 1000 + bufferTime)
      : null;
  const nextInvocationDate = getNextInvocationDate(reminder.time, reminder.interval);
  if (endDate == null) return false;
  if (nextInvocationDate == null) return true; // This can't actually happen
  return endDate < nextInvocationDate;
}

function schedule(id: string, date: Date, onTick: () => void) {
  timeouts[id] = {
    date,
    job: CronJob.from({ cronTime: date, start: true, unrefTimeout: true, onTick }),
  };
}

export function setReminder(reminder: Reminder): void {
  stopReminder(reminder.id);

  if (hasReminderExpired(reminder)) {
    removeReminder(reminder).catch(logError);
    return;
  }

  function handleFirst() {
    handleReminder(reminder, !reminder.interval).catch(logError);
    if (reminder.interval) {
      (function interval() {
        const nextIntervalInvocationDate = getNextInvocationDate(reminder.time, reminder.interval);
        if (hasReminderExpired(reminder) || !nextIntervalInvocationDate) {
          removeReminder(reminder).catch(logError);
        } else {
          schedule(reminder.id, nextIntervalInvocationDate, () => {
            handleReminder(reminder, false).catch(logError);
            interval();
          });
          emit(reminder.owner_id, 'changed');
        }
      }());
    }
  }

  const nextInvocationDate = getNextInvocationDate(reminder.time, reminder.interval);
  if (nextInvocationDate == null) {
    handleFirst();
  } else {
    schedule(reminder.id, nextInvocationDate, handleFirst);
  }
}

export async function loadReminders(): Promise<void> {
  const { rows } = await pool.query('SELECT * FROM reminders_app.reminders');
  rows.forEach(row => setReminder(readReminder(row)));
}
