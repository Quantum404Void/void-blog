<template>
  <nav v-if="headings.length > 0" class="toc" aria-label="文章章节">
    <p class="toc-title"><span style="color:var(--color-neon-green)">&#9658;</span> 本文目录</p>
    <ul>
      <li
        v-for="h in headings"
        :key="h.slug"
        :class="['toc-item', `toc-h${h.depth}`, { active: activeSlug === h.slug }]"
      >
        <a :href="`#${h.slug}`" :title="h.text" @click.prevent="scrollTo(h.slug)">
          <span v-if="h.depth === 3" class="toc-h3-dot">·</span>
          <span class="truncate">{{ h.text }}</span>
        </a>
      </li>
    </ul>
  </nav>
</template>

<script setup lang="ts">
defineOptions({ name: 'TableOfContents' })

interface Heading { depth: number; slug: string; text: string }
const props = defineProps<{ headings: Heading[] }>()
const emit = defineEmits<{ select: [slug: string] }>()

const activeSlug = shallowRef('')
const prefersReducedMotion = useReducedMotion()
let rafId = 0

function scrollTo(slug: string) {
  const el = document.getElementById(slug)
  if (el) {
    const y = el.getBoundingClientRect().top + window.scrollY - 80
    window.scrollTo({ top: Math.max(0, y), behavior: prefersReducedMotion.value ? 'auto' : 'smooth' })
    activeSlug.value = slug
  }
  emit('select', slug)
}

function updateActiveHeading() {
  rafId = 0
  const pairs = props.headings
    .map(h => ({ slug: h.slug, el: document.getElementById(h.slug) }))
    .filter((item): item is { slug: string; el: HTMLElement } => Boolean(item.el))

  if (!pairs.length) {
    activeSlug.value = props.headings[0]?.slug ?? ''
    return
  }

  const threshold = window.scrollY + 120
  for (let i = pairs.length - 1; i >= 0; i--) {
    const item = pairs[i]!
    const top = item.el.getBoundingClientRect().top + window.scrollY
    if (top <= threshold) {
      activeSlug.value = item.slug
      return
    }
  }
  activeSlug.value = pairs[0]!.slug
}

function scheduleUpdate() {
  if (rafId) return
  rafId = window.requestAnimationFrame(updateActiveHeading)
}

watch(() => props.headings, () => {
  nextTick(updateActiveHeading)
})

onMounted(() => {
  window.addEventListener('scroll', scheduleUpdate, { passive: true })
  window.addEventListener('resize', scheduleUpdate, { passive: true })
  updateActiveHeading()
})

onUnmounted(() => {
  window.removeEventListener('scroll', scheduleUpdate)
  window.removeEventListener('resize', scheduleUpdate)
  if (rafId) window.cancelAnimationFrame(rafId)
})
</script>

<style scoped>
.toc {
  position: sticky;
  top: 5rem;
  max-height: calc(100vh - 7rem);
  overflow-y: auto;
  font-size: 0.75rem;
  font-family: var(--font-mono);
  padding: 0.25rem 0 0.25rem 1rem;
  border-left: 1px solid var(--color-void-border);
  scrollbar-width: thin;
  scrollbar-color: rgba(0,212,255,0.2) transparent;
}
.toc-title {
  font-size: 0.75rem;
  color: var(--color-text-muted);
  margin-bottom: 0.75rem;
  display: flex;
  align-items: center;
  gap: 0.4rem;
}
.toc ul { list-style: none; padding: 0; margin: 0; }
.toc-item { margin: 0.1rem 0; }
.toc-item a {
  color: var(--color-text-muted);
  text-decoration: none;
  line-height: 1.55;
  display: flex;
  align-items: baseline;
  gap: 0.25rem;
  transition: color 0.15s, padding-left 0.15s;
  padding: 0.45rem 0.5rem;
  font-size: 0.75rem;
  min-width: 0;
}
.toc-item.active a {
  color: var(--color-neon-cyan);
  background: rgba(0,212,255,0.07);
  padding-left: 0.75rem;
  border-radius: 0.375rem;
}
.toc-item a:hover {
  color: var(--color-text-secondary);
  padding-left: 0.75rem;
}
.toc-h3 a {
  padding-left: 1.25rem;
  font-size: 0.7rem;
  opacity: 0.85;
}
.toc-h3.active a {
  padding-left: 1.5rem;
  opacity: 1;
  color: var(--color-neon-cyan);
}
.toc-h3 a:hover {
  padding-left: 1.5rem;
  opacity: 1;
}
.toc-h3-dot {
  color: var(--color-void-muted);
  flex-shrink: 0;
  font-size: 0.8rem;
}
</style>
