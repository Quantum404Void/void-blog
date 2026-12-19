<template>
  <div
    aria-hidden="true"
    class="pointer-events-none fixed inset-x-0 top-0 h-[2px] w-full origin-left transition-none"
    :style="{
      zIndex: 'calc(var(--z-nav) + 10)',
      background: 'linear-gradient(to right, #00ff88, #00d4ff, #b44cff, #ff2d78)',
      boxShadow: '0 0 8px rgba(0,212,255,0.6)',
      transform: `scaleX(${progress})`,
    }"
  />
</template>

<script setup lang="ts">
defineOptions({ name: 'ReadingProgress' })

const progress = shallowRef(0)
let rafId = 0

function computeProgress() {
  rafId = 0
  const scrollTop = window.scrollY
  const docHeight = document.documentElement.scrollHeight - window.innerHeight
  progress.value = docHeight > 0 ? Math.min(1, Math.max(0, scrollTop / docHeight)) : 0
}

function scheduleUpdate() {
  if (rafId) return
  rafId = window.requestAnimationFrame(computeProgress)
}

onMounted(() => {
  window.addEventListener('scroll', scheduleUpdate, { passive: true })
  window.addEventListener('resize', scheduleUpdate, { passive: true })
  computeProgress()
})

onUnmounted(() => {
  window.removeEventListener('scroll', scheduleUpdate)
  window.removeEventListener('resize', scheduleUpdate)
  if (rafId) window.cancelAnimationFrame(rafId)
})
</script>
