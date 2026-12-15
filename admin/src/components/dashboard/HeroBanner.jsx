import { useRef, useState } from 'react'
import { Link } from 'react-router-dom'

import Icon from '../ui/Icon.jsx'

export const BANNER_SRC = '/dashboard-banner.jpg'
export const MAIN_BANNER_SRC = '/dashboard-banner-main.jpg'

const slidesFor = (appName) => [
  {
    src: MAIN_BANNER_SRC,
    alt: `${appName}: Manage app filters easily. Add, update and organize hair and beard styles for the live try-on experience.`,
  },
  {
    src: BANNER_SRC,
    alt: `${appName}: AR filters and effects platform. Manage filters, users, subscriptions and analyze your app's performance.`,
  },
]

// The dashboard banner: a row of banners that scrolls sideways (swipe, trackpad, the arrows or the dots).
// The "Manage app filters easily" artwork comes first. The artwork already carries the name, tagline and
// tiles, so the pictures are shown as they are. If a picture is missing it is skipped, and if none can be
// loaded a built-in banner with the logo, name and a Manage Filters button is shown, so the page never
// has a hole.
export default function HeroBanner({ appName = 'New Looks' }) {
  const [failed, setFailed] = useState({})
  const [index, setIndex] = useState(0)
  const track = useRef(null)
  const slides = slidesFor(appName).filter((s) => !failed[s.src])

  const goTo = (i) => {
    const el = track.current
    if (!el) return
    const next = (i + slides.length) % slides.length
    const calm = typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
    el.scrollTo({ left: next * el.clientWidth, behavior: calm ? 'auto' : 'smooth' })
  }
  const onScroll = (e) => {
    const el = e.currentTarget
    if (el.clientWidth) setIndex(Math.min(slides.length - 1, Math.round(el.scrollLeft / el.clientWidth)))
  }

  if (slides.length) {
    const many = slides.length > 1
    return (
      <section className="hero hero--image hero--carousel" aria-label={`${appName} dashboard banner`} aria-roledescription="carousel">
        <div className="hero__track" ref={track} onScroll={onScroll} tabIndex={0}>
          {slides.map((s, i) => (
            <div className="hero__slide" key={s.src} role="group" aria-roledescription="slide" aria-label={`Banner ${i + 1} of ${slides.length}`}>
              <img className="hero__image" src={s.src} alt={s.alt} onError={() => setFailed((f) => ({ ...f, [s.src]: true }))} />
            </div>
          ))}
        </div>
        {many && (
          <>
            <button type="button" className="hero__nav hero__nav--prev" aria-label="Previous banner" onClick={() => goTo(index - 1)}>
              <Icon name="chevron-left" size={20} />
            </button>
            <button type="button" className="hero__nav hero__nav--next" aria-label="Next banner" onClick={() => goTo(index + 1)}>
              <Icon name="chevron-right" size={20} />
            </button>
            <div className="hero__dots">
              {slides.map((s, i) => (
                <button type="button" key={s.src} className={`hero__dot${i === index ? ' is-active' : ''}`} aria-label={`Show banner ${i + 1}`} aria-current={i === index} onClick={() => goTo(i)} />
              ))}
            </div>
          </>
        )}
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
