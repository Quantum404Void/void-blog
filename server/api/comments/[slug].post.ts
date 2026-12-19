import type { H3Event } from 'h3'
import { getD1, hasD1, queryD1 } from '~~/server/utils/d1'

const MAX_CONTENT_LEN = 2000
const MIN_CONTENT_LEN = 2
const MAX_NICKNAME_LEN = 50
const RATE_LIMIT_SEC = 60
const MAX_COMMENTS_PER_WINDOW = 5

function isMissingIpColumnError(error: unknown): boolean {
  const msg = error instanceof Error ? error.message : String(error)
  return /no such column:\s*ip|has no column named ip/i.test(msg)
}

export default defineEventHandler(async (event: H3Event) => {
  const slug = getRouterParam(event, 'slug')
  if (!slug) {
    throw createError({ statusCode: 400, message: 'Missing slug' })
  }
  if (!hasD1(event)) {
    throw createError({ statusCode: 503, message: '评论服务仅在数据库就绪时可用' })
  }

  const body = await readBody<{
    nickname?: string
    email?: string
    content?: string
    parent_id?: number | null
  }>(event).catch(() => null)

  if (!body || typeof body !== 'object') {
    throw createError({ statusCode: 400, message: '请求参数无效' })
  }

  const nickname = String(body.nickname ?? '').trim()
  const content = String(body.content ?? '').trim()
  const email = String(body.email ?? '').trim().slice(0, 200)
  const parentId = typeof body.parent_id === 'number' && Number.isInteger(body.parent_id) && body.parent_id > 0
    ? body.parent_id
    : null

  if (!nickname || nickname.length > MAX_NICKNAME_LEN) {
    throw createError({ statusCode: 400, message: '昵称长度需在 1-50 字符之间' })
  }
  if (!content || content.length < MIN_CONTENT_LEN || content.length > MAX_CONTENT_LEN) {
    throw createError({ statusCode: 400, message: '评论内容长度需在 2-2000 字符之间' })
  }

  // 确认目标文章已发布
  const existingPost = await queryD1<{ slug: string }>(
    event,
    'SELECT slug FROM posts WHERE slug = ? AND draft = 0 LIMIT 1',
    [slug],
  )
  if (!existingPost.length) {
    throw createError({ statusCode: 404, message: '文章不存在' })
  }

  const db = getD1(event)
  const ip = getRequestIP(event, { xForwardedFor: true }) || 'unknown'

  // 按 IP 限流并写入 ip 字段；若生产库尚未执行 0005 迁移则优雅降级避免 500
  let supportsIpColumn = true
  try {
    const recent = await db.prepare(
      `SELECT COUNT(*) AS c FROM comments
       WHERE slug = ? AND ip = ? AND created_at > datetime('now', ?)`,
    ).bind(slug, ip, `-${RATE_LIMIT_SEC} seconds`).first<{ c: number }>()

    if ((recent?.c ?? 0) >= MAX_COMMENTS_PER_WINDOW) {
      throw createError({ statusCode: 429, message: '评论过于频繁，请稍后再试' })
    }
  }
  catch (error) {
    if (typeof error === 'object' && error && 'statusCode' in error) throw error
    if (isMissingIpColumnError(error)) {
      supportsIpColumn = false
      const recent = await db.prepare(
        `SELECT COUNT(*) AS c FROM comments
         WHERE slug = ? AND nickname = ? AND created_at > datetime('now', ?)`,
      ).bind(slug, nickname, `-${RATE_LIMIT_SEC} seconds`).first<{ c: number }>()
      if ((recent?.c ?? 0) >= MAX_COMMENTS_PER_WINDOW) {
        throw createError({ statusCode: 429, message: '评论过于频繁，请稍后再试' })
      }
    }
    else {
      throw error
    }
  }

  if (supportsIpColumn) {
    try {
      await db.prepare(
        `INSERT INTO comments (slug, nickname, email, content, parent_id, approved, ip)
         VALUES (?, ?, ?, ?, ?, 1, ?)`,
      ).bind(slug, nickname, email, content, parentId, ip).run()
      return { ok: true }
    }
    catch (error) {
      if (!isMissingIpColumnError(error)) throw error
    }
  }

  await db.prepare(
    `INSERT INTO comments (slug, nickname, email, content, parent_id, approved)
     VALUES (?, ?, ?, ?, ?, 1)`,
  ).bind(slug, nickname, email, content, parentId).run()

  return { ok: true }
})
