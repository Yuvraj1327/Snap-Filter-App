import { useEffect, useRef, useState } from 'react'
import { NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom'

import Button from '../components/ui/Button.jsx'
import { useAuth } from '../context/authContext.js'
import { NAV_ITEMS } from './navItems.js'

function ProfileMenu() {
  const { email, logout } = useAuth()
  const navigate = useNavigate()
  const [open, setOpen] = useState(false)
  const ref = useRef(null)

  useEffect(() => {
    if (!open) return undefined
    const close = (e) => {
      if (e.type === 'keydown' ? e.key === 'Escape' : !ref.current?.contains(e.target)) setOpen(false)
    }
    document.addEventListener('mousedown', close)
    document.addEventListener('keydown', close)
    return () => {
      document.removeEventListener('mousedown', close)
      document.removeEventListener('keydown', close)
    }
  }, [open])

  return (
    <div className="profile" ref={ref}>
      <button type="button" className="profile__button" aria-haspopup="menu" aria-expanded={open} onClick={() => setOpen((o) => !o)}>
        <span className="avatar">{(email ?? 'A')[0].toUpperCase()}</span>
        <span className="profile__name">{email ?? 'Admin'}</span>
      </button>
      {open && (
        <div className="menu" role="menu">
          <div className="menu__meta">
            <strong>Administrator</strong>
            <div className="muted">{email}</div>
          </div>
          <button type="button" role="menuitem" className="menu__item" onClick={() => (setOpen(false), navigate('/settings'))}>
            Account settings
          </button>
          <button type="button" role="menuitem" className="menu__item" onClick={logout}>
            Sign out
          </button>
        </div>
      )}
    </div>
  )
}

// Shell for all authenticated admin pages: sidebar, top bar, content.
export default function AdminLayout() {
  const [navOpen, setNavOpen] = useState(false)
  const location = useLocation()

  const current = NAV_ITEMS.find((i) => (i.end ? location.pathname === i.to : location.pathname.startsWith(i.to)))

  return (
    <div className="shell">
      <aside className={`sidebar${navOpen ? ' open' : ''}`} aria-label="Main navigation">
        <div className="sidebar__brand">
          <span className="sidebar__logo">S</span>
          Snap Filter Admin
        </div>
        <nav className="sidebar__nav">
          {NAV_ITEMS.map((item) => (
            <NavLink key={item.to} to={item.to} end={item.end} onClick={() => setNavOpen(false)} className={({ isActive }) => `nav-link${isActive ? ' active' : ''}`}>
              <span className="nav-link__icon" aria-hidden="true">
                {item.icon}
              </span>
              {item.label}
            </NavLink>
          ))}
        </nav>
      </aside>
      <div className={`scrim${navOpen ? ' open' : ''}`} onClick={() => setNavOpen(false)} aria-hidden="true" />
      <div className="main">
        <header className="topbar">
          <div className="topbar__left">
            <Button className="menu-button" size="sm" aria-label="Open navigation" onClick={() => setNavOpen(true)}>
              ☰
            </Button>
            <strong>{current?.label ?? 'Admin'}</strong>
          </div>
          <ProfileMenu />
        </header>
        <main className="content">
          <Outlet />
        </main>
      </div>
    </div>
  )
}
