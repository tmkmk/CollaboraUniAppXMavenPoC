<script setup lang="ts">
import { ref } from 'vue'
import { onLoad, onUnload, onBackPress } from '@dcloudio/uni-app'
import { getWebPageSession, finishWebPage, pollWebPage, cancelWebPage } from '../web-fallback'

const handoffId = ref('')
const editorUrl = ref('')
const status = ref('正在打开 Collabora Web…')
const busy = ref(false)
let pollTimer: ReturnType<typeof setInterval> | null = null
let closing = false
let polling = false

onLoad((query: any) => {
  const id = String(query?.handoffId || '')
  const session = getWebPageSession(id)
  if (!session) { status.value = '编辑会话已失效'; return }
  handoffId.value = id
  editorUrl.value = session.editorUrl
  pollTimer = setInterval(() => { if (!busy.value) void checkResult() }, 2000)
})

onUnload(() => {
  if (pollTimer) clearInterval(pollTimer)
  cancelWebPage(handoffId.value)
})

onBackPress(() => {
  if (closing) return false
  requestCancel()
  return true
})

async function checkResult(): Promise<void> {
  if (!handoffId.value || busy.value || polling) return
  polling = true
  try {
    const state = await pollWebPage(handoffId.value)
    if (state === 'saved' || state === 'unchanged') {
      status.value = state === 'saved' ? '已确认保存' : '文档没有修改'
      closing = true
      uni.navigateBack()
    }
  } catch (cause: any) {
    status.value = (cause?.message || '会话状态查询失败') + '；编辑会话仍保留。'
  } finally { polling = false }
}

async function saveAndReturn(): Promise<void> {
  if (!handoffId.value || busy.value) return
  busy.value = true
  status.value = '正在确认最终保存…'
  try {
    const result = await finishWebPage(handoffId.value)
    status.value = result === 'saved' ? '已确认保存' : '文档没有修改'
    closing = true
    uni.navigateBack()
  } catch (cause: any) {
    status.value = (cause?.message || '保存失败') + '；编辑会话仍保留，请重试。'
  } finally { busy.value = false }
}

function cancel(): void {
  if (busy.value || polling) return
  closing = true
  cancelWebPage(handoffId.value)
  uni.navigateBack()
}

function requestCancel(): void {
  if (busy.value || polling) { status.value = '正在确认保存状态，请稍候'; return }
  uni.showModal({
    title: '放弃本次 Web 编辑？',
    content: '可能存在未保存的修改。取消后不会返回编辑副本，也不会自动切换其他编辑器。',
    confirmText: '放弃',
    success: result => { if (result.confirm) cancel() }
  })
}

function onEditorMessage(event: any): void {
  const messages = event?.detail?.data
  if (!Array.isArray(messages)) return
  for (const item of messages) {
    const message = item?.data || item
    if (message?.type !== 'collabora-web-action' || message?.sessionId !== getWebPageSession(handoffId.value)?.sessionId) continue
    if (message.action === 'finalize') { status.value = '正在确认最终保存…'; void checkResult() }
    if (message.action === 'cancel') requestCancel()
  }
}

function onEditorError(): void {
  status.value = 'Collabora Web 页面加载失败；会话可能仍在服务端，请保留当前页面重试。'
}
</script>

<template>
  <view class="page">
    <web-view v-if="editorUrl" :src="editorUrl" :update-title="false" @message="onEditorMessage" @error="onEditorError" />
    <view v-else class="status">{{ status }}</view>
    <cover-view v-if="editorUrl" class="actions">
      <cover-view class="message">{{ status }}</cover-view>
      <cover-view class="button" @click="saveAndReturn">保存并返回</cover-view>
      <cover-view class="button" @click="requestCancel">取消</cover-view>
    </cover-view>
  </view>
</template>

<style scoped>
.page { min-height: 100vh; }
.status { padding: 24rpx; }
.actions { position: fixed; bottom: 0; left: 0; right: 0; display: flex; align-items: center; background: #fff; padding: 12rpx; }
.message { flex: 1; font-size: 22rpx; color: #333; }
.button { margin-left: 12rpx; padding: 12rpx; background: #1168c5; color: #fff; border-radius: 8rpx; }
</style>
