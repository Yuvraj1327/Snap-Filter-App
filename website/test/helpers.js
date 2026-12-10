// Test helpers: build the real site (in a throw-away copy, so configuration and approved content
// can vary per test) and read the generated HTML. No test dependencies; only Node.

import { spawnSync } from 'node:child_process'
import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..')
export const PAGE_PATHS = ['/', '/features/', '/about/', '/contact/', '/support/', '/terms/', '/privacy/']

// Builds the site with the given PUBLIC_* env and file overrides ({ 'src/content/faq.json': '...' }).
export function buildSite({ env = {}, files = {} } = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'sfsite-'))
  for (const entry of ['src', 'public', 'astro.config.mjs', 'package.json']) {
    cpSync(join(ROOT, entry), join(dir, entry), { recursive: true })
  }
  symlinkSync(join(ROOT, 'node_modules'), join(dir, 'node_modules'))
  for (const [path, content] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, path)), { recursive: true })
    writeFileSync(join(dir, path), content)
  }
  // Start from a clean environment so developer .env values never leak into tests.
  const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !k.startsWith('PUBLIC_')))
  const result = spawnSync(process.execPath, [join(ROOT, 'node_modules/astro/bin/astro.mjs'), 'build'], {
    cwd: dir,
    env: { ...clean, ASTRO_TELEMETRY_DISABLED: '1', ...env },
    encoding: 'utf8',
  })
  if (result.status !== 0) throw new Error(`astro build failed:\n${result.stdout}\n${result.stderr}`)
  const out = join(dir, 'dist')
  return {
    out,
    log: result.stdout + result.stderr,
    read: (file) => readFileSync(join(out, file), 'utf8'),
    exists: (file) => existsSync(join(out, file)),
    page: (path) => readFileSync(join(out, path === '/' ? 'index.html' : `${path.replace(/^\//, '')}index.html`), 'utf8'),
    cleanup: () => rmSync(dir, { recursive: true, force: true }),
  }
}

// ---- tiny HTML helpers (the output is our own, so regexes are enough) ----
export const title = (html) => html.match(/<title>([^<]*)<\/title>/)?.[1]
export const meta = (html, key) => html.match(new RegExp(`<meta (?:name|property)="${key}" content="([^"]*)"`))?.[1]
export const canonical = (html) => html.match(/<link rel="canonical" href="([^"]*)"/)?.[1]
export const headings = (html) => [...html.matchAll(/<h([1-6])[ >]/g)].map((m) => Number(m[1]))
export const hrefs = (html) => [...html.matchAll(/<a [^>]*?href="([^"]*)"/g)].map((m) => decode(m[1]))
export const ids = (html) => new Set([...html.matchAll(/ id="([^"]+)"/g)].map((m) => m[1]))
export const text = (html) => decode(html.replace(/<script[\s\S]*?<\/script>/g, '').replace(/<style[\s\S]*?<\/style>/g, '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' '))
export const decode = (s) => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'")

// Maps an internal href to the file Astro generated for it.
export function fileFor(path) {
  const clean = path.split('#')[0].split('?')[0]
  if (clean.endsWith('/')) return `${clean.replace(/^\//, '')}index.html`
  return clean.replace(/^\//, '')
}
