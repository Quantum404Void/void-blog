import { demoPost } from '../../content/demo-post'
import { hasD1, queryD1 } from '../../utils/d1'
import { parseTags } from '../../utils/response'

export default defineEventHandler(async (event) => {
  if (!hasD1(event)) {
    return Object.fromEntries(demoPost.tags.map(tag => [tag, 1]))
  }

  const rows = await queryD1<{ tags: string }>(event, "SELECT tags FROM posts WHERE draft=0 AND slug!='about'")
  const counts: Record<string, number> = {}
  for (const r of rows) {
    for (const t of parseTags(r.tags)) {
      counts[t] = (counts[t] || 0) + 1
    }
  }
  return counts
})
