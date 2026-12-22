import assert from 'node:assert/strict'
import { test } from 'node:test'

import { appFilterCards, attentionNotes, BEARD_STYLE_OPTIONS, deleteConfirmed, publishCheck, SECTIONS, statusBadge, summaryCards, validateStyleUpload } from './styles.js'

const glb = (name = 'bob.glb', size = 1000) => ({ name, size })
const summary = (extra = {}) => ({ kind: 'hair', total: 4, published: 1, draft: 3, published_hidden: 0, types: { models_3d: 3, images_2d: 1, lenses: 0 }, needs_attention: 0, without_human_photo: 0, unclassified_filters: 0, by_style: null, ...extra })

test('status: draft, live and published-but-hidden are told apart', () => {
  assert.equal(statusBadge({ is_active: false, live: false }).label, 'Draft')
  assert.equal(statusBadge({ is_active: true, live: true }).tone, 'success')
  const hidden = statusBadge({ is_active: true, live: false })
  assert.equal(hidden.tone, 'warning')
  assert.match(hidden.title, /category is disabled/)
})

test('summary cards show only the counts the backend returned', () => {
  const cards = summaryCards(summary(), SECTIONS.hair)
  assert.deepEqual(cards.map((c) => [c.label, c.value]), [['Total hairstyles (catalogue)', '4'], ['Published (active)', '1'], ['Draft (inactive)', '3']])
  assert.equal(cards[0].hint, '3 3D · 1 2D')
  assert.equal(cards[1].hint, '25% of hairstyles')
  assert.deepEqual(summaryCards(null, SECTIONS.hair), [])
})

test('an empty catalogue shows zeros and "No ... yet", never a percentage of nothing', () => {
  const cards = summaryCards(summary({ total: 0, published: 0, draft: 0, types: { models_3d: 0, images_2d: 0, lenses: 0 } }), SECTIONS.hair)
  assert.deepEqual(cards.map((c) => c.value), ['0', '0', '0'])
  assert.equal(cards[1].hint, 'No hairstyles yet')
})

test('beards and moustaches get separate category cards that add up to the total', () => {
  const s = summary({ kind: 'beard', total: 5, published: 2, draft: 3, by_style: [{ style: 'beard', total: 3, published: 1, draft: 2 }, { style: 'moustache', total: 2, published: 1, draft: 1 }] })
  const cards = summaryCards(s, SECTIONS.beard)
  assert.deepEqual(cards.slice(3).map((c) => [c.label, c.value, c.hint]), [['Beards', '3', '1 published · 2 draft'], ['Moustaches', '2', '1 published · 1 draft']])
  assert.equal(cards.slice(3).reduce((n, c) => n + Number(c.value), 0), 5)
  assert.equal(cards[1].hint, '40% of styles')
})

test('a published item hidden by a disabled category is called out on the card', () => {
  assert.match(summaryCards(summary({ published_hidden: 1 }), SECTIONS.hair)[1].hint, /1 hidden by a disabled category/)
})

test('attention notes list only real problems', () => {
  assert.deepEqual(attentionNotes(summary()), [])
  assert.deepEqual(attentionNotes(summary({ needs_attention: 2, without_human_photo: 1, published_hidden: 3 })), [
    '2 3D models did not pass the automatic check and cannot be published.',
    '1 3D model still shows the automatic drawing instead of a realistic photo.',
    '3 published items are hidden because their category is disabled.',
  ])
  assert.match(attentionNotes(summary({ published_hidden: 1 }))[0], /^1 published item is hidden because its category/)
  assert.deepEqual(attentionNotes(null), [])
})

test('upload validation: a .glb is required, beards need a style, the photo is optional but checked', () => {
  assert.deepEqual(validateStyleUpload({ file: glb(), kind: 'hair' }), {})
  assert.ok(validateStyleUpload({ file: null, kind: 'hair' }).file)
  assert.match(validateStyleUpload({ file: glb('bob.png'), kind: 'hair' }).file, /\.glb/)
  assert.match(validateStyleUpload({ file: glb('bob.glb', 0), kind: 'hair' }).file, /empty/)
  assert.match(validateStyleUpload({ file: glb('bob.glb', 9 * 1024 * 1024), kind: 'hair' }).file, /8 MB/)
  assert.ok(validateStyleUpload({ file: glb(), kind: 'beard', style: '' }).style)
  assert.deepEqual(validateStyleUpload({ file: glb(), kind: 'beard', style: 'moustache' }), {})
  assert.match(validateStyleUpload({ file: glb(), kind: 'hair', photo: { type: 'image/gif', size: 10 } }).photo, /PNG, JPEG or WebP/)
  assert.deepEqual(BEARD_STYLE_OPTIONS.map((o) => o.value), ['beard', 'moustache'])
})

