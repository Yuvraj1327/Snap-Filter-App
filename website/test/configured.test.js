// The site once the client has supplied store links, contact details and approved content.

import assert from 'node:assert/strict'
import { after, before, describe, test } from 'node:test'

import { PAGE_PATHS, buildSite, canonical, hrefs, ids, meta, text, title } from './helpers.js'

const PLAY = 'https://play.google.com/store/apps/details?id=com.acme.snap'
const STORE = 'https://apps.apple.com/in/app/snap/id123456789'
const SITE = 'https://www.snap-filter.test'

const env = {
  PUBLIC_SITE_URL: SITE,
  PUBLIC_GOOGLE_PLAY_URL: PLAY,
  PUBLIC_APP_STORE_URL: STORE,
  PUBLIC_SUPPORT_EMAIL: 'support@snap-filter.test',
  PUBLIC_CONTACT_EMAIL: 'hello@snap-filter.test',
  PUBLIC_CONTACT_PHONE: '+91 98765 43210',
  PUBLIC_SUPPORT_URL: 'https://help.snap-filter.test/',
  PUBLIC_INSTAGRAM_URL: 'https://instagram.com/snapfilter',
  PUBLIC_COMPANY_NAME: 'Acme Studio <b>&</b> Co',
  PUBLIC_COMPANY_DESCRIPTION: 'We build camera apps.',
  PUBLIC_COMPANY_ADDRESS: '1 Test Street\nTest City',
  PUBLIC_OG_IMAGE_URL: 'https://www.snap-filter.test/og.png',
  PUBLIC_PRIVACY_URL: 'https://legal.snap-filter.test/privacy',
}

const files = {
  'src/content/legal/privacy.md': '---\napproved: false\n---\n',
  'src/content/legal/terms.md': '---\napproved: true\nlastUpdated: "1 January 2027"\n---\n\n## 1. Using the app\n\nApproved terms body for tests.\n',
  'src/content/faq.json': JSON.stringify({ approved: true, items: [{ question: 'How do I log in?', answer: 'Use your email and password.' }] }),
}

let site
before(() => {
  site = buildSite({ env, files })
})
after(() => site?.cleanup())

describe('store links', () => {
  test('Google Play and App Store buttons link to the configured URLs on the home page (hero and download section) and in every footer', () => {
    const home = site.page('/')
    for (const store of [['google-play', PLAY], ['app-store', STORE]]) {
      const tags = home.match(new RegExp(`<a class="store" href="[^"]*"[^>]*data-store="${store[0]}"[^>]*>`, 'g')) ?? []
      assert.equal(tags.length, 3, `${store[0]}: hero + download section + footer`)
      for (const tag of tags) {
        assert.ok(tag.includes(`href="${store[1]}"`), tag)
        assert.match(tag, /target="_blank" rel="noopener noreferrer"/)
      }
    }
    for (const p of PAGE_PATHS) {
      const footer = site.page(p).match(/<footer[\s\S]*?<\/footer>/)[0]
      assert.ok(hrefs(footer).includes(PLAY) && hrefs(footer).includes(STORE), `${p} footer`)
    }
    assert.doesNotMatch(home, /is-disabled/)
  })

  test('only one store configured: the other stays "coming soon"', () => {
    const one = buildSite({ env: { PUBLIC_GOOGLE_PLAY_URL: PLAY, PUBLIC_APP_STORE_URL: 'https://example.com/fake' } })
    try {
      const home = one.page('/')
      assert.ok(hrefs(home).includes(PLAY))
      assert.doesNotMatch(home, /example\.com/)
      assert.match(home, /Coming soon on<\/span>\s*<span class="store__name">App Store/)
      assert.match(one.log, /PUBLIC_APP_STORE_URL looks like a placeholder/)
    } finally {
      one.cleanup()
    }
  })
})

describe('contact links', () => {
  test('contact page: mailto, tel, support site, Instagram and address', () => {
    const html = site.page('/contact/')
    const links = hrefs(html)
    for (const l of ['mailto:support@snap-filter.test', 'mailto:hello@snap-filter.test', 'tel:+919876543210', 'https://help.snap-filter.test/', 'https://instagram.com/snapfilter']) {
      assert.ok(links.includes(l), l)
    }
    assert.match(html, /<address>1 Test Street\nTest City<\/address>/)
    assert.doesNotMatch(text(html), /have not been published/)
  })

  test('support page links the support email with a subject; footer shows contact links', () => {
    const support = site.page('/support/')
    assert.ok(hrefs(support).includes('mailto:support@snap-filter.test?subject=New%20Looks%20support'))
    assert.ok(hrefs(site.page('/')).includes('mailto:support@snap-filter.test'))
  })

  test('configured text is HTML-escaped', () => {
    const html = site.page('/about/')
    assert.doesNotMatch(html, /<b>&<\/b>/)
    assert.match(html, /Acme Studio &lt;b&gt;&amp;&lt;\/b&gt; Co/)
    assert.match(text(site.page('/')), /© \d{4} Acme Studio <b>&<\/b> Co/)
  })
})

