<template>
  <view class="page">
    <input v-model="resourceBase" placeholder="HTTPS 资源前缀" />
    <input v-model="documentPath" placeholder="DOCX file:// 或 HTTPS 地址" />
    <input v-model="author" placeholder="修订作者" />
    <view class="modes">
      <button @click="mode = 'view'">查看</button>
      <button @click="mode = 'edit'">编辑</button>
      <button @click="mode = 'review'">修订</button>
    </view>
    <text>模式：{{ mode }}</text>
    <textarea v-model="diagnosticSequence" placeholder='低层诊断序列，例如 [{"delayMs":1000,"action":"saveDocument"}]' />
    <button :disabled="busy" @click="open">打开并等待返回</button>
    <button :disabled="busy" @click="openLowLevel">低层 openDocument 对象参数验收</button>
    <input v-model="uploadUrl" placeholder="验收 HTTPS 上传地址" />
    <button :disabled="busy || uploading || !output || !uploadUrl" @click="upload('original')">上传原始 URL</button>
    <button :disabled="busy || uploading || !output || !uploadUrl" @click="upload('decodedUrl')">上传解码 URL</button>
    <button :disabled="busy || uploading || !output || !uploadUrl" @click="upload('absolutePath')">上传解码绝对路径</button>
    <text>本次上传路径：{{ uploadPath }}</text>
    <text>上传响应：{{ uploadResponse }}</text>
    <text>阶段：{{ phase }}</text>
    <text>原始返回：{{ output }}</text>
    <text>Documents 取证副本：{{ diagnostic }}</text>
    <text>错误：{{ error }}</text>
    <text>低层事件与请求：{{ eventLog }}</text>
  </view>
