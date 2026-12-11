import assert from 'node:assert/strict'
import { test } from 'node:test'

import { buildResults, LIMIT } from './searchResults.js'

const users = [{ id: 'u1', email: 'ada@x.test', full_name: 'Ada' }, { id: 'u2', email: 'bob@x.test', full_name: null }]
const filters = [{ id: 'f1', name: 'Cat Ears', category_name: 'Animals' }]
const categories = [{ id: 'c1', name: 'Animals', filter_count: 3 }, { id: 'c2', name: 'Festival', filter_count: 0 }]

test('rows are grouped, labelled and linked to the page that can act on them', () => {
  const groups = buildResults({ users, filters, categories }, 'an')
  assert.deepEqual(groups.map((g) => g.label), ['Users', 'Filters', 'Categories'])
  assert.deepEqual(groups[0].items.map((i) => [i.title, i.hint, i.to]), [['Ada', 'ada@x.test', '/users?q=ada%40x.test'], ['bob@x.test', null, '/users?q=bob%40x.test']])
  assert.deepEqual(groups[1].items[0], { key: 'f-f1', title: 'Cat Ears', hint: 'Animals', to: '/filters?q=Cat%20Ears' })
  assert.deepEqual(groups[2].items.map((i) => [i.title, i.to]), [['Animals', '/filters?category_id=c1']]) // "Festival" has no "an"
})

test('categories are matched locally, case-insensitively; empty groups disappear', () => {
  assert.deepEqual(buildResults({ categories }, 'FEST')[0].items.map((i) => i.title), ['Festival'])
  assert.deepEqual(buildResults({ users: [], filters: [], categories }, 'zzz'), [])
  assert.deepEqual(buildResults({}, 'x'), [])
})

test('each group is capped', () => {
  const many = Array.from({ length: 20 }, (_, i) => ({ id: `f${i}`, name: `F${i}`, category_name: 'c' }))
  assert.equal(buildResults({ filters: many }, 'f')[0].items.length, LIMIT)
})
