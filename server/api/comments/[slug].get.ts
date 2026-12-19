import type { H3Event } from 'h3'
import { hasD1, queryD1 } from '~~/server/utils/d1'

export default defineEventHandler(async (event: H3Event) => {
  const slug = getRouterParam(event, 'slug')
  if (!slug) throw createError({ statusCode: 400, message: 'Missing slug' })
  if (!hasD1(event)) return []

  const rows = await queryD1<{
    id: number
    nickname: string
    content: string
    parent_id: number | null
    created_at: string
  }>(
    event,
    `SELECT id, nickname, content, parent_id, created_at
     FROM comments
     WHERE slug = ? AND approved = 1
     ORDER BY created_at ASC`,
    [slug],
  )

  return rows
})
