// POST /api/stats/:slug  body: { action: 'view' | 'like' }
import { getD1, hasD1, queryD1 } from '../../utils/d1'

export default defineEventHandler(async (event) => {
  const slug = getRouterParam(event, 'slug')
  if (!slug) throw createError({ statusCode: 400, message: 'Missing slug' })
  if (!hasD1(event)) return { views: 0, likes: 0 }

  const body = await readBody(event).catch(() => ({}))
  const action = body?.action === 'like' ? 'like' : 'view'
  const col = action === 'like' ? 'likes' : 'views'

  await getD1(event).prepare(
    `INSERT INTO post_stats (slug, ${col}, updated_at)
     VALUES (?, 1, datetime('now'))
     ON CONFLICT(slug) DO UPDATE SET ${col} = ${col} + 1, updated_at = datetime('now')`,
  ).bind(slug).run()

  const rows = await queryD1<{ views: number; likes: number }>(
    event,
    'SELECT views, likes FROM post_stats WHERE slug=?',
    [slug],
  )
  return rows[0] ?? { views: 0, likes: 0 }
})
