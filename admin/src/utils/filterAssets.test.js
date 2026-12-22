import assert from 'node:assert/strict'
import { test } from 'node:test'

import { fileName, missingFiles, SLOTS } from './filterAssets.js'

test('three slots; thumbnail and asset are required, preview is optional', () => {
  assert.deepEqual(SLOTS.map((s) => [s.kind, s.pathKey, s.required]), [['thumbnail', 'thumbnail_path', true], ['asset', 'asset_path', true], ['preview', 'preview_path', false]])
})

test('missingFiles lists exactly what is absent', () => {
  assert.deepEqual(missingFiles({ asset_path: 'f/a', thumbnail_path: 'f/t', preview_path: 'f/p' }), [])
  assert.deepEqual(missingFiles({ asset_path: null, thumbnail_path: 'f/t', preview_path: 'f/p' }), ['AR asset'])
  assert.deepEqual(missingFiles({ asset_path: null, thumbnail_path: null, preview_path: null }), ['Thumbnail', 'AR asset', 'Preview'])
})

test('fileName shows only the last path segment', () => {
  assert.equal(fileName('3f2/asset-ab12-lens.bin'), 'asset-ab12-lens.bin')
  assert.equal(fileName(null), null)
})

test('a 3D filter has one "Preview photo": it is the thumbnail, uploaded through the dedicated endpoint, and it is not the model', async () => {
  const { PHOTO_SLOT } = await import('./filterAssets.js')
  assert.equal(PHOTO_SLOT.kind, 'photo')
  assert.equal(PHOTO_SLOT.pathKey, 'thumbnail_path')
  assert.notEqual(PHOTO_SLOT.pathKey, 'asset_path')
  assert.match(PHOTO_SLOT.hint, /never|always the 3D model/)
})
