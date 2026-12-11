// The About Us page: written from what is true of the product, with progress taken from the same
// feature statuses as the Features page.

import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { after, before, describe, test } from 'node:test'

import { buildSite, headings, hrefs, ids, text } from './helpers.js'

const read = (rel) => readFileSync(new URL(rel, import.meta.url), 'utf8')
let site
before(() => {
  site = buildSite()
})
after(() => site?.cleanup())

describe('About Us', () => {
  test('tells the story in sections: aim, how it works, what we stand for, progress, company, download', () => {
    const html = site.page('/about/')
    const body = text(html)
    for (const h of ['How it works', 'What we stand for', 'Where we are today', 'The company', 'Download']) assert.ok(body.includes(h), h)
    assert.match(body, /New Looks is a camera app built around real-time AR face filters, made for Android and iOS\./)
    const levels = headings(html)
    assert.equal(levels.filter((n) => n === 1).length, 1)
    levels.forEach((n, i) => i > 0 && assert.ok(n - levels[i - 1] <= 1, `heading jumps from h${levels[i - 1]} to h${n}`))
  })

  test('each "how it works" step shows a status that follows the features it relies on', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const { default: copy } = await import('../src/content/copy.json', { with: { type: 'json' } })
    const status = Object.fromEntries(data.features.map((f) => [f.id, f.status]))
    const html = site.page('/about/')
    const steps = [...html.matchAll(/<li class="card step">([\s\S]*?)<\/li>/g)].map((m) => m[1])
    assert.equal(steps.length, copy.about.steps.length)
    copy.about.steps.forEach((s, i) => {
      const expected = s.features.every((id) => status[id] === 'available') ? 'available' : 'in-development'
      assert.match(steps[i], new RegExp(`badge--${expected}"`), `step "${s.title}" is ${expected}`)
      for (const id of s.features) assert.ok(id in status, `step "${s.title}" refers to a real feature (${id})`)
    })
    // The camera works today; filters are not finished, so the "Try a filter" step must not claim otherwise.
    assert.match(steps[0], /badge--available/)
    assert.match(steps[1], /badge--in-development/)
  })

  test('the progress figure and bar are computed from features.json, not typed in', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const available = data.features.filter((f) => f.status === 'available').length
    const percent = Math.round((available / data.features.length) * 100)
    const html = site.page('/about/')
    assert.match(text(html), new RegExp(`${available} of ${data.features.length} features are available now`))
    assert.match(html, new RegExp(`aria-label="${available} of ${data.features.length} features available"`))
    assert.match(html, new RegExp(`style="width: ${percent}%"`))
  })

  test('every "what we stand for" card links somewhere that exists, including the section anchors', () => {
    const html = site.page('/about/')
    const cards = [...html.matchAll(/<article class="card card--feature">[\s\S]*?<\/article>/g)].map((m) => m[0])
    assert.equal(cards.length, 5)
    for (const card of cards) {
      const [href] = hrefs(card)
      const [path, hash] = href.split('#')
      assert.ok(site.exists(`${path.replace(/^\//, '')}index.html`), href)
      if (hash) assert.ok(ids(site.read(`${path.replace(/^\//, '')}index.html`)).has(hash), `${href} anchor exists`)
    }
  })

  test('the promises are the ones the Privacy Policy and the app itself make', () => {
    const body = text(site.page('/about/'))
    const privacy = read('../src/content/legal/privacy.md')
    const plist = read('../../mobile/ios/Runner/Info.plist')
    assert.match(body, /Photos you take stay on your device\. The app never uploads them automatically\./)
    assert.match(privacy, /never uploaded automatically/)
    assert.match(plist, /never uploaded automatically/)
    assert.match(body, /Your face is analysed on your device while the camera is open\. We do not store it or send it to our servers\./)
    assert.match(privacy, /do not store faces or face measurements and we do not send them to our servers/)
    assert.match(body, /English or Hindi/)
    assert.match(read('../../mobile/lib/features/localization/supported_languages.dart'), /Hindi|हिन्दी/)
  })

  test('nothing is invented: no founding year, team size, user numbers, awards or company claims', () => {
    const body = text(site.page('/about/'))
    assert.doesNotMatch(body, /\b(founded|established|since) (in )?(19|20)\d\d\b/i)
    assert.doesNotMatch(body, /\bteam of \d+|\b\d+ (employees|engineers|designers)\b/i)
    assert.doesNotMatch(body, /\b\d[\d,.]*\+? (users|downloads|customers|installs)\b/i)
    assert.doesNotMatch(body, /award|#1|number one|best[- ]in|leading|trusted by/i)
    assert.match(body, /Company information has not been published yet/)
    assert.doesNotMatch(site.page('/about/'), /mailto:|tel:/, 'no contact details without configuration')
  })

  test('with contact details configured, a "Talk to us" card appears; the company card shows the configured company, escaped', () => {
    const configured = buildSite({ env: { PUBLIC_SUPPORT_EMAIL: 'owner@example.test', PUBLIC_CONTACT_PHONE: '+91 72359 66955', PUBLIC_COMPANY_NAME: 'Acme <b>Studio</b>' } })
    try {
      const html = configured.page('/about/')
      assert.match(text(html), /Talk to us/)
      assert.ok(hrefs(html).includes('mailto:owner@example.test?subject=New%20Looks%3A%20hello'))
      assert.ok(hrefs(html).includes('tel:+917235966955'))
      assert.match(html, /Acme &lt;b&gt;Studio&lt;\/b&gt;/)
      assert.doesNotMatch(text(html), /Company information has not been published yet/)
    } finally {
      configured.cleanup()
    }
  })
})
