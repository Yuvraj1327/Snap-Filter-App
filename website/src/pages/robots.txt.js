import { absoluteUrl } from '../config/pages.js'
import { site } from '../config/site.js'

// Until PUBLIC_SITE_URL is configured the site must not be crawled (see BaseLayout).
export function GET() {
  const body = site.siteUrlIsPlaceholder
    ? 'User-agent: *\nDisallow: /\n'
    : `User-agent: *\nAllow: /\n\nSitemap: ${absoluteUrl(site.siteUrl, '/sitemap.xml')}\n`
  return new Response(body, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } })
}
