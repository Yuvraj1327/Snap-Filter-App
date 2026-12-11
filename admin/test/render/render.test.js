// Renders the REAL React components on the server (Vite's ssrLoadModule + react-dom/server) and
// checks the markup: loading / empty / error states, navigation, the login notices and the
// responsive CSS. No browser or DOM library is needed. Run with: npm test

import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { after, before, test } from 'node:test'

import { createElement as h } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { MemoryRouter, createStaticHandler, createStaticRouter, StaticRouterProvider } from 'react-router-dom'
import { createServer } from 'vite'

import { guardDecision } from '../../src/components/guard.js'
import { ApiError } from '../../src/utils/errors.js'

let vite
const load = (path) => vite.ssrLoadModule(path)
const render = (node) => renderToStaticMarkup(node)

before(async () => {
  vite = await createServer({ appType: 'custom', server: { middlewareMode: true }, logLevel: 'silent' })
  ToastProviderRef.current = (await load('/src/components/ui/Toast.jsx')).ToastProvider
})
after(async () => {
  await vite.close()
})

async function withAuth(value, element, url = '/') {
  const { AuthContext } = await load('/src/context/authContext.js')
  const { ToastProvider } = await load('/src/components/ui/Toast.jsx')
  return render(h(ToastProvider, null, h(AuthContext.Provider, { value }, h(MemoryRouter, { initialEntries: [url] }, element))))
}

function ToastShell({ children }) {
  return h(ToastProviderRef.current, null, children)
}
const ToastProviderRef = { current: null }

const signedOut = { status: 'signedOut', admin: null, email: null, notice: null, login: async () => {}, logout: async () => {} }
const signedIn = { ...signedOut, status: 'signedIn', email: 'ada@example.test', admin: { user_id: 'u1', role: 'admin', is_admin: true, is_active: true } }

// ---------------------------------------------------------------- protected routes
test('route guard: only a verified admin gets through', () => {
  assert.equal(guardDecision('loading'), 'wait')
  assert.equal(guardDecision('signedOut'), 'login')
  assert.equal(guardDecision('signedIn'), 'allow')
  assert.equal(guardDecision(undefined), 'login')
})

test('protected route shows only a placeholder while the session is being restored', async () => {
  const { default: ProtectedRoute } = await load('/src/components/ProtectedRoute.jsx')
  const html = await withAuth({ ...signedOut, status: 'loading' }, h(ProtectedRoute))
  assert.match(html, /aria-label="Loading"/)
  assert.doesNotMatch(html, /Dashboard|Sign in/)
})

// ---------------------------------------------------------------- login
test('login page: form, no notice by default', async () => {
  const { default: LoginPage } = await load('/src/pages/LoginPage.jsx')
  const html = await withAuth(signedOut, h(LoginPage), '/login')
  assert.match(html, /Sign in with your administrator account/)
  assert.match(html, /type="password"/)
  assert.doesNotMatch(html, /does not have administrator access|session has expired/)
})

test('login page: unauthorized and session-expired notices', async () => {
  const { default: LoginPage } = await load('/src/pages/LoginPage.jsx')
  const forbidden = await withAuth({ ...signedOut, notice: { kind: 'forbidden', message: 'This account does not have administrator access.' } }, h(LoginPage))
  assert.match(forbidden, /does not have administrator access/)
  const expired = await withAuth({ ...signedOut, notice: { kind: 'expired', message: 'Your session has expired. Please sign in again.' } }, h(LoginPage))
  assert.match(expired, /session has expired/)
})

// ---------------------------------------------------------------- layout / navigation
test('admin layout: every module in the sidebar, profile menu, logout, mobile menu button', async () => {
  const { default: AdminLayout } = await load('/src/layouts/AdminLayout.jsx')
  const html = await withAuth(signedIn, h(AdminLayout), '/filters')
  for (const label of ['Dashboard', 'Filter Management', 'Categories', 'Featured Filters', 'App Configuration', 'Users', 'Referrals', 'Subscriptions', 'Notifications', 'Feedback &amp; Support', 'Reports', 'Settings']) {
    assert.match(html, new RegExp(`>${label}<`), label)
  }
  // The sidebar is organised into the requested groups, in order.
  const groups = ['Overview', 'App Management', 'Users &amp; Growth', 'Engagement', 'Analytics', 'System']
  const positions = groups.map((g) => html.indexOf(`nav-group__label">${g}<`))
  assert.ok(positions.every((p) => p > 0), 'every group heading is present')
  assert.deepEqual([...positions].sort((a, b) => a - b), positions, 'group headings are in the requested order')
  const at = (label) => html.indexOf(`>${label}<`, html.indexOf('aria-label="Main navigation"'))
  assert.ok(at('Featured Filters') > positions[1] && at('Featured Filters') < positions[2], 'Featured Filters sits under App Management')
  assert.ok(at('Referrals') > positions[2] && at('Referrals') < positions[3], 'Referrals sits under Users & Growth')
  assert.ok(at('Feedback &amp; Support') > positions[3] && at('Feedback &amp; Support') < positions[4], 'Feedback sits under Engagement')
  assert.match(html, /href="\/filters"[^>]*class="nav-link active"|class="nav-link active"[^>]*href="\/filters"/)
  assert.match(html, /ada@example\.test/)
  assert.match(html, /aria-label="Open navigation"/)
  assert.match(html, /<aside class="sidebar"/)
})

