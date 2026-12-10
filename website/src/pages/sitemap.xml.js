import { PAGES, absoluteUrl } from '../config/pages.js'
import { site } from '../config/site.js'
import { isIndexable } from '../lib/legal.js'

const LEGAL = new Set(['terms', 'privacy'])

// Lists the indexable pages. Legal pages that only say "will be published" are left out.
export function GET() {
  const pages = site.siteUrlIsPlaceholder ? [] : PAGES.filter((p) => !LEGAL.has(p.key) || isIndexable(p.key))
  const urls = pages.map((p) => `  <url><loc>${absoluteUrl(site.siteUrl, p.path)}</loc></url>`).join('\n')
  const body = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls}\n</urlset>\n`
  return new Response(body, { headers: { 'Content-Type': 'application/xml; charset=utf-8' } })
}
