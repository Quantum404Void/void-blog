// server/api/stats/index.get.ts
import type { PostRow } from '../../types/index'
import { demoPost } from '../../content/demo-post'
import { hasD1, queryD1 } from '../../utils/d1'
import { calcWordCount } from '../../utils/fts'
import { parseTags } from '../../utils/response'

export default defineEventHandler(async (event) => {
  if (!hasD1(event)) {
    const year = demoPost.pub_date.slice(0, 4)
    const month = demoPost.pub_date.slice(0, 7)
    const tagCounts = Object.fromEntries(demoPost.tags.map(tag => [tag, 1]))
    const wc = demoPost.word_count ?? calcWordCount(demoPost.content)
    return {
      totalPosts: 1,
      totalTags: demoPost.tags.length,
      byYear: { [year]: 1 },
      byMonth: { [month]: 1 },
      tagCounts,
      recentPosts: [{ slug: demoPost.slug, pub_date: demoPost.pub_date, tags: demoPost.tags }],
      totalWords: wc,
      longestPost: { slug: demoPost.slug, title: demoPost.title, wordCount: wc },
      shortestPost: { slug: demoPost.slug, title: demoPost.title, wordCount: wc },
      tagPosts: Object.fromEntries(demoPost.tags.map(tag => [tag, [demoPost.slug]])),
    }
  }

  const rows = await queryD1<PostRow>(
    event,
    "SELECT slug,pub_date,tags,word_count,content,title FROM posts WHERE draft=0 AND slug!='about' ORDER BY pub_date DESC",
  )
  const posts = rows.map(r => ({
    slug: r.slug,
    pub_date: r.pub_date,
    tags: parseTags(r.tags),
    wordCount: r.word_count && r.word_count > 0 ? r.word_count : calcWordCount(r.content || ''),
    title: r.title,
  }))

  const byYear: Record<string, number> = {}
  const byMonth: Record<string, number> = {}
  const tagCounts: Record<string, number> = {}
  const tagPosts: Record<string, string[]> = {}
  let totalWords = 0
  let longestPost = { slug: '', title: '', wordCount: 0 }
  let shortestPost = { slug: '', title: '', wordCount: Infinity }

  for (const p of posts) {
    const y = p.pub_date.slice(0, 4)
    if (y) byYear[y] = (byYear[y] || 0) + 1
    const m = p.pub_date.slice(0, 7)
    if (m) byMonth[m] = (byMonth[m] || 0) + 1
    for (const t of p.tags) {
      tagCounts[t] = (tagCounts[t] || 0) + 1
      tagPosts[t] = tagPosts[t] || []
      tagPosts[t].push(p.slug)
    }
    totalWords += p.wordCount
    if (p.wordCount > longestPost.wordCount) {
      longestPost = { slug: p.slug, title: p.title, wordCount: p.wordCount }
    }
    if (p.wordCount < shortestPost.wordCount) {
      shortestPost = { slug: p.slug, title: p.title, wordCount: p.wordCount }
    }
  }

  return {
    totalPosts: posts.length,
    totalTags: Object.keys(tagCounts).length,
    byYear,
    byMonth,
    tagCounts,
    recentPosts: posts.slice(0, 5).map(p => ({ slug: p.slug, pub_date: p.pub_date, tags: p.tags })),
    totalWords,
    longestPost: longestPost.slug ? longestPost : null,
    shortestPost: shortestPost.wordCount !== Infinity ? shortestPost : null,
    tagPosts,
  }
})
