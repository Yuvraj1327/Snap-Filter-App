import assert from 'node:assert/strict'
import { test } from 'node:test'

import { currentItem, isItemActive, NAV_GROUPS, NAV_ITEMS } from './navItems.js'

const item = (label) => NAV_ITEMS.find((i) => i.label === label)

test('the sidebar has the requested groups in order, each item with an icon', () => {
  assert.deepEqual(NAV_GROUPS.map((g) => g.label), ['Overview', 'App Management', 'Users & Growth', 'Engagement', 'Analytics', 'System'])
  assert.ok(NAV_ITEMS.every((i) => typeof i.icon === 'string' && i.icon))
  assert.deepEqual(NAV_GROUPS.find((g) => g.label === 'Analytics').items.map((i) => i.label), ['Reports', 'Filter Analytics'])
})

test('only the System group is pinned to the bottom, and it holds Settings', () => {
  assert.deepEqual(NAV_GROUPS.filter((g) => g.pinned).map((g) => [g.label, g.items.map((i) => i.label)]), [['System', ['Settings']]])
  assert.equal(NAV_GROUPS.at(-1).pinned, true, 'it is the last group, so the order of groups is unchanged')
})

test('Dashboard is active only on "/", other items on their own path and below it', () => {
  assert.equal(isItemActive(item('Dashboard'), '/'), true)
  assert.equal(isItemActive(item('Dashboard'), '/filters'), false)
  assert.equal(isItemActive(item('Filter Management'), '/filters'), true)
  assert.equal(isItemActive(item('Filter Management'), '/filters/anything'), true)
  assert.equal(isItemActive(item('Filter Management'), '/filtersX'), false)
})

test('Reports and Filter Analytics share a path but are never both active', () => {
  const cases = [['/reports', '', [true, false]], ['/reports', '?tab=users', [true, false]], ['/reports', '?tab=trending', [true, false]], ['/reports', '?tab=filter-analytics', [false, true]], ['/settings', '?tab=filter-analytics', [false, false]]]
  for (const [path, search, [reports, analytics]] of cases) {
    assert.equal(isItemActive(item('Reports'), path, search), reports, `${path}${search} Reports`)
    assert.equal(isItemActive(item('Filter Analytics'), path, search), analytics, `${path}${search} Filter Analytics`)
  }
  assert.equal(currentItem('/reports', '?tab=filter-analytics').label, 'Filter Analytics')
  assert.equal(currentItem('/reports', '').label, 'Reports')
  assert.equal(currentItem('/nowhere'), undefined)
})

test('Hairstyles, Beards & Moustaches and Revenue are real routes in the right groups, each active only on its own path', () => {
  const where = (label) => NAV_GROUPS.find((g) => g.items.some((i) => i.label === label))?.label
  assert.equal(where('Hairstyles'), 'App Management')
  assert.equal(where('Beards & Moustaches'), 'App Management')
  assert.equal(where('Revenue'), 'Users & Growth')
  assert.deepEqual(['Hairstyles', 'Beards & Moustaches', 'Revenue'].map((l) => item(l).to), ['/hairstyles', '/beard-styles', '/revenue'])
  assert.equal(new Set(NAV_ITEMS.filter((i) => !i.tab).map((i) => i.to)).size, NAV_ITEMS.filter((i) => !i.tab).length, 'no two items share a path')
  assert.equal(currentItem('/beard-styles').label, 'Beards & Moustaches')
  assert.equal(currentItem('/hairstyles').label, 'Hairstyles')
  assert.equal(currentItem('/revenue').label, 'Revenue')
  assert.equal(isItemActive(item('Hairstyles'), '/beard-styles'), false)
})
