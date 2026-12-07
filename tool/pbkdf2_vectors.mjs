// The PBKDF2-HMAC-SHA256 vectors backup format v2 is checked against
// (test/contracts/pbkdf2_vectors.json), made by a third implementation:
// Node.js's crypto.pbkdf2Sync (OpenSSL), with the password normalized by
// JavaScript's own String.normalize('NFC'). Neither the Dart nor the Kotlin
// code under test makes these bytes. Both test suites read the file.
//
//   node tool/pbkdf2_vectors.mjs > test/contracts/pbkdf2_vectors.json
//
// RFC 7914 §11's two PBKDF2-HMAC-SHA256 vectors (c = 1 and c = 80,000,
// 4-byte salts) check the bare function, outside version 2's bounds; the
// others sit at the bounds a version 2 file may use.
import { pbkdf2Sync } from 'node:crypto';

const hex = (bytes) => Buffer.from(bytes).toString('hex');
const range = (n) => Buffer.from(Array.from({ length: n }, (_, i) => i));

const vectors = [
  { name: 'RFC 7914 §11, c = 1', text: 'passwd', salt: Buffer.from('salt'), c: 1 },
  { name: 'RFC 7914 §11, c = 80,000', text: 'Password', salt: Buffer.from('NaCl'), c: 80000 },
  {
    name: 'the rounds version 2 writes, the shortest salt',
    text: 'correct horse battery staple',
    salt: Buffer.from('piggybow-salt-16'),
    c: 600000,
  },
  {
    // Given in NFD ("e" + U+0301, "a" + U+0303): NFC makes "é" and "ã".
    name: 'a non-ASCII password, given in NFD',
    text: 'café com pão, \u{1F437} poupa',
    salt: range(16),
    c: 600000,
  },
  {
    name: 'the most rounds a file may ask for, the longest salt',
    text: 'Longer is safer: a few words work well.',
    salt: range(64),
    c: 2000000,
  },
  // HMAC's key: a password up to SHA-256's block (64 bytes) is the key as
  // it is; a longer one is hashed first. Both sides of that line, and the
  // longest a version 2 password may be. Few rounds: the key is the point.
  ...[64, 65, 4096].map((n) => ({
    name: `a ${n.toLocaleString('en-US')}-byte password`,
    text: Array.from({ length: n }, (_, i) => 'piggybow'[i % 8]).join(''),
    salt: range(64),
    c: 1000,
  })),
];

const out = {
  about:
    'PBKDF2-HMAC-SHA256, 32-byte keys (backup format v2). Made by tool/pbkdf2_vectors.mjs with ' +
    'Node.js crypto.pbkdf2Sync (OpenSSL), a third implementation; checked by ' +
    'test/backup/backup_pbkdf2_test.dart and android/app/src/test/.../Pbkdf2Test.kt.',
  vectors: vectors.map(({ name, text, salt, c }) => {
    const password = Buffer.from(text.normalize('NFC'), 'utf8');
    return {
      name,
      password_text: text,
      password_nfc_utf8_hex: hex(password),
      salt_hex: hex(salt),
      iterations: c,
      key_hex: hex(pbkdf2Sync(password, salt, c, 32, 'sha256')),
    };
  }),
};
process.stdout.write(JSON.stringify(out, null, 2) + '\n');
