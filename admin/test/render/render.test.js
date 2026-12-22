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
test('admin layout: every module in the sidebar, icons, search, notifications, profile menu, menu toggle', async () => {
  const { default: AdminLayout } = await load('/src/layouts/AdminLayout.jsx')
  const html = await withAuth(signedIn, h(AdminLayout), '/filters')
  for (const label of ['Dashboard', 'Filter Management', 'Hairstyles', 'Beards &amp; Moustaches', 'Categories', 'Featured Filters', 'App Configuration', 'Users', 'Referrals', 'Subscriptions', 'Revenue', 'Notifications', 'Feedback &amp; Support', 'Reports', 'Settings']) {
    assert.match(html, new RegExp(`>${label}<`), label)
  }
  // The sidebar is organised into the requested groups, in order.
  const groups = ['Overview', 'App Management', 'Users &amp; Growth', 'Engagement', 'Analytics', 'System']
  const positions = groups.map((g) => html.indexOf(`nav-group__label">${g}<`))
  assert.ok(positions.every((p) => p > 0), 'every group heading is present')
  assert.deepEqual([...positions].sort((a, b) => a - b), positions, 'group headings are in the requested order')
  const at = (label) => html.indexOf(`>${label}<`, html.indexOf('aria-label="Main navigation"'))
  assert.ok(at('Featured Filters') > positions[1] && at('Featured Filters') < positions[2], 'Featured Filters sits under App Management')
  assert.ok(at('Hairstyles') > positions[1] && at('Beards &amp; Moustaches') < positions[2], 'Hairstyles and Beards & Moustaches sit under App Management')
  assert.ok(at('Revenue') > positions[2] && at('Revenue') < positions[3], 'Revenue sits under Users & Growth')
  assert.ok(at('Referrals') > positions[2] && at('Referrals') < positions[3], 'Referrals sits under Users & Growth')
  assert.ok(at('Feedback &amp; Support') > positions[3] && at('Feedback &amp; Support') < positions[4], 'Feedback sits under Engagement')
  assert.match(html, /href="\/filters"[^>]*class="nav-link active"|class="nav-link active"[^>]*href="\/filters"/)
  assert.match(html, /ada@example\.test/)
  assert.match(html, /aria-label="Toggle navigation"/)
  assert.match(html, /<input class="search__input"[^>]*placeholder="Search users, filters, categories..."/)
  assert.match(html, /aria-label="Notifications: nothing needs attention"/)
  assert.equal((html.match(/<svg[^>]*class="nav-link__icon"/g) ?? []).length, 16, 'every sidebar item has an icon')
  assert.match(html, />Filter Analytics</)
  assert.match(html, /<img class="sidebar__logo"/)
  assert.match(html, /<aside class="sidebar"/)
  assert.match(html, /<img class="sidebar__logo" src="\/logo.png"/)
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

test('Settings is pinned in the sidebar footer, below the scrolling menu', async () => {
  const { default: AdminLayout } = await load('/src/layouts/AdminLayout.jsx')
  const html = await withAuth(signedIn, h(AdminLayout), '/settings')
  const nav = html.indexOf('<nav class="sidebar__nav"')
  const navEnd = html.indexOf('</nav>', nav)
  const footer = html.indexOf('<div class="sidebar__footer">')
  assert.ok(nav > 0 && footer > navEnd, 'the footer comes after (outside) the scrolling nav')
  const inNav = html.slice(nav, navEnd)
  const inFooter = html.slice(footer, html.indexOf('</aside>', footer))
  assert.doesNotMatch(inNav, />Settings</, 'Settings is not in the scrolling part')
  assert.match(inFooter, /<a class="nav-link active" aria-current="page" href="\/settings"[^>]*>.*Settings<\/a>/)
  assert.match(inFooter, /nav-group__label">System</)
  for (const label of ['Dashboard', 'Reports', 'Filter Analytics', 'Feedback &amp; Support']) assert.match(inNav, new RegExp(`>${label}<`), label)
  assert.match(css, /\.sidebar__nav \{[^}]*flex: 1 1 auto; min-height: 0;[^}]*overflow-y: auto/, 'only the menu scrolls')
  assert.match(css, /\.sidebar__footer \{ flex: none;/)
})

test('sign out is two clicks: the menu item only opens a dialog, and only the dialog\'s button signs out', async () => {
  const { default: SignOutDialog } = await load('/src/components/SignOutDialog.jsx')
  const html = render(h(SignOutDialog, { onCancel() {}, onSignOut() {} }))
  assert.match(html, /role="dialog"[^>]*aria-modal="true"/)
  assert.match(html, />Sign out\?</)
  assert.match(html, />Cancel</)
  assert.match(html, /<button[^>]*class="btn btn--danger"[^>]*>Sign out<\/button>/)

  // The layout renders no dialog until the profile menu item is used, and the menu item is not wired to logout itself.
  const { default: AdminLayout } = await load('/src/layouts/AdminLayout.jsx')
  const layout = await withAuth(signedIn, h(AdminLayout), '/')
  assert.doesNotMatch(layout, /role="dialog"/)
  const source = readFileSync(new URL('../../src/layouts/AdminLayout.jsx', import.meta.url), 'utf8')
  assert.doesNotMatch(source, /onClick=\{logout\}/, 'the profile menu must not call logout directly')
  assert.match(source, /<SignOutDialog onCancel=\{\(\) => setSigningOut\(false\)\} onSignOut=\{logout\}/)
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

test('branding: the New Looks logo is on the login page, in the head, and every referenced file exists', async () => {
  const { default: LoginPage } = await load('/src/pages/LoginPage.jsx')
  assert.match(await withAuth(signedOut, h(LoginPage), '/login'), /<img class="login__logo" src="\/logo.png" alt="New Looks"/)
  const index = readFileSync(new URL('../../index.html', import.meta.url), 'utf8')
  for (const file of ['favicon.png', 'apple-touch-icon.png', 'logo.png']) {
    readFileSync(new URL(`../../public/${file}`, import.meta.url)) // throws if missing
    if (file !== 'logo.png') assert.ok(index.includes(`/${file}`), file)
  }
  assert.doesNotMatch(index, /favicon\.svg/)
})

test('login page: the supplied background, the card scaled and placed from the artwork\'s own ratios, always light', () => {
  readFileSync(new URL('../../public/login-bg.jpg', import.meta.url)) // throws if the artwork is missing
  const login = css.slice(css.indexOf('.login {'), css.indexOf('.login__card {'))
  assert.match(login, /url\('\/login-bg.jpg'\) center \/ cover no-repeat/)
  assert.match(login, /--login-w: min\(max\(32\.4vw, 57\.6vh\), 94vw, 620px\)/, '542px of the 1672x941 picture, scaled like background-size: cover')
  assert.match(login, /--surface: #fff; --text: var\(--light-text\)[^}]*color-scheme: light/, 'the page stays light even when the admin uses the dark theme')
  assert.match(css, /\.login__card \{[^}]*width: var\(--login-w\)[^}]*font-size: clamp\(13px, calc\(var\(--login-w\) \/ 32\), 24px\)/, 'contents scale with the card')
  assert.match(css, /@media \(max-width: 700px\) \{ \.login__card \{ transform: none;/, 'phones get a plain centred card')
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

test('automatic filter upload: pick a picture and nothing else; no alignment controls anywhere', async () => {
  const { default: AutoFilterUpload } = await load('/src/components/AutoFilterUpload.jsx')
  const html = render(h(ToastShell, null, h(AutoFilterUpload, { onClose() {}, onChanged() {} })))
  assert.match(html, /Upload filter/)
  assert.match(html, /type="file"/)
  assert.match(html, /accept="image\/png,image\/webp"/)
  assert.match(html, /Upload and process/)
  assert.match(html, /nothing to adjust/i)
  // No manual alignment: no sliders, number inputs, offsets, scale or rotation fields.
  assert.doesNotMatch(html, /type="range"|type="number"/)
  assert.doesNotMatch(html, /anchor|offset|rotation|scale|X\/Y/i)
})

test('filters page: 3D model and 2D picture uploads are separate actions; the manual form stays available', async () => {
  const { default: FiltersPage } = await load('/src/pages/FiltersPage.jsx')
  const html = await withAuth(signedIn, h(ToastShell, null, h(FiltersPage)), '/filters')
  assert.match(html, />Upload 3D model</)
  assert.match(html, />Upload 2D picture</)
  assert.match(html, />Add manually</)
})

test('3D model upload: a .glb, a name, Hairstyles or Beards and an optional preview photo; no alignment controls anywhere', async () => {
  const { default: Model3dUpload } = await load('/src/components/Model3dUpload.jsx')
  const html = render(h(ToastShell, null, h(Model3dUpload, { onClose() {}, onChanged() {} })))
  assert.match(html, /Upload 3D model/)
  assert.match(html, /accept="\.glb,model\/gltf-binary"/)
  assert.match(html, />Hairstyles</)
  assert.match(html, />Beards</)
  assert.match(html, /Preview photo \(optional\)/)
  assert.match(html, /Upload and analyse/)
  assert.match(html, /flat pictures/)
  assert.doesNotMatch(html, /type="range"|type="number"/)
  assert.doesNotMatch(html, /<label[^>]*>[^<]*(offset|rotation|scale|anchor|X\/Y)/i)
})

test('filter asset manager: a 3D model has no AR-asset swap slot (only its preview photo) and says how to replace it', async () => {
  const { default: FilterAssetManager } = await load('/src/components/FilterAssetManager.jsx')
  const filter = { id: 'm1', name: 'Pompadour', provider: 'custom_3d', is_active: false, asset_path: 'm1/asset-9-pompadour.glb', thumbnail_path: 'm1/thumb.webp', preview_path: null, model_bytes: 1234567 }
  const html = render(h(ToastShell, null, h(FilterAssetManager, { filter, onClose() {}, onChanged() {} })))
  assert.match(html, /3D model<\/strong>: asset-9-pompadour\.glb \(1\.2 MB\)/)
  assert.match(html, /Upload 3D model/)
  assert.doesNotMatch(html, /Upload ar asset|Replace ar asset/i)
  assert.match(html, /Replace preview photo/)
  assert.doesNotMatch(html, /Replace thumbnail|Replace preview</i)
  assert.match(html, /never the effect|always the 3D model/)
})

// ---------------------------------------------------------------- dashboard (reference design)
const insightsData = {
  generated_at: '2026-12-11T18:00:00Z', days: 30,
  popular_filters: [{ filter_id: 'f1', filter_name: 'Cat Ears', events: 6, unique_users: 2 }],
  recent_filters: [{ id: 'f1', name: 'Cat Ears', category_name: 'Animals', is_active: true, created_at: '2026-12-10T00:00:00Z' }],
  filter_usage: { views_last_7_days: 9, applied_last_7_days: 8, captured_last_7_days: 1, views_last_30_days: 20, applied_last_30_days: 8, captured_last_30_days: 2 },
  registrations: [{ day: '2026-12-10', count: 2 }, { day: '2026-12-11', count: 1 }],
  activity: [], subscriptions: [], referrals: { total: 1, last_7_days: 1, last_30_days: 1, series: [] },
  alerts: [{ kind: 'feedback', severity: 'info', message: '3 open feedback / support request(s) waiting.', count: 3 }],
}
async function withInsights(value, element) {
  const { InsightsContext } = await load('/src/context/insightsContext.js')
  return withAuth(signedIn, h(InsightsContext.Provider, { value }, element))
}
const loaded = { data: insightsData, error: null, loading: false, reload() {} }

test('dashboard panels show the backend figures: donut total and legend, top filter, growth chart, quick actions', async () => {
  const P = await load('/src/components/dashboard/Panels.jsx')
  const usage = await withInsights(loaded, h(P.FilterUsageCard, { insights: loaded }))
  assert.match(usage, /role="img" aria-label="Filters applied in the last 30 days: 8"/)
  assert.match(usage, /<strong>8<\/strong><span>Total Uses<\/span>/)
  assert.match(usage, /Top Filter<\/span><strong>75%<\/strong>/)
  assert.match(usage, /Others<\/span><strong>25%<\/strong>/)

  const top = await withInsights(loaded, h(P.TopFiltersCard, { insights: loaded }))
  assert.match(top, /Top Filters \(Last 30 Days\)/)
  assert.match(top, /Cat Ears/)
  assert.match(top, /href="\/reports\?tab=filter-analytics"/)

  const growth = await withInsights(loaded, h(P.UserGrowthCard, { insights: loaded }))
  assert.match(growth, /3 new user\(s\) in this period/)
  assert.match(growth, /<option value="7"[^>]*>Last 7 Days/)
  assert.match(growth, /role="img" aria-label="New registrations per day, last 7 days"/)

  const quick = render(h(MemoryRouter, null, h(P.QuickActions)))
  for (const [label, href] of [['Upload Filter', '/filters?new=1'], ['Add Category', '/categories?new=1'], ['Feature Filter', '/featured'], ['Send Notification', '/notifications?new=1']]) {
    assert.match(quick, new RegExp(`href="${href.replace(/[?]/g, '\\?')}"[^>]*>.*?${label}`), label)
  }
})

test('dashboard panels with no usage: empty donut at 0 and the reference empty message, nothing invented', async () => {
  const P = await load('/src/components/dashboard/Panels.jsx')
  const empty = { ...loaded, data: { ...insightsData, popular_filters: [], filter_usage: { ...insightsData.filter_usage, applied_last_30_days: 0 }, registrations: [] } }
  const usage = await withInsights(empty, h(P.FilterUsageCard, { insights: empty }))
  assert.match(usage, /<strong>0<\/strong><span>Total Uses<\/span>/)
  assert.match(usage, /Top Filter<\/span><strong>—<\/strong>/)
  assert.doesNotMatch(usage, /stroke-dasharray/, 'no segment is drawn for 0 uses')
  const top = await withInsights(empty, h(P.TopFiltersCard, { insights: empty }))
  assert.match(top, /No filter data yet/)
  assert.match(top, /Filter usage will appear here once users start using them/)
})

test('dashboard panels: loading and failure are shown, not blank or fake', async () => {
  const P = await load('/src/components/dashboard/Panels.jsx')
  const loading = { data: null, error: null, loading: true, reload() {} }
  assert.match(await withInsights(loading, h(P.FilterUsageCard, { insights: loading })), /aria-label="Loading"/)
  const failed = { data: null, error: new ApiError({ code: 'x', message: 'Insights are down', status: 500 }), loading: false, reload() {} }
  const html = await withInsights(failed, h(P.TopFiltersCard, { insights: failed }))
  assert.match(html, /Insights are down/)
  assert.match(html, /Try again/)
})

test('attention card lists real alerts with links and respects notification preferences', async () => {
  const P = await load('/src/components/dashboard/Panels.jsx')
  const { ProfileContext } = await load('/src/context/profileContext.js')
  const html = await withAuth(signedIn, h(ProfileContext.Provider, { value: { profile: null, preferences: null, reload() {}, setPreferences() {} } }, h(P.AttentionCard, { insights: loaded })))
  assert.match(html, /3 open feedback/)
  assert.match(html, /href="\/feedback"/)
  const muted = await withAuth(signedIn, h(ProfileContext.Provider, { value: { profile: null, preferences: { in_app_feedback: false }, reload() {}, setPreferences() {} } }, h(P.AttentionCard, { insights: { ...loaded, data: { ...insightsData, registrations: [], referrals: { ...insightsData.referrals, last_7_days: 0 } } } })))
  assert.doesNotMatch(muted, /open feedback/)
})

test('metric card: icon tile, value, hint, and a trend badge only when one is given', async () => {
  const { default: MetricCard } = await load('/src/components/dashboard/MetricCard.jsx')
  const up = render(h(MetricCard, { icon: 'users', tone: 'blue', label: 'Total Users', value: '12', hint: '3 active', trend: { percent: 25 } }))
  assert.match(up, /metric__icon--blue/)
  assert.match(up, /Total Users/)
  assert.match(up, /metric__trend--up[^>]*>.*\+25%/)
  assert.match(render(h(MetricCard, { icon: 'users', label: 'x', value: '1', trend: { percent: -10 } })), /metric__trend--down[^>]*>.*-10%/)
  assert.doesNotMatch(render(h(MetricCard, { icon: 'users', label: 'x', value: '1', trend: null })), /metric__trend/)
})

test('banner: shows the "Manage App Filters Easily" artwork only (no second banner, so no arrows or dots)', async () => {
  const { default: HeroBanner, MAIN_BANNER_SRC } = await load('/src/components/dashboard/HeroBanner.jsx')
  assert.equal(MAIN_BANNER_SRC, '/dashboard-banner-main.jpg')
  const html = render(h(MemoryRouter, null, h(HeroBanner)))
  assert.match(html, /<img class="hero__image" src="\/dashboard-banner-main.jpg" alt="New Looks: Manage app filters easily/)
  assert.equal((html.match(/<img/g) || []).length, 1)
  assert.doesNotMatch(html, /dashboard-banner\.jpg/)
  assert.doesNotMatch(html, /hero__nav|hero__dots/)
})

test('top-bar search shows nothing until there is something to search for', async () => {
  const { default: GlobalSearch } = await load('/src/components/GlobalSearch.jsx')
  const html = render(h(MemoryRouter, null, h(GlobalSearch)))
  assert.match(html, /role="search"/)
  assert.doesNotMatch(html, /search__panel/)
})

// ---------------------------------------------------------------- every page: loading state first
test('every data page renders a loading skeleton before data arrives (no dummy numbers)', async () => {
  const pages = ['Dashboard', 'Filters', 'Hairstyles', 'BeardStyles', 'Revenue', 'Categories', 'Users', 'Subscriptions', 'Notifications', 'Reports', 'Featured', 'AppConfig', 'Referrals', 'Feedback']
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
  // Light theme: the original solid blue sidebar. Dark theme: a deeper navy. Both with white text.
  const light = theme.slice(0, theme.indexOf("[data-theme='dark']"))
  const dark = theme.slice(theme.indexOf("[data-theme='dark']"))
  assert.match(light, /--sidebar-1: var\(--blue-900\)/)
  assert.match(light, /--bg: #f4f7fb/)
  assert.match(light, /--sidebar-fg: #ffffff/)
  assert.match(dark, /--sidebar-1: #0c2a7a/)
  assert.match(dark, /--sidebar-fg: #ffffff/)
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
  const desktop = block('@media (min-width: 901px)')
  assert.match(desktop, /\.shell--collapsed \{ grid-template-columns: 0 1fr; \}/, 'the desktop toggle slides the column shut (animated), it never hides the mobile drawer')
  assert.match(desktop, /\.shell--collapsed \.sidebar \{ visibility: hidden; transition: visibility 0s linear 0\.28s; \}/)
  assert.match(css, /\.shell \{[^}]*transition: grid-template-columns 0\.28s/)
  assert.match(tablet, /\.scrim \{[^}]*opacity: 0[^}]*transition: opacity/, 'the scrim fades instead of popping')
  assert.match(tablet, /\.sidebar \{[^}]*transition: transform 0\.28s/)
  assert.match(css, /prefers-reduced-motion: reduce\) \{ \.sidebar, \.scrim, \.shell/, 'motion is switched off for people who ask for that')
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
  const expected = { '/': 'Dashboard', '/filters': 'Filter Management', '/hairstyles': 'Hairstyles', '/beard-styles': 'Beards &amp; Moustaches', '/revenue': 'Revenue Management', '/categories': 'Categories', '/users': 'Users', '/subscriptions': 'Subscriptions', '/notifications': 'Notifications', '/reports': 'Reports &amp; Analytics', '/settings': 'Settings', '/featured': 'Featured Filters', '/app-config': 'App Configuration', '/referrals': 'Referrals', '/feedback': 'Feedback &amp; Support', '/no-such-page': 'Page not found' }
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

// ---------------------------------------------------------------- hairstyles, beards & moustaches, revenue
const draft3d = (extra = {}) => ({ id: 'f1', name: 'Classic Short', description: null, category_name: 'Hairstyles', provider: 'custom_3d', kind: 'hair', style: null, is_active: false, live: false, category_active: true, has_human_photo: false, sort_order: 0, asset_path: 'f1/m.glb', thumbnail_path: 'f1/t.webp', model_bytes: 2048, created_at: '2026-12-01T10:00:00Z', updated_at: '2026-12-02T10:00:00Z', preview_url: 'https://signed.test/p.webp', model_meta: { status: 'ok', problems: [], warnings: [], stats: { triangles: 1200 } }, ...extra })

test('hairstyles page: its own upload action, loading first, no figures before the backend answers', async () => {
  const { default: Page } = await load('/src/pages/HairstylesPage.jsx')
  const html = await withAuth(signedIn, h(ToastShell, null, h(Page)), '/hairstyles')
  assert.match(html, /<h1>Hairstyles<\/h1>/)
  assert.match(html, />Upload hairstyle</)
  assert.match(html, /aria-label="Loading"/)
  assert.doesNotMatch(html, /metric__value/)
  assert.match(html, /aria-label="Search hairstyles"/)
  assert.match(html, /aria-label="Filter by status"/)
  assert.doesNotMatch(html, /aria-label="Filter by category"/, 'hairstyles have no beard/moustache split')
})

test('beards & moustaches page: category filter, search, status and its own upload action', async () => {
  const { default: Page } = await load('/src/pages/BeardStylesPage.jsx')
  const html = await withAuth(signedIn, h(ToastShell, null, h(Page)), '/beard-styles')
  assert.match(html, /<h1>Beards &amp; Moustaches<\/h1>/)
  assert.match(html, />Upload beard \/ moustache</)
  assert.match(html, /aria-label="Filter by category"/)
  assert.match(html, />Beards</)
  assert.match(html, />Moustaches</)
  assert.match(html, /aria-label="Filter by status"/)
})

test('unclassified filters table: loading state, and the action matches the section', async () => {
  const { default: Table } = await load('/src/components/styles/UnclassifiedFilters.jsx')
  const { SECTIONS } = await load('/src/utils/styles.js')
  for (const section of [SECTIONS.hair, SECTIONS.beard]) {
    const html = render(h(ToastShell, null, h(Table, { section, service: { listUnclassified: () => new Promise(() => {}), classify() {} }, onChanged() {} })))
    assert.match(html, /Filters with no type yet/)
    assert.match(html, /aria-label="Loading"/)
  }
})

test('built-in looks table: read-only, lists only this section, says they ship with the app', async () => {
  const { default: Table } = await load('/src/components/styles/BuiltInLooks.jsx')
  const { SECTIONS } = await load('/src/utils/styles.js')
  const bundled = { app_version: '1.0.0+1', items: [
    { slug: 'classic_short', name: 'Classic Short', kind: 'hair', style: null, has_2d: true, has_3d: true },
    { slug: 'mustache', name: 'Mustache', kind: 'beard', style: 'moustache', has_2d: true, has_3d: false },
  ] }
  const hair = render(h(Table, { section: SECTIONS.hair, bundled }))
  assert.match(hair, /Built into the app \(1\)/)
  assert.match(hair, /Classic Short/)
  assert.doesNotMatch(hair, /Mustache/)
  assert.match(hair, /version 1\.0\.0\+1/)
  assert.doesNotMatch(hair, /<button/, 'no actions: the looks live in the app bundle')
  const beard = render(h(Table, { section: SECTIONS.beard, bundled }))
  assert.match(beard, /Mustache/)
  assert.match(beard, />Moustache</)
})

test('style upload dialog: a .glb, an optional realistic photo, drafts only, no alignment controls', async () => {
  const { default: Dialog } = await load('/src/components/styles/StyleUploadDialog.jsx')
  const { SECTIONS } = await load('/src/utils/styles.js')
  const hair = render(h(ToastShell, null, h(Dialog, { section: SECTIONS.hair, service: {}, onClose() {}, onChanged() {} })))
  assert.match(hair, /accept="\.glb,model\/gltf-binary"/)
  assert.match(hair, /Realistic preview photo \(recommended\)/)
  assert.match(hair, /saved as a <strong>draft<\/strong>/)
  assert.match(hair, /Upload and check/)
  assert.doesNotMatch(hair, /<label[^>]*>Category/, 'a hairstyle has no beard/moustache choice')
  assert.doesNotMatch(hair, /type="range"|type="number"/)
  const beard = render(h(ToastShell, null, h(Dialog, { section: SECTIONS.beard, service: {}, onClose() {}, onChanged() {} })))
  assert.match(beard, />Beard</)
  assert.match(beard, />Moustache</)
  assert.match(beard, /counted separately/)
})

test('style preview dialog: shows the status, blocks publishing a model that failed its check, and explains why', async () => {
  const { default: Dialog } = await load('/src/components/styles/StylePreviewDialog.jsx')
  const { SECTIONS } = await load('/src/utils/styles.js')
  const props = { section: SECTIONS.hair, service: {}, onClose() {}, onChanged() {} }
  const ok = render(h(ToastShell, null, h(Dialog, { ...props, item: draft3d() })))
  assert.match(ok, /Preview: Classic Short/)
  assert.match(ok, />Draft</)
  assert.match(ok, /No realistic photo yet/)
  assert.match(ok, /<button[^>]*class="btn btn--primary"[^>]*>Publish<\/button>/)
  const bad = render(h(ToastShell, null, h(Dialog, { ...props, item: draft3d({ model_meta: { status: 'invalid', problems: ['No triangles.'], warnings: [] } }) })))
  assert.match(bad, /No triangles\./)
  assert.match(bad, /<button[^>]*disabled=""[^>]*>Publish<\/button>/)
  const live = render(h(ToastShell, null, h(Dialog, { ...props, item: draft3d({ is_active: true, live: true }) })))
  assert.match(live, />Unpublish</)
  const hidden = render(h(ToastShell, null, h(Dialog, { ...props, item: draft3d({ is_active: true, live: false, category_active: false }) })))
  assert.match(hidden, /category \(Hairstyles\) is disabled/)
})

test('style delete dialog: nothing can be deleted until the exact name is typed', async () => {
  const { default: Dialog } = await load('/src/components/styles/StyleDeleteDialog.jsx')
  const { SECTIONS } = await load('/src/utils/styles.js')
  const html = render(h(ToastShell, null, h(Dialog, { item: draft3d({ is_active: true, live: true }), section: SECTIONS.hair, service: {}, onClose() {}, onDeleted() {} })))
  assert.match(html, /Delete hairstyle\?/)
  assert.match(html, /cannot be undone/)
  assert.match(html, /disappear from the app/)
  assert.match(html, /Type &quot;Classic Short&quot; to confirm/)
  assert.match(html, /<button[^>]*class="btn btn--danger"[^>]*disabled=""[^>]*>Delete permanently<\/button>/)
})

test('style edit dialog: details and the photo can be changed, the model cannot', async () => {
  const { default: Dialog } = await load('/src/components/styles/StyleEditDialog.jsx')
  const { SECTIONS } = await load('/src/utils/styles.js')
  const html = render(h(ToastShell, null, h(Dialog, { item: draft3d({ kind: 'beard', style: 'moustache' }), section: SECTIONS.beard, service: {}, onClose() {}, onChanged() {} })))
  assert.match(html, /Edit beard or moustache/)
  assert.match(html, /value="Classic Short"/)
  assert.match(html, /<option value="moustache" selected="">Moustache<\/option>/)
  assert.match(html, /Add a realistic preview photo/)
  assert.doesNotMatch(html, /accept="\.glb/)
})

test('revenue page: loading first, never a figure before the backend answers', async () => {
  const { default: Page } = await load('/src/pages/RevenuePage.jsx')
  const html = await withAuth(signedIn, h(ToastShell, null, h(Page)), '/revenue')
  assert.match(html, /<h1>Revenue Management<\/h1>/)
  assert.match(html, /aria-label="Loading"/)
  assert.doesNotMatch(html, /metric__value/)
})

test('monetization status: says the figures are estimates, which stores are connected and what is still required', async () => {
  const { default: Status } = await load('/src/components/revenue/MonetizationStatus.jsx')
  const monetization = { amount_basis: 'plan_reference_price', amounts_are_estimates: true, google_play_verification: false, app_store_verification: true, plans_total: 2, plans_active: 1, plans_with_store_product: 0, store_transactions: 0, manual_grants: 3, has_revenue_data: false, missing_integrations: [{ code: 'store_products', title: 'Plans linked to store products', detail: 'Add the product id.' }, { code: 'payment_ledger', title: 'A ledger of settled payments', detail: 'Needs notifications.' }] }
  const html = await withAuth(signedIn, h(Status, { monetization }), '/revenue')
  assert.match(html, /estimates, not money received/)
  assert.match(html, /Google Play purchase verification<\/th><td><span class="badge badge--warning">Not configured/)
  assert.match(html, /App Store purchase verification<\/th><td><span class="badge badge--success">Configured/)
  assert.match(html, /Manual grants \(not revenue\)<\/th><td>3/)
  assert.match(html, /Required backend integration/)
  assert.match(html, /A ledger of settled payments\./)
  const ready = await withAuth(signedIn, h(Status, { monetization: { ...monetization, missing_integrations: [] } }), '/revenue')
  assert.doesNotMatch(ready, /Required backend integration/)
})
