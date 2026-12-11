import { useCallback, useEffect, useRef, useState } from 'react'
import { Link, Outlet, useLocation, useNavigate } from 'react-router-dom'

import GlobalSearch from '../components/GlobalSearch.jsx'
import SignOutDialog from '../components/SignOutDialog.jsx'
import Icon from '../components/ui/Icon.jsx'
import { InsightsProvider } from '../context/InsightsProvider.jsx'
import { ProfileProvider } from '../context/ProfileProvider.jsx'
import { useAuth } from '../context/authContext.js'
import { useInsights } from '../context/insightsContext.js'
import { useProfile } from '../context/profileContext.js'
import { useDismiss } from '../hooks/useDismiss.js'
import { visibleAlerts } from '../utils/alerts.js'
import { formatNumber } from '../utils/format.js'
import { sumWindow } from '../utils/stats.js'
import { currentItem, isItemActive, NAV_GROUPS } from './navItems.js'

const SIDEBAR_KEY = 'snapfilter.admin.sidebar'
const readCollapsed = () => {
  try {
    return localStorage.getItem(SIDEBAR_KEY) === 'collapsed'
  } catch {
    return false
  }
}

// Things that need an admin's attention, from real data and the admin's own notification choices.
function useAttention() {
  const { data } = useInsights()
  const { preferences } = useProfile()
  if (!data) return []
  return visibleAlerts(data, sumWindow(data.registrations, 'count', data.generated_at, 7), preferences)
}

function NotificationBell() {
  const alerts = useAttention()
  const { reload } = useInsights()
  const [open, setOpen] = useState(false)
  const ref = useRef(null)
  const close = useCallback(() => setOpen(false), [])
  useDismiss(ref, open, close)
  return (
    <div className="popover" ref={ref}>
      <button type="button" className="icon-button" aria-label={alerts.length ? `Notifications: ${alerts.length} need attention` : 'Notifications: nothing needs attention'} aria-haspopup="menu" aria-expanded={open} onClick={() => (!open && reload(), setOpen((o) => !o))}>
        <Icon name="bell" />
        {alerts.length > 0 && <span className="icon-button__dot" aria-hidden="true" />}
      </button>
      {open && (
        <div className="menu menu--wide" role="menu">
          <div className="menu__meta"><strong>Needs your attention</strong></div>
          {alerts.length === 0 && <div className="menu__empty muted">Nothing needs your attention right now.</div>}
          {alerts.map((a) => (
            <Link key={a.kind} role="menuitem" className="menu__item menu__alert" to={a.to ?? '/'} onClick={close}>
              {a.message}
            </Link>
          ))}
        </div>
      )}
    </div>
  )
}

function ProfileMenu() {
  const { email, logout } = useAuth()
  const { profile } = useProfile()
  const navigate = useNavigate()
  const [open, setOpen] = useState(false)
  const [signingOut, setSigningOut] = useState(false) // click 2 of 2 happens in the dialog
  const ref = useRef(null)
  const close = useCallback(() => setOpen(false), [])
  useDismiss(ref, open, close)
  const name = profile?.full_name || 'Admin'
  const avatar = profile?.avatar_url

  return (
    <div className="profile" ref={ref}>
      <button type="button" className="profile__button" aria-haspopup="menu" aria-expanded={open} onClick={() => setOpen((o) => !o)}>
        {avatar ? <img className="avatar" src={avatar} alt="" /> : <span className="avatar">{(name || email || 'A')[0].toUpperCase()}</span>}
        <span className="profile__name">
          <strong>{name}</strong>
          <span className="muted">{email}</span>
        </span>
        <Icon name="chevron-down" size={16} />
      </button>
      {open && (
        <div className="menu" role="menu">
          <div className="menu__meta">
            <strong>{profile?.full_name || 'Administrator'}</strong>
            <div className="muted">{email}</div>
          </div>
          <button type="button" role="menuitem" className="menu__item" onClick={() => (setOpen(false), navigate('/settings'))}>
            Account settings
          </button>
          <button type="button" role="menuitem" className="menu__item" onClick={() => (setOpen(false), setSigningOut(true))}>
            Sign out
          </button>
        </div>
      )}
      {signingOut && <SignOutDialog onCancel={() => setSigningOut(false)} onSignOut={logout} />}
    </div>
  )
}

