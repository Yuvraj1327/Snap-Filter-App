// Responsive layout, accessibility of colours and design consistency, checked from the stylesheet.

import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'

const css = readFileSync(new URL('../src/styles/global.css', import.meta.url), 'utf8')
const vars = Object.fromEntries([...css.matchAll(/--([\w-]+):\s*(#[0-9a-fA-F]{6})/g)].map((m) => [m[1], m[2]]))

function luminance(hex) {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((c) => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4))
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}
const contrast = (a, b) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x)
  return (hi + 0.05) / (lo + 0.05)
}
// Returns the declarations of the first rule matching `selector`.
const rule = (selector) => css.match(new RegExp(`(?:^|\\n)${selector.replace(/[.[\]()]/g, '\\$&')}\\s*\\{([^}]*)\\}`))?.[1] ?? ''

test('text and background colours meet WCAG AA (4.5:1)', () => {
  const pairs = [
    ['#ffffff', vars['brand-strong'], 'white on brand buttons / logo'],
    [vars['brand-strong'], vars.bg, 'links on white'],
    [vars['brand-strong'], vars['brand-soft'], 'active nav item'],
    [vars.ink, vars.bg, 'body text'],
    [vars.muted, vars.bg, 'muted text'],
    [vars.muted, vars['bg-alt'], 'muted text on tinted sections'],
    [vars.ok, vars['ok-bg'], '"Available" badge'],
    [vars.warn, vars['warn-bg'], '"In development" badge and warning notice'],
    ['#ffffff', '#15101f', 'footer text'],
    ['#bdb6d3', '#15101f', 'footer muted text'],
    ['#d3cde6', '#2a2338', 'disabled store button in footer'],
    ['#4d4863', '#efedf6', 'disabled store button'],
    ['#ffffff', '#3f27b5', 'button hover'],
  ]
  for (const [fg, bg, label] of pairs) assert.ok(contrast(fg, bg) >= 4.5, `${label}: ${contrast(fg, bg).toFixed(2)}`)
})

test('mobile first: the menu is the default; the desktop navigation appears from 900px', () => {
  assert.match(rule('.nav-desktop'), /display:\s*none/)
  const desktop = css.slice(css.indexOf('@media (min-width: 900px)'))
  assert.match(desktop, /\.nav-desktop \{ display: block; \}/)
  assert.match(desktop, /\.nav-mobile \{ display: none; \}/)
})

test('tablet and desktop breakpoints exist and layouts collapse to one column on phones', () => {
  assert.ok(css.includes('@media (min-width: 640px)'))
  assert.ok(css.includes('@media (min-width: 900px)'))
  assert.match(rule('.grid'), /grid-template-columns:\s*1fr/)
  assert.match(rule('.site-footer__grid'), /grid-template-columns:\s*1fr/)
  assert.match(css.slice(css.indexOf('@media (min-width: 640px)')), /\.grid--2, \.grid--3 \{ grid-template-columns: repeat\(2, 1fr\)/)
  assert.match(css.slice(css.indexOf('@media (min-width: 900px)')), /\.grid--3 \{ grid-template-columns: repeat\(3, 1fr\)/)
})

test('nothing forces horizontal scrolling on small screens', () => {
  assert.match(rule('img, svg'), /max-width:\s*100%/)
  assert.match(rule('.container'), /max-width:\s*var\(--maxw\)/)
  assert.match(rule('.contact-list p'), /overflow-wrap:\s*anywhere/)
  assert.doesNotMatch(css, /[^-\w]width:\s*\d{3,}px/, 'no fixed pixel widths')
})

test('touch targets and focus are accessible', () => {
  assert.match(rule('.store'), /min-height:\s*3\.5rem/)
  assert.match(css, /:focus-visible \{[^}]*outline:\s*3px/)
  assert.match(css, /\.skip-link:focus \{ top: 0\.75rem; \}/)
})

test('motion respects the reduced-motion preference', () => {
  const block = css.slice(css.indexOf('@media (prefers-reduced-motion: reduce)'))
  assert.match(block, /@view-transition \{ navigation: none; \}/)
  assert.match(block, /animation: none/)
})

test('consistent design: colours come from variables, brand matches the mobile app', () => {
  assert.equal(vars.brand.toLowerCase(), '#6c4dff') // mobile/lib/theme/app_branding.dart seedColor 0xFF6C4DFF
  const branding = readFileSync(new URL('../../mobile/lib/theme/app_branding.dart', import.meta.url), 'utf8')
  assert.match(branding, /0xFF6C4DFF/)
  const body = css.slice(css.indexOf('/* ---------- header'))
  const hardcoded = new Set(body.match(/#[0-9a-fA-F]{6}\b/g))
  assert.ok(hardcoded.size <= 14, `${hardcoded.size} hard-coded colours outside :root`)
})
