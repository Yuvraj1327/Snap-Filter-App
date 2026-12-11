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
    ['#ffffff', vars['footer-bg'], 'footer headings and links'],
    [vars['footer-text'], vars['footer-bg'], 'footer text'],
    [vars['footer-muted'], vars['footer-bg'], 'footer muted text'],
    [vars['footer-store-fg'], vars['footer-store-bg'], 'disabled store button in footer'],
    [vars['store-off-fg'], vars['store-off-bg'], 'disabled store button'],
    ['#ffffff', vars['store-bg'], 'store button'],
    ['#ffffff', vars['button-hover'], 'button hover'],
    ['#ffffff', vars['blue-strong'], 'download band (white on the blue end of the gradient)'],
    [vars['brand-strong'], '#ffffff', 'hero title gradient start on white'],
    [vars['blue-strong'], '#ffffff', 'hero title gradient end on white'],
    [vars.ink, vars['brand-soft'], 'status list and chips'],
  ]
  for (const [fg, bg, label] of pairs) assert.ok(contrast(fg, bg) >= 4.5, `${label}: ${contrast(fg, bg).toFixed(2)}`)
})

test('mobile first: the menu is the default; the desktop navigation appears from 900px', () => {
  assert.match(rule('.nav-desktop'), /display:\s*none/)
  const desktop = css.slice(css.indexOf('@media (min-width: 900px)'))
  assert.match(desktop, /\.nav-desktop \{ display: block; \}/)
  assert.match(desktop, /\.nav-mobile \{ display: none; \}/)
})