describe('contact and help pages with real details', () => {
  const one = {
    PUBLIC_SUPPORT_EMAIL: 'owner@example.test',
    PUBLIC_CONTACT_EMAIL: 'owner@example.test',
    PUBLIC_CONTACT_PHONE: '+91 72359 66955',
  }
  let single
  before(() => { single = buildSite({ env: one }) })
  after(() => single?.cleanup())

  test('the same address for support and general enquiries is shown once, with a phone card', () => {
    const page = single.page('/contact/')
    const html = page.match(/<main[\s\S]*<\/main>/)[0] // the footer also lists the address
    assert.equal((html.match(/class="contact-list__title">Email</g) ?? []).length, 1)
    assert.doesNotMatch(html, /Support email|General enquiries/)
    assert.equal((html.match(/>owner@example\.test</g) ?? []).length, 1)
    assert.ok(hrefs(html).includes('tel:+917235966955'))
    assert.match(text(html), /\+91 72359 66955/)
  })

  test('the contact page offers ready-made emails for each topic, with an encoded subject and a bug-report template', () => {
    const links = hrefs(single.page('/contact/')).filter((h) => h.startsWith('mailto:owner@example.test?subject='))
    const subjects = links.map((h) => decodeURIComponent(h.match(/subject=([^&]*)/)[1]))
    assert.deepEqual(subjects, ['New Looks support', 'New Looks feedback', 'New Looks problem report', 'New Looks account question'])
    const report = decodeURIComponent(links[2].split('&body=')[1])
    assert.match(report, /Phone model and Android or iOS version/)
    assert.match(report, /App version/)
    assert.doesNotMatch(report, /password/i, 'the template never asks for a password')
  })

  test('the support page has email and phone buttons, and its topic links reach every section', () => {
    const html = single.page('/support/')
    assert.ok(hrefs(html).includes('mailto:owner@example.test?subject=New%20Looks%20support'))
    assert.ok(hrefs(html).includes('tel:+917235966955'))
    assert.match(html, /Still need help\?/)
    for (const href of hrefs(html).filter((h) => h.startsWith('#help-'))) assert.ok(ids(html).has(href.slice(1)), href)
  })

  test('a flat FAQ list (the old format) still renders', () => {
    const flat = buildSite({ files: { 'src/content/faq.json': JSON.stringify({ approved: true, items: [{ question: 'How do I log in?', answer: 'Use your email and password.' }] }) } })
    try {
      assert.match(flat.page('/support/'), /<details class="faq">\s*<summary>How do I log in\?<\/summary>/)
    } finally {
      flat.cleanup()
    }
  })
})

describe('approved content', () => {
  test('approved Terms render as a readable document with its date; the page is indexable', () => {
    const html = site.page('/terms/')
    assert.match(html, /<article class="prose legal">/)
    assert.match(html, /<h2[^>]*>1\. Using the app<\/h2>/)
    assert.match(text(html), /Approved terms body for tests\./)
    assert.match(text(html), /Last updated: 1 January 2027/)
    assert.doesNotMatch(html, /noindex/)
    assert.doesNotMatch(text(html), /will be published/)
  })

  test('a configured public legal URL is linked when there is no approved text', () => {
    const html = site.page('/privacy/')
    assert.ok(hrefs(html).includes('https://legal.snap-filter.test/privacy'))
    assert.doesNotMatch(html, /noindex/)
    assert.doesNotMatch(text(html), /will be published/)
  })

  test('approved FAQ is shown on the support page', () => {
    const html = site.page('/support/')
    assert.match(html, /<details class="faq">\s*<summary>How do I log in\?<\/summary>/)
  })
})

describe('SEO when configured', () => {
  test('canonical, og:url, og:image and twitter card use the public URL; indexable', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.equal(canonical(html), `${SITE}${p}`, p)
      assert.equal(meta(html, 'og:url'), `${SITE}${p}`, p)
      assert.equal(meta(html, 'og:image'), 'https://www.snap-filter.test/og.png')
      assert.equal(meta(html, 'twitter:card'), 'summary_large_image')
      assert.doesNotMatch(html, /noindex/, p)
      assert.ok(title(html))
    }
  })

  test('robots.txt allows crawling and points to the sitemap; the sitemap lists every page once', () => {
    const robots = site.read('robots.txt')
    assert.match(robots, /Allow: \//)
    assert.match(robots, new RegExp(`Sitemap: ${SITE}/sitemap.xml`))
    const locs = [...site.read('sitemap.xml').matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1])
    assert.deepEqual(locs.sort(), PAGE_PATHS.map((p) => `${SITE}${p}`).sort())
  })

  test('sitemap leaves out a legal page that has neither approved text nor a URL', () => {
    const partial = buildSite({ env: { PUBLIC_SITE_URL: SITE }, files: { 'src/content/legal/terms.md': '---\napproved: false\n---\n', 'src/content/legal/privacy.md': '---\napproved: false\n---\n' } })
    try {
      const locs = [...partial.read('sitemap.xml').matchAll(/<loc>([^<]+)<\/loc>/g)].map((m) => m[1])
      assert.equal(locs.length, 5)
      assert.ok(!locs.some((l) => l.endsWith('/terms/') || l.endsWith('/privacy/')))
    } finally {
      partial.cleanup()
    }
  })
})