const model = (status, extra = {}) => ({ name: 'Bob', provider: 'custom_3d', has_human_photo: true, model_meta: { status, problems: [], warnings: [] }, ...extra })

test('publish check: only a model whose analysis is ok can be published; a missing photo is a warning, not a block', () => {
  assert.deepEqual(publishCheck(model('ok')), { ok: true, reason: null, warnings: [] })
  assert.equal(publishCheck(model('needs_review')).ok, false)
  assert.match(publishCheck(model('invalid')).reason, /not usable/)
  assert.equal(publishCheck(model(undefined, { model_meta: null })).ok, false)
  const noPhoto = publishCheck(model('ok', { has_human_photo: false }))
  assert.equal(noPhoto.ok, true)
  assert.match(noPhoto.warnings[0], /realistic preview photo/)
  assert.equal(publishCheck(null).ok, false)
})

test('publish check for a 2D filter follows its files and placement', () => {
  const two = { provider: 'overlay_2d', name: 'x', has_human_photo: true, asset_path: 'a', thumbnail_path: 't', placement_status: 'ok' }
  assert.equal(publishCheck(two).ok, true)
  assert.equal(publishCheck({ ...two, asset_path: null }).ok, false)
  assert.match(publishCheck({ ...two, placement_status: 'needs_review' }).reason, /not confirmed/)
  assert.match(publishCheck({ ...two, placement_status: 'invalid' }).reason, /placement/)
})

test('delete is confirmed only by typing the exact name (outer spaces ignored, case matters)', () => {
  const item = { name: 'Classic Short' }
  assert.equal(deleteConfirmed(item, 'Classic Short'), true)
  assert.equal(deleteConfirmed(item, '  Classic Short '), true)
  assert.equal(deleteConfirmed(item, 'classic short'), false)
  assert.equal(deleteConfirmed(item, ''), false)
  assert.equal(deleteConfirmed(item, undefined), false)
  assert.equal(deleteConfirmed({ name: '' }, ''), false)
})

test('edit validation mirrors the backend limits', async () => {
  const { validateStyleEdit } = await import('./styles.js')
  assert.deepEqual(validateStyleEdit({ name: 'Bob', description: '', sort_order: '3' }), {})
  assert.ok(validateStyleEdit({ name: '  ', description: '', sort_order: '0' }).name)
  assert.ok(validateStyleEdit({ name: 'x'.repeat(101), description: '', sort_order: '0' }).name)
  assert.ok(validateStyleEdit({ name: 'Bob', description: 'x'.repeat(1001), sort_order: '0' }).description)
  assert.ok(validateStyleEdit({ name: 'Bob', description: '', sort_order: 'abc' }).sort_order)
})

test('appFilterCards adds the looks built into the app to the database catalogue, without double counting', () => {
  assert.deepEqual(appFilterCards(null), [])
  const app = { total: 7, hair: 3, beard: 2, unclassified: 2, published: 4, draft: 3, models_3d: 1, images_2d: 6, lenses: 0 }
  const bundled = { total: 15, hair: 10, beard: 5, moustache: 1 }
  const cards = appFilterCards(app, bundled)
  assert.deepEqual(cards.map((c) => [c.key, c.value]), [['all', '22'], ['hair', '13'], ['beard', '7'], ['untyped', '2']])
  assert.equal(cards[0].hint, '15 built into the app · 7 in the catalogue')
  assert.match(cards[2].hint, /\(1 moustache built in\)/)
  assert.match(cards[3].hint, /Sort them below/)
  assert.deepEqual(appFilterCards(app).map((c) => c.value), ['7', '3', '2', '2'], 'without the built-in list it is just the catalogue')
  assert.match(appFilterCards({ ...app, unclassified: 0 }, bundled)[3].hint, /^Every catalogue filter has a type/)
})
