/**
 * useReadingProgress — 文章阅读进度持久化 composable
 * 仅在客户端 onMounted 读取 localStorage，避免 SSR hydration mismatch。
 */

export interface ReadingProgress {
  /** 百分比 0-100 */
  pct: number
  /** 页面 Y 坐标 */
  y: number
}

const MIN_RECORD_PCT = 5
const MAX_RECORD_PCT = 95

export function useReadingProgress(slug: string) {
  const storageKey = `reading-progress-${slug}`
  const prefersReducedMotion = useReducedMotion()

  const bar = reactive({
    show: false,
    pct: 0,
    savedY: 0,
  })

  let lastSavedPct = -1
  let rafId = 0

  function saveProgress() {
    rafId = 0
    const docHeight = document.documentElement.scrollHeight - window.innerHeight
    if (docHeight <= 0) return
    const pct = Math.min(100, Math.max(0, Math.round((window.scrollY / docHeight) * 100)))
    if (pct <= MIN_RECORD_PCT || pct === lastSavedPct) return
    lastSavedPct = pct
    try {
      const payload: ReadingProgress = { pct, y: Math.round(window.scrollY) }
      window.localStorage.setItem(storageKey, JSON.stringify(payload))
    }
    catch {}
  }

  function onScroll() {
    if (rafId) return
    rafId = window.requestAnimationFrame(saveProgress)
  }

  function jumpToSaved() {
    window.scrollTo({
      top: bar.savedY,
      behavior: prefersReducedMotion.value ? 'auto' : 'smooth',
    })
    bar.show = false
  }

  onMounted(() => {
    try {
      const raw = window.localStorage.getItem(storageKey)
      if (raw) {
        const parsed = JSON.parse(raw) as Partial<ReadingProgress>
        if (
          typeof parsed.pct === 'number'
          && typeof parsed.y === 'number'
          && parsed.pct > MIN_RECORD_PCT
          && parsed.pct < MAX_RECORD_PCT
        ) {
          bar.pct = parsed.pct
          bar.savedY = parsed.y
          bar.show = true
        }
      }
    }
    catch {}

    window.addEventListener('scroll', onScroll, { passive: true })
  })

  onUnmounted(() => {
    window.removeEventListener('scroll', onScroll)
    if (rafId) window.cancelAnimationFrame(rafId)
  })

  return { bar, jumpToSaved }
}
