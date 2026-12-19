// app/utils/commentMarkdown.ts — 安全的评论 Markdown 渲染与时间格式化

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;')
}

function sanitizeHref(rawUrl: string): string | null {
  const trimmed = rawUrl.trim()
  try {
    const parsed = new URL(trimmed)
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
      return null
    }
    return escapeHtml(parsed.toString())
  }
  catch {
    return null
  }
}

/**
 * 将评论文本安全渲染为有限 HTML（支持行内代码、粗体、安全 http/https 链接、换行）。
 * 彻底阻断 HTML 标签注入与 javascript:/data: 伪协议 XSS。
 */
export function renderCommentMarkdown(text: string): string {
  const codeSpans: string[] = []

  // 先提取行内代码并转义，避免代码内符号被后续粗体/链接规则误替换
  const withPlaceholders = escapeHtml(text).replace(/`([^`\n]+)`/g, (_match, code: string) => {
    const idx = codeSpans.push(`<code class="inline-code">${code}</code>`) - 1
    return `\u0000CODE${idx}\u0000`
  })

  let html = withPlaceholders
    .replace(/\*\*([^*\n]+)\*\*/g, '<strong>$1</strong>')
    .replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_match, label: string, url: string) => {
      // 还原被转义的 & 以便 URL 解析
      const decodedUrl = url.replace(/&amp;/g, '&')
      const safeHref = sanitizeHref(decodedUrl)
      if (!safeHref) return label
      return `<a href="${safeHref}" target="_blank" rel="noopener noreferrer nofollow">${label}</a>`
    })
    .replace(/\r?\n/g, '<br>')

  html = html.replace(/\u0000CODE(\d+)\u0000/g, (_match, idx: string) => codeSpans[Number(idx)] ?? '')
  return html
}

/**
 * 格式化 SQLite datetime('now') 或 ISO 时间字符串。
 */
export function formatCommentTime(iso: string, nowMs = Date.now()): string {
  if (!iso) return ''
  const normalized = /(?:Z|[+-]\d{2}:?\d{2})$/i.test(iso)
    ? iso
    : `${iso.replace(' ', 'T')}Z`

  const date = new Date(normalized)
  if (Number.isNaN(date.getTime())) return iso

  const diff = nowMs - date.getTime()
  const mins = Math.floor(diff / 60000)
  if (mins < 1) return '刚刚'
  if (mins < 60) return `${mins} 分钟前`
  const hours = Math.floor(mins / 60)
  if (hours < 24) return `${hours} 小时前`
  const days = Math.floor(hours / 24)
  if (days < 30) return `${days} 天前`
  return date.toLocaleDateString('zh-CN', { year: 'numeric', month: '2-digit', day: '2-digit' })
}