test('the hero title keeps a solid fallback colour behind its gradient text', () => {
  assert.match(rule('.hero h1'), /color:\s*var\(--brand-strong\)/)
  assert.match(rule('.hero h1'), /background-clip:\s*text/)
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

// ---------------------------------------------------------------------------------------------
// Responsive behaviour (mobile first). A stylesheet cannot be "looked at" in a test, so these
// checks pin down the rules that make the layout work on phones, tablets and desktops.
// ---------------------------------------------------------------------------------------------
const blockAfter = (query) => {
  const start = css.indexOf(query)
  assert.ok(start >= 0, `${query} exists`)
  let depth = 0
  for (let i = css.indexOf('{', start); i < css.length; i++) {
    if (css[i] === '{') depth++
    if (css[i] === '}' && --depth === 0) return css.slice(start, i + 1)
  }
  return ''
}

test('breakpoints are mobile first, in ascending order, from a small set', () => {
  const mins = [...css.matchAll(/@media \(min-width: (\d+)px\)/g)].map((m) => Number(m[1]))
  assert.deepEqual(mins, [480, 640, 768, 900, 1200, 1600], 'one block per breakpoint, smallest first')
  const maxWidths = [...css.matchAll(/@media \(max-width: (\d+)px\)/g)].map((m) => Number(m[1]))
  assert.deepEqual(maxWidths, [359], 'the only max-width query is the very-small-phone tweak')
  const others = [...css.matchAll(/@media ([^{]+)\{/g)].map((m) => m[1].trim()).filter((q) => !/^\((min|max)-width: \d+px\)$/.test(q))
  assert.deepEqual(others, ['(prefers-reduced-motion: reduce)', '(hover: hover)', '(max-height: 30rem) and (orientation: landscape)', 'print'])
})

test('phones get the compact single-column layout by default; the roomy layout is opt-in from 480px', () => {
  assert.match(rule('.card'), /padding:\s*1\.15rem/)
  assert.match(blockAfter('@media (min-width: 480px)'), /\.card \{ padding: 1\.5rem; \}/)
  assert.match(rule('.section'), /padding:\s*2\.5rem 0/)
  assert.match(rule('.hero__grid'), /grid-template-columns:\s*1fr/)
  assert.match(rule('.steps'), /grid-template-columns:\s*1fr/)
  assert.match(rule('.about-intro'), /grid-template-columns:\s*1fr/)
  assert.match(rule('.legal-layout'), /grid-template-columns:\s*1fr/)
  assert.match(rule('.cta-band__inner'), /grid-template-columns:\s*1fr/)
})

test('store and call-to-action buttons stack full-width on phones and sit in a row from 480px', () => {
  assert.match(css, /\.stores li \{ flex: 1 1 100%; \}/)
  assert.match(rule('.store'), /width:\s*100%/)
  assert.match(css, /\.cta-row \.button \{ width: 100%; \}/)
  const large = blockAfter('@media (min-width: 480px)')
  assert.match(large, /\.stores li \{ flex: 0 0 auto; \}/)
  assert.match(large, /\.store \{ width: auto; min-width: 11\.5rem; \}/)
  assert.match(large, /\.cta-row \.button \{ width: auto; \}/)
})

test('the hero goes side by side from 768px and the full navigation appears at 900px', () => {
  assert.match(blockAfter('@media (min-width: 768px)'), /\.hero__grid \{ grid-template-columns: 1\.02fr 1fr;/)
  const desktop = blockAfter('@media (min-width: 900px)')
  assert.match(desktop, /\.steps \{ grid-template-columns: repeat\(3, 1fr\); \}/)
  assert.match(desktop, /\.legal-layout \{ grid-template-columns: 16rem 1fr;/)
  assert.match(desktop, /\.site-footer__grid \{ grid-template-columns: 1\.7fr 1fr 1fr 1\.2fr; \}/)
})

test('the open mobile menu can scroll on short screens and follows the phone\'s collapsing browser bars', () => {
  const nav = rule('.nav-mobile nav')
  assert.match(nav, /max-height:\s*calc\(100vh - 4\.25rem\)/)
  assert.match(nav, /overflow-y:\s*auto/)
  assert.match(nav, /overscroll-behavior:\s*contain/)
  assert.match(css, /@supports \(height: 100dvh\) \{ \.nav-mobile nav \{ max-height: calc\(100dvh - 4\.25rem\); \} \}/)
})

test('tap targets are at least 44px high on touch screens', () => {
  assert.match(rule('.nav-mobile summary'), /min-height:\s*2\.75rem/)
  assert.match(rule('.chip--link'), /min-height:\s*2\.75rem/)
  assert.match(rule('.legal-toc a'), /min-height:\s*2\.5rem/)
  assert.match(css, /\.nav-mobile nav a:not\(\.button\) \{ padding: 0\.85rem 0\.8rem;/)
  assert.match(css, /\.site-footer li a \{ display: inline-block; padding: 0\.35rem 0;/)
  assert.match(rule('.store'), /min-height:\s*3\.5rem/)
  assert.match(css, /a, button, summary \{ touch-action: manipulation; \}/)
})

test('hover "lift" effects exist only for real pointers, so taps never leave them stuck', () => {
  const hover = blockAfter('@media (hover: hover)')
  assert.match(hover, /\.card:hover \{ transform: translateY\(-2px\)/)
  assert.match(hover, /\.button:hover \{[^}]*transform: translateY\(-1px\)/)
  assert.match(hover, /a\.store:hover \{ transform: translateY\(-1px\); \}/)
  const outside = css.replace(hover, '')
  assert.doesNotMatch(outside, /:hover \{[^}]*transform:/, 'no hover transform outside the (hover: hover) block')
  assert.doesNotMatch(outside, /\.card:hover/)
})

test('the legal "On this page" list is a swipeable chip row on phones and a sticky list on desktop', () => {
  const toc = rule('.legal-toc ol')
  assert.match(toc, /display:\s*flex/)
  assert.match(toc, /overflow-x:\s*auto/)
  assert.match(toc, /scroll-snap-type:\s*x proximity/)
  const desktop = blockAfter('@media (min-width: 900px)')
  assert.match(desktop, /\.legal-toc \{ position: sticky;/)
  assert.match(desktop, /\.legal-toc ol \{ display: grid;/)
})

test('very small phones (320px) and very large screens are handled', () => {
  const tiny = blockAfter('@media (max-width: 359px)')
  assert.match(tiny, /\.container \{ padding: 0 1rem; \}/)
  assert.match(tiny, /h1 \{ font-size: 2rem; \}/)
  assert.match(tiny, /\.nav-mobile__label \{ display: none; \}/)
  assert.match(blockAfter('@media (min-width: 1200px)'), /--maxw: 1180px/)
  const xl = blockAfter('@media (min-width: 1600px)')
  assert.match(xl, /html \{ font-size: 112\.5%; \}/)
})

test('phones held sideways: the header stops being sticky and spacing shrinks', () => {
  const landscape = blockAfter('@media (max-height: 30rem) and (orientation: landscape)')
  assert.match(landscape, /\.site-header \{ position: static; \}/)
  assert.match(landscape, /\.nav-mobile nav \{ max-height: calc\(100vh - 3\.5rem\); \}/)
  assert.match(landscape, /html \{ scroll-padding-top: 0; \}/)
})

test('print: the legal pages print as plain documents, without navigation, footer or buttons', () => {
  const print = blockAfter('@media print')
  assert.match(print, /\.site-header, \.site-footer, \.skip-link, \.cta-band, \.legal-toc[^{]*\{ display: none !important; \}/)
  assert.match(print, /a\[href\^='http'\]::after \{ content: ' \(' attr\(href\) '\)'/)
  assert.match(print, /break-inside: avoid/)
})

test('anchors land below the sticky header', () => {
  assert.match(rule('html'), /scroll-padding-top:\s*5rem/)
  assert.match(css, /\.prose\.legal h2 \{ scroll-margin-top: 5\.5rem;/)
})
