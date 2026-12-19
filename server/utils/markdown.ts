// server/utils/markdown.ts — 服务端基础 Markdown 渲染（无 Shiki，Worker 安全）
// 结构化渲染：heading id（去重）、callout、响应式表格容器、KaTeX 公式、外链安全、图片 lazy
import MarkdownIt from 'markdown-it'
import type { MarkdownIt as MarkdownItInstance } from 'markdown-it'
import { applySharedMarkdownRules, renderArticleMarkdown } from '~~/app/utils/markdown'

let _md: MarkdownItInstance | null = null

export function getServerMd(): MarkdownItInstance {
  if (_md) return _md
  _md = applySharedMarkdownRules(new MarkdownIt({ html: true, linkify: true, typographer: true }))
  return _md
}

export function renderServerPostMarkdown(content: string, title?: string): string {
  return renderArticleMarkdown(getServerMd(), content, title)
}
