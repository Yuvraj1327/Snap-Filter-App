import assert from 'node:assert/strict'
import { test } from 'node:test'

import { ApiError, fieldErrors } from './errors.js'
import { parseUserIds, validateCategory, validateFilter, validateGrant, validateNotification, validatePlan } from './validation.js'

test('category / filter validation mirrors backend limits', () => {
  assert.deepEqual(validateCategory({ name: 'Faces', description: '', sort_order: 0 }), {})
  assert.ok(validateCategory({ name: '  ' }).name)
  assert.ok(validateCategory({ name: 'x'.repeat(101) }).name)
  assert.ok(validateCategory({ name: 'ok', sort_order: 'abc' }).sort_order)
  assert.deepEqual(validateFilter({ name: 'Dog', category_id: 'c1', sort_order: 1 }), {})
  assert.ok(validateFilter({ name: 'Dog' }).category_id)
})

test('plan validation', () => {
  const ok = { name: 'Pro', price_amount: '499', currency_code: 'INR', duration_days: '30', sort_order: 0 }
  assert.deepEqual(validatePlan(ok), {})
  assert.ok(validatePlan({ ...ok, currency_code: 'inr' }).currency_code)
  assert.ok(validatePlan({ ...ok, price_amount: '-1' }).price_amount)
  assert.ok(validatePlan({ ...ok, price_amount: '12.5' }).price_amount)
  assert.ok(validatePlan({ ...ok, duration_days: '0' }).duration_days)
  assert.ok(validatePlan({ ...ok, duration_days: '4000' }).duration_days)
})

test('notification validation', () => {
  assert.deepEqual(validateNotification({ title: 'Hi', body: 'There' }), {})
  assert.ok(validateNotification({ title: '', body: 'x' }).title)
  assert.ok(validateNotification({ title: 'x', body: 'y'.repeat(2001) }).body)
})

test('user id parsing de-duplicates and reports invalid entries', () => {
  const id = '123e4567-e89b-12d3-a456-426614174000'
  assert.deepEqual(parseUserIds(`${id}, ${id}\nnot-an-id`), { ids: [id, 'not-an-id'], invalid: ['not-an-id'] })
  assert.deepEqual(parseUserIds('').ids, [])
})

test('grant validation', () => {
  const id = '123e4567-e89b-12d3-a456-426614174000'
  assert.deepEqual(validateGrant({ user_id: id, plan_id: 'p' }), {})
  assert.ok(validateGrant({ user_id: 'x', plan_id: '' }).user_id)
})

test('backend 422 details map to field messages', () => {
  const err = new ApiError({ code: 'validation_error', message: 'x', status: 422, details: [{ loc: ['body', 'name'], msg: 'Too long' }] })
  assert.deepEqual(fieldErrors(err), { name: 'Too long' })
  assert.deepEqual(fieldErrors(new Error('x')), {})
})
