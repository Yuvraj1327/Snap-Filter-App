// The written Terms & Conditions and Privacy Policy (src/content/legal/*.md), checked against the
// product: what the mobile app really asks for, which services it uses and what the backend stores.

import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { after, before, describe, test } from 'node:test'

import { buildSite, hrefs, ids, text } from './helpers.js'

const read = (rel) => readFileSync(new URL(rel, import.meta.url), 'utf8')
const markdown = { terms: read('../src/content/legal/terms.md'), privacy: read('../src/content/legal/privacy.md') }
const body = (kind) => markdown[kind].replace(/^---[\s\S]*?---\n/, '')
const frontmatter = (kind) => markdown[kind].match(/^---\n([\s\S]*?)\n---/)[1]

let site
before(() => {
  site = buildSite()
})
after(() => site?.cleanup())

describe('the documents are published, dated and organised', () => {
  test('both are approved and dated, so the site shows them instead of a placeholder', () => {
    for (const kind of ['terms', 'privacy']) {
      assert.match(frontmatter(kind), /approved: true/, kind)
      assert.match(frontmatter(kind), /lastUpdated: "\d{1,2} [A-Z][a-z]+ \d{4}"/, kind)
      const html = site.page(`/${kind}/`)
      assert.doesNotMatch(text(html), /will be published here once it has been approved/, kind)
      assert.match(text(html), /Last updated: \d{1,2} [A-Z][a-z]+ \d{4}/, kind)
      assert.match(html, /<article class="prose legal">/, kind)
    }
  })

  test('sections are numbered h2s with no skipped levels, and "On this page" links to every one', () => {
    for (const kind of ['terms', 'privacy']) {
      const html = site.page(`/${kind}/`)
      const article = html.match(/<article class="prose legal">[\s\S]*?<\/article>/)[0]
      const levels = [...article.matchAll(/<h([1-6])[ >]/g)].map((m) => Number(m[1]))
      assert.ok(levels.length > 15, `${kind} has substantial content`)
      assert.ok(levels.every((l) => l === 2 || l === 3), `${kind} uses only h2 and h3 inside the document`)
      const toc = html.match(/<nav class="legal-toc"[\s\S]*?<\/nav>/)[0]
      const links = [...toc.matchAll(/href="#([^"]+)"/g)].map((m) => m[1])
      assert.equal(links.length, levels.filter((l) => l === 2).length, `${kind}: one link per section`)
      for (const id of links) assert.ok(ids(html).has(id), `${kind}: anchor #${id} exists`)
      const numbered = [...article.matchAll(/<h2[^>]*>(\d+)\. /g)].map((m) => Number(m[1]))
      assert.deepEqual(numbered, numbered.map((_, i) => i + 1), `${kind}: section numbers run 1..n in order`)
    }
  })

  test('internal cross-references point at sections that exist', () => {
    for (const kind of ['terms', 'privacy']) {
      const numbers = new Set([...body(kind).matchAll(/^## (\d+)\./gm)].map((m) => Number(m[1])))
      for (const m of body(kind).matchAll(/\bsections? (\d+)((?:,? (?:and )?\d+)*)/g)) {
        for (const n of [m[1], ...[...(m[2] ?? '').matchAll(/\d+/g)].map((x) => x[0])]) assert.ok(numbers.has(Number(n)), `${kind}: "section ${n}" exists`)
      }
    }
  })

  test('the contact box is on both pages; without configured details it points to the Contact page and never invents any', () => {
    for (const p of ['/terms/', '/privacy/']) {
      const html = site.page(p)
      assert.match(html, /<aside class="card card--icon legal-contact" aria-label="Contact us">/)
      assert.ok(hrefs(html).includes('/contact/'))
      assert.doesNotMatch(html, /mailto:|tel:/)
    }
    for (const kind of ['terms', 'privacy']) assert.doesNotMatch(body(kind), /@[a-z0-9.-]+\.[a-z]{2,}|\+\d[\d ]{6,}/i, `${kind}: contact details come from the site configuration, not the text`)
  })
})

describe('with contact details configured', () => {
  test('the contact box shows the email and phone from the configuration', () => {
    const configured = buildSite({ env: { PUBLIC_SUPPORT_EMAIL: 'owner@example.test', PUBLIC_CONTACT_PHONE: '+91 72359 66955' } })
    try {
      for (const [p, name] of [['/terms/', 'Terms and Conditions'], ['/privacy/', 'Privacy Policy']]) {
        const html = configured.page(p)
        assert.ok(hrefs(html).includes(`mailto:owner@example.test?subject=${encodeURIComponent(`New Looks: ${name}`)}`), p)
        assert.ok(hrefs(html).includes('tel:+917235966955'), p)
      }
    } finally {
      configured.cleanup()
    }
  })
})

describe('the Privacy Policy matches what the product really does', () => {
  const privacy = () => body('privacy')
  const has = (re, msg) => assert.match(privacy(), re, msg)

  test('every third-party SDK in the mobile app is named in the policy, and a new one fails this test until reviewed', () => {
    const pubspec = read('../../mobile/pubspec.yaml')
    const deps = [...pubspec.match(/\ndependencies:\n([\s\S]*?)\n\w/)[1].matchAll(/^  ([a-z_0-9]+):/gm)].map((m) => m[1]).filter((d) => !['flutter', 'flutter_localizations'].includes(d))
    // dependency -> what the policy must mention; `null` = reviewed, handles no personal data off the device.
    const reviewed = {
      supabase_flutter: /Supabase/,
      firebase_core: /Firebase/,
      firebase_messaging: /Firebase Cloud Messaging/,
      google_mobile_ads: /AdMob/,
      in_app_purchase: /Google Play and the Apple App Store/,
      google_mlkit_face_detection: /ML Kit/,
      camera: /Camera/,
      gal: /gallery/,
      image_picker: /choose/,
      share_plus: /sharing tools/,
      app_settings: null, url_launcher: null, dio: null, flutter_riverpod: null, go_router: null, image: null, intl: null,
      package_info_plus: null, path: null, path_provider: null, shared_preferences: null,
    } // fmt: skip
    for (const dep of deps) {
      assert.ok(dep in reviewed, `New dependency "${dep}" in mobile/pubspec.yaml: check whether it collects data and update the Privacy Policy, then add it to this list`)
      if (reviewed[dep]) assert.match(privacy(), reviewed[dep], `${dep} must be covered in the Privacy Policy`)
    }
  })

  test('every Android permission and the iOS tracking prompt are explained', () => {
    const manifest = read('../../mobile/android/app/src/main/AndroidManifest.xml')
    const permissions = [...manifest.matchAll(/uses-permission android:name="android\.permission\.([A-Z_]+)"/g)].map((m) => m[1])
    const explained = { INTERNET: /\*\*Internet:\*\*/, CAMERA: /\*\*Camera:\*\*/, WRITE_EXTERNAL_STORAGE: /\*\*Photos or storage:\*\*/, POST_NOTIFICATIONS: /\*\*Notifications:\*\*/ }
    for (const p of permissions) {
      assert.ok(p in explained, `Android permission ${p} is not covered: update the Privacy Policy and this list`)
      assert.match(privacy(), explained[p], p)
    }
    assert.match(read('../../mobile/ios/Runner/Info.plist'), /NSUserTrackingUsageDescription/)
    has(/\*\*Tracking permission \(iPhone\):\*\*/)
    assert.doesNotMatch(manifest, /ACCESS_(FINE|COARSE)_LOCATION|RECORD_AUDIO|READ_CONTACTS/, 'the policy says no location, microphone or contacts')
  })

  test('the data it says is collected is what the backend stores', () => {
    const migrations = read('../../supabase/migrations/20261209100100_profiles_and_auth.sql') + read('../../supabase/migrations/20261211130000_customer_settings.sql')
    for (const column of ['full_name', 'email', 'phone_number', 'date_of_birth', 'photo_path', 'language_code']) assert.ok(migrations.includes(column), column)
    has(/full name/i)
    has(/phone number, a date of birth and a profile photo/)
    has(/language, your light or dark appearance/)
    has(/push token/)
    has(/transaction reference/)
    has(/do not receive or store your card or payment details/)
    has(/do not sell your personal information/)
  })

  test('photos and faces: the policy says they stay on the device, which the app\'s own permission texts also say', () => {
    const plist = read('../../mobile/ios/Runner/Info.plist')
    assert.match(plist, /Photos stay on your device/)
    assert.match(plist, /never uploaded automatically/)
    has(/never uploaded automatically/)
    has(/do not store faces or face measurements and we do not send them to our servers/)
  })

  test('account deletion is described the way the backend does it', () => {
    const service = read('../../backend/app/services/users.py')
    assert.match(service, /Usage events and\s+feedback are kept without the link to the person/)
    assert.match(service, /clear_contact_email/)
    assert.match(service, /Billing at the app store is NOT cancelled/)
    has(/Deleting your account \*\*does not cancel a subscription\.\*\*/)
    has(/clear the email address attached to such feedback/)
    has(/Summary usage records and any feedback you sent from inside the app/)
    has(/Settings, then Privacy & account, then Delete account/)
  })

  test('it covers children, rights, retention, transfers, security, advertising consent and changes', () => {
    for (const heading of ['Children', 'Your choices and rights', 'How long we keep information', 'Where your information is processed', 'How we protect information', 'Advertising', 'Changes to this policy', 'Deleting your account', 'Who we share information with']) {
      assert.match(privacy(), new RegExp(`^## \\d+\\. ${heading}`, 'm'), heading)
    }
    has(/consent form/)
    has(/grievance/)
  })
})

describe('the Terms & Conditions match what the product really does', () => {
  const terms = () => body('terms')

  test('they cover the essentials of an app with accounts, subscriptions and ads', () => {
    for (const heading of ['Acceptance and changes', 'Who can use the app', 'Your account', 'Licence to use the app', 'Acceptable use', 'Your photos and content', 'Subscriptions and payments', 'Advertising', 'Referral feature', 'Suspension, ending your account', 'Disclaimers', 'Limitation of liability', 'Governing law and disputes', 'Contact us']) {
      assert.match(terms(), new RegExp(`^## \\d+\\. ${heading}`, 'm'), heading)
    }
  })

  test('feature descriptions agree with the Features page, and in-development features are not promised', async () => {
    const { default: data } = await import('../src/content/features.json', { with: { type: 'json' } })
    const inDevelopment = data.features.filter((f) => f.status !== 'available').map((f) => f.id)
    assert.ok(inDevelopment.includes('filters') && inDevelopment.includes('subscriptions') && inDevelopment.includes('referral'))
    assert.match(terms(), /Features in development/)
    assert.match(terms(), /AR filters, face tracking and live filter preview, subscriptions and referrals, are still being built/)
    assert.match(terms(), /We give no promise that a feature will be released/)
    assert.doesNotMatch(terms(), /guarantee|guaranteed|always available|100%/i)
  })

  test('payments are described as handled by the stores, and deleting an account is said not to cancel billing', () => {
    assert.match(terms(), /the store, not us, takes your payment/)
    assert.match(terms(), /Deleting your account does not cancel billing/)
    assert.match(terms(), /Restore purchases/)
    assert.match(terms(), /Referral codes have no cash value/)
    assert.doesNotMatch(terms(), /we (charge|bill) you directly/i)
  })

  test('the Terms point to the Privacy Policy and state the age rule used in both documents', () => {
    assert.match(terms(), /Privacy Policy/)
    assert.match(terms(), /at least 13 years old/)
    assert.match(body('privacy'), /under 13/)
  })

  test('they never invent a specific figure, deadline, company name or address', () => {
    assert.doesNotMatch(terms(), /INR|Rs\.?\s?\d|₹|\bwithin \d+ (days|hours)\b/i)
    assert.doesNotMatch(body('privacy'), /\bwithin \d+ (days|hours)\b|\b\d+ (days|months|years)\b/i, 'no invented retention periods')
    for (const kind of ['terms', 'privacy']) assert.doesNotMatch(body(kind), /Pvt|Ltd|LLP|Inc\.|\bGmbH\b/, `${kind}: no invented company name`)
  })
})