</template>
<script>
import { configureCollaboraResources, initializeEngine, editDocument, openDocument, onEngineProgress, offEngineProgress, onEditorEvent, offEditorEvent, saveDocument, insertText, replaceText, executeUnoCommand, closeDocument } from '@/uni_modules/mac-collabora-editor'
import { copyOutputForAcceptance } from '@/uni_modules/collabora-acceptance-only'
export default {
  data() { return { resourceBase: 'https://gjy.gzjtjt.cn/appsource/ios/engine-0.1.14-data-v1/', documentPath: 'https://gjy.gzjtjt.cn/appsource/ios/acceptance/ios-acceptance-20261118-92c72c7d.docx', author: '', mode: 'edit', busy: false, uploading: false, uploadUrl: '', uploadPath: '', uploadResponse: '', phase: '', output: '', diagnostic: '', error: '', diagnosticSequence: '[]', eventLog: '' } },
  methods: {
    async openLowLevel() {
      if (this.busy) return
      this.busy = true; this.error = ''; this.eventLog = ''; this.output = ''
      let listenerId = ''
      try {
        configureCollaboraResources(this.resourceBase)
        await initializeEngine(this.resourceBase)
        listenerId = onEditorEvent((event) => {
          this.appendDiagnostic(JSON.stringify(event))
          if (event.type === 'returned' || event.type === 'closed' || event.type === 'error') {
            if (listenerId) offEditorEvent(listenerId)
            this.busy = false
          }
        })
        openDocument({ filePath: this.documentPath, sourceUri: '', userName: 'Acceptance', mode: 'edit', webOptions: { collaboraFinalView: true }, enableTrackChanges: false })
        this.appendDiagnostic('低层 openDocument 已调用，等待真实 ready 或 error 事件')
      } catch (error) {
        if (listenerId) offEditorEvent(listenerId)
        this.error = String(error)
        this.busy = false
      }
    },
    appendDiagnostic(message) {
      this.eventLog = (this.eventLog + '\n' + message).slice(-8000)
    },
    parseDiagnosticSequence() {
      const sequence = JSON.parse(this.diagnosticSequence || '[]')
      if (!Array.isArray(sequence) || sequence.length > 12) throw new Error('诊断序列必须是最多 12 项的数组')
      const allowed = ['saveDocument', 'insertText', 'replaceText', 'executeUnoCommand', 'closeDocument']
      let totalDelay = 0
      for (const step of sequence) {
        if (!step || !allowed.includes(step.action) || !Number.isInteger(step.delayMs) || step.delayMs < 0 || step.delayMs > 30000) throw new Error('诊断动作或 delayMs 无效')
        if (step.action === 'executeUnoCommand') {
          if (typeof step.command !== 'string' || !step.command.startsWith('.uno:')) throw new Error('UNO 命令必须以 .uno: 开头')
          if (step.callVariant != null && !['commandOnly', 'commandArgs', 'argsForce', 'default'].includes(step.callVariant)) throw new Error('UNO 调用形式无效')
        }
        totalDelay += step.delayMs
      }
      if (totalDelay > 120000) throw new Error('诊断总延时不能超过 120 秒')
      return sequence
    },
    runDiagnostic(step) {
      try {
        let requestId = ''
        if (step.action === 'saveDocument') requestId = saveDocument()
        else if (step.action === 'insertText') requestId = insertText(String(step.value ?? ''))
        else if (step.action === 'replaceText') requestId = replaceText(String(step.searchText ?? ''), String(step.replacement ?? ''))
        else if (step.action === 'executeUnoCommand') {
          if (step.callVariant === 'commandOnly') requestId = executeUnoCommand(step.command)
          else if (step.callVariant === 'commandArgs') requestId = executeUnoCommand(step.command, step.args || {})
          else requestId = executeUnoCommand(step.command, step.args || {}, step.callVariant === 'argsForce' ? true : step.force === true)
        }
        else if (step.action === 'closeDocument') requestId = closeDocument()
        this.appendDiagnostic(`调用 ${step.action} requestId=${requestId}`)
      } catch (error) { this.appendDiagnostic(`调用 ${step.action} 失败：${String(error)}`) }
    },
    scheduleDiagnostics(sequence, timers) {
      let elapsed = 0
      for (const step of sequence) {
        elapsed += step.delayMs
        timers.push(setTimeout(() => { if (this.busy) this.runDiagnostic(step) }, elapsed))
      }
    },
    async open() {
      this.busy = true; this.error = ''; this.output = ''; this.diagnostic = ''; this.uploadPath = ''; this.uploadResponse = ''; this.eventLog = ''
      let progressListener = ''
      let editorListener = ''
      const diagnosticTimers = []
      try {
        const sequence = this.parseDiagnosticSequence()
        let scheduled = false
        progressListener = onEngineProgress((progress) => { this.phase = `${progress.phase} ${progress.percent}% ${progress.message}` })
        editorListener = onEditorEvent((event) => {
          this.appendDiagnostic(JSON.stringify(event))
          if (event.type === 'ready' && !scheduled) {
            scheduled = true
            this.scheduleDiagnostics(sequence, diagnosticTimers)
          }
        })
        configureCollaboraResources(this.resourceBase)
        this.output = await editDocument(this.documentPath, this.mode, this.author)
        if (this.output) this.diagnostic = copyOutputForAcceptance(this.output)
      } catch (error) { this.error = String(error) }
      finally {
        for (const timer of diagnosticTimers) clearTimeout(timer)
        if (progressListener) offEngineProgress(progressListener)
        if (editorListener) offEditorEvent(editorListener)
        this.busy = false
      }
    },
    upload(mode) {
      if (!this.output || !this.uploadUrl || this.uploading) return
      this.uploadPath = mode === 'original' ? encodeURI('file://' + this.output) : mode === 'decodedUrl' ? 'file://' + this.output : this.output
      this.uploading = true; this.uploadResponse = ''; this.error = ''
      uni.uploadFile({
        url: this.uploadUrl,
        files: [{ name: 'file', uri: this.uploadPath }],
        success: (result) => { this.uploadResponse = `${result.statusCode} ${result.data}` },
        fail: (error) => { this.error = String(error) },
        complete: () => { this.uploading = false }
      })
    }
  }
}
</script>
<style>.page { padding: 24px; display: flex; flex-direction: column; gap: 16px; } input, textarea { border: 1px solid #aaa; padding: 10px; } textarea { min-height: 80px; } text { word-break: break-all; }</style>
