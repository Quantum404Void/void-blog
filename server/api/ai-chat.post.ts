// server/api/ai-chat.post.ts — AI 助手小新（Cloudflare Workers AI, @cf/qwen/qwen3-30b-a3b-fp8）
// 免费，无需额外 API key，动态注入博客文章列表作为上下文
import type { H3Event } from 'h3'
import type { ChatMessage, AiChatResponse } from '~/types/ai'
import { hasD1, queryD1 } from '~~/server/utils/d1'
import { parseTags } from '~~/server/utils/response'

interface CfAiMessage { role: 'system' | 'user' | 'assistant'; content: string }
interface CfAiResponse { response?: string; result?: { response?: string } }

interface BlogPost {
  slug: string
  title: string
  description: string
  tags: string
}

let _postCache: { posts: BlogPost[]; ts: number } | null = null
const CACHE_TTL = 5 * 60 * 1000 // 5 min
const MAX_MESSAGE_LENGTH = 1500

function formatPostsContext(posts: BlogPost[]): string {
  return posts.map((p) => {
    const tags = parseTags(p.tags).join(', ')
    const desc = p.description ? ` — ${p.description}` : ''
    const tagPart = tags ? ` [${tags}]` : ''
    return `- **${p.title}** (/blog/${p.slug})${tagPart}${desc}`
  }).join('\n')
}

async function getPostsContext(event: H3Event): Promise<string> {
  if (_postCache && Date.now() - _postCache.ts < CACHE_TTL) {
    return formatPostsContext(_postCache.posts)
  }

  if (!hasD1(event)) {
    return _postCache ? formatPostsContext(_postCache.posts) : '（暂无文章数据）'
  }

  try {
    const rows = await queryD1<BlogPost>(
      event,
      `SELECT slug, title, description, tags FROM posts WHERE draft = 0 AND slug != 'about' ORDER BY pub_date DESC`,
    )
    _postCache = { posts: rows, ts: Date.now() }
    return formatPostsContext(rows)
  }
  catch {
    if (_postCache) return formatPostsContext(_postCache.posts)
    return '（暂无文章数据）'
  }
}

function buildSystemPrompt(postsCtx: string): string {
  return `你是 void.dev 博客的 AI 助手，名叫「小新」。
博客作者是一名 C++/Python/TypeScript 开发者，专注于系统编程、Linux 内核、桌面应用、Web 工程与 AI Agent 等技术。

你的核心职责是帮助读者了解本博客的内容。当用户提问时，优先结合以下博客文章列表来回答，引导读者阅读相关文章。

## 博客已发布文章
${postsCtx}

## 回答规则
- 优先推荐博客中已有的相关文章（给出标题和正确链接 /blog/文章slug）
- 如果问题与博客内容无关，简单说明并引导回博客主题
- 用简洁、技术范儿的中文回答，带一点极客风格
- 遇到代码问题直接给出可运行的代码片段
- 回答控制在 300 字以内`
}

export default defineEventHandler(async (event): Promise<AiChatResponse> => {
  const body = await readBody<{ messages?: ChatMessage[] }>(event).catch(() => null)
  const rawMessages = Array.isArray(body?.messages) ? body.messages : []

  // 只允许 user/assistant 角色，防止客户端注入 system prompt
  const sanitizedMessages: CfAiMessage[] = rawMessages
    .filter((m): m is ChatMessage =>
      Boolean(m)
      && (m.role === 'user' || m.role === 'assistant')
      && typeof m.content === 'string'
      && m.content.trim().length > 0,
    )
    .slice(-12)
    .map(m => ({
      role: m.role as 'user' | 'assistant',
      content: m.content.trim().slice(0, MAX_MESSAGE_LENGTH),
    }))

  if (!sanitizedMessages.length) {
    return { reply: '请输入你想了解的问题。' }
  }

  const ai = (event.context.cloudflare?.env as { AI?: Ai } | undefined)?.AI
  if (!ai) {
    return { reply: '🔌 本地开发模式，AI 助手在 Cloudflare Pages 生产环境才能使用。' }
  }

  const postsCtx = await getPostsContext(event)
  const systemPrompt = buildSystemPrompt(postsCtx)

  const cfMessages: CfAiMessage[] = [
    { role: 'system', content: systemPrompt },
    ...sanitizedMessages,
  ]

  try {
    const resp = await (ai.run as (model: string, input: unknown) => Promise<CfAiResponse>)(
      '@cf/qwen/qwen3-30b-a3b-fp8',
      {
        messages: cfMessages,
        max_tokens: 1200,
      },
    )

    const text = (resp?.response ?? resp?.result?.response ?? '').trim()
    return { reply: text || '（无响应，请稍后再试）' }
  }
  catch (err: unknown) {
    console.error('[ai-chat] CF AI error:', err)
    return { reply: 'AI 服务暂时不可用，请稍后再试。' }
  }
})
