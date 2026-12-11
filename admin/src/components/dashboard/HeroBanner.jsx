import { useState } from 'react'
import { Link } from 'react-router-dom'

import Icon from '../ui/Icon.jsx'

export const BANNER_SRC = '/dashboard-banner.jpg'

// The dashboard banner. If public/dashboard-banner.jpg exists it is shown as is (the artwork
// already carries the name, tagline and feature tiles). Without it a built-in banner with the
// logo, name and a Manage Filters button is shown, so the page never has a hole.
export default function HeroBanner({ appName = 'New Looks' }) {
  const [missing, setMissing] = useState(false)
  if (!missing) {
    return (
      <section className="hero hero--image" aria-label={`${appName} dashboard banner`}>
        <img className="hero__image" src={BANNER_SRC} alt={`${appName}: AR filters and effects platform. Manage filters, users, subscriptions and analyze your app's performance.`} onError={() => setMissing(true)} />
      </section>
    )
  }
  return (
    <section className="hero" aria-label={`${appName} dashboard banner`}>
      <img className="hero__logo" src="/logo.png" alt="" width="84" height="84" />
      <div className="hero__text">
        <h2 className="hero__title">{appName}</h2>
        <p className="hero__subtitle">AR Filters &amp; Effects Platform</p>
        <p className="hero__lead">Manage filters, users, subscriptions and analyze your app’s performance.</p>
      </div>
      <Link className="btn hero__cta" to="/filters">
        Manage Filters <Icon name="arrow-right" size={16} />
      </Link>
    </section>
  )
}
