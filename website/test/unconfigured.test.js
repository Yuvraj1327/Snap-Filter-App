// The site exactly as it ships: no store links, contact details or legal documents configured.
// It must stay honest (no fake links, no invented content) and keep itself out of search engines.

import assert from 'node:assert/strict'
import { after, before, describe, test } from 'node:test'

import { PAGE_PATHS, buildSite, canonical, fileFor, headings, hrefs, ids, meta, text, title } from './helpers.js'

let site
before(() => {
  site = buildSite()
})
after(() => site?.cleanup())

describe('every page', () => {
  test('all pages and the 404 page are generated', () => {
    for (const p of PAGE_PATHS) assert.ok(site.exists(fileFor(p)), p)
    assert.ok(site.exists('404.html'))
    assert.ok(site.exists('favicon.svg'))
  })

  test('unique titles and meta descriptions, one h1, no skipped heading levels', () => {
    const titles = new Set()
    const descriptions = new Set()
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      const t = title(html)
      const d = meta(html, 'description')
      assert.ok(t && t.includes('Snap Filter App'), `${p} title`)
      assert.ok(d && d.length >= 50 && d.length <= 200, `${p} description length ${d?.length}`)
      titles.add(t)
      descriptions.add(d)
      const h = headings(html)
      assert.equal(h.filter((n) => n === 1).length, 1, `${p} must have exactly one h1`)
      assert.equal(h[0], 1, `${p} must start with h1`)
      h.forEach((n, i) => i > 0 && assert.ok(n - h[i - 1] <= 1, `${p}: heading jumps from h${h[i - 1]} to h${n}`))
    }
    assert.equal(titles.size, PAGE_PATHS.length)
    assert.equal(descriptions.size, PAGE_PATHS.length)
  })

  test('basic structure: lang, viewport, landmarks, skip link, favicon, Open Graph', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.match(html, /<html lang="en">/, p)
      assert.match(html, /<meta name="viewport" content="width=device-width, initial-scale=1">/, p)
      assert.match(html, /<a class="skip-link" href="#main">/, p)
      assert.equal((html.match(/<main /g) ?? []).length, 1, p)
      assert.match(html, /<header /, p)
      assert.match(html, /<footer /, p)
      assert.match(html, /<link rel="icon" type="image\/svg\+xml" href="\/favicon.svg">/, p)
      for (const key of ['og:title', 'og:description', 'og:type', 'og:site_name', 'twitter:title']) assert.ok(meta(html, key), `${p} ${key}`)
      assert.equal(meta(html, 'og:title'), title(html), p)
      assert.equal(meta(html, 'og:image'), undefined, 'no OG image is invented')
    }
  })

  test('the 404 page is helpful and not indexed', () => {
    const html = site.read('404.html')
    assert.match(html, /Page not found/)
    assert.match(html, /noindex/)
    assert.ok(hrefs(html).includes('/'))
  })
})

