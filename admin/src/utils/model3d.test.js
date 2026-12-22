import assert from 'node:assert/strict'
import { test } from 'node:test'

import {
  canPublishModel,
  formatBytes,
  hasGlbMagic,
  isModelFilter,
  MAX_MODEL_BYTES,
  modelSummary,
  publishBlockedReason,
  typeBadge,
  validateModelFile,
  validateThumbnail,
} from './model3d.js'

test('validateModelFile: a .glb within 8 MB and a chosen category; anything else is refused before upload', () => {
  const glb = { name: 'Pompadour.GLB', size: 1000 }
  assert.equal(validateModelFile(null, 'hair'), 'Choose a .glb file first.')
  assert.equal(validateModelFile(glb, 'hair'), null)
  assert.equal(validateModelFile(glb, 'beard'), null)
  assert.match(validateModelFile({ name: 'x.png', size: 10 }, 'hair'), /\.glb/)
  assert.match(validateModelFile({ name: 'x.gltf', size: 10 }, 'hair'), /\.glb/)
  assert.match(validateModelFile({ name: 'x.glb', size: 0 }, 'hair'), /empty/)
  assert.match(validateModelFile({ name: 'x.glb', size: MAX_MODEL_BYTES + 1 }, 'hair'), /8 MB/)
  assert.equal(validateModelFile({ name: 'x.glb', size: MAX_MODEL_BYTES }, 'hair'), null)
  assert.match(validateModelFile(glb, ''), /Hairstyles or Beards/)
  assert.match(validateModelFile(glb, 'cap'), /Hairstyles or Beards/)
})

test('hasGlbMagic: only a real GLB header passes', async () => {
  const good = new Blob([new Uint8Array([0x67, 0x6c, 0x54, 0x46, 2, 0, 0, 0])])
  const bad = new Blob([new Uint8Array([0x89, 0x50, 0x4e, 0x47])]) // a PNG renamed to .glb
  assert.equal(await hasGlbMagic(good), true)
  assert.equal(await hasGlbMagic(bad), false)
  assert.equal(await hasGlbMagic(new Blob([])), false)
  assert.equal(await hasGlbMagic({}), false)
})

test('validateThumbnail is optional and limited to PNG / JPEG / WebP up to 12 MB', () => {
  assert.equal(validateThumbnail(null), null)
  assert.equal(validateThumbnail({ type: 'image/png', size: 100 }), null)
  assert.equal(validateThumbnail({ type: 'image/jpeg', size: 100 }), null)
  assert.match(validateThumbnail({ type: 'image/gif', size: 100 }), /PNG, JPEG or WebP/)
  assert.match(validateThumbnail({ type: 'image/png', size: 13 * 1024 * 1024 }), /12 MB/)
  assert.match(validateThumbnail({ type: 'image/png', size: 0 }), /empty/)
})

test('typeBadge never calls a picture 3D, and calls a GLB model 3D', () => {
  assert.equal(typeBadge({ provider: 'custom_3d' }).label, '3D model')
  assert.equal(typeBadge({ provider: 'overlay_2d' }).label, '2D image')
  assert.equal(typeBadge({}).label, '2D image')
  assert.equal(typeBadge(null).label, '2D image')
  assert.equal(typeBadge({ provider: 'model_3d' }).label, '3D Lens')
  assert.equal(typeBadge({ provider: 'snap_lens' }).label, 'Snap Lens')
  assert.equal(isModelFilter({ provider: 'custom_3d' }), true)
  assert.equal(isModelFilter({ provider: 'overlay_2d', asset_path: 'x.glb' }), false)
})

const meta = {
  schema: 1,
  status: 'ok',
  kind: 'hair',
  problems: [],
  warnings: ['Texture is large.'],
  stats: {
    bytes: 1127232, triangles: 28672, vertices: 26717, materials: 2, textures: 2, textureMaxPx: 512,
    extentsM: [0.16374, 0.15296, 0.19133], morphTargets: ['jawOpen'], detectedKind: 'hair', penetrationRatio: 0, contactRatio: 0.9654,
  },
  fit: { template: 'newlooks_reference_head_v1', modelScale: 0.964, adaptChin: false },
}

test('modelSummary shows dimensions, geometry and the automatic (read-only) fit, defensively', () => {
  const s = modelSummary({ model_meta: meta, model_bytes: 1127232 })
  assert.equal(s.status, 'ok')
  assert.deepEqual(s.warnings, ['Texture is large.'])
  const rows = Object.fromEntries(s.rows)
  assert.equal(rows['File size'], '1.1 MB')
  assert.equal(rows.Triangles, '28,672')
  assert.equal(rows['Materials / textures'], '2 / 2')
  assert.equal(rows['Size (W x H x D)'], '16.4 cm x 15.3 cm x 19.1 cm')
  assert.equal(rows['Shape detected as'], 'Hairstyles')
  assert.equal(rows['Jaw morph (beard follows the mouth)'], 'yes')
  assert.equal(rows['Touches the reference head'], '97%')
  assert.equal(Object.fromEntries(s.fit).Scale, '0.964')
  // Nothing editable is offered: the fit is a list of labelled values only.
  assert.ok(s.fit.every((r) => Array.isArray(r) && r.length === 2))

  for (const bad of [null, {}, { model_meta: null }, { model_meta: 'x' }]) {
    const e = modelSummary(bad)
    assert.equal(e.status, 'none')
    assert.deepEqual(e.rows, [])
  }
  assert.equal(modelSummary({ model_meta: { status: 'weird', stats: {}, fit: {} } }).status, 'none')
  assert.equal(modelSummary({ model_meta: { status: 'invalid', problems: ['bad'], stats: null } }).problems[0], 'bad')
})

test('publishing needs a name and an analysis that says ok; a flagged or invalid model is blocked with a reason', () => {
  assert.equal(canPublishModel({ name: 'Pompadour', status: 'ok' }), true)
  assert.equal(canPublishModel({ name: ' ', status: 'ok' }), false)
  assert.equal(canPublishModel({ name: 'x', status: 'needs_review' }), false)
  assert.equal(canPublishModel({ name: 'x', status: 'invalid' }), false)
  assert.equal(canPublishModel({ name: 'x', status: 'none' }), false)
  assert.equal(publishBlockedReason({ name: 'x', status: 'ok' }), null)
  assert.match(publishBlockedReason({ name: '', status: 'ok' }), /name/i)
  assert.match(publishBlockedReason({ name: 'x', status: 'invalid' }), /not usable/)
  assert.match(publishBlockedReason({ name: 'x', status: 'needs_review' }), /template/)
})

test('formatBytes', () => {
  assert.equal(formatBytes(512), '512 B')
  assert.equal(formatBytes(2048), '2 KB')
  assert.equal(formatBytes(5 * 1024 * 1024), '5.0 MB')
  assert.equal(formatBytes(undefined), '-')
})
