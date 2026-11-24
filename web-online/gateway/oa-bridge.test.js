'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createOaBridge } = require('./oa-bridge');

test('OA bridge pins origin, rejects redirects and confirms saved version', async () => {
  const calls = [];
  const bridge = createOaBridge('https://oa.example', async (url, options) => {
    calls.push({ url, options });
    if (url.includes('/download/')) return new Response(Buffer.from('doc'));
    if (url.includes('/save/')) return Response.json({ code: 0, data: { documentId: 7, versionId: 8 } });
    return Response.json({ code: 0, data: { currentVersionId: 8 } });
  });
  const auth = { token: 'token', tenant: '1' }, session = { mode: 'EDIT', documentId: 7, downloadPath: '/admin-api/bpm/oa/document/public/download/abcdefghijklmnop', savePath: '/admin-api/bpm/oa/document/public/save/abcdefghijklmnop' };
  assert.equal((await bridge.download(auth, session)).toString(), 'doc');
  assert.deepEqual(await bridge.save(auth, session, 7, { formField: 'body' }, 'body.docx', Buffer.from('doc')), { versionId: 8 });
  assert.ok(calls.every(c => c.url.startsWith('https://oa.example/') && c.options.redirect === 'error'));
  await assert.rejects(() => bridge.download(auth, { downloadPath: 'https://evil.example/file' }), /invalid OA path/);
  await assert.rejects(() => bridge.save(auth, { ...session, mode: 'VIEW' }, 7, {}, 'body.docx', Buffer.from('doc')), /invalid OA session/);
});

test('version mismatch is reported and caller retains export', async () => {
  const bridge = createOaBridge('https://oa.example', async url => Response.json({ code: 0, data: url.includes('/save/') ? { documentId: 7, versionId: 8 } : { currentVersionId: 9 } }));
  const data = Buffer.from('retained');
  await assert.rejects(() => bridge.save({ token: 't', tenant: '1' }, { mode: 'EDIT', documentId: 7, savePath: '/admin-api/bpm/oa/document/public/save/abcdefghijklmnop' }, 7, {}, 'body.docx', data), /not confirmed/);
  assert.equal(data.toString(), 'retained');
});
