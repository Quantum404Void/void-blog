<template>
  <div class="comment-list mt-6">
    <p class="list-title"><span class="list-icon">▶</span> 评论 ({{ comments.length }})</p>

    <div v-if="comments.length === 0" class="empty-text">
      暂无评论，成为第一个留言的人吧。
    </div>

    <div v-for="c in comments" :key="c.id" class="comment-item">
      <div class="comment-header">
        <span class="comment-nickname">{{ c.nickname }}</span>
        <span class="comment-time">{{ formatCommentTime(c.created_at) }}</span>
      </div>
      <div class="comment-body" v-html="renderCommentMarkdown(c.content)"></div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { formatCommentTime, renderCommentMarkdown } from '~/utils/commentMarkdown'

defineOptions({ name: 'CommentList' })

interface Comment {
  id: number
  nickname: string
  content: string
  parent_id: number | null
  created_at: string
}

defineProps<{ comments: Comment[] }>()
</script>

<style scoped>
.list-title {
  font-size: 10px;
  text-transform: uppercase;
  letter-spacing: 2px;
  color: var(--color-text-muted);
  margin-bottom: 16px;
  display: flex;
  align-items: center;
  gap: 8px;
}
.list-icon {
  color: var(--color-neon-green);
  font-size: 9px;
}

.empty-text {
  font-size: 12px;
  color: var(--color-text-muted);
  padding: 24px 0;
  text-align: center;
  border: 1px dashed var(--color-void-border);
  border-radius: 8px;
}

.comment-item {
  padding: 14px 0;
  border-bottom: 1px solid var(--color-void-border);
}
.comment-item:last-child {
  border-bottom: none;
}

.comment-header {
  display: flex;
  align-items: center;
  gap: 12px;
  margin-bottom: 8px;
}

.comment-nickname {
  font-size: 12px;
  font-weight: 600;
  color: var(--color-neon-green);
  font-family: var(--font-mono);
}

.comment-time {
  font-size: 10px;
  color: var(--color-text-muted);
}

.comment-body {
  font-size: 13px;
  line-height: 1.7;
  color: var(--color-text-secondary);
  overflow-wrap: break-word;
}
.comment-body :deep(.inline-code) {
  background: var(--color-void-muted);
  color: var(--color-neon-cyan);
  padding: 1px 5px;
  border-radius: 3px;
  font-size: 11px;
  font-family: var(--font-mono);
}
.comment-body :deep(a) {
  color: var(--color-neon-cyan);
  text-decoration: underline;
}
.comment-body :deep(strong) {
  color: var(--color-text-primary);
}
</style>
