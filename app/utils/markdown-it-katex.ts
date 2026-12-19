// app/utils/markdown-it-katex.ts
// Custom markdown-it plugin for KaTeX math rendering
// Supports: multi-line / single-line $$...$$ (display) and safe $...$ (inline)
import type { MarkdownIt } from 'markdown-it'
import katex from 'katex'

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;')
}

function renderMath(tex: string, displayMode: boolean): string {
  try {
    return katex.renderToString(tex, {
      displayMode,
      throwOnError: false,
      trust: false,
      strict: false,
    })
  }
  catch {
    return `<code class="katex-error">${escapeHtml(tex)}</code>`
  }
}

function isEscaped(src: string, pos: number): boolean {
  let backslashes = 0
  let i = pos - 1
  while (i >= 0 && src[i] === '\\') {
    backslashes++
    i--
  }
  return backslashes % 2 === 1
}

export function katexPlugin(md: MarkdownIt): void {
  // Block $$...$$ display math (single-line or multi-line)
  md.block.ruler.after('blockquote', 'katex_block', (state, startLine, endLine, silent) => {
    const startPos = state.bMarks[startLine]! + state.tShift[startLine]!
    const startMax = state.eMarks[startLine]!
    if (startPos + 2 > startMax) return false
    if (state.src.slice(startPos, startPos + 2) !== '$$') return false

    const firstLine = state.src.slice(startPos + 2, startMax).trim()

    // Single-line block: $$ ... $$
    if (firstLine.endsWith('$$') && firstLine.length > 2) {
      const tex = firstLine.slice(0, -2).trim()
      if (!tex) return false
      if (silent) return true

      const token = state.push('katex_block', 'div', 0)
      token.block = true
      token.content = tex
      token.map = [startLine, startLine + 1]
      token.markup = '$$'
      state.line = startLine + 1
      return true
    }

    // Multi-line block
    let nextLine = startLine
    let found = false
    let lastLineContent = ''

    while (++nextLine < endLine) {
      const pos = state.bMarks[nextLine]! + state.tShift[nextLine]!
      const max = state.eMarks[nextLine]!
      const lineText = state.src.slice(pos, max).trim()
      if (lineText.endsWith('$$')) {
        lastLineContent = lineText.slice(0, -2).trim()
        found = true
        break
      }
    }

    if (!found) return false
    if (silent) return true

    const middleLines = state.getLines(startLine + 1, nextLine, state.tShift[startLine]!, true)
    const parts = [firstLine, middleLines.trimEnd(), lastLineContent].filter(Boolean)
    const tex = parts.join('\n').trim()
    if (!tex) return false

    const token = state.push('katex_block', 'div', 0)
    token.block = true
    token.content = tex
    token.map = [startLine, nextLine + 1]
    token.markup = '$$'
    state.line = nextLine + 1
    return true
  }, { alt: ['paragraph', 'reference', 'blockquote', 'list'] })

  md.renderer.rules.katex_block = (tokens, idx) => {
    return `<div class="math-display">${renderMath(tokens[idx]!.content, true)}</div>\n`
  }

  // Inline $$...$$ display math
  md.inline.ruler.before('escape', 'katex_display', (state, silent) => {
    const start = state.pos
    if (state.src.slice(start, start + 2) !== '$$') return false
    if (isEscaped(state.src, start)) return false

    const endIdx = state.src.indexOf('$$', start + 2)
    if (endIdx === -1) return false

    const tex = state.src.slice(start + 2, endIdx).trim()
    if (!tex) return false

    if (!silent) {
      const token = state.push('katex_display', '', 0)
      token.content = tex
      token.markup = '$$'
    }

    state.pos = endIdx + 2
    return true
  })

  md.renderer.rules.katex_display = (tokens, idx) => {
    return `<div class="math-display">${renderMath(tokens[idx]!.content, true)}</div>`
  }

  // Inline $...$ math (Pandoc-style safe delimiters to avoid shell vars & currency)
  md.inline.ruler.before('escape', 'katex_inline', (state, silent) => {
    const src = state.src
    const start = state.pos
    if (src[start] !== '$' || src[start + 1] === '$') return false
    if (isEscaped(src, start)) return false

    // Opening $ cannot be preceded by ASCII word char (e.g. foo$bar)
    const prevChar = start > 0 ? src[start - 1]! : ''
    if (prevChar && /[A-Za-z0-9]/.test(prevChar)) return false

    // Opening $ cannot be followed by whitespace or newline
    const firstInner = src[start + 1]
    if (!firstInner || /\s/.test(firstInner)) return false

    let end = start + 1
    while (end < src.length) {
      const ch = src[end]
      if (ch === '\n') return false
      if (ch === '$' && !isEscaped(src, end)) {
        // Closing $ cannot be preceded by whitespace, cannot be followed by $$ or ASCII alphanumeric
        const beforeClose = src[end - 1]!
        const afterClose = src[end + 1] ?? ''
        if (!/\s/.test(beforeClose) && afterClose !== '$' && !/[A-Za-z0-9]/.test(afterClose)) {
          break
        }
      }
      end++
    }

    if (end >= src.length || src[end] !== '$') return false

    const tex = src.slice(start + 1, end)
    if (!tex.trim() || tex.includes('`')) return false

    if (!silent) {
      const token = state.push('katex_inline', '', 0)
      token.content = tex
      token.markup = '$'
    }

    state.pos = end + 1
    return true
  })

  md.renderer.rules.katex_inline = (tokens, idx) => {
    return renderMath(tokens[idx]!.content, false)
  }
}
