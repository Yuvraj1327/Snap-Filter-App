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
    assert.ok(site.exists('favicon.png') && site.exists('logo.png') && site.exists('apple-touch-icon.png'))
  })

  test('unique titles and meta descriptions, one h1, no skipped heading levels', () => {
    const titles = new Set()
    const descriptions = new Set()
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      const t = title(html)
      const d = meta(html, 'description')
      assert.ok(t && t.includes('New Looks'), `${p} title`)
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

  test('basic structure: lang, viewport, landmarks, skip link, favicon, Open Graph, logo in the header', () => {
    for (const p of PAGE_PATHS) {
      const html = site.page(p)
      assert.match(html, /<html lang="en">/, p)
      assert.match(html, /<meta name="viewport" content="width=device-width, initial-scale=1">/, p)
      assert.match(html, /<a class="skip-link" href="#main">/, p)
      assert.equal((html.match(/<main /g) ?? []).length, 1, p)
      assert.match(html, /<header /, p)
      assert.match(html, /<footer /, p)
      assert.match(html, /<img class="logo__img" src="\/logo.png"/, `${p} shows the logo`)
      assert.match(html, /<link rel="icon" type="image\/png" href="\/favicon.png">/, p)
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

describe('redesigned header, footer and home page', () => {
  test('the header has a "Get the app" button that jumps to the download section on every page', () => {
    for (const p of PAGE_PATHS) {
      const header = site.page(p).match(/<header[\s\S]*?<\/header>/)[0]
      assert.match(header, /<a class="button button--small site-header__cta" href="\/#download">Get the app<\/a>/, p)
    }
    const home = site.page('/')
    assert.match(home, /<section class="cta-band" id="download"/)
    assert.ok(ids(home).has('download'))
  })

  test('the footer groups its links (Explore / Legal) and ends with a copyright line and back-to-top', () => {
    const footer = site.page('/').match(/<footer[\s\S]*?<\/footer>/)[0]
    const group = (label) => footer.match(new RegExp(`aria-label="${label}"[\\s\\S]*?</nav>`))?.[0] ?? ''
    assert.deepEqual(hrefs(group('Footer')), ['/', '/features/', '/about/', '/contact/', '/support/'])
    assert.deepEqual(hrefs(group('Legal')), ['/terms/', '/privacy/'])
    assert.match(footer, /© \d{4} New Looks\. All rights reserved\./)
    assert.ok(hrefs(footer).includes('#main'))
    assert.match(footer, /<img src="\/logo.png" alt=""/)
  })

  test('the hero shows the supplied illustration with real dimensions, honest alt text and an existing file', () => {
    const home = site.page('/')
    const img = home.match(/<img src="\/hero-phones.jpg"[^>]*>/)?.[0]
    assert.ok(img, 'hero image')
    assert.match(img, /width="1082" height="724"/)
    assert.match(img, /alt="Illustration of the New Looks app/)
    assert.doesNotMatch(img, /screenshot/i, 'it is artwork, not a screenshot')
    assert.ok(site.exists('hero-phones.jpg'))
  })

  test('"Where the app is today" is built from features.json and links every feature to its card', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const home = site.page('/')
    const section = home.match(/<section class="section section--alt" aria-labelledby="today">[\s\S]*?<\/section>/)[0]
    const lists = [...section.matchAll(/<ul class="status-list">([\s\S]*?)<\/ul>/g)].map((m) => [...m[1].matchAll(/href="\/features\/#([^"]+)"/g)].map((x) => x[1]))
    assert.deepEqual(lists[0], data.features.filter((f) => f.status === 'available').map((f) => f.id))
    assert.deepEqual(lists[1], data.features.filter((f) => f.status !== 'available').map((f) => f.id))
    const features = site.page('/features/')
    for (const f of data.features) assert.ok(ids(features).has(f.id), `${f.id} anchor exists`)
    const available = data.features.filter((f) => f.status === 'available').length
    assert.match(text(home), new RegExp(`${available} features available now`))
  })

  test('the Features page groups cards under "Available now" and "In development"', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const html = site.page('/features/')
    const [available, rest] = html.split('id="group-in-development"')
    assert.match(available, /id="group-available"/)
    for (const f of data.features) {
      const inRest = rest.includes(`id="${f.id}"`)
      assert.equal(inRest, f.status !== 'available', `${f.id} is in the ${f.status} group`)
    }
  })

  test('contact, support and about pages keep their honest empty states with the new layout', () => {
    assert.match(text(site.page('/contact/')), /Contact details have not been published yet/)
    assert.match(text(site.page('/support/')), /Support contact details have not been published yet/)
    assert.match(text(site.page('/about/')), /Company information has not been published yet/)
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
    // every page, plus the "Get the app" shortcut to the download section
    assert.deepEqual([...hrefs(mobile)].sort(), [...PAGE_PATHS, '/#download'].sort())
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

  test('a legal document that is not approved says "will be published", contains no legal text, and is noindex', () => {
    const none = buildSite({ files: { 'src/content/legal/terms.md': '---\napproved: false\n---\n', 'src/content/legal/privacy.md': '---\napproved: false\n---\n' } })
    try {
      for (const p of ['/terms/', '/privacy/']) {
        const html = none.page(p)
        assert.match(text(html), /will be published here once it has been approved/)
        assert.match(html, /noindex/)
        assert.equal((html.match(/<h2/g) ?? []).length, 0, `${p} must not contain document sections`)
        assert.doesNotMatch(html, /On this page/)
      }
    } finally {
      none.cleanup()
    }
  })

  test('help content is shown only while it is marked approved', () => {
    const unapproved = buildSite({ files: { 'src/content/faq.json': JSON.stringify({ approved: false, categories: [{ id: 'x', title: 'Hidden', items: [{ question: 'Q?', answer: 'A.' }] }] }) } })
    try {
      const html = unapproved.page('/support/')
      assert.doesNotMatch(html, /class="faq"|Hidden|Browse help by topic/)
    } finally {
      unapproved.cleanup()
    }
  })

  test('the written help covers the app\'s real features, grouped by topic with working anchors', async () => {
    const { default: faq } = await import('../src/content/faq.json', { with: { type: 'json' } })
    const html = site.page('/support/')
    assert.equal(faq.approved, true)
    const topics = faq.categories.map((c) => c.id)
    assert.deepEqual(topics, ['account', 'camera', 'filters', 'subscription', 'preferences', 'referrals', 'notifications', 'privacy', 'problems'])
    for (const c of faq.categories) {
      assert.ok(ids(html).has(`help-${c.id}`), `${c.id} section`)
      assert.ok(hrefs(html).includes(`#help-${c.id}`), `${c.id} topic link`)
      assert.match(html, new RegExp(`<h2>${c.title.replace(/&/g, '&amp;')}</h2>`), c.title)
      for (const item of c.items) assert.ok(html.includes(`<summary>${item.question.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/'/g, '&#39;')}</summary>`), item.question)
    }
    assert.equal((html.match(/<details class="faq">/g) ?? []).length, faq.categories.reduce((n, c) => n + c.items.length, 0))
  })

  test('help never promises what the app cannot do yet, and features still in development carry a notice', async () => {
    const { default: faq } = await import('../src/content/faq.json', { with: { type: 'json' } })
    const { default: features } = await import('../src/content/features.json', { with: { type: 'json' } })
    const html = site.page('/support/')
    const body = text(html)
    // The app has no password-reset screen: the help must say so instead of describing one.
    assert.match(body, /does not have a "forgot password" screen yet/)
    assert.doesNotMatch(body, /reset (your )?password (link|email)|click.*forgot password/i)
    // No invented service levels or hours.
    assert.doesNotMatch(body, /within \d+ (hours?|days?)|24\/7|business hours|response time/i)
    for (const c of faq.categories.filter((x) => x.feature)) {
      const f = features.features.find((x) => x.id === c.feature)
      const section = html.match(new RegExp(`id="help-${c.id}"[\\s\\S]*?(?=<div class="faq-block"|<article class="card still-need"|<p class="muted status-note")`))[0]
      assert.equal(section.includes('is still in development'), f.status !== 'available', `${c.id} notice follows the feature status`)
    }
    const others = faq.categories.filter((x) => !x.feature)
    for (const c of others) {
      const section = html.match(new RegExp(`id="help-${c.id}"[\\s\\S]*?(?=<div class="faq-block"|<article class="card still-need"|<p class="muted status-note")`))[0]
      assert.ok(!section.includes('is still in development'), `${c.id} has no notice`)
    }
  })

  test('feature statuses match the content file and in-development features are not advertised as available', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const html = site.page('/features/')
    assert.equal(data.features.length, 9)
    for (const f of data.features) {
      const card = html.match(new RegExp(`<article class="card[^"]*" id="${f.id}">[\\s\\S]*?</article>`))?.[0]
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

describe('mobile friendliness of the built pages', () => {
  test('the viewport is set and nothing zooms or locks the page', () => {
    for (const p of [...PAGE_PATHS, '/404.html']) {
      const html = p === '/404.html' ? site.read('404.html') : site.page(p)
      assert.match(html, /<meta name="viewport" content="width=device-width, initial-scale=1">/, p)
      assert.doesNotMatch(html, /user-scalable=no|maximum-scale/, `${p}: pinch-zoom stays available`)
    }
  })

  test('every image has explicit dimensions (no layout jump while it loads) and alt text', () => {
    for (const p of PAGE_PATHS) {
      for (const tag of site.page(p).match(/<img [^>]*>/g) ?? []) {
        assert.match(tag, /\swidth="\d+"/, `${p}: ${tag}`)
        assert.match(tag, /\sheight="\d+"/, `${p}: ${tag}`)
        assert.match(tag, /\salt="/, `${p}: ${tag}`)
      }
    }
  })

  test('the only inline styles are the progress bar width; layout comes from the stylesheet', () => {
    for (const p of PAGE_PATHS) {
      for (const style of site.page(p).match(/ style="[^"]*"/g) ?? []) assert.match(style, /^ style="width: \d+%"$/, `${p}: ${style}`)
    }
  })

  test('pages use no tables or embedded frames that would overflow a phone', () => {
    for (const p of PAGE_PATHS) assert.doesNotMatch(site.page(p), /<table|<iframe|<embed|<object/, p)
  })

  test('long unbroken text (emails, URLs) can wrap instead of widening the page', async () => {
    const { readFileSync } = await import('node:fs')
    const css = readFileSync(new URL('../src/styles/global.css', import.meta.url), 'utf8')
    for (const selector of ['.contact-list p', '.support-contact__actions .button', '.site-footer li a', '.legal-contact__list', '.prose', 'address']) {
      assert.match(css, new RegExp(`${selector.replace(/[.[\]()]/g, '\\$&')}[^{]*\\{[^}]*overflow-wrap:\\s*(anywhere|break-word)`), selector)
    }
  })
})