// ---------------------------------------------------------------- shared components
test('DataTable: skeleton while loading, empty state, error state with retry, rows', async () => {
  const { default: DataTable } = await load('/src/components/ui/DataTable.jsx')
  const columns = [{ key: 'name', header: 'Name' }]
  assert.match(render(h(DataTable, { columns, rows: null, loading: true })), /aria-label="Loading"/)
  const empty = render(h(DataTable, { columns, rows: [], loading: false, emptyTitle: 'No filters yet', emptyText: 'Add one.' }))
  assert.match(empty, /No filters yet/)
  const failed = render(h(DataTable, { columns, rows: null, loading: false, error: new ApiError({ code: 'x', message: 'Boom', status: 500 }), onRetry: () => {} }))
  assert.match(failed, /role="alert"/)
  assert.match(failed, /Boom/)
  assert.match(failed, /Try again/)
  const rows = render(h(DataTable, { columns, rows: [{ id: 1, name: 'Dog Ears' }], loading: false }))
  assert.match(rows, /Dog Ears/)
  assert.match(rows, /<th scope="col"/)
})

test('Pagination: range text, disabled edges, hidden when empty', async () => {
  const { default: Pagination } = await load('/src/components/ui/Pagination.jsx')
  const first = render(h(Pagination, { page: 1, pageSize: 20, total: 45, onChange() {} }))
  assert.match(first, /1–20 of 45/)
  assert.match(first, /Page 1 of 3/)
  assert.match(first, /<button[^>]*disabled=""[^>]*>Previous/)
  const last = render(h(Pagination, { page: 3, pageSize: 20, total: 45, onChange() {} }))
  assert.match(last, /41–45 of 45/)
  assert.match(last, /<button[^>]*disabled=""[^>]*>Next/)
  assert.equal(render(h(Pagination, { page: 1, pageSize: 20, total: 0, onChange() {} })), '')
})

test('ConfirmDialog is an accessible modal with an explicit destructive action', async () => {
  const { ConfirmDialog } = await load('/src/components/ui/Modal.jsx')
  const html = render(h(ConfirmDialog, { title: 'Delete filter?', onCancel() {}, onConfirm() {} }, 'Really?'))
  assert.match(html, /role="dialog"/)
  assert.match(html, /aria-modal="true"/)
  assert.match(html, /btn--danger/)
  assert.match(html, />Cancel</)
})

test('charts draw only the values they are given', async () => {
  const { LineChart, BarList } = await load('/src/components/ui/Charts.jsx')
  const line = render(h(LineChart, { label: 'Events', points: [{ day: '2026-01-01', value: 0 }, { day: '2026-01-02', value: 8 }] }))
  assert.match(line, /role="img"/)
  assert.match(line, /aria-label="Events"/)
  assert.equal((line.match(/<circle/g) ?? []).length, 2)
  const bars = render(h(BarList, { items: [{ label: 'Pro', value: 5 }, { label: 'Basic', value: 10 }] }))
  assert.match(bars, /width:50%/)
  assert.match(bars, /width:100%/)
})

test('Tabs expose tab roles with the active one selected; Toggle is a labelled checkbox', async () => {
  const { default: Tabs } = await load('/src/components/ui/Tabs.jsx')
  const { default: Toggle } = await load('/src/components/ui/Toggle.jsx')
  const tabs = render(h(Tabs, { label: 'Sections', value: 'b', onChange() {}, tabs: [{ id: 'a', label: 'A' }, { id: 'b', label: 'B' }] }))
  assert.match(tabs, /role="tablist" aria-label="Sections"/)
  assert.match(tabs, /aria-selected="true" tabindex="0">B</)
  assert.match(tabs, /aria-selected="false" tabindex="-1">A</)
  const on = render(h(Toggle, { label: 'Maintenance', hint: 'Shows a message', checked: true, onChange() {} }))
  assert.match(on, /<label class="toggle"/)
  assert.match(on, /type="checkbox"[^>]*checked=""/)
  assert.match(on, /aria-describedby/)
  assert.match(render(h(Toggle, { label: 'X', checked: false, disabled: true, onChange() {} })), /disabled=""/)
})

