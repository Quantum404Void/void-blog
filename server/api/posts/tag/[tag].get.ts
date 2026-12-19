import type { PostRow } from '../../../types/index'
import { demoPostSummary } from '../../../content/demo-post'
import { hasD1, queryD1 } from '../../../utils/d1'
import { parseTags, rowToSummary } from '../../../utils/response'

function escapeSqlLike(value: string): string {
  return value.replace(/[\\%_]/g, ch => `\\${ch}`)
}

export default defineEventHandler(async (event) => {
  const rawTag = getRouterParam(event, 'tag', { decode: true })
  if (!rawTag) throw createError({ statusCode: 400, message: 'Missing tag' })

  let tag = rawTag
  try {
    tag = decodeURIComponent(rawTag)
  }
  catch {
    tag = rawTag
  }
  tag = tag.trim()
  if (!tag) throw createError({ statusCode: 400, message: 'Missing tag' })

  if (!hasD1(event)) {
    return demoPostSummary.tags.includes(tag) ? [demoPostSummary] : []
  }

  const escaped = escapeSqlLike(JSON.stringify(tag))
  const rows = await queryD1<PostRow>(
    event,
    `SELECT slug,title,description,pub_date,tags,draft,word_count
     FROM posts
     WHERE draft=0 AND slug!='about' AND tags LIKE ? ESCAPE '\\'
     ORDER BY pub_date DESC, updated_at DESC`,
    [`%${escaped}%`],
  )

  return rows
    .filter(r => parseTags(r.tags).includes(tag))
    .map(rowToSummary)
})
