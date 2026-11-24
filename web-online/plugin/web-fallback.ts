export type EditorMode = 'view' | 'edit' | 'review'
export type EditorPhase = 'pre-ready' | 'web-startup' | 'web-editing' | 'web-save' | 'post-ready' | 'cancelled'
export type EditorFallbackError = Error & {
  phase: EditorPhase
  fallbackEligible: boolean
  nativeSessionClosed: boolean
  webSessionClosed: boolean
}
export type WebAuthorization = { bearer: string; tenantId?: string }
export type PreparedWebInput = { path: string; name: string; cleanup?: () => void | Promise<void> }
export type WebFallbackOptions = {
  webBaseUrl: string
  getWebAuthorization: () => Promise<WebAuthorization>
  native?: { editDocument: (address: string, mode: EditorMode, userName: string) => Promise<string> }
  prepareWebInput?: (address: string) => Promise<PreparedWebInput>
  openWebPage?: (handoffId: string) => Promise<void>
}
export type OpenDocumentOptions = {
  fileAddress?: string
  filePath?: string
  mode: EditorMode | 'readonly' | 'revision'
  userName?: string
  enableTrackChanges?: boolean
  sourceUri?: string
}

type Session = {
  id: string
  token: string
  editorUrl: string
  base: string
  nativeSessionClosed: boolean
  resolve: (path: string) => void
  reject: (error: EditorFallbackError) => void
  busy: boolean
  done: boolean
  completed: 'saved' | 'unchanged' | null
  checking: Promise<'editing' | 'pending' | 'saved' | 'unchanged'> | null
  downloaded?: { path: string; version: number; sha256: string }
}

let config: WebFallbackOptions | null = null
let active = false
const sessions = new Map<string, Session>()

function error(message: string, phase: EditorPhase, eligible: boolean, nativeClosed: boolean, webClosed: boolean): EditorFallbackError {
  return Object.assign(new Error(message), { phase, fallbackEligible: eligible, nativeSessionClosed: nativeClosed, webSessionClosed: webClosed })
}

function isSafeNativeFailure(value: any): boolean {
  return value?.phase === 'pre-ready' && value?.fallbackEligible === true && value?.nativeSessionClosed === true
}

