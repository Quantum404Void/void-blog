// server/api/search.get.ts
import type { PostRow } from '../types/index'
import { demoPost, demoPostSummary } from '../content/demo-post'
import { hasD1, queryD1 } from '../utils/d1'
import { rowToSummary } from '../utils/response'
import { buildFtsQuery } from '../utils/search'

export default defineEventHandler(async (event) => {
  const q = ((getQuery(event).q as string) || '').trim()
  if (!q) return []

  if (!hasD1(event)) {
    const needle = q.toLowerCase()
    const haystack = [demoPost.title, demoPost.description, demoPost.content, ...demoPost.tags].join('\n').toLowerCase()
    return haystack.includes(needle) ? [demoPostSummary] : []
  }

  // 尝试 FTS5 全文搜索（速度快，支持 CJK）
  const ftsQuery = buildFtsQuery(q)
  if (ftsQuery) {
    const rows = await queryD1<PostRow>(
      event,
      `SELECT p.slug, p.title, p.description, p.pub_date, p.tags, p.draft, p.word_count
       FROM posts_fts f
       JOIN posts p ON p.slug = f.slug
       WHERE posts_fts MATCH ? AND p.draft = 0 AND p.slug != 'about'
       ORDER BY rank
       LIMIT 20`,
      [ftsQuery],
    ).catch(() => null)

    if (rows !== null && rows.length > 0) {
      return rows.map(rowToSummary)
    }
  }

  const like = `%${q}%`
  const fallbackRows = await queryD1<PostRow>(
    event,
    `SELECT slug,title,description,pub_date,tags,draft,word_count
     FROM posts
     WHERE draft=0 AND slug!='about'
       AND (title LIKE ? OR description LIKE ? OR content LIKE ? OR tags LIKE ?)
     ORDER BY pub_date DESC, updated_at DESC
     LIMIT 20`,
    [like, like, like, like],
  )
  return fallbackRows.map(rowToSummary)
})
