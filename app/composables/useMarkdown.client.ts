// composables/useMarkdown.client.ts
// SSR: 不存在（.client.ts 不加入服务端 bundle）
// Client: 通过 nuxtApp.$buildMd 使用 Shiki
import type { MarkdownIt as MarkdownItInstance } from 'markdown-it'
import { renderArticleMarkdown, toSlug } from '~/utils/markdown'

export function useMarkdown() {
  const nuxtApp = useNuxtApp()
  const buildMd = nuxtApp.$buildMd as () => Promise<MarkdownItInstance>

  async function renderPost(content: string, title?: string): Promise<string> {
    const md = await buildMd()
    return renderArticleMarkdown(md, content, title)
  }

  return {
    buildMd,
    renderPost,
    toSlug,
  }
}
