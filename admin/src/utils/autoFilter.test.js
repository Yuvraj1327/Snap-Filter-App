import assert from 'node:assert/strict'
import { test } from 'node:test'

import { canPublish, kindLabel, MAX_PICTURE_BYTES, placementBadge, reviewNotes, validateFilterPicture } from './autoFilter.js'

test('validateFilterPicture accepts transparent-capable formats only, within the size limit', () => {
  assert.equal(validateFilterPicture(null), 'Choose a picture first.')
  assert.equal(validateFilterPicture({ type: 'image/png', size: 1000 }), null)
  assert.equal(validateFilterPicture({ type: 'image/webp', size: 1000 }), null)
  assert.match(validateFilterPicture({ type: 'image/jpeg', size: 1000 }), /PNG or WebP/)
  assert.match(validateFilterPicture({ type: 'image/svg+xml', size: 1000 }), /PNG or WebP/)
  assert.match(validateFilterPicture({ type: 'image/png', size: 0 }), /empty/)
  assert.match(validateFilterPicture({ type: 'image/png', size: MAX_PICTURE_BYTES + 1 }), /8 MB/)
  assert.equal(validateFilterPicture({ type: 'image/png', size: MAX_PICTURE_BYTES }), null)
})

test('kindLabel names the two detected types', () => {
  assert.equal(kindLabel('hair'), 'Hairstyle')
  assert.equal(kindLabel('beard'), 'Beard')
  assert.equal(kindLabel(null), 'Unknown')
})

test('reviewNotes reads the backend metadata defensively', () => {
  assert.deepEqual(reviewNotes(null), { needsReview: false, warnings: [] })
  assert.deepEqual(reviewNotes({ asset_meta: null }), { needsReview: false, warnings: [] })
  assert.deepEqual(reviewNotes({ asset_meta: { needs_review: true, warnings: ['a'] } }), { needsReview: true, warnings: ['a'] })
  assert.deepEqual(reviewNotes({ asset_meta: { needs_review: 'yes', warnings: 'x' } }), { needsReview: false, warnings: [] })
})

test('canPublish: an uncertain type needs the "I checked the type" tick; a confident one does not', () => {
  assert.equal(canPublish({ name: 'Cut', needsReview: false, typeChecked: false }), true)
  assert.equal(canPublish({ name: 'Cut', needsReview: true, typeChecked: false }), false)
  assert.equal(canPublish({ name: 'Cut', needsReview: true, typeChecked: true }), true)
  assert.equal(canPublish({ name: '  ', needsReview: false, typeChecked: true }), false)
  assert.equal(canPublish({ name: '', needsReview: false }), false)
})

test('placementBadge flags only filters that need attention', () => {
  assert.equal(placementBadge(null), null)
  assert.equal(placementBadge({ placement_status: 'none' }), null)
  assert.equal(placementBadge({ placement_status: 'ok' }), null)
  assert.equal(placementBadge({ placement_status: 'needs_review' }).tone, 'warning')
  assert.equal(placementBadge({ placement_status: 'invalid' }).tone, 'danger')
  assert.match(placementBadge({ placement_status: 'invalid' }).label, /invalid/i)
})
