/**
 * useCodeCopy — 为 .prose 内 Shiki 代码块注入固定在右上角的复制按钮
 * 通过 .code-block-wrap 外壳固定按钮位置，避免代码横向滚动时按钮滚出视口。
 */
export function useCodeCopy() {
  function attachCopyButtons(container: HTMLElement | null) {
    if (!container) return
    container.querySelectorAll<HTMLElement>('pre.shiki').forEach((pre) => {
      let wrap = pre.parentElement
      if (!wrap || !wrap.classList.contains('code-block-wrap')) {
        wrap = document.createElement('div')
        wrap.className = 'code-block-wrap'
        if (pre.hasAttribute('data-lang')) {
          wrap.dataset.hasLang = '1'
        }
        pre.parentNode?.insertBefore(wrap, pre)
        wrap.appendChild(pre)
      }

      if (wrap.querySelector('.copy-btn')) return

      const btn = document.createElement('button')
      btn.type = 'button'
      btn.className = 'copy-btn'
      btn.setAttribute('aria-label', '复制代码')
      btn.setAttribute('title', '复制代码')
      btn.innerHTML = `${iconCopy}<span class="copy-label">copy</span>`

      let resetTimer: ReturnType<typeof setTimeout> | undefined

      btn.addEventListener('click', async () => {
        const code = (pre.querySelector('code')?.innerText ?? pre.innerText).replace(/\n$/, '')
        try {
          await navigator.clipboard.writeText(code)
        }
        catch {
          const ta = Object.assign(document.createElement('textarea'), {
            value: code,
            style: 'position:fixed;opacity:0;pointer-events:none',
          })
          document.body.appendChild(ta)
          ta.select()
          document.execCommand('copy')
          ta.remove()
        }

        btn.dataset.copied = '1'
        btn.innerHTML = `${iconCheck}<span class="copy-label">copied!</span>`
        if (resetTimer) clearTimeout(resetTimer)
        resetTimer = setTimeout(() => {
          delete btn.dataset.copied
          btn.innerHTML = `${iconCopy}<span class="copy-label">copy</span>`
        }, 2000)
      })

      wrap.appendChild(btn)
    })
  }

  return { attachCopyButtons }
}

const iconCopy = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>`
const iconCheck = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="20 6 9 17 4 12"/></svg>`
