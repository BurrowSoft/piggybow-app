// Backup format v2, a third implementation (Node.js / OpenSSL), for the
// tester's interop row. Nothing here is the app's code.
//
//   node backup_v2_node.mjs open   <in.piggybow>
//   node backup_v2_node.mjs reseal <in.piggybow> <out.piggybow>
//
// Passwords come from the environment: BACKUP_PASSWORD opens <in>;
// BACKUP_PASSWORD_OUT (default: the same) seals <out>. Test passwords only.
//
// open:   checks the header (version 2, pbkdf2-hmac-sha256, rounds, salt,
//         nonce), derives the key, opens AES-256-GCM with the header as AAD,
//         gunzips, and prints the schema and a count per part: no content.
// reseal: the same, then seals the same JSON again with a fresh salt and
//         nonce (and BACKUP_PASSWORD_OUT), 600,000 rounds, in the app's
//         byte layout: the header's JSON, then ,"payload":"<base64>"}.
import { createCipheriv, createDecipheriv, pbkdf2Sync, randomBytes } from 'node:crypto';
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { gunzipSync, gzipSync } from 'node:zlib';

const [cmd, inPath, outPath] = process.argv.slice(2);
if (!['open', 'reseal'].includes(cmd) || !inPath || (cmd === 'reseal' && !outPath)) {
  console.error('usage: node backup_v2_node.mjs open <in> | reseal <in> <out>');
  process.exit(2);
}
const pwIn = process.env.BACKUP_PASSWORD;
if (!pwIn) throw new Error('BACKUP_PASSWORD is not set');
const pwOut = process.env.BACKUP_PASSWORD_OUT || pwIn;

const ROUNDS = 600000;
const b64 = (s) => {
  const b = Buffer.from(s, 'base64');
  if (b.toString('base64') !== s) throw new Error('not standard padded base64');
  return b;
};
const pwBytes = (p) => Buffer.from(p.normalize('NFC'), 'utf8');
const headerOf = (rounds, salt, nonce) => ({
  format: 'piggybow-backup',
  version: 2,
  kdf: { name: 'pbkdf2-hmac-sha256', iterations: rounds, salt: salt.toString('base64') },
  cipher: { name: 'aes-256-gcm', nonce: nonce.toString('base64') },
});

// Open.
const file = JSON.parse(readFileSync(inPath, 'utf8'));
const keys = (o) => Object.keys(o).sort().join(',');
if (keys(file) !== 'cipher,format,kdf,payload,version') throw new Error(`top keys: ${keys(file)}`);
if (file.format !== 'piggybow-backup' || file.version !== 2) throw new Error(`not v2: version ${file.version}`);
if (keys(file.kdf) !== 'iterations,name,salt' || file.kdf.name !== 'pbkdf2-hmac-sha256') throw new Error('kdf');
if (keys(file.cipher) !== 'name,nonce' || file.cipher.name !== 'aes-256-gcm') throw new Error('cipher');
const rounds = file.kdf.iterations;
if (!Number.isInteger(rounds) || rounds < 600000 || rounds > 2000000) throw new Error(`rounds ${rounds}`);
const salt = b64(file.kdf.salt);
const nonce = b64(file.cipher.nonce);
if (salt.length < 16 || salt.length > 64 || nonce.length !== 12) throw new Error('salt or nonce length');
const box = b64(file.payload);
if (box.length < 16) throw new Error('payload too short');
const aad = Buffer.from(JSON.stringify(headerOf(rounds, salt, nonce)), 'utf8');
const key = pbkdf2Sync(pwBytes(pwIn), salt, rounds, 32, 'sha256');
const d = createDecipheriv('aes-256-gcm', key, nonce);
d.setAAD(aad);
d.setAuthTag(box.subarray(box.length - 16));
const plain = Buffer.concat([d.update(box.subarray(0, box.length - 16)), d.final()]);
const data = JSON.parse(gunzipSync(plain).toString('utf8'));

const j = data.journal ?? {};
const count = (v) => (Array.isArray(v) ? v.length : v && typeof v === 'object' ? Object.keys(v).length : 0);
console.log(`opened ${inPath}: version 2, ${rounds} rounds, salt ${salt.length} B, schema ${data.schema}`);
console.log(
  `parts: ${['entries', 'goals', 'categories', 'repeats', 'wants', 'photos']
    .map((k) => `${k} ${count(j[k])}`)
    .join(', ')}`,
);

if (cmd === 'reseal') {
  if (existsSync(outPath)) throw new Error(`${outPath} exists: give a new name`);
  const salt2 = randomBytes(16);
  const nonce2 = randomBytes(12);
  const header = headerOf(ROUNDS, salt2, nonce2);
  const key2 = pbkdf2Sync(pwBytes(pwOut), salt2, ROUNDS, 32, 'sha256');
  const c = createCipheriv('aes-256-gcm', key2, nonce2);
  c.setAAD(Buffer.from(JSON.stringify(header), 'utf8'));
  const ct = Buffer.concat([c.update(gzipSync(Buffer.from(JSON.stringify(data), 'utf8'))), c.final()]);
  const head = JSON.stringify(header);
  const payload = Buffer.concat([ct, c.getAuthTag()]).toString('base64');
  writeFileSync(outPath, `${head.slice(0, -1)},"payload":"${payload}"}`);
  console.log(`sealed ${outPath}: version 2, ${ROUNDS} rounds, a new salt and nonce`);
}
