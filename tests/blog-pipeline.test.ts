import { describe, expect, test } from 'bun:test'
import MarkdownIt from 'markdown-it'
import { applySharedMarkdownRules, renderArticleMarkdown, stripLeadingTitleH1 } from '../app/utils/markdown'
import { formatCommentTime, renderCommentMarkdown } from '../app/utils/commentMarkdown'
import { demoPost } from '../server/content/demo-post'
import { renderServerPostMarkdown } from '../server/utils/markdown'
import { escapeXml, wrapOgText } from '../server/utils/og'
import { buildFtsQuery } from '../server/utils/search'

describe('markdown article pipeline', () => {
  const md = applySharedMarkdownRules(new MarkdownIt({ html: true, linkify: true, typographer: true }))

  test('strips duplicate leading H1 matching post title', () => {
    const src = '# Linux 内核骨架：struct、函数指针与 container_of\n\n正文第一段'
    const stripped = stripLeadingTitleH1(src, 'Linux 内核骨架：struct、函数指针与 container_of')
    expect(stripped).toBe('正文第一段')
  })

  test('keeps leading H1 when it differs from post title', () => {
    const src = '# 序言\n\n正文'
    expect(stripLeadingTitleH1(src, '完全不同的文章标题')).toBe(src)
  })

  test('deduplicates heading ids and provides fallback for symbol-only headings', () => {
    const html = renderArticleMarkdown(md, '## 小结\n\n## 小结\n\n### !!!\n\n## 小结')
    expect(html).toContain('<h2 id="小结">小结</h2>')
    expect(html).toContain('<h2 id="小结-2">小结</h2>')
    expect(html).toContain('<h3 id="section-1">!!!</h3>')
    expect(html).toContain('<h2 id="小结-3">小结</h2>')
  })

  test('escapes callout titles to prevent HTML injection', () => {
    const html = renderArticleMarkdown(md, ':::tip <img src=x onerror=alert(1)>\n内容\n:::')
    expect(html).not.toContain('<img src=x')
    expect(html).toContain('&lt;img src=x onerror=alert(1)&gt;')
  })

  test('wraps markdown tables in .table-wrap and hardens external links', () => {
    const html = renderArticleMarkdown(md, [
      '| 列1 | 列2 |',
      '| --- | --- |',
      '| A | B |',
      '',
      '[外链](https://example.com) [站内](/blog) [主站](https://void.redx.space/blog)',
    ].join('\n'))

    expect(html).toContain('<div class="table-wrap"><table>')
    expect(html).toContain('</table>\n</div>')
    expect(html).toContain('<a href="https://example.com" target="_blank" rel="noopener noreferrer">外链</a>')
    expect(html).toContain('<a href="/blog">站内</a>')
    expect(html).toContain('<a href="https://void.redx.space/blog">主站</a>')
  })

  test('renders multi-line block KaTeX and inline math without mangling shell vars or currency', () => {
    const html = renderArticleMarkdown(md, [
      '$$',
      'E = mc^2',
      '$$',
      '',
      '复杂度为 $O(n \\log n)$，中文紧跟 $x + 1$个元素。',
      '',
      '环境变量 $HOME 和 $PATH 以及 $HOME/$USER 不应被当作公式，价格区间 $10-$20 和 $10 到 $20 也不能误判。',
    ].join('\n'))

    expect(html).toContain('<div class="math-display">')
    expect(html).toContain('class="katex"')
    expect(html).toContain('$HOME 和 $PATH')
    expect(html).toContain('$HOME/$USER')
    expect(html).toContain('$10-$20')
    expect(html).toContain('$10 到 $20')
  })

  test('renders demo post cleanly with KaTeX, table wrapper, callouts and no duplicate H1', () => {
    const html = renderServerPostMarkdown(demoPost.content, demoPost.title)
    expect(html).not.toContain('<h1')
    expect(html).toContain('<div class="table-wrap">')
    expect(html).toContain('<div class="math-display">')
    expect(html).toContain('class="callout callout-tip"')
    expect(demoPost.word_count).toBeGreaterThan(800)
  })
})

describe('comment markdown security and timestamp formatting', () => {
  test('blocks javascript: and attribute-breakout XSS while keeping safe links', () => {
    const xss = renderCommentMarkdown('[点我](javascript:alert(1)) <script>alert(1)</script> [安全](https://void.redx.space/blog?a=1&b=2)')
    expect(xss).not.toContain('javascript:')
    expect(xss).not.toContain('<script>')
    expect(xss).toContain('点我')
    expect(xss).toContain('href="https://void.redx.space/blog?a=1&amp;b=2"')
    expect(xss).toContain('rel="noopener noreferrer nofollow"')
  })

  test('preserves inline code without applying bold or link parsing inside it', () => {
    const html = renderCommentMarkdown('使用 `**not bold**` 和 **真粗体**')
    expect(html).toContain('<code class="inline-code">**not bold**</code>')
    expect(html).toContain('<strong>真粗体</strong>')
  })

  test('formats both SQLite UTC timestamps and ISO-Z timestamps without Invalid Date', () => {
    const base = Date.parse('2026-12-19T12:00:00Z')
    expect(formatCommentTime('2026-12-19 11:55:00', base)).toBe('5 分钟前')
    expect(formatCommentTime('2026-12-19T10:00:00Z', base)).toBe('2 小时前')
    expect(formatCommentTime('2026-01-01T00:00:00Z', base)).not.toContain('Invalid')
  })
})

describe('search FTS5 sanitization and OG text wrapping', () => {
  test('sanitizes FTS5 operators safely', () => {
    expect(buildFtsQuery('vue-router')).toBe('"vue"* "router"*')
    expect(buildFtsQuery('c++ "test" -exclude')).toBe('"c"* "test"* "exclude"*')
    expect(buildFtsQuery('---***')).toBeNull()
  })

  test('wraps CJK OG titles by visual width without exceeding maxLines', () => {
    const lines = wrapOgText('Astro 5 深度剖析：Islands 架构原理、构建优化与 Cloudflare Workers 边缘部署与实践总结', 24, 3)
    expect(lines.length).toBeLessThanOrEqual(3)
    expect(lines.at(-1)?.endsWith('…')).toBe(true)
    expect(escapeXml('<a & "b">')).toBe('&lt;a &amp; &quot;b&quot;&gt;')
  })
})
