import assert from 'node:assert/strict'
import { test } from 'node:test'

import { ApiError } from './errors.js'

test('parses the backend error envelope', () => {
  const err = ApiError.fromResponseBody(
    { error: { code: 'not_found', message: 'Missing', details: null } },
    404,
  )
  assert.equal(err.code, 'not_found')
  assert.equal(err.message, 'Missing')
  assert.equal(err.status, 404)
})

test('falls back to unknown_error for unexpected bodies', () => {
  const err = ApiError.fromResponseBody('<html>oops</html>', 502)
  assert.equal(err.code, 'unknown_error')
  assert.equal(err.status, 502)
})
