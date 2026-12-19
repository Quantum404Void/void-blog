// composables/useCanonical.ts
export function useCanonical(path: string = '') {
  const { siteUrl } = useSiteConfig()
  useHead({
    link: [{ key: 'canonical', rel: 'canonical', href: `${siteUrl}${path}` }],
  })
}
