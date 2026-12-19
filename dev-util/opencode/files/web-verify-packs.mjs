const fs = require('node:fs'), p = require('node:path');
const [stagedDir, indexPath, builtinsPath, mode, sidecarPath, wasmSha256, outDir] = process.argv.slice(2);
const MAX_PACK_BYTES = 4 * 1024 * 1024;
const MAX_PACK_MODULES = 1024;
const FNV_OFFSET = 0xcbf29ce484222325n;
const FNV_PRIME = 0x0100000001b3n;
const MASK64 = 0xffffffffffffffffn;
const ID_RE = /^[a-z][a-z0-9-]{0,63}$/;
const fail = (msg) => { console.error('web plugin packs verify failed: ' + msg); process.exit(1); };
const fnv64 = (buf) => {
  let h = FNV_OFFSET;
  for (let i = 0; i < buf.length; i++) h = ((h ^ BigInt(buf[i])) * FNV_PRIME) & MASK64;
  return h.toString(16).padStart(16, '0');
};
const index = JSON.parse(fs.readFileSync(indexPath, 'utf8'));
if (!Array.isArray(index) || index.length === 0) fail('index.json must be a non-empty array');
const builtins = fs.readFileSync(builtinsPath, 'utf8');
const blockMatch = builtins.match(/pub static PSBC_PACKS:\s*&\[\(&str,\s*&str\)\]\s*=\s*&\[([\s\S]*?)\r?\n\];/);
if (!blockMatch) fail('PSBC_PACKS not found in ' + builtinsPath);
const embedded = new Map();
for (const m of blockMatch[1].matchAll(/\("([^"]+)",\s*"([0-9a-f]{16})"\)/g)) {
  if (embedded.has(m[1])) fail('duplicate PSBC_PACKS entry: ' + m[1]);
  embedded.set(m[1], m[2]);
}
const expectedFiles = new Set();
const seenIds = new Set();
const verified = new Map();
for (const entry of index) {
  if (!entry || typeof entry.id !== 'string' || typeof entry.file !== 'string' || typeof entry.hash !== 'string') {
    fail('malformed index.json entry');
  }
  if (!ID_RE.test(entry.id)) fail('invalid plugin id: ' + entry.id);
  if (!/^[0-9a-f]{16}$/.test(entry.hash)) fail('invalid hash for ' + entry.id + ': ' + entry.hash);
  if (entry.file !== `${entry.id}.psbcpack`) {
    fail('invalid file name for ' + entry.id + ': expected ' + entry.id + '.psbcpack, got ' + entry.file);
  }
  if (seenIds.has(entry.id)) fail('duplicate index.json id: ' + entry.id);
  seenIds.add(entry.id);
  if (expectedFiles.has(entry.file)) fail('duplicate index.json file: ' + entry.file);
  if (embedded.get(entry.id) !== entry.hash) {
    fail('index.json hash mismatch vs PSBC_PACKS for ' + entry.id + ' (index=' + entry.hash + ', psbc_packs=' + embedded.get(entry.id) + ')');
  }
  expectedFiles.add(entry.file);
  const full = p.join(stagedDir, entry.file);
  if (!fs.existsSync(full)) fail('missing staged pack: ' + entry.file);
  const buf = fs.readFileSync(full);
  if (buf.length < 12 || buf.length > MAX_PACK_BYTES) fail(entry.file + ' size out of bounds: ' + buf.length);
  if (buf.subarray(0, 4).toString('ascii') !== 'PSBP') fail(entry.file + ' bad magic');
  const version = buf.readUInt32LE(4);
  if (version !== 1) fail(entry.file + ' unsupported version ' + version);
  const count = buf.readUInt32LE(8);
  if (count > MAX_PACK_MODULES) fail(entry.file + ' module count exceeds ' + MAX_PACK_MODULES + ': ' + count);
  let pos = 12;
  for (let i = 0; i < count; i++) {
    if (pos + 4 > buf.length) fail(entry.file + ' truncated path_len');
    const plen = buf.readUInt32LE(pos); pos += 4;
    if (pos + plen > buf.length) fail(entry.file + ' truncated path');
    pos += plen;
    if (pos + 4 > buf.length) fail(entry.file + ' truncated psbc_len');
    const blen = buf.readUInt32LE(pos); pos += 4;
    if (pos + blen > buf.length) fail(entry.file + ' truncated psbc');
    pos += blen;
  }
  if (pos !== buf.length) fail(entry.file + ' has trailing bytes');
  const actual = fnv64(buf);
  if (actual !== entry.hash) fail(entry.file + ' FNV-1a mismatch (expected=' + entry.hash + ', actual=' + actual + ')');
  verified.set(entry.id, actual);
}
if (embedded.size !== seenIds.size) {
  fail('PSBC_PACKS count (' + embedded.size + ') != index.json count (' + seenIds.size + ')');
}
const actualFiles = fs.readdirSync(stagedDir).sort();
for (const f of actualFiles) {
  if (!expectedFiles.has(f)) fail('unexpected extra file in staged plugins/: ' + f);
}
if (actualFiles.length !== expectedFiles.size) fail('staged file count mismatch');
const packsObj = {};
for (const id of [...verified.keys()].sort()) packsObj[id] = verified.get(id);
if (mode === 'check') {
  if (!fs.existsSync(sidecarPath)) fail('missing build sidecar: ' + sidecarPath);
  const sidecar = JSON.parse(fs.readFileSync(sidecarPath, 'utf8'));
  if (!sidecar || sidecar.wasm_sha256 !== wasmSha256) {
    fail('sidecar wasm_sha256 mismatch (rebuild without -SkipCargo)');
  }
  const pinned = sidecar.packs;
  if (!pinned || typeof pinned !== 'object' || Array.isArray(pinned)) {
    fail('sidecar missing pinned packs map (rebuild without -SkipCargo)');
  }
  const pinnedKeys = Object.keys(pinned).sort();
  const actualKeys = Object.keys(packsObj);
  if (pinnedKeys.length !== actualKeys.length || pinnedKeys.some((k, i) => k !== actualKeys[i])) {
    fail('OUT_DIR plugin pack set drifted from -SkipCargo sidecar (rebuild without -SkipCargo)');
  }
  for (const id of actualKeys) {
    if (pinned[id] !== packsObj[id]) {
      fail('OUT_DIR pack ' + id + ' hash drifted from -SkipCargo sidecar (pinned=' + pinned[id] + ', actual=' + packsObj[id] + '; rebuild without -SkipCargo)');
    }
  }
} else if (mode === 'write') {
  const payload = JSON.stringify({ wasm_sha256: wasmSha256, out_dir: outDir, packs: packsObj }) + '\n';
  const tmp = sidecarPath + '.' + process.pid + '.tmp';
  fs.writeFileSync(tmp, payload, 'utf8');
  fs.renameSync(tmp, sidecarPath);
} else {
  fail('unknown verify mode: ' + mode);
}
console.log('web plugin packs: verified ' + actualFiles.length + ' files against index.json, PSBC_PACKS, and sidecar');