function NavGroup({ group, location, badges, onNavigate }) {
  return (
    <div className="nav-group" role="group" aria-label={group.label}>
      <div className="nav-group__label">{group.label}</div>
      {group.items.map((item) => {
        const active = isItemActive(item, location.pathname, location.search)
        const badge = item.badge ? badges[item.badge] : undefined
        return (
          <Link key={item.label} to={item.tab ? `${item.to}?tab=${item.tab}` : item.to} onClick={onNavigate} className={`nav-link${active ? ' active' : ''}`} aria-current={active ? 'page' : undefined}>
            <Icon name={item.icon} size={19} className="nav-link__icon" />
            {item.label}
            {badge > 0 && <span className="nav-link__badge" aria-label={`${badge} open`}>{formatNumber(badge)}</span>}
          </Link>
        )
      })}
    </div>
  )
}

function Sidebar({ open, onNavigate }) {
  const location = useLocation()
  const attention = useAttention()
  const navRef = useRef(null)
  const badges = { feedback: attention.find((a) => a.kind === 'feedback')?.count }
  const scrolling = NAV_GROUPS.filter((g) => !g.pinned)
  const pinned = NAV_GROUPS.filter((g) => g.pinned)

  // On a short screen the menu scrolls; keep the current page's item in view.
  useEffect(() => {
    navRef.current?.querySelector('.nav-link.active')?.scrollIntoView?.({ block: 'nearest' })
  }, [location.pathname, location.search])

  return (
    <aside className={`sidebar${open ? ' open' : ''}`} aria-label="Main navigation">
      <div className="sidebar__brand">
        <img className="sidebar__logo" src="/logo.png" alt="" width="32" height="32" />
        New Looks Admin
      </div>
      <nav className="sidebar__nav" ref={navRef} aria-label="Pages">
        {scrolling.map((group) => <NavGroup key={group.label} group={group} location={location} badges={badges} onNavigate={onNavigate} />)}
      </nav>
      <div className="sidebar__footer">
        {pinned.map((group) => <NavGroup key={group.label} group={group} location={location} badges={badges} onNavigate={onNavigate} />)}
      </div>
    </aside>
  )
}

// Shell for all authenticated admin pages: sidebar, top bar, content.
export default function AdminLayout() {
  return (
    <ProfileProvider>
      <InsightsProvider>
        <Shell />
      </InsightsProvider>
    </ProfileProvider>
  )
}

function Shell() {
  const [navOpen, setNavOpen] = useState(false) // mobile drawer
  const [collapsed, setCollapsed] = useState(readCollapsed) // desktop: sidebar hidden
  const location = useLocation()
  const current = currentItem(location.pathname, location.search)

  useEffect(() => {
    try {
      localStorage.setItem(SIDEBAR_KEY, collapsed ? 'collapsed' : 'expanded')
    } catch {
      /* the choice just will not be remembered */
    }
  }, [collapsed])

  // Escape closes the mobile drawer.
  useEffect(() => {
    if (!navOpen) return undefined
    const onKey = (e) => e.key === 'Escape' && setNavOpen(false)
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [navOpen])

  // One button: opens the drawer on small screens, hides/shows the sidebar on large ones.
  const toggleMenu = () => (window.matchMedia('(max-width: 900px)').matches ? setNavOpen((o) => !o) : setCollapsed((c) => !c))

  return (
    <div className={`shell${collapsed ? ' shell--collapsed' : ''}`}>
      <Sidebar open={navOpen} onNavigate={() => setNavOpen(false)} />
      <div className={`scrim${navOpen ? ' open' : ''}`} onClick={() => setNavOpen(false)} aria-hidden="true" />
      <div className="main">
        <header className="topbar">
          <div className="topbar__left">
            <button type="button" className="icon-button" aria-label="Toggle navigation" aria-expanded={navOpen || !collapsed} onClick={toggleMenu}>
              <Icon name="menu" />
            </button>
            <strong className="topbar__title">{current?.label ?? 'Admin'}</strong>
          </div>
          <GlobalSearch />
          <div className="topbar__right">
            <NotificationBell />
            <ProfileMenu />
          </div>
        </header>
        <main className="content">
          <Outlet />
        </main>
      </div>
    </div>
  )
}