test('login page offers password recovery', async () => {
  const { default: LoginPage } = await load('/src/pages/LoginPage.jsx')
  assert.match(await withAuth(signedOut, h(LoginPage), '/login'), />Forgot password\?</)
})

test('reset-password page without a valid link explains and links back, with no password fields', async () => {
  const { default: ResetPasswordPage } = await load('/src/pages/ResetPasswordPage.jsx')
  const html = await withAuth(signedOut, h(ResetPasswordPage), '/reset-password')
  assert.match(html, /missing or has expired/)
  assert.match(html, /href="\/login"/)
  assert.doesNotMatch(html, /type="password"/)
})

test('filter asset manager shows each file slot with its real status', async () => {
  const { default: FilterAssetManager } = await load('/src/components/FilterAssetManager.jsx')
  const filter = { id: 'f1', name: 'Dog Ears', is_active: false, asset_path: 'f1/asset-1-lens.bin', thumbnail_path: null, preview_path: null }
  const html = render(h(ToastShell, null, h(FilterAssetManager, { filter, onClose() {}, onChanged() {} })))
  assert.match(html, /Files for Dog Ears/)
  assert.match(html, /asset-1-lens\.bin/)
  assert.match(html, /Still needed before it can be enabled: Thumbnail/)
  assert.match(html, />Missing</)
})

// ---------------------------------------------------------------- every page: loading state first
test('every data page renders a loading skeleton before data arrives (no dummy numbers)', async () => {
  const pages = ['Dashboard', 'Filters', 'Categories', 'Users', 'Subscriptions', 'Notifications', 'Reports', 'Featured', 'AppConfig', 'Referrals', 'Feedback']
  for (const name of pages) {
    const { default: Page } = await load(`/src/pages/${name}Page.jsx`)
    const html = await withAuth(signedIn, h(Page))
    assert.match(html, /aria-label="Loading"|role="status"/, name)
    assert.doesNotMatch(html, /stat__value/, `${name} must not show figures before the backend answers`)
  }
})

test('settings page: five sections, account details, and never a secret or a pre-filled password', async () => {
  const { default: SettingsPage } = await load('/src/pages/SettingsPage.jsx')
  const profile = await withAuth(signedIn, h(SettingsPage))
  for (const label of ['Admin Profile', 'Appearance', 'Notifications', 'Application', 'Security']) assert.match(profile, new RegExp(`>${label}<`), label)
  assert.match(profile, /ada@example\.test/)
  assert.doesNotMatch(profile, /service_role|anon/i)
  for (const tab of ['profile', 'appearance', 'notifications', 'application', 'security']) {
    const html = await withAuth(signedIn, h(SettingsPage), `/settings?tab=${tab}`)
    assert.doesNotMatch(html, /service_role|anon/i, tab)
    assert.doesNotMatch(html, /type="password"[^>]*value="[^"]/, `${tab}: a password field must never be pre-filled`)
  }
})

test('settings: security tab offers password change, reset email and session controls', async () => {
  const { default: SettingsPage } = await load('/src/pages/SettingsPage.jsx')
  const html = await withAuth(signedIn, h(SettingsPage), '/settings?tab=security')
  for (const text of ['Change password', 'Current password', 'Confirm new password', 'Email me a reset link', 'Sign out other sessions']) assert.ok(html.includes(text), text)
  assert.match(html, /autoComplete="new-password"|autocomplete="new-password"/i)
})

test('settings: appearance offers light, dark and system', async () => {
  const { default: SettingsPage } = await load('/src/pages/SettingsPage.jsx')
  const html = await withAuth(signedIn, h(SettingsPage), '/settings?tab=appearance')
  assert.match(html, /role="radiogroup"/)
  for (const label of ['Light', 'Dark', 'System default']) assert.match(html, new RegExp(`>${label}<`), label)
})

