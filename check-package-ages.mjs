// Fails if any locked package version is newer than 14 days.
// Run from the project folder: node check-package-ages.mjs
import { existsSync, readFileSync } from 'node:fs';

const limit = Date.now() - 14 * 24 * 60 * 60 * 1000;
const found = [];

const lock = JSON.parse(readFileSync('server/package-lock.json', 'utf8'));
for (const [path, { version, name }] of Object.entries(lock.packages)) {
  if (!path) continue;
  found.push({ kind: 'npm', name: name ?? path.split('node_modules/').pop(), version });
}
if (existsSync('client/pubspec.lock')) {
  const text = readFileSync('client/pubspec.lock', 'utf8').replaceAll('\r', '');
  for (const block of text.split(/\n(?=  \w+:\n)/)) {
    if (!block.includes('source: hosted')) continue;
    found.push({
      kind: 'pub',
      name: block.match(/^ {2}(\w+):/m)[1],
      version: block.match(/version: "(.+)"/)[1],
    });
  }
}

const get = async url => {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`${url}: ${res.status}`);
  return res.json();
};
let bad = 0;
async function check({ kind, name, version }) {
  const date = kind === 'npm'
    ? (await get(`https://registry.npmjs.org/${name.replace('/', '%2F')}`)).time[version]
    : (await get(`https://pub.dev/api/packages/${name}/versions/${version}`)).published;
  if (!(new Date(date) < limit)) {
    bad++;
    console.log(`Too new: ${kind} ${name} ${version}, published ${date}`);
  }
}
const queue = [...found];
await Promise.all(Array.from({ length: 8 }, async () => {
  while (queue.length) await check(queue.pop());
}));
console.log(`${found.length} packages checked, ${bad} too new.`);
process.exitCode = bad ? 1 : 0;
