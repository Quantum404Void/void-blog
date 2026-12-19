// server/utils/search.ts — FTS5 查询净化工具

/**
 * 将用户搜索词转换为安全的 FTS5 MATCH 查询。
 * 去除/隔离 FTS5 操作符（- ^ * " ( ) [ ] : 等），每个词加引号做前缀匹配。
 * 若没有有效词元则返回 null（调用方直接降级到 LIKE 查询）。
 */
export function buildFtsQuery(raw: string): string | null {
  const tokens = raw
    .replace(/["*^()[\]:{}<>~\\/|+=\-]/g, ' ')
    .split(/\s+/)
    .map(t => t.trim())
    .filter(Boolean)
    .slice(0, 8)

  if (!tokens.length) return null
  return tokens.map(t => `"${t}"*`).join(' ')
}
