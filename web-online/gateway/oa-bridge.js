'use strict';

// Isolated OA transport. Credentials are supplied per operation and never stored.
function createOaBridge(origin, transport = fetch) {
  const base = new URL(origin);
  if (base.protocol !== 'https:' || base.origin !== origin || base.username || base.password) throw Error('invalid OA origin');
  function publicUrl(value, kind) {
    if (typeof value !== 'string' || !new RegExp('^/admin-api/bpm/oa/document/public/' + kind + '/[A-Za-z0-9_-]{16,160}$').test(value)) throw Error('invalid OA path');
    return new URL(value, base).href;
  }
  function headers(auth) {
    if (!auth || !/^[A-Za-z0-9_.-]+$/.test(auth.token) || !/^\d{1,20}$/.test(String(auth.tenant))) throw Error('invalid OA credentials');
    return { Authorization: 'Bearer ' + auth.token, 'tenant-id': String(auth.tenant) };
  }
  async function request(url, options) {
    const response = await transport(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(30000) });
    if (!response.ok) throw Error('OA request failed: ' + response.status);
    return response;
  }
  async function json(url, options) {
    const response = await request(url, options);
    const body = await response.json();
    if (body?.code !== 0) throw Error('OA request rejected');
    return body.data;
  }
  return {
    async download(auth, session) {
      const response = await request(publicUrl(session.downloadPath, 'download'), { headers: headers(auth) });
      const length = Number(response.headers.get('content-length') || 0);
      if (length > 100 * 1024 * 1024) throw Error('OA document too large');
      const data = Buffer.from(await response.arrayBuffer());
      if (!data.length || data.length > 100 * 1024 * 1024) throw Error('invalid OA document size');
      return data;
    },
    async save(auth, session, documentId, context, name, data) {
      if (session.mode !== 'EDIT' || Number(session.documentId) !== Number(documentId) || !Number.isSafeInteger(documentId) || documentId <= 0) throw Error('invalid OA session');
      if (!Buffer.isBuffer(data) || !data.length || data.length > 100 * 1024 * 1024 || !/^[^\\/\x00-\x1f]{1,180}\.docx$/i.test(name)) throw Error('invalid OA export');
      const form = new FormData();
      form.append('name', name); form.append('upfile', new Blob([data]), name);
      const saved = await json(publicUrl(session.savePath, 'save'), { method: 'POST', headers: headers(auth), body: form });
      if (Number(saved?.documentId) !== documentId || !saved?.versionId) throw Error('invalid OA save response');
      const query = new URLSearchParams({ id: String(documentId), ...context });
      const current = await json(new URL('/admin-api/bpm/oa/document/get?' + query, base).href, { headers: headers(auth) });
      if (String(current?.currentVersionId) !== String(saved.versionId)) throw Error('OA version not confirmed');
      return { versionId: saved.versionId };
    }
  };
}
module.exports = { createOaBridge };
