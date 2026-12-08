// test/contracts/aes_gcm_vectors.json: AES-256-GCM known answers for backup
// format v2's cipher (12-byte nonce, 16-byte tag, the header as associated
// data), made by a third implementation (Node.js, OpenSSL), so Dart's and
// the iPhone's own AES-GCM are each checked against bytes neither made.
// The first four are the GCM specification's published AES-256 test cases
// 13 to 16, checked here against OpenSSL; the rest are Node-made: fixed
// inputs of lengths around the block size, and one with a v2 header as its
// associated data.
//
//   node tool/aes_gcm_vectors.mjs > test/contracts/aes_gcm_vectors.json
import { createCipheriv, createHash } from 'node:crypto';

const hex = (b) => Buffer.from(b).toString('hex');
// Fixed, reproducible bytes: SHA-256 of a label, stretched as needed.
const bytes = (label, n) => {
  const out = [];
  for (let i = 0; out.length < n; i++) out.push(...createHash('sha256').update(`${label}/${i}`).digest());
  return Buffer.from(out.slice(0, n));
};

function seal(name, key, nonce, aad, plain) {
  const c = createCipheriv('aes-256-gcm', key, nonce);
  c.setAAD(aad);
  const ct = Buffer.concat([c.update(plain), c.final()]);
  return {
    name,
    key_hex: hex(key),
    nonce_hex: hex(nonce),
    aad_hex: hex(aad),
    plaintext_hex: hex(plain),
    ciphertext_hex: hex(ct),
    tag_hex: hex(c.getAuthTag()),
  };
}

const vectors = [];

// Published: the GCM specification's AES-256 test cases 13 to 16 (96-bit
// IV; 16 with associated data), copied as published, each checked here
// against OpenSSL before it's written. Source: D. McGrew and J. Viega, "The
// Galois/Counter Mode of Operation (GCM)", 2005, Appendix B.
const K0 = '00'.repeat(32);
const K1 = 'feffe9928665731c6d6a8f9467308308'.repeat(2);
const P =
  'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72' +
  '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255';
const C15 =
  '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa' +
  '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad';
for (const [n, key, iv, aad, plain, ct, tag] of [
  [13, K0, '00'.repeat(12), '', '', '', '530f8afbc74536b9a963b4f1c4cb738b'],
  [14, K0, '00'.repeat(12), '', '00'.repeat(16), 'cea7403d4d606b6e074ec5d3baf39d18', 'd0d1c8a799996bf0265b98b5d48ab919'],
  [15, K1, 'cafebabefacedbaddecaf888', '', P, C15, 'b094dac5d93471bdec1a502270e3cc6c'],
  [16, K1, 'cafebabefacedbaddecaf888', 'feedfacedeadbeeffeedfacedeadbeefabaddad2', P.slice(0, 120), C15.slice(0, 120), '76fc6ece0f4e1768cddf8853bb2d551b'],
]) {
  const v = seal(`gcm-spec test case ${n} (published)`, ...[key, iv, aad, plain].map((h) => Buffer.from(h, 'hex')));
  if (v.ciphertext_hex !== ct || v.tag_hex !== tag) throw new Error(`test case ${n}: OpenSSL differs from the published bytes`);
  vectors.push(v);
}

for (const n of [0, 1, 15, 16, 17, 1000]) {
  vectors.push(
    seal(`fixed, ${n} bytes`, bytes(`key ${n}`, 32), bytes(`nonce ${n}`, 12), bytes(`aad ${n}`, 20), bytes(`plain ${n}`, n)),
  );
}

const header = JSON.stringify({
  format: 'piggybow-backup',
  version: 2,
  kdf: { name: 'pbkdf2-hmac-sha256', iterations: 600000, salt: bytes('salt', 16).toString('base64') },
  cipher: { name: 'aes-256-gcm', nonce: bytes('nonce hdr', 12).toString('base64') },
});
vectors.push(
  seal('a v2 header as the associated data', bytes('key hdr', 32), bytes('nonce hdr', 12), Buffer.from(header, 'utf8'), bytes('plain hdr', 333)),
);

process.stdout.write(
  `${JSON.stringify({ about: `AES-256-GCM, 12-byte nonce, 16-byte tag (backup format v2). Made by tool/aes_gcm_vectors.mjs with Node.js ${process.version} crypto (OpenSSL), a third implementation; the first four are the GCM specification's published test cases 13 to 16 (McGrew and Viega, 2005, Appendix B).`, vectors }, null, 2)}\n`,
);
