'use strict';
const fs = require('node:fs');
const crypto = require('node:crypto');
async function main() {
  const [input, output] = process.argv.slice(2);
  const session = JSON.parse(fs.readFileSync(input));
  const root = new URL(session.editorUrl).origin;
  const api = root + '/collabora/api/v1/sessions/' + session.sessionId;
  const headers = { Authorization: 'Bearer ' + session.sessionToken };
  const r = await fetch(api + '/result', { headers });
  if (!r.ok) throw Error('result HTTP ' + r.status);
  const result = await r.json();
  if (result.state === 'unchanged') { console.log('unchanged'); return; }
  if (result.state !== 'ready' || !result.export) throw Error('not ready: ' + result.state);
  const url = new URL(result.export.downloadPath, root);
  if (url.origin !== root) throw Error('export origin mismatch');
  const file = await fetch(url, { headers });
  if (!file.ok) throw Error('download HTTP ' + file.status);
  const bytes = Buffer.from(await file.arrayBuffer());
  const digest = crypto.createHash('sha256').update(bytes).digest('hex');
  if (digest !== result.export.sha256 || bytes.length !== result.export.size) throw Error('export integrity mismatch');
  fs.writeFileSync(output, bytes, { flag: 'wx', mode: 0o600 });
  const ack = await fetch(api + '/ack', { method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' }, body: JSON.stringify({ version: result.export.version, sha256: digest }) });
  console.log(JSON.stringify({ state: result.state, version: result.export.version, bytes: bytes.length, sha256: digest, ackStatus: ack.status }));
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
