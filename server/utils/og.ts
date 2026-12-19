// server/utils/og.ts — OG SVG 文本折行与 XML 转义

export function escapeXml(str: string): string {
  return str
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;')
}

/**
 * 按视觉宽度折行（CJK / 全角字符按 2 宽度，ASCII 按 1 宽度），支持最大行数截断。
 */
export function wrapOgText(text: string, maxUnits: number, maxLines = 3): string[] {
  const clean = text.trim().replace(/\s+/g, ' ')
  if (!clean) return []

  const lines: string[] = []
  let cur = ''
  let curWidth = 0

  for (const char of clean) {
    const w = /[\u2e80-\u9fff\uf900-\ufaff\uff00-\uffef]/.test(char) ? 2 : 1
    if (curWidth + w > maxUnits && cur) {
      if (lines.length === maxLines - 1) {
        lines.push(`${cur.slice(0, Math.max(1, cur.length - 1)).trimEnd()}…`)
        return lines
      }
      lines.push(cur.trimEnd())
      cur = char === ' ' ? '' : char
      curWidth = char === ' ' ? 0 : w
      continue
    }
    cur += char
    curWidth += w
  }

  if (cur.trim()) lines.push(cur.trimEnd())
  return lines
}