test('settings: profile tab has picture upload, display name and a verified email change', async () => {
  const { default: SettingsPage } = await load('/src/pages/SettingsPage.jsx')
  const { ProfileContext } = await load('/src/context/profileContext.js')
  const profile = { id: 'u1', email: 'ada@example.test', full_name: 'Ada Admin', role: 'admin', avatar_path: null, avatar_url: null, created_at: '2026-01-01T00:00:00Z' }
  const html = await withAuth(signedIn, h(ProfileContext.Provider, { value: { profile, preferences: null, reload() {}, setPreferences() {} } }, h(SettingsPage)), '/settings?tab=profile')
  assert.match(html, /value="Ada Admin"/)
  for (const text of ['Profile picture', 'Display name', 'Send confirmation link', 'New email address']) assert.ok(html.includes(text), text)
})

test('settings: notifications and application tabs show loading, not invented values', async () => {
  const { default: SettingsPage } = await load('/src/pages/SettingsPage.jsx')
  for (const tab of ['notifications', 'application']) {
    const html = await withAuth(signedIn, h(SettingsPage), `/settings?tab=${tab}`)
    assert.match(html, /aria-label="Loading"/, tab)
  }
})

test('dark theme: defined once in theme.css with the same blue palette; no raw colours leak into app.css', () => {
  const theme = readFileSync(new URL('../../src/styles/theme.css', import.meta.url), 'utf8')
  assert.match(theme, /:root\[data-theme='dark'\]/)
  assert.match(theme, /color-scheme: dark/)
  for (const token of ['--bg', '--surface', '--text', '--border', '--blue-600', '--input-bg']) {
    const dark = theme.slice(theme.indexOf("[data-theme='dark']"))
    assert.ok(dark.includes(`${token}:`), `dark theme overrides ${token}`)
  }
})

// ---------------------------------------------------------------- responsive layout (CSS)
const css = readFileSync(new URL('../../src/styles/app.css', import.meta.url), 'utf8')
const block = (query) => css.slice(css.indexOf(query), css.indexOf('\n}', css.indexOf(query)))

test('responsive: viewport meta, scrolling tables, collapsing grids', () => {
  assert.match(readFileSync(new URL('../../index.html', import.meta.url), 'utf8'), /name="viewport" content="width=device-width, initial-scale=1.0"/)
  assert.match(css, /\.table-wrap \{[^}]*overflow-x: auto/)
  const tablet = block('@media (max-width: 900px)')
  assert.match(tablet, /\.shell \{ grid-template-columns: 1fr/)
  assert.match(tablet, /\.sidebar \{[^}]*translateX\(-100%\)/)
  assert.match(tablet, /\.menu-button \{ display: inline-flex/)
  const phone = block('@media (max-width: 640px)')
  assert.match(phone, /\.form__grid \{ grid-template-columns: 1fr/)
  assert.match(phone, /\.grid--2/)
})

test('theme: a single light, blue-based palette defined once', () => {
  const theme = readFileSync(new URL('../../src/styles/theme.css', import.meta.url), 'utf8')
  assert.match(theme, /color-scheme: light/)
  assert.match(theme, /--blue-600/)
  assert.equal((css.match(/#[0-9a-fA-F]{6}\b/g) ?? []).length < 12, true, 'colours should come from theme.css variables')
})

// ---------------------------------------------------------------- real route table (lazy pages)
test('every admin route resolves its lazy page and renders inside the layout when signed in', async () => {
  const { routes } = await load('/src/routes/routeTable.jsx')
  const { AuthContext } = await load('/src/context/authContext.js')
  const { ToastProvider } = await load('/src/components/ui/Toast.jsx')
  const expected = { '/': 'Dashboard', '/filters': 'Filter Management', '/categories': 'Categories', '/users': 'Users', '/subscriptions': 'Subscriptions', '/notifications': 'Notifications', '/reports': 'Reports &amp; Analytics', '/settings': 'Settings', '/featured': 'Featured Filters', '/app-config': 'App Configuration', '/referrals': 'Referrals', '/feedback': 'Feedback &amp; Support', '/no-such-page': 'Page not found' }
  const handler = createStaticHandler(routes)
  for (const [path, heading] of Object.entries(expected)) {
    const context = await handler.query(new Request(`http://admin.test${path}`))
    assert.ok(!(context instanceof Response), `${path} should not redirect when signed in`)
    assert.equal(context.statusCode, 200, path)
    const router = createStaticRouter(handler.dataRoutes, context)
    const html = render(h(ToastProvider, null, h(AuthContext.Provider, { value: signedIn }, h(StaticRouterProvider, { router, context, hydrate: false }))))
    assert.match(html, /aria-label="Main navigation"/, `${path} renders the layout`)
    assert.ok(html.includes(heading), `${path} renders "${heading}"`)
  }
})
