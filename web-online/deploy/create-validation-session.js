'use strict';
// Run only on the server with its isolated validation environment loaded.
// Output holds a temporary bearer; keep outside Git and never print it.
const fs = require('node:fs');
const { sign, random } = require('../current/gateway/auth');
async function main() {
  const [file, output, mode = 'edit'] = process.argv.slice(2);
  if (!file || !output || fs.existsSync(output)) throw Error('new output path required');
  if (process.env.OFFICE_AUTH_MODE !== 'jwt') throw Error('isolated JWT mode required');
  const token = sign({ iss: process.env.OFFICE_JWT_ISSUER, aud: 'collabora-web', sub: 'isolated-acceptance', tenantId: 'isolated', jti: random(), scope: 'office:edit', exp: Math.floor(Date.now() / 1000) + 300 }, process.env.OFFICE_ACTIVE_KEY, process.env.OFFICE_ACTIVE_KID);
  const base = process.env.OFFICE_PUBLIC_ORIGIN + '/collabora/api/v1/';
  const headers = { Authorization: 'Bearer ' + token };
  const form = new FormData();
  form.append('file', new Blob([fs.readFileSync(file)]), 'isolated-acceptance.docx');
  const imported = await fetch(base + 'imports', { method: 'POST', headers, body: form });
  if (imported.status !== 201) throw Error('import HTTP ' + imported.status);
  const input = await imported.json();
  const created = await fetch(base + 'sessions', { method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' }, body: JSON.stringify({ importId: input.importId, mode, userName: 'Web验收作者' }) });
  if (created.status !== 201) throw Error('session HTTP ' + created.status);
  fs.writeFileSync(output, JSON.stringify(await created.json()), { mode: 0o600, flag: 'wx' });
  console.log('Isolated session created; credentials saved privately.');
}
main().catch(error => { console.error(error.message); process.exitCode = 1; });
