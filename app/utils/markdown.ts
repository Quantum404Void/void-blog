// app/utils/markdown.ts — 服务端与客户端共享的 Markdown 辅助规则
import type { MarkdownIt as MarkdownItInstance, RendererRule, Token } from 'markdown-it'
// @ts-expect-error markdown-it-container 未提供类型声明
import markdownItContainer from 'markdown-it-container'
import { katexPlugin } from './markdown-it-katex'

export function escapeMarkdownHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;')
}

export function toSlug(text: string): string {
  return text.toLowerCase().replace(/[^\w\u4e00-\u9fa5]+/g, '-').replace(/^-|-$/g, '')
}

function normalizeTitleText(text: string): string {
  return text
    .replace(/[`*_~[\]()]/g, '')
    .replace(/[\s\p{P}\p{S}]+/gu, '')
    .toLowerCase()
}

/**
 * 去除正文开头与文章 title 重复的一级标题（`# 标题`），避免页面出现两个相同 H1。
 */
export function stripLeadingTitleH1(markdown: string, title?: string): string {
  if (!markdown || !title) return markdown
  const match = markdown.match(/^\uFEFF?\s*#\s+([^\r\n]+?)(?:\s+#+\s*)?(?:\r?\n|$)/)
  if (!match) return markdown

  const headingText = match[1]?.trim() ?? ''
  const normHeading = normalizeTitleText(headingText)
  const normTitle = normalizeTitleText(title)
  if (!normHeading || !normTitle) return markdown

  if (normHeading === normTitle) {
    return markdown.slice(match[0].length).replace(/^(?:\r?\n)+/, '')
  }
  return markdown
}

interface RenderEnv {
  __headingSlugCounts?: Map<string, number>
  __headingFallbackIndex?: number
}

const CALLOUTS = [
  { name: 'tip', icon: '💡', label: '提示' },
  { name: 'warning', icon: '⚠️', label: '注意' },
  { name: 'danger', icon: '🚨', label: '危险' },
  { name: 'info', icon: 'ℹ️', label: '说明' },
] as const

export function applySharedMarkdownRules(
  md: MarkdownItInstance,
  options: { siteOrigin?: string } = {},
): MarkdownItInstance {
  const siteOrigin = (options.siteOrigin ?? 'https://void.redx.space').replace(/\/+$/, '')

  // KaTeX 数学公式（服务端与客户端一致）
  md.use(katexPlugin)

  // Heading id（h2/h3 生成稳定且无重复的锚点 ID）
  const defHeading: RendererRule = md.renderer.rules.heading_open
    || ((tokens, idx, opts, _env, self) => self.renderToken(tokens, idx, opts))

  md.renderer.rules.heading_open = (tokens, idx, opts, env, self) => {
    const token = tokens[idx]!
    if (token.tag === 'h2' || token.tag === 'h3') {
      const renderEnv = (env ?? {}) as RenderEnv
      if (!renderEnv.__headingSlugCounts) {
        renderEnv.__headingSlugCounts = new Map<string, number>()
      }
      const text = tokens[idx + 1]?.children?.map(child => child.content).join('') ?? ''
      let baseSlug = toSlug(text)
      if (!baseSlug) {
        renderEnv.__headingFallbackIndex = (renderEnv.__headingFallbackIndex ?? 0) + 1
        baseSlug = `section-${renderEnv.__headingFallbackIndex}`
      }
      const prevCount = renderEnv.__headingSlugCounts.get(baseSlug) ?? 0
      renderEnv.__headingSlugCounts.set(baseSlug, prevCount + 1)
      const uniqueSlug = prevCount === 0 ? baseSlug : `${baseSlug}-${prevCount + 1}`
      token.attrSet('id', uniqueSlug)
    }
    return defHeading(tokens, idx, opts, env, self)
  }

  // Callout 提示框（标题严格转义）
  for (const { name, icon, label } of CALLOUTS) {
    md.use(markdownItContainer, name, {
      render(tokens: Token[], idx: number) {
        const token = tokens[idx]!
        if (token.nesting === 1) {
          const rawTitle = token.info.trim().slice(name.length).trim() || label
          return `<div class="callout callout-${name}"><p class="callout-title">${icon} ${escapeMarkdownHtml(rawTitle)}</p>\n`
        }
        return '</div>\n'
      },
    })
  }

  // 响应式表格容器（全视口水平滚动不溢出）
  const defTableOpen: RendererRule = md.renderer.rules.table_open
    || ((tokens, idx, opts, _env, self) => self.renderToken(tokens, idx, opts))
  const defTableClose: RendererRule = md.renderer.rules.table_close
    || ((tokens, idx, opts, _env, self) => self.renderToken(tokens, idx, opts))

  md.renderer.rules.table_open = (tokens, idx, opts, env, self) => {
    return `<div class="table-wrap">${defTableOpen(tokens, idx, opts, env, self)}`
  }
  md.renderer.rules.table_close = (tokens, idx, opts, env, self) => {
    return `${defTableClose(tokens, idx, opts, env, self)}</div>\n`
  }

  // 图片懒加载
  const defImg: RendererRule = md.renderer.rules.image
    || ((tokens, idx, opts, _env, self) => self.renderToken(tokens, idx, opts))
  md.renderer.rules.image = (tokens, idx, opts, env, self) => {
    const token = tokens[idx]!
    token.attrSet('loading', 'lazy')
    token.attrSet('decoding', 'async')
    return defImg(tokens, idx, opts, env, self)
  }

  // 外链安全属性
  const defLinkOpen: RendererRule = md.renderer.rules.link_open
    || ((tokens, idx, opts, _env, self) => self.renderToken(tokens, idx, opts))
  md.renderer.rules.link_open = (tokens, idx, opts, env, self) => {
    const token = tokens[idx]!
    const href = String(token.attrGet('href') ?? '')
    if (/^https?:\/\//i.test(href) && !href.startsWith(siteOrigin)) {
      token.attrSet('target', '_blank')
      token.attrSet('rel', 'noopener noreferrer')
    }
    return defLinkOpen(tokens, idx, opts, env, self)
  }

  return md
}

/** 渲染文章正文（自动去重开头重复 H1 并重置每次渲染的 env） */
export function renderArticleMarkdown(
  md: MarkdownItInstance,
  markdown: string,
  title?: string,
): string {
  const cleaned = stripLeadingTitleH1(markdown, title)
  return md.render(cleaned, {})
}
