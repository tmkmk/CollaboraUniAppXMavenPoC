'use strict';
(async () => {
 const status = document.getElementById('status');
 const frame = document.getElementById('editor');
 const saveButton = document.getElementById('save');
 const fragment = location.hash.slice(1);
 history.replaceState(null, '', location.pathname);
 const parts = fragment.split('.');
 if (parts.length !== 2) throw Error('启动凭据无效');
 const sessionId = decodeURIComponent(parts[0]);
 let current = null, loaded = false, reviewConfigured = false, tracking = false, userModified = false;
 let stopped = false, reviewStarting = false;
 setFrozen(true);
 saveButton.disabled = true;
 function setFrozen(value) {
  frame.inert = value;
  // Chromium 87 ignores inert. Block pointer and keyboard entry as well.
  frame.style.pointerEvents = value ? 'none' : '';
  frame.tabIndex = value ? -1 : 0;
  if (value && document.activeElement === frame) saveButton.focus();
 }
 const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
 async function fitPageWidth() {
  try {
   let previous = '', stable = 0;
   for (let i = 0; i < 40; i++) {
    const win = frame.contentWindow;
    const size = frame.clientWidth + 'x' + frame.clientHeight;
    stable = size === previous && frame.clientWidth > 0 && frame.clientHeight > 0 ? stable + 1 : 0;
    previous = size;
    if (stable >= 3 && typeof win.app?.dispatcher?.dispatch === 'function' && win.app?.map?._docLayer && win.app?.activeDocument?.fileSize?.x > 0) {
     win.app.dispatcher.dispatch('fitwidthzoom');
     return;
    }
    await delay(100);
   }
   console.warn('Page width fitting unavailable');
  } catch (error) { console.warn('Page width fitting failed', error); }
 }
 async function api(route, body) {
  const response = await fetch('/collabora/app/' + route, {
   method: body === undefined ? 'GET' : 'POST', credentials: 'same-origin',
   headers: body === undefined ? {} : {'Content-Type': 'application/json'},
   body: body === undefined ? undefined : JSON.stringify(body)
  });
  if (!response.ok) throw Error('编辑会话请求失败（' + response.status + '）');
  return response.json();
 }
 function notify(action) {
  if (window.uni?.webView && typeof window.uni.webView.postMessage === 'function') {
   window.uni.webView.postMessage({data: {type: 'collabora-web-action', action, sessionId}});
  }
 }
 saveButton.onclick = async () => {
  try { await api('finalize', {}); status.textContent = '正在准备保存'; }
  catch (error) { status.textContent = error.message; }
 };
 await api('exchange', {sessionId, ticket: decodeURIComponent(parts[1])});
 const data = await api('launch');
 function installToolbarStyle() {
  const doc = frame.contentDocument;
  if (!doc?.head) return Promise.reject(Error('工具栏初始化失败'));
  if (!doc._hostSaveHandler) {
   doc._hostSaveHandler = true;
   doc.addEventListener('click', event => {
    if (!event.target.closest?.('#toolbar-mobile-back')) return;
    event.preventDefault(); event.stopImmediatePropagation();
    if (!saveButton.disabled) saveButton.click();
   }, true);
  }
  const existing = doc.getElementById('host-mobile-toolbar-style');
  if (existing) return existing._ready;
  const link = doc.createElement('link');
  link.id = 'host-mobile-toolbar-style';
  link.rel = 'stylesheet';
  link.href = '/collabora/app/mobile-toolbar.css?v=toolbar-save-2';
  link._ready = new Promise((resolve, reject) => {
   link.onload = resolve;
   link.onerror = () => reject(Error('工具栏样式加载失败'));
  });
  doc.head.appendChild(link);
  return link._ready;
 }
 frame.addEventListener('load', () => {
  installToolbarStyle().catch(error => { status.textContent = error.message; });
 });
 function startTracking() {
  if (tracking) return;
  const map = frame.contentWindow.app?.map;
  if (!map || typeof map.on !== 'function') throw Error('修改状态监听不可用，尚未开放编辑');
  userModified = false;
  tracking = true;
  map.on('commandstatechanged', event => {
   if (tracking && event.commandName === '.uno:ModifiedStatus' && (event.state === true || event.state === 'true')) userModified = true;
  });
 }
 async function configureReview() {
  if (reviewStarting) return;
  reviewStarting = true;
  try {
   const end = Date.now() + 20000;
   let sent = false, switched = false;
   while (Date.now() < end) {
    const w = frame.contentWindow, map = w.app?.map, handler = map?.stateChangeHandler;
    if (map && handler && map._docLoaded && w.app?.socket?.connected()) {
     if (!map.isEditMode()) {
      if (!switched) { map._switchToEditMode(); switched = true; }
     } else if (!sent) {
      map.sendUnoCommand('.uno:TrackChanges', {TrackChanges: {type: 'boolean', value: true}});
      map.sendUnoCommand('.uno:ShowTrackedChanges', {ShowTrackedChanges: {type: 'boolean', value: false}});
      sent = true;
     } else if (String(handler.getItemValue('.uno:TrackChanges')) === 'true' && String(handler.getItemValue('.uno:ShowTrackedChanges')) === 'false') {
      await api('baseline', {});
      reviewConfigured = true;
      status.textContent = '正在建立修订基线';
      return;
     }
    }
    await delay(100);
   }
   throw Error('修订初始化超时，请保留此页面并重试');
  } catch (error) { status.textContent = error.message; }
 }
 async function configureEdit() {
  try {
   const end = Date.now() + 20000;
   let switched = false, sent = false;
   while (Date.now() < end) {
    const w = frame.contentWindow, map = w.app?.map, handler = map?.stateChangeHandler;
    if (map && handler && map._docLoaded && w.app?.socket?.connected()) {
     if (!map.isEditMode()) {
      if (!switched) { map._switchToEditMode(); switched = true; }
     } else if (!sent) {
      map.sendUnoCommand('.uno:ShowTrackedChanges', {ShowTrackedChanges: {type: 'boolean', value: false}});
      sent = true;
     } else if (String(handler.getItemValue('.uno:ShowTrackedChanges')) === 'false') {
      await api('baseline', {});
      reviewConfigured = true;
      status.textContent = '正在建立编辑基线';
      return;
     }
    }
    await delay(100);
   }
   throw Error('编辑器初始化超时，请重新打开文档');
  } catch (error) { status.textContent = error.message; }
 }
 window.addEventListener('message', event => {
  if (event.origin !== location.origin || event.source !== frame.contentWindow) return;
  let msg;
  try { msg = typeof event.data === 'string' ? JSON.parse(event.data) : event.data; } catch { return; }
  if (!msg) return;
  if (msg.MessageId === 'App_LoadingStatus' && ['Frame_Ready', 'Document_Loaded'].includes(msg.Values?.Status)) {
   frame.contentWindow.postMessage(JSON.stringify({MessageId: 'Host_PostmessageReady'}), location.origin);
  }
  if (msg.MessageId === 'App_LoadingStatus' && msg.Values?.Status === 'Document_Loaded' && !loaded) {
   loaded = true;
   installToolbarStyle().then(async () => {
    if (data.mode === 'review') configureReview();
    else if (data.mode === 'edit') configureEdit();
    else { await fitPageWidth(); setFrozen(false); saveButton.disabled = false; status.textContent = '文档已加载'; }
   }).catch(error => { status.textContent = error.message; });
  }
  // The editor's save response carries no request nonce and can belong to an
  // autosave. The gateway confirms only the matching durable WOPI write.
  if (msg.MessageId === 'Action_Save_Resp' && current) status.textContent = '正在确认文件已保存';
 });
 const form = document.createElement('form');
 frame.name = 'collabora_editor';
 frame.contentWindow.name = frame.name;
 form.method = 'POST'; form.action = data.action; form.target = frame.name;
 for (const [name, value] of [['access_token', data.accessToken], ['access_token_ttl', String(data.accessTokenTTL)]]) {
  const input = document.createElement('input');
  input.type = 'hidden'; input.name = name; input.value = value; form.appendChild(input);
 }
 document.body.appendChild(form);
 frame.addEventListener('load', () => form.remove(), {once: true});
 form.submit();
 status.textContent = '正在连接编辑器';
 async function execute(command) {
  if (data.mode === 'view') {
   await api('events', {requestId: command.requestId, type: 'view-close'});
   current = command;
   return;
  }
  const editor = frame.contentWindow, barrier = editor.collaboraInputBarrier;
  // Composition must finish while the frame is still interactive. Do not freeze
  // the editor until the version-pinned queue adapter reports it can flush.
  if (!barrier || typeof barrier.flush !== 'function' || !barrier.flush()) {
   status.textContent = '请先完成当前输入，系统会继续保存'; return;
  }
  setFrozen(true);
  const active = editor.document.activeElement;
  if (active && typeof active.blur === 'function') active.blur();
  if (!barrier.flush()) {
   setFrozen(data.mode !== 'view' && reviewConfigured);
   status.textContent = '输入尚未提交，正在等待'; return;
  }
  try {
   // This acknowledgement precedes Action_Save, so a fast WOPI response cannot
   // race with the snapshot used for the unchanged return value.
   await api('events', {requestId: command.requestId, type: command.type === 'baseline' ? 'baseline-prepared' : 'save-prepared', barrier: true, changeObserved: command.type === 'save' && tracking ? userModified : null});
   current = command;
   status.textContent = '正在请求保存';
   editor.postMessage(JSON.stringify({MessageId: 'Action_Save', SendTime: Date.now(), Values: {Notify: true, DontTerminateEdit: true, DontSaveIfUnmodified: false, ExtendedData: command.nonce}}), location.origin);
  } catch (error) {
   setFrozen(data.mode !== 'view' && reviewConfigured);
   status.textContent = error.message;
  }
 }
 async function poll() {
  if (stopped) return;
  try {
   const {command, state} = await api('commands');
   if (['ready', 'unchanged', 'acknowledged'].includes(state)) {
    stopped = true; setFrozen(true); saveButton.disabled = true;
    status.textContent = state === 'unchanged' ? '文档未修改，正在返回' : '文件已保存，正在返回';
    return; // The host polls the durable result; do not start another finalize.
   }
   if (state === 'failed') {
    current = null; setFrozen(false); saveButton.disabled = false;
    status.textContent = '尚未确认保存，编辑会话已保留；请点击保存重试';
   }
   if (data.mode !== 'view' && reviewConfigured && state === 'editing' && !command) {
    await fitPageWidth();
    startTracking(); setFrozen(false); saveButton.disabled = false;
    reviewConfigured = false; current = null; status.textContent = data.mode === 'review' ? '修订模式已就绪' : '编辑模式已就绪';
   }
   if (loaded && command && !current) await execute(command);
  } catch { status.textContent = '连接中断，会话已保留，正在重试'; }
  setTimeout(poll, 1000);
 }
 poll();
})().catch(error => { document.getElementById('status').textContent = error.message || '编辑器初始化失败'; });
