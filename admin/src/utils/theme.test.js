import assert from 'node:assert/strict'
import { test } from 'node:test'

import { createMemoryStorage } from '../services/sessionStore.js'
import { applyTheme, loadTheme, normalizeTheme, resolveTheme, saveTheme, THEME_KEY } from './theme.js'

test('unknown or missing values fall back to the light theme (the default)', () => {
  for (const bad of [undefined, null, '', 'neon', 42, 'DARK']) assert.equal(normalizeTheme(bad), 'light')
  for (const good of ['light', 'dark', 'system']) assert.equal(normalizeTheme(good), good)
})

test('system follows the operating system; explicit choices ignore it', () => {
  assert.equal(resolveTheme('system', true), 'dark')
  assert.equal(resolveTheme('system', false), 'light')
  assert.equal(resolveTheme('light', true), 'light')
  assert.equal(resolveTheme('dark', false), 'dark')
  assert.equal(resolveTheme('garbage', true), 'light') // garbage = light, even when the OS is dark
  assert.equal(resolveTheme(undefined, true), 'light')
})

test('the preference is persisted and restored, and a broken storage never throws', () => {
  const storage = createMemoryStorage()
  assert.equal(loadTheme(storage), 'light') // nothing saved yet
  saveTheme(storage, 'dark')
  assert.equal(storage.getItem(THEME_KEY), 'dark')
  assert.equal(loadTheme(storage), 'dark')
  saveTheme(storage, 'system')
  assert.equal(loadTheme(storage), 'system') // still available as an explicit choice
  saveTheme(storage, 'bogus')
  assert.equal(loadTheme(storage), 'light')

  const broken = { getItem: () => { throw new Error('denied') }, setItem: () => { throw new Error('full') } }
  assert.equal(loadTheme(broken), 'light')
  assert.doesNotThrow(() => saveTheme(broken, 'dark'))
})

test('applyTheme sets the data attribute and colour scheme the CSS keys off', () => {
  const root = { dataset: {}, style: {} }
  assert.equal(applyTheme(root, 'system', true), 'dark')
  assert.equal(root.dataset.theme, 'dark')
  assert.equal(root.style.colorScheme, 'dark')
  assert.equal(applyTheme(root, 'light', true), 'light')
  assert.equal(root.dataset.theme, 'light')
})
