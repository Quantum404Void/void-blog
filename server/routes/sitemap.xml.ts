import { demoPost } from '../content/demo-post'
import { hasD1, queryD1 } from '../utils/d1'
import { escapeXml } from '../utils/og'

export default defineEventHandler(async (event) => {
  const rows = hasD1(event)
    ? await queryD1<{
      slug: string; pub_date: string; updated_at: string
    }>(event, "SELECT slug,pub_date,updated_at FROM posts WHERE draft=0 AND slug!='about' ORDER BY pub_date DESC")
    : [{ slug: demoPost.slug, pub_date: demoPost.pub_date, updated_at: demoPost.updated_at ?? '' }]

  const config = useRuntimeConfig()
  const base = (config.public.siteUrl as string).replace(/\/+$/, '')

  const staticUrls = [
    { loc: `${base}/`, priority: '1.0', changefreq: 'daily' },
    { loc: `${base}/blog`, priority: '0.9', changefreq: 'daily' },
    { loc: `${base}/explore`, priority: '0.7', changefreq: 'weekly' },
    { loc: `${base}/about`, priority: '0.6', changefreq: 'monthly' },
    { loc: `${base}/lab`, priority: '0.6', changefreq: 'monthly' },
    { loc: `${base}/xuanwei`, priority: '0.5', changefreq: 'monthly' },
  ]

  const staticXml = staticUrls.map(u => `
  <url>
    <loc>${escapeXml(u.loc)}</loc>
    <priority>${u.priority}</priority>
    <changefreq>${u.changefreq}</changefreq>
  </url>`).join('')

  const postXml = rows.map((r) => {
    const lastmod = (r.updated_at || r.pub_date || '').slice(0, 10)
    return `
  <url>
    <loc>${escapeXml(`${base}/blog/${encodeURIComponent(r.slug)}`)}</loc>${lastmod ? `\n    <lastmod>${escapeXml(lastmod)}</lastmod>` : ''}
    <priority>0.8</priority>
    <changefreq>monthly</changefreq>
  </url>`
  }).join('')

  const xml = `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${staticXml}${postXml}
</urlset>`

  setHeader(event, 'Content-Type', 'application/xml; charset=utf-8')
  return xml
})
