import type { Post } from '~~/app/types/post'
import { calcWordCount } from '../utils/fts'

export const DEMO_POST_SLUG = 'building-a-resilient-nuxt-content-pipeline'

const demoContent = `真正可靠的内容页面，不是“Markdown 能变成 HTML”就结束了。它还要在数据库暂时不可用、JavaScript 尚未加载、语法高亮仍在下载时，依然保持正文可读、目录可跳、代码块可横向滚动且布局不抖动。

这篇文章沿着一条完整的请求链路，拆解如何把这些工程约束收敛进同一个设计：**服务端先交付稳定的结构与公式，客户端再增量叠加高亮和交互，任何单点失败都不遮住正文。**

> 好的渐进增强不是维护两套页面，而是让同一份内容在能力逐层就绪时平滑升级。

## 先定义可靠性的边界

写组件之前，先把文章页必须守住的基线写清楚：

| 阶段 | 必须立即可用 | 允许延迟增强 | 失败时的兜底 |
| --- | --- | --- | --- |
| SSR 响应 | 标题、摘要、正文、表格、KaTeX 公式、目录锚点 | Shiki 语法高亮、代码复制按钮 | 展示服务端结构化 HTML |
| Hydration | 导航、阅读进度条、目录联动、断点续读 | 阅读量、点赞、评论列表 | 正文与导航不受影响 |
| 增强完成 | 代码高亮、外链安全属性、语音朗读 | 非关键入场动效 | 静默回退，不弹阻断报错 |

按这个优先级划分后，所有工程决策都会变简单：Shiki 加载失败时代码依然可读；统计或评论接口超时时，文章照常打开。

:::tip 设计原则
把“内容抵达”当作基线，把动画、高亮与互动当作增益。不要让增益变成进入内容的门槛。
:::

## 服务端交付稳定的结构

在 Cloudflare Pages 边缘函数里，服务端渲染只做确定性、低开销的结构化转换：

1. 自动剔除正文开头与文章 \`title\` 重复的一级标题，避免页面出现双 \`<h1>\`；
2. 为 \`h2\` / \`h3\` 生成去重后的稳定锚点，让目录与页面内链接在 SSR 与客户端完全一致；
3. 将表格包进可横向滚动的容器，防止宽表在手机端撑破布局；
4. 直接在服务端完成 KaTeX 数学公式渲染，同时避开 \`$HOME\`、\`$PATH\` 或价格区间这类非公式文本。

~~~ts
export default defineEventHandler(async (event) => {
  const slug = getRouterParam(event, 'slug')
  if (!slug) {
    throw createError({ statusCode: 400, message: 'Missing slug' })
  }

  const post = await findPublishedPost(event, slug)
  return {
    ...post,
    content_html: renderServerPostMarkdown(post.content, post.title), // [!code highlight]
  }
})
~~~

### 为什么把 Shiki 留在客户端

Shiki 携带几十种语言语法定义，直接打包进边缘 Worker 会显著抬高冷启动时间与包体积。我们可以用一个简单的首屏到达时间预算衡量收益：

$$
T_{\\text{readable}} = T_{\\text{edge}} + T_{\\text{d1}} + T_{\\text{ssr}} \\ll T_{\\text{readable}} + T_{\\text{shiki}}
$$

把高亮延后到客户端后，用户看到首屏正文只取决于 $T_{\\text{edge}} + T_{\\text{d1}} + T_{\\text{ssr}}$，而不必等待全部语法包下载完毕。

~~~ts
const displayContent = computed(() =>
  renderedContent.value || post.value?.content_html || '',
)
~~~

这行回退逻辑非常朴素，却保证了一件事：无论客户端处于加载中、弱网还是高亮初始化异常，服务端渲染出的完整正文始终在 DOM 里。

## 客户端只做无闪烁的增量增强

挂载完成后再异步构建 Shiki 渲染器，且仅在结果确实变化时替换 HTML，并把复制按钮固定在代码块外层容器的右上角，避免横向滚动代码时按钮跟着滚走。

~~~ts
watch(
  () => [post.value?.content, post.value?.title] as const,
  async ([content, title]) => {
    if (!content) return

    const highlighted = await renderPost(content, title) // [!code ++]
    if (highlighted !== renderedContent.value) {
      renderedContent.value = highlighted
    }
  },
  { immediate: true },
)
~~~

:::warning 避免正文闪烁
不要在 Shiki 初始化前清空 \`renderedContent\` 或覆盖服务端 HTML。弱网环境下，那会让正文先出现、再空白、最后重新闪入。
:::

### 目录必须来自最终渲染结构

目录如果直接用正则扫原始 Markdown，很容易把代码块里的 \`# 注释\` 误判为标题，也无法处理同名小节。从最终渲染结果提取带唯一 \`id\` 的 \`h2\` / \`h3\`，才能让桌面端侧边目录和移动端抽屉目录始终精确对齐。

## 把失败隔离在功能边界内

阅读统计、点赞、评论和全文搜索都需要独立隔离：

- 统计接口失败时静默回退，不阻塞正文与目录；
- 评论输入在渲染前做协议白名单校验，拒绝 \`javascript:\` 等危险链接；
- 全文搜索先走 FTS5 词元净化查询，未命中或遇到 \`C++\` 这类符号词时自动回退到 \`LIKE\` 检索；
- 本地开发即使没有 D1 binding，也能通过内置示例文章验证完整阅读链路。

## 可访问性与阅读细节

技术博客最容易被忽略的往往不是配色，而是真实设备上的细节：

- 顶部阅读进度条铺满视口宽度，滚动时实时反馈当前位置；
- 移动端目录抽屉在点击章节或按下 \`Esc\` 后立即收起，触控目标不小于 44 × 44 像素；
- \`prefers-reduced-motion\` 下关闭平滑滚动与入场位移动画；
- 语音朗读自动跳过代码块与装饰元素，只朗读清洗后的正文；
- 全局快捷键（例如按 \`/\` 搜索）自动忽略编辑器与输入框，写作时绝不误触跳转。

:::info 上线前验证清单
1. 运行单元测试、\`nuxt typecheck\` 与生产构建，确认零错误退出。
2. 检查服务端渲染结果与客户端增强后的一致性，确认无重复 \`<h1>\` 与无 Hydration 警告。
3. 在 390px 移动端视口验证宽表格、长代码块、复制按钮与目录抽屉交互。
4. 在开启 \`prefers-reduced-motion\` 时确认无强制位移或滚动动画。
:::

可靠性很少来自某一个炫酷框架。它更常来自一组克制而清晰的工程优先级：**先让内容稳定抵达，再逐层叠加体验；先守住安全与可访问性底线，再做性能打磨。**
`

export const demoPost: Post = {
  slug: DEMO_POST_SLUG,
  title: '构建一条可靠的 Nuxt 内容管线：从 Markdown 到边缘渲染',
  description: '拆解个人技术博客的内容渲染管线：覆盖 SSR 结构化渲染、KaTeX 公式、Shiki 渐进高亮、安全隔离、可访问性与失败回退。',
  pub_date: '2026-07-10',
  updated_at: '2026-12-19',
  tags: ['Nuxt', 'Vue', 'Cloudflare', '工程实践'],
  draft: false,
  demo: true,
  word_count: calcWordCount(demoContent),
  content: demoContent,
}

export const demoPostSummary = {
  slug: demoPost.slug,
  title: demoPost.title,
  description: demoPost.description,
  pub_date: demoPost.pub_date,
  tags: demoPost.tags,
  draft: demoPost.draft,
  demo: true,
  word_count: demoPost.word_count,
}
