// The single reader of environment configuration for the website.
//
// Everything here ends up in public HTML, so only PUBLIC_* variables are used and no secret may
// ever be added. Nothing is invented: every optional value that is not configured is simply
// left out of the pages. Invalid values are ignored (and reported in `issues`), never guessed.

const PLAY_HOSTS = ['play.google.com']
const APPSTORE_HOSTS = ['apps.apple.com', 'itunes.apple.com']
// Obvious placeholders that must never be published as real links.
const PLACEHOLDER_HOSTS = ['example.com', 'example.org', 'example.net', 'localhost', 'your-domain.com']

const PLACEHOLDER_SITE_URL = 'http://localhost:4321'

export function loadSiteConfig(raw = {}) {
  const issues = []
  const text = (key) => String(raw[key] ?? '').trim()

  function url(key, { hosts } = {}) {
    const value = text(key)
    if (!value) return ''
    let parsed
    try {
      parsed = new URL(value)
    } catch {
      issues.push(`${key} is not a valid URL and was ignored.`)
      return ''
    }
    if (parsed.protocol !== 'https:') {
      issues.push(`${key} must start with https:// and was ignored.`)
      return ''
    }
    const host = parsed.hostname.toLowerCase()
    if (PLACEHOLDER_HOSTS.some((p) => host === p || host.endsWith(`.${p}`))) {
      issues.push(`${key} looks like a placeholder (${host}) and was ignored.`)
      return ''
    }
    if (hosts && !hosts.includes(host)) {
      issues.push(`${key} must point to ${hosts.join(' or ')} and was ignored.`)
      return ''
    }
    return parsed.toString()
  }

  function email(key) {
    const value = text(key)
    if (!value) return ''
    if (!/^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/.test(value) || /@(example\.(com|org|net)|your-domain\.com)$/i.test(value)) {
      issues.push(`${key} is not a usable email address and was ignored.`)
      return ''
    }
    return value
  }

  const siteUrlValue = (() => {
    const value = text('PUBLIC_SITE_URL')
    if (!value) return ''
    try {
      const parsed = new URL(value)
      if (!['https:', 'http:'].includes(parsed.protocol)) throw new Error('protocol')
      return parsed.origin + parsed.pathname.replace(/\/+$/, '')
    } catch {
      issues.push('PUBLIC_SITE_URL is not a valid URL and was ignored.')
      return ''
    }
  })()

  const phone = text('PUBLIC_CONTACT_PHONE')
  const phoneHref = phone.replace(/[^\d+]/g, '')
  if (phone && phoneHref.replace(/\D/g, '').length < 6) issues.push('PUBLIC_CONTACT_PHONE does not look like a phone number and was ignored.')

  return {
    appName: text('PUBLIC_APP_NAME') || 'Snap Filter App',
    // Without a real public URL, canonical links / sitemap would be wrong, so the site marks
    // itself noindex until PUBLIC_SITE_URL is set.
    siteUrl: siteUrlValue || PLACEHOLDER_SITE_URL,
    siteUrlIsPlaceholder: !siteUrlValue,
    ogImageUrl: url('PUBLIC_OG_IMAGE_URL'),
    company: {
      name: text('PUBLIC_COMPANY_NAME'),
      description: text('PUBLIC_COMPANY_DESCRIPTION'),
      address: text('PUBLIC_COMPANY_ADDRESS'),
    },
    stores: {
      googlePlay: url('PUBLIC_GOOGLE_PLAY_URL', { hosts: PLAY_HOSTS }),
      appStore: url('PUBLIC_APP_STORE_URL', { hosts: APPSTORE_HOSTS }),
    },
    contact: {
      supportEmail: email('PUBLIC_SUPPORT_EMAIL'),
      contactEmail: email('PUBLIC_CONTACT_EMAIL'),
      phone: phone && phoneHref.replace(/\D/g, '').length >= 6 ? phone : '',
      phoneHref: phone && phoneHref.replace(/\D/g, '').length >= 6 ? phoneHref : '',
      supportUrl: url('PUBLIC_SUPPORT_URL'),
      instagramUrl: url('PUBLIC_INSTAGRAM_URL'),
    },
    legal: {
      termsUrl: url('PUBLIC_TERMS_URL'),
      privacyUrl: url('PUBLIC_PRIVACY_URL'),
    },
    issues,
  }
}

export const site = loadSiteConfig(import.meta.env ?? {})

// Printed once per build/dev start so a wrong value is never silently dropped.
for (const issue of site.issues) console.warn(`[site config] ${issue}`)
if (site.siteUrlIsPlaceholder && import.meta.env?.PROD) {
  console.warn('[site config] PUBLIC_SITE_URL is not set: pages are marked noindex and robots.txt disallows crawling.')
}
