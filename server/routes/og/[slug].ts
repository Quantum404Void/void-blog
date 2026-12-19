// server/routes/og/[slug].ts
import { DEMO_POST_SLUG, demoPost } from '../../content/demo-post'
import { hasD1, queryD1 } from '../../utils/d1'
import { escapeXml, wrapOgText } from '../../utils/og'
import { parseTags } from '../../utils/response'

export default defineEventHandler(async (event) => {
  const slug = getRouterParam(event, 'slug')
  if (!slug) throw createError({ statusCode: 400, message: 'Missing slug' })

  const config = useRuntimeConfig()
  const siteName = config.public.siteName as string
  const authorName = config.public.authorName as string

  let title = siteName
  let description = ''
  let tags: string[] = []

  if (hasD1(event)) {
    const rows = await queryD1<{ title: string; description: string; tags: string }>(
      event,
      'SELECT title, description, tags FROM posts WHERE slug=? AND draft=0',
      [slug],
    )
    const row = rows[0]
    if (row) {
      title = row.title
      description = row.description || ''
      tags = parseTags(row.tags)
    }
  }
  else if (slug === DEMO_POST_SLUG) {
    title = demoPost.title
    description = demoPost.description
    tags = demoPost.tags
  }

  const titleLines = wrapOgText(title, 34, 3)
  const descLines = wrapOgText(description, 60, 2)
  const tagsStr = tags.slice(0, 4).map(t => `#${t}`).join('  ')

  const titleStartY = 152
  const titleLineHeight = 62
  const titleSvg = titleLines.map((line, i) =>
    `<text x="60" y="${titleStartY + i * titleLineHeight}" font-family="monospace" font-size="46" font-weight="bold" fill="#e8e8f0">${escapeXml(line)}</text>`,
  ).join('\n  ')

  const descStartY = titleStartY + titleLines.length * titleLineHeight + 28
  const descSvg = descLines.map((line, i) =>
    `<text x="60" y="${descStartY + i * 38}" font-family="monospace" font-size="24" fill="#9292b8">${escapeXml(line)}</text>`,
  ).join('\n  ')

  const svg = `<?xml version="1.0" encoding="UTF-8"?>
<svg width="1200" height="630" viewBox="0 0 1200 630" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="bg" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" style="stop-color:#0a0a0f"/>
      <stop offset="100%" style="stop-color:#0f0f1a"/>
    </linearGradient>
    <linearGradient id="accent" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" style="stop-color:#00ff88"/>
      <stop offset="100%" style="stop-color:#00d4ff"/>
    </linearGradient>
  </defs>

  <rect width="1200" height="630" fill="url(#bg)"/>

  <pattern id="grid" width="40" height="40" patternUnits="userSpaceOnUse">
    <circle cx="20" cy="20" r="0.8" fill="rgba(255,255,255,0.06)"/>
  </pattern>
  <rect width="1200" height="630" fill="url(#grid)"/>

  <rect x="0" y="0" width="6" height="630" fill="url(#accent)"/>

  <text x="60" y="72" font-family="monospace" font-size="22" fill="#00ff88" letter-spacing="4">${escapeXml(siteName)}</text>
  <text x="196" y="72" font-family="monospace" font-size="22" fill="#3a3a5a">/</text>
  <text x="214" y="72" font-family="monospace" font-size="22" fill="#9292b8">blog</text>

  ${titleSvg}

  ${descSvg}

  ${tagsStr ? `<text x="60" y="535" font-family="monospace" font-size="22" fill="#00d4ff">${escapeXml(tagsStr)}</text>` : ''}

  <rect x="60" y="566" width="200" height="1" fill="rgba(0,212,255,0.3)"/>
  <text x="60" y="598" font-family="monospace" font-size="20" fill="#9292b8">${escapeXml(authorName)} · ${escapeXml(siteName)}</text>

  <text x="900" y="450" font-family="monospace" font-size="280" fill="rgba(0,255,136,0.04)" font-weight="bold">&gt;_</text>
</svg>`

  setHeader(event, 'Content-Type', 'image/svg+xml; charset=utf-8')
  setHeader(event, 'Cache-Control', 'public, max-age=86400')
  return svg
})
