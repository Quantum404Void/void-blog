// plugins/shiki.client.ts
// Shiki 只在客户端初始化，完全不进入 SSR/Worker bundle
import {
  transformerMetaHighlight,
  transformerNotationDiff,
  transformerNotationFocus,
  transformerNotationHighlight,
  transformerNotationWordHighlight,
} from '@shikijs/transformers'
import MarkdownIt from 'markdown-it'
import type { MarkdownIt as MarkdownItInstance } from 'markdown-it'
import type { BundledLanguage } from 'shiki'
import { applySharedMarkdownRules, toSlug } from '~~/app/utils/markdown'

let _mdPromise: Promise<MarkdownItInstance> | null = null

function buildMd(): Promise<MarkdownItInstance> {
  if (_mdPromise) return _mdPromise

  _mdPromise = (async () => {
    const { createHighlighterCore } = await import('shiki/core')
    const { createJavaScriptRegexEngine } = await import('shiki/engine/javascript')
    const { fromHighlighter } = await import('@shikijs/markdown-it')

    // 所有语言一次性加载，避免 fromHighlighter 遇到未知语言时抛错导致整篇不渲染
    const hl = await createHighlighterCore({
      themes: [import('shiki/themes/github-dark-dimmed.mjs')],
      langs: [
        import('shiki/langs/c.mjs'),
        import('shiki/langs/cpp.mjs'),
        import('shiki/langs/python.mjs'),
        import('shiki/langs/typescript.mjs'),
        import('shiki/langs/javascript.mjs'),
        import('shiki/langs/bash.mjs'),
        import('shiki/langs/shellscript.mjs'),
        import('shiki/langs/json.mjs'),
        import('shiki/langs/yaml.mjs'),
        import('shiki/langs/toml.mjs'),
        import('shiki/langs/sql.mjs'),
        import('shiki/langs/rust.mjs'),
        import('shiki/langs/zig.mjs'),
        import('shiki/langs/go.mjs'),
        import('shiki/langs/java.mjs'),
        import('shiki/langs/markdown.mjs'),
        import('shiki/langs/html.mjs'),
        import('shiki/langs/css.mjs'),
        import('shiki/langs/vue.mjs'),
        import('shiki/langs/diff.mjs'),
        import('shiki/langs/ini.mjs'),
        import('shiki/langs/powershell.mjs'),
        import('shiki/langs/dockerfile.mjs'),
        import('shiki/langs/nginx.mjs'),
        import('shiki/langs/xml.mjs'),
        import('shiki/langs/csharp.mjs'),
        import('shiki/langs/cmake.mjs'),
        import('shiki/langs/astro.mjs'),
        import('shiki/langs/http.mjs'),
        import('shiki/langs/groovy.mjs'),
        import('shiki/langs/bat.mjs'),
      ],
      engine: createJavaScriptRegexEngine(),
    })

    const md = new MarkdownIt({ html: true, linkify: true, typographer: true })

    md.use(fromHighlighter(hl as Parameters<typeof fromHighlighter>[0], {
      theme: 'github-dark-dimmed',
      // 'text' 是 shiki 的 SpecialLanguage，类型签名只接受 BuiltinLanguage
      defaultLanguage: 'text' as BundledLanguage,
      fallbackLanguage: 'text' as BundledLanguage,
      transformers: [
        {
          pre(node) {
            const lang = this.options.lang
            if (lang && lang !== 'text' && lang !== 'plaintext') {
              node.properties['data-lang'] = lang
            }
            const cls = node.properties['class'] || ''
            node.properties['class'] = cls ? `${cls} has-line-numbers` : 'has-line-numbers'
          },
        },
        transformerNotationDiff(),
        transformerNotationHighlight(),
        transformerNotationFocus(),
        transformerNotationWordHighlight(),
        transformerMetaHighlight(),
      ],
    }))

    return applySharedMarkdownRules(md)
  })().catch((error) => {
    _mdPromise = null
    throw error
  })
  return _mdPromise
}

export default defineNuxtPlugin((nuxtApp) => {
  // 插件加载时立刻开始预热（后台默默 import），用户还在浏览首页时 Shiki 已经准备好
  nuxtApp.hook('app:created', () => {
    buildMd().catch(() => {})
  })
  return {
    provide: {
      buildMd,
      toSlug,
    },
  }
})