describe('navigation and footer', () => {
  test('header (desktop + mobile menu) and footer link to every page, current page is marked', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      const header = html.match(/<header[\s\S]*?<\/header>/)[0]
      const footer = html.match(/<footer[\s\S]*?<\/footer>/)[0]
      for (const target of PAGE_PATHS.filter((x) => x !== '/')) {
        assert.ok(hrefs(header).includes(target), `${p} header -> ${target}`)
        assert.ok(hrefs(footer).includes(target), `${p} footer -> ${target}`)
      }
      assert.ok(hrefs(header).includes('/'))
      if (p !== '/') assert.match(header, new RegExp(`href="${p}" aria-current="page"`), `${p} current marker`)
    }
  })

  test('the mobile menu is a native <details>: works without JavaScript', () => {
    const html = site.page('/')
    assert.match(html, /<details class="nav-mobile" id="mobile-nav">\s*<summary aria-label="Menu">/)
    const mobile = html.match(/<details class="nav-mobile"[\s\S]*?<\/details>/)[0]
    assert.equal(hrefs(mobile).length, PAGE_PATHS.length)
  })

  test('no broken internal links or anchors, and every asset exists', () => {
    const files = ['404.html', ...PAGE_PATHS.map(fileFor)]
    for (const f of files) {
      const html = site.read(f)
      for (const href of hrefs(html)) {
        if (/^(https?:|mailto:|tel:)/.test(href)) continue
        const [path, hash] = href.split('#')
        const target = path === '' ? f : fileFor(path)
        assert.ok(site.exists(target), `${f}: broken link ${href}`)
        if (hash) assert.ok(ids(site.read(target)).has(hash), `${f}: missing anchor ${href}`)
      }
      for (const asset of [...html.matchAll(/(?:href|src)="(\/[^"#]*\.(?:css|js|svg|png|jpg|webp|ico))"/g)].map((m) => m[1])) {
        assert.ok(site.exists(asset.replace(/^\//, '')), `${f}: missing asset ${asset}`)
      }
    }
  })

  test('external links open safely', () => {
    for (const f of ['404.html', ...PAGE_PATHS.map(fileFor)]) {
      for (const tag of site.read(f).match(/<a [^>]*href="https?:[^>]*>/g) ?? []) {
        assert.match(tag, /rel="noopener noreferrer"/, `${f}: ${tag}`)
      }
    }
  })
})

describe('honesty: nothing is invented', () => {
  test('store buttons are not links without configured URLs, and no fake URL appears anywhere', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.doesNotMatch(html, /play\.google\.com|apps\.apple\.com|itunes\.apple\.com/, p)
      assert.doesNotMatch(html, /href="#"/, p)
    }
    const home = site.page('/')
    assert.equal((home.match(/class="store is-disabled"/g) ?? []).length >= 4, true) // hero, download section, footer: 2 each
    assert.match(home, /Coming soon on<\/span>\s*<span class="store__name">Google Play/)
    assert.match(home, /Coming soon on<\/span>\s*<span class="store__name">App Store/)
    assert.doesNotMatch(home, /<a [^>]*data-store=/)
  })

  test('no contact details are invented', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.doesNotMatch(html, /mailto:|tel:/, p)
    }
    assert.match(text(site.page('/contact/')), /Contact details have not been published yet/)
    assert.match(text(site.page('/support/')), /Support contact details have not been published yet/)
    assert.match(text(site.page('/about/')), /Company information has not been published yet/)
  })

  test('legal pages say "will be published" and contain no legal text, and are noindex', () => {
    for (const p of ['/terms/', '/privacy/']) {
      const html = site.page(p)
      assert.match(text(html), /will be published here once it has been approved/)
      assert.match(html, /noindex/)
      assert.equal((html.match(/<h2/g) ?? []).length, 0, `${p} must not contain document sections`)
    }
  })

  test('support page has no FAQ until approved FAQ content exists', () => {
    const html = site.page('/support/')
    assert.doesNotMatch(html, /Frequently asked questions|class="faq"/)
  })

  test('feature statuses match the content file and in-development features are not advertised as available', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const html = site.page('/features/')
    assert.equal(data.features.length, 9)
    for (const f of data.features) {
      const card = html.match(new RegExp(`<article class="card" id="${f.id}">[\\s\\S]*?</article>`))?.[0]
      assert.ok(card, `${f.id} card`)
      assert.match(card, f.status === 'available' ? /badge--available">Available</ : /badge--in-development">In development</, f.id)
    }
    for (const id of ['filters', 'live-preview', 'face-tracking', 'subscriptions']) {
      assert.equal(data.features.find((f) => f.id === id).status, 'in-development', `${id} is not complete in the app`)
    }
    assert.match(text(html), /still in development/)
  })

  test('the home page states the development status next to its highlights', () => {
    assert.match(text(site.page('/')), /still in development/)
  })
})

describe('SEO when the public site URL is not configured', () => {
  test('pages are noindex with no canonical or og:url; robots disallows; sitemap is empty', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.match(html, /<meta name="robots" content="noindex, nofollow">/, p)
      assert.equal(canonical(html), undefined, p)
      assert.equal(meta(html, 'og:url'), undefined, p)
    }
    assert.match(site.read('robots.txt'), /Disallow: \//)
    assert.doesNotMatch(site.read('sitemap.xml'), /<loc>/)
  })

  test('the build warns about the missing site URL', () => {
    assert.match(site.log, /PUBLIC_SITE_URL is not set/)
  })
})

describe('performance and browser compatibility', () => {
  test('no client JavaScript bundles; the only script is the tiny inline menu helper', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.doesNotMatch(html, /<script[^>]*\ssrc=/, p)
      assert.doesNotMatch(html, /type="module"/, p)
    }
    const script = site.page('/').match(/<script>([\s\S]*?)<\/script>/)[1]
    // ES5 only (no arrow functions, const/let, optional chaining, template strings) for old browsers.
    assert.doesNotMatch(script, /=>|\bconst\b|\blet\b|\?\.|`/)
    assert.ok(script.length < 1200)
  })

  test('the stylesheet avoids very new CSS and uses new features only as progressive enhancement', async () => {
    const { readFileSync } = await import('node:fs')
    const css = readFileSync(new URL('../src/styles/global.css', import.meta.url), 'utf8')
    for (const modern of [':has(', '@container', '@layer', 'subgrid', 'color-mix(', 'oklch(', 'text-wrap', ':is(', '@scope']) {
      assert.ok(!css.includes(modern), `uses ${modern}`)
    }
    assert.match(css, /@view-transition/) // optional: ignored by browsers that do not support it
    assert.match(css, /rgb\(255 255 255 \/ 94%\)/) // header background stays readable without backdrop-filter
  })
})