// App JavaScript engines need not provide the browser URL global. These service
// URLs deliberately accept only ASCII DNS hosts and unambiguous absolute paths.
function httpsAddress(value: string): { origin: string; pathname: string; search: string; hash: string } {
  if (typeof value !== 'string' || /[\s\\\x00-\x1f\x7f]/.test(value)) throw new Error('Collabora Web 地址格式无效')
  const match = /^https:\/\/([A-Za-z0-9.-]+)(?::([0-9]{1,5}))?(\/[^?#]*)?(\?[^#]*)?(#.*)?$/.exec(value)
  if (!match || match[1].length > 253 || match[1].split('.').some(label => !/^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/.test(label))) throw new Error('Collabora Web 必须使用有效的 HTTPS 主机地址')
  const port = match[2] ? Number(match[2]) : 443
  const pathname = match[3] || '/'
  if (port < 1 || port > 65535 || /%|\/\//.test(pathname) || pathname.split('/').some(segment => segment === '.' || segment === '..')) throw new Error('Collabora Web 地址包含无效端口或路径')
  return { origin: 'https://' + match[1].toLowerCase() + (port === 443 ? '' : ':' + port), pathname, search: match[4] || '', hash: match[5] || '' }
}

function baseUrl(value: string): string {
  const url = httpsAddress(value)
  if (url.search || url.hash || url.pathname !== '/collabora/') throw new Error('Collabora Web 服务地址必须是 HTTPS /collabora/ 前缀')
  return url.origin + url.pathname
}

function gateway(base: string, suffix: string): string {
  return base + 'api/v1/' + suffix
}

function request<T>(url: string, method: string, bearer: string, data?: any, tenantId?: string): Promise<T> {
  return new Promise((resolve, reject) => uni.request({
    url, method: method as any, data,
    header: { Authorization: 'Bearer ' + bearer, ...(tenantId ? { 'tenant-id': tenantId } : {}), ...(data ? { 'Content-Type': 'application/json' } : {}) },
    success: response => {
      const status = Number(response.statusCode)
      if (status < 200 || status >= 300) {
        const body = typeof response.data === 'string' ? (() => { try { return JSON.parse(response.data) } catch (_) { return {} } })() : response.data || {}
        reject(Object.assign(new Error('Collabora Web 请求失败（HTTP ' + status + (typeof body.code === 'string' ? '，' + body.code : '') + '）'), { status, code: body.code, sessionCreated: body.sessionCreated }))
        return
      }
      try { resolve((!response.data ? undefined : typeof response.data === 'string' ? JSON.parse(response.data) : response.data) as T) }
      catch (cause) { reject(cause) }
    }, fail: reject
  }))
}

function upload(url: string, bearer: string, input: PreparedWebInput, tenantId?: string): Promise<{ importId: string }> {
  if (!/\.(doc|docx)$/i.test(input.name) || !/\.(doc|docx)$/i.test(input.path.split(/[?#]/, 1)[0])) return Promise.reject(new Error('导入文件须是带 .doc 或 .docx 后缀的本地副本'))
  return new Promise((resolve, reject) => uni.uploadFile({
    url, files: [{ name: 'file', uri: input.path }],
    header: { Authorization: 'Bearer ' + bearer, ...(tenantId ? { 'tenant-id': tenantId } : {}) },
    success: result => {
      const status = Number(result.statusCode)
      if (status < 200 || status >= 300) { reject(Object.assign(new Error('Collabora Web 导入失败（HTTP ' + status + '）'), { status })); return }
      try { const body = JSON.parse(result.data); if (typeof body.importId !== 'string') throw Error('缺少 importId'); resolve(body) } catch (cause) { reject(cause) }
    }, fail: reject
  }))
}

function download(url: string, bearer: string): Promise<string> {
  return new Promise((resolve, reject) => uni.downloadFile({
    url, header: { Authorization: 'Bearer ' + bearer },
    success: response => {
      if (response.statusCode !== 200 || !response.tempFilePath) { reject(new Error('Collabora Web 导出下载失败')); return }
      uni.saveFile({ tempFilePath: response.tempFilePath, success: saved => resolve(saved.savedFilePath), fail: reject })
    }, fail: reject
  }))
}

function defaultInput(address: string): Promise<PreparedWebInput> {
  if (/^https:\/\//i.test(address)) return new Promise((resolve, reject) => {
    let name = address.split(/[?#]/, 1)[0].split('/').pop() || ''
    try { name = decodeURIComponent(name) } catch (_) { reject(new Error('文档文件名编码无效')); return }
    if (!/\.(doc|docx)$/i.test(name)) { reject(new Error('文档文件名必须以 .doc 或 .docx 结尾')); return }
    const directory = (uni as any).env?.USER_DATA_PATH || '_doc'
    const target = directory.replace(/\/$/, '') + '/collabora-web-' + Date.now() + '-' + name
    uni.downloadFile({ url: address, filePath: target,
    success: response => {
      if (response.statusCode !== 200 || !response.tempFilePath) { reject(new Error('文档下载失败')); return }
      if (!/\.(doc|docx)$/i.test(response.tempFilePath)) { reject(new Error('下载文件丢失 Word 扩展名，请配置 prepareWebInput')); return }
      resolve({ path: response.tempFilePath, name })
    }, fail: reject
    })
  })
  if (/^file:\/\/\//i.test(address)) {
    try {
      const path = decodeURIComponent(address.substring(7))
      const name = path.split('/').pop() || ''
      if (/\.(doc|docx)$/i.test(name)) return Promise.resolve({ path, name })
    } catch (_) { return Promise.reject(new Error('本地 file URL 编码无效')) }
  }
  if (/^(\/|_doc\/|_downloads\/|_www\/)/i.test(address)) {
    const name = address.split(/[?#]/, 1)[0].split('/').pop() || ''
    if (/\.(doc|docx)$/i.test(name)) return Promise.resolve({ path: address, name })
  }
  return Promise.reject(new Error('当前地址无法直接导入 Web 编辑器，请由业务层提供 prepareWebInput'))
}

function settled(session: Session, path: string | null, failure?: EditorFallbackError): void {
  if (session.done) return
  session.done = true
  session.completed = failure ? null : path ? 'saved' : 'unchanged'
  sessions.delete(session.id)
  active = false
  if (failure) session.reject(failure)
  else session.resolve(path || '')
}

export function initialize(options: WebFallbackOptions): void {
  if (active) throw new Error('已有 Word 编辑会话正在进行')
  config = { ...options, webBaseUrl: baseUrl(options.webBaseUrl) }
}

export async function editDocument(address: string, mode: EditorMode, userName: string = ''): Promise<string> {
  if (active) throw error('已有 Word 编辑会话正在进行', 'pre-ready', false, false, true)
  if (!config) throw error('Collabora Web 尚未配置', 'web-startup', false, true, true)
  if (!['view', 'edit', 'review'].includes(mode)) throw error('无效的编辑模式', 'pre-ready', false, true, true)
  active = true
  const options = config
  let nativeClosed = true
  let webCreationAttempted = false
  try {
    if (options.native) {
      nativeClosed = false
      try { return await options.native.editDocument(address, mode, userName) }
      catch (cause) {
        if (!isSafeNativeFailure(cause)) throw error((cause as Error)?.message || '原生编辑会话失败', 'post-ready', false, false, true)
        nativeClosed = true
      }
    }
    let authorization: WebAuthorization
    try { authorization = await options.getWebAuthorization() }
    catch (cause) { throw error('Collabora Web 鉴权失败', 'web-startup', false, nativeClosed, true) }
    if (!authorization?.bearer || /\s/.test(authorization.bearer)) throw error('Collabora Web 凭证无效', 'web-startup', false, nativeClosed, true)
    let input: PreparedWebInput
    try { input = await (options.prepareWebInput || defaultInput)(address) }
    catch (cause: any) { throw error(cause?.message || '无法准备 Web 输入文件', 'web-startup', false, nativeClosed, true) }
    try {
      const imported = await upload(gateway(options.webBaseUrl, 'imports'), authorization.bearer, input, authorization.tenantId)
      webCreationAttempted = true
      let session: { sessionId: string; sessionToken: string; editorUrl: string }
      try { session = await request<{ sessionId: string; sessionToken: string; editorUrl: string }>(gateway(options.webBaseUrl, 'sessions'), 'POST', authorization.bearer, { importId: imported.importId, mode, userName }, authorization.tenantId) }
      catch (cause: any) {
        if (cause?.status === 501 && cause?.code === 'REVIEW_UNSUPPORTED' && cause?.sessionCreated === false) throw error('Collabora Web 修订模式尚不可用', 'web-startup', true, nativeClosed, true)
        throw cause
      }
      const editorAddress = session.editorUrl ? httpsAddress(session.editorUrl) : null
      if (!session.sessionId || !session.sessionToken || !editorAddress || editorAddress.origin !== httpsAddress(options.webBaseUrl).origin || editorAddress.pathname !== '/collabora/app/' || editorAddress.search) throw error('Collabora Web 会话响应无效', 'web-startup', false, nativeClosed, false)
      const handoffId = session.sessionId
      return await new Promise<string>((resolve, reject) => {
        const state: Session = { id: handoffId, token: session.sessionToken, editorUrl: session.editorUrl, base: options.webBaseUrl, nativeSessionClosed: nativeClosed, resolve, reject, busy: false, done: false, completed: null, checking: null }
        sessions.set(handoffId, state)
        const open = options.openWebPage || ((id: string) => new Promise<void>((ok, fail) => uni.navigateTo({ url: '/uni_modules/mac-collabora-editor/pages/web-editor?handoffId=' + encodeURIComponent(id), success: () => ok(), fail })))
        Promise.resolve().then(() => open(handoffId)).catch(() => { settled(state, null, error('Collabora Web 页面打开失败', 'web-startup', false, nativeClosed, false)) })
      })
    } finally { try { await input.cleanup?.() } catch (_) { /* 临时输入清理失败不能覆盖会话结果。 */ } }
  } catch (cause: any) {
    if (cause?.phase) throw cause
    const status = Number(cause?.status || 0)
    const authError = status === 401 || status === 403
    throw error(cause?.message || 'Collabora Web 启动失败', 'web-startup', !authError && !webCreationAttempted, nativeClosed, !webCreationAttempted)
  } finally { if (!sessions.size) active = false }
}

export function openDocument(options: OpenDocumentOptions): Promise<string> {
  if (options.sourceUri) return Promise.reject(error('Web 编辑不支持直接写回 sourceUri', 'web-startup', false, true, true))
  if (options.enableTrackChanges && (options.mode === 'view' || options.mode === 'readonly')) return Promise.reject(error('只读模式不能启用修订', 'web-startup', false, true, true))
  const mode = options.mode === 'readonly' ? 'view' : options.mode === 'revision' || options.enableTrackChanges ? 'review' : options.mode
  return editDocument(options.fileAddress || options.filePath || '', mode, options.userName || '')
}

export function getWebPageSession(handoffId: string): { editorUrl: string; sessionId: string } | null {
  const session = sessions.get(handoffId)
  return session && !session.done ? { editorUrl: session.editorUrl, sessionId: session.id } : null
}

export async function pollWebPage(handoffId: string): Promise<'editing' | 'pending' | 'saved' | 'unchanged'> {
  const session = sessions.get(handoffId)
  if (!session || session.done) throw new Error('编辑会话已结束')
  if (session.checking) return session.checking
  const checking = (async (): Promise<'editing' | 'pending' | 'saved' | 'unchanged'> => {
    const result = await request<{ state: string; export?: { version: number; sha256: string; downloadPath: string }; error?: { code: string } }>(gateway(session.base, 'sessions/' + session.id + '/result'), 'GET', session.token)
    if (session.done) return 'editing'
    if (result.state === 'unchanged') { settled(session, ''); return 'unchanged' }
    if (result.state === 'ready' && result.export) {
      const serviceOrigin = httpsAddress(session.base).origin
      const exportPath = result.export.downloadPath
      const exportUrl = httpsAddress(exportPath.startsWith('/') && !exportPath.startsWith('//') ? serviceOrigin + exportPath : exportPath)
      if (exportUrl.origin !== serviceOrigin || !exportUrl.pathname.startsWith('/collabora/api/v1/sessions/' + session.id + '/exports/') || exportUrl.search || exportUrl.hash) throw new Error('导出地址不属于当前 Collabora Web 会话')
      if (session.downloaded && (session.downloaded.version !== result.export.version || session.downloaded.sha256 !== result.export.sha256)) throw new Error('导出版本发生变化，已有副本保留在：' + session.downloaded.path)
      if (!session.downloaded) {
        const path = await download(exportUrl.origin + exportUrl.pathname, session.token)
        session.downloaded = { path, version: result.export.version, sha256: result.export.sha256 }
      }
      if (session.done) return 'editing'
      await request(gateway(session.base, 'sessions/' + session.id + '/ack'), 'POST', session.token, { version: result.export.version, sha256: result.export.sha256 })
      if (session.done) return 'editing'
      settled(session, session.downloaded.path)
      return 'saved'
    }
    if (result.state === 'failed') throw new Error('Collabora Web 保存确认失败' + (result.error?.code ? '（' + result.error.code + '）' : '') + '，编辑会话仍保留')
    return result.state === 'pending' ? 'pending' : 'editing'
  })()
  session.checking = checking
  try { return await checking } finally { if (session.checking === checking) session.checking = null }
}

export async function finishWebPage(handoffId: string): Promise<'saved' | 'unchanged'> {
  const session = sessions.get(handoffId)
  if (!session || session.done) throw new Error('编辑会话已结束')
  if (session.busy) throw new Error('正在确认保存，请稍候')
  session.busy = true
  try {
    // A previous save may already be ready while download/ack is still retrying.
    // Resume that result instead of asking the server to finalize it again.
    const current = await request<{ state: string }>(gateway(session.base, 'sessions/' + session.id + '/result'), 'GET', session.token)
    if (session.completed) return session.completed
    if (!['ready', 'unchanged', 'pending'].includes(current.state)) {
      const requestId = 'final_' + Date.now() + '_' + Math.random().toString(36).slice(2)
      await request(gateway(session.base, 'sessions/' + session.id + '/finalize'), 'POST', session.token, { requestId })
    }
    for (let i = 0; i < 30; i++) {
      if (session.completed) return session.completed
      const state = await pollWebPage(handoffId)
      if (state === 'unchanged') return 'unchanged'
      if (state === 'saved') return 'saved'
      await new Promise(resolve => setTimeout(resolve, 1000))
    }
    throw new Error('Collabora Web 保存确认超时，编辑会话仍保留')
  } finally { session.busy = false }
}

export function cancelWebPage(handoffId: string): void {
  const session = sessions.get(handoffId)
  if (session) settled(session, null, error('用户取消 Web 编辑' + (session.downloaded ? '；已下载的编辑副本保留在：' + session.downloaded.path : ''), 'cancelled', false, session.nativeSessionClosed, false))
}
