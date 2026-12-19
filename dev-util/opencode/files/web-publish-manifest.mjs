const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
const [srcManifest, nextDir] = process.argv.slice(2);
const manifest = JSON.parse(fs.readFileSync(srcManifest, 'utf8'));
const sha256 = (buf) => crypto.createHash('sha256').update(buf).digest('hex');
if (manifest.main && typeof manifest.main === 'object') {
  manifest.main.file = 'app_bg.wasm';
  const mainBytes = fs.readFileSync(path.join(nextDir, 'app_bg.wasm'));
  manifest.main.raw_bytes = mainBytes.length;
  manifest.main.sha256 = sha256(mainBytes);
}
const refresh = (entry) => {
  if (!entry || typeof entry !== 'object' || typeof entry.file !== 'string') return;
  const data = fs.readFileSync(path.join(nextDir, entry.file));
  entry.raw_bytes = data.length;
  entry.sha256 = sha256(data);
};
refresh(manifest.shared);
for (const chunk of manifest.chunks ?? []) refresh(chunk);
fs.writeFileSync(path.join(nextDir, 'split-manifest.json'), JSON.stringify(manifest, null, 2) + '\n', 'utf8');
