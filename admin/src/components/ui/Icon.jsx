// A small inline icon set (24x24, drawn with strokes so it follows `currentColor`).
// No icon library: each name maps to SVG path data below.

const CIRCLE = (cx, cy, r) => ({ cx, cy, r })

const ICONS = {
  home: { d: 'M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z' },
  layers: { d: 'M12 3 3 8l9 5 9-5-9-5z M3 12.5l9 5 9-5 M3 17l9 5 9-5' },
  grid: { d: 'M4 4h6v6H4z M14 4h6v6h-6z M4 14h6v6H4z M14 14h6v6h-6z' },
  star: { d: 'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z' },
  sliders: { d: 'M4 6h9 M19 6h1 M4 12h3 M13 12h7 M4 18h9 M19 18h1', circles: [CIRCLE(16, 6, 3), CIRCLE(10, 12, 3), CIRCLE(16, 18, 3)] },
  users: { d: 'M2.5 20c0-3.6 2.9-6 6.5-6s6.5 2.4 6.5 6 M17 14.2c2.7.2 4.5 2.2 4.5 5.3', circles: [CIRCLE(9, 8, 3.5), CIRCLE(17.5, 8.5, 2.5)] },
  user: { d: 'M4 21c0-4.4 3.6-7 8-7s8 2.6 8 7', circles: [CIRCLE(12, 8, 4)] },
  'user-plus': { d: 'M2 21c0-4 3-6 7-6 M19 8v6 M16 11h6', circles: [CIRCLE(9, 8, 4)] },
  link: { d: 'M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1 M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1' },
  crown: { d: 'M3 8l4.5 4L12 5l4.5 7L21 8l-2 11H5z' },
  bell: { d: 'M6 16v-5a6 6 0 0 1 12 0v5l1.5 2h-15z M10 21h4' },
  message: { d: 'M4 5h16v11H9l-5 4z' },
  'bar-chart': { d: 'M5 20v-9 M12 20V4 M19 20v-6' },
  pie: { d: 'M21 12A9 9 0 1 1 12 3 M12 3v9h9' },
  settings: { d: 'M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z', circles: [CIRCLE(12, 12, 3)] },
  search: { d: 'M20 20l-4-4', circles: [CIRCLE(11, 11, 7)] },
  menu: { d: 'M4 6h16 M4 12h16 M4 18h16' },
  'chevron-down': { d: 'M6 9l6 6 6-6' },
  'chevron-left': { d: 'M15 6l-6 6 6 6' },
  'chevron-right': { d: 'M9 6l6 6-6 6' },
  upload: { d: 'M12 16V4 M7 9l5-5 5 5 M4 20h16' },
  'folder-plus': { d: 'M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z M12 10v6 M9 13h6' },
  megaphone: { d: 'M3 11v2a1 1 0 0 0 1 1h3l8 4V6L7 10H4a1 1 0 0 0-1 1z M19 9a4 4 0 0 1 0 6' },
  calendar: { d: 'M4 7a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z M4 10h16 M8 3v4 M16 3v4' },
  phone: { d: 'M8 2h8a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V3a1 1 0 0 1 1-1z M11 18h2' },
  eye: { d: 'M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z', circles: [CIRCLE(12, 12, 3)] },
  play: { d: 'M10 8.5l5 3.5-5 3.5z', circles: [CIRCLE(12, 12, 9)] },
  pause: { d: 'M9 8v8 M15 8v8', circles: [CIRCLE(12, 12, 9)] },
  'arrow-up': { d: 'M12 19V5 M6 11l6-6 6 6' },
  'arrow-down': { d: 'M12 5v14 M6 13l6 6 6-6' },
  'arrow-right': { d: 'M5 12h14 M13 6l6 6-6 6' },
  close: { d: 'M6 6l12 12 M18 6L6 18' },
  scissors: { d: 'M8.1 8.1L20 20 M8.1 15.9L20 4', circles: [CIRCLE(6, 6, 3), CIRCLE(6, 18, 3)] },
  mustache: { d: 'M2 16c1.5-5 6-6.5 10-3.2 4-3.3 8.5-1.8 10 3.2-3-1.4-6-2-10 .2-4-2.2-7-1.6-10-.2z' },
  wallet: { d: 'M4 7a2 2 0 0 1 2-2h12v3 M4 7v11a2 2 0 0 0 2 2h13a1 1 0 0 0 1-1V9a1 1 0 0 0-1-1H6a2 2 0 0 1-2-2 M16 14h2' },
}

export default function Icon({ name, size = 20, className, strokeWidth = 1.8 }) {
  const icon = ICONS[name]
  if (!icon) return null
  return (
    <svg className={className} width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={strokeWidth} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
      <path d={icon.d} />
      {icon.circles?.map((c) => <circle key={`${c.cx}-${c.cy}`} cx={c.cx} cy={c.cy} r={c.r} />)}
    </svg>
  )
}
