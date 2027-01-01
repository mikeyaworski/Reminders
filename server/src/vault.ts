// Encrypts what the server has to read itself, such as the times of reminders,
// so that the database alone reveals nothing. DATA_KEY is only in the server's .env.
// Messages were already encrypted by the devices, and stay unreadable here.
import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';

const key = Buffer.from(process.env.DATA_KEY ?? '', 'base64');
if (key.length !== 32) {
  console.error('Set DATA_KEY in .env to 32 random bytes as Base64; see docs/3-raspberry-pi.md.');
  process.exit(1);
}

export function seal(data: unknown): string {
  const nonce = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', key, nonce);
  return Buffer.concat([nonce, cipher.update(JSON.stringify(data)), cipher.final(), cipher.getAuthTag()])
    .toString('base64');
}

/** Throws if the key is wrong or the data was changed. */
export function open(sealed: string): any {
  const all = Buffer.from(sealed, 'base64');
  const decipher = createDecipheriv('aes-256-gcm', key, all.subarray(0, 12), { authTagLength: 16 });
  decipher.setAuthTag(all.subarray(-16));
  return JSON.parse(Buffer.concat([decipher.update(all.subarray(12, -16)), decipher.final()]).toString());
}
