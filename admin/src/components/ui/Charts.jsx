import { linePoints, niceMax, ticks, toPath } from '../../utils/chart.js'
import { formatNumber } from '../../utils/format.js'
import { donutSegments } from '../../utils/stats.js'

const W = 640
const H = 220
const PAD = { left: 44, right: 12, top: 12, bottom: 28 }

// points: [{ day: 'YYYY-MM-DD', value: number }]. Only plots the values it is given.
export function LineChart({ points, label }) {
  const innerW = W - PAD.left - PAD.right
  const innerH = H - PAD.top - PAD.bottom
  const max = niceMax(Math.max(0, ...points.map((p) => p.value)))
  const pts = linePoints(points.map((p) => p.value), innerW, innerH, max)
  const path = toPath(pts)
  // A short series is labelled on every point; a long one on first, middle and last only.
  const labelIdx = points.length <= 8 ? points.map((_, i) => i) : [0, Math.floor((points.length - 1) / 2), points.length - 1].filter((v, i, a) => a.indexOf(v) === i)
  return (
    <svg className="chart" viewBox={`0 0 ${W} ${H}`} role="img" aria-label={label}>
      <g transform={`translate(${PAD.left},${PAD.top})`}>
        {ticks(max).map((t) => {
          const y = innerH - (t / max) * innerH
          return (
            <g key={t}>
              <line className="chart__grid" x1="0" x2={innerW} y1={y} y2={y} />
              <text x="-8" y={y + 4} textAnchor="end">
                {formatNumber(Math.round(t))}
              </text>
            </g>
          )
        })}
        {pts.length > 0 && <path className="chart__area" d={`${path} L${pts[pts.length - 1].x},${innerH} L${pts[0].x},${innerH} Z`} />}
        <path className="chart__line" d={path} />
        {points.length <= 45 && pts.map((p, i) => <circle key={points[i].day} className="chart__dot" cx={p.x} cy={p.y} r="2.5" />)}
        {labelIdx.map((i) => (
          <text key={i} x={pts[i].x} y={innerH + 18} textAnchor={i === 0 ? 'start' : i === points.length - 1 ? 'end' : 'middle'}>
            {points[i].day.slice(5)}
          </text>
        ))}
      </g>
    </svg>
  )
}

// items: [{ label, value }] -> horizontal bars scaled to the largest value.
export function BarList({ items, valueLabel = (v) => formatNumber(v) }) {
  const max = Math.max(1, ...items.map((i) => i.value))
  return (
    <div className="bar-list">
      {items.map((item) => (
        <div key={item.label} className="bar-list__row">
          <span title={item.label} style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
            {item.label}
          </span>
          <div className="bar-list__track" role="presentation">
            <div className="bar-list__fill" style={{ width: `${(item.value / max) * 100}%` }} />
          </div>
          <span className="num" style={{ textAlign: 'right' }}>
            {valueLabel(item.value)}
          </span>
        </div>
      ))}
    </div>
  )
}

const DONUT_COLORS = ['var(--donut-1)', 'var(--donut-2)', 'var(--donut-3)']

// items: [{ label, value }] -> a ring split by value, with `center` text inside.
// With a total of 0 only the empty track is drawn.
export function DonutChart({ items, center, caption, label }) {
  const size = 150
  const stroke = 20
  const r = (size - stroke) / 2
  const c = 2 * Math.PI * r
  const segments = donutSegments(items)
  return (
    <div className="donut" role="img" aria-label={label}>
      <svg viewBox={`0 0 ${size} ${size}`} width={size} height={size} aria-hidden="true">
        <circle className="donut__track" cx={size / 2} cy={size / 2} r={r} fill="none" strokeWidth={stroke} />
        {segments.filter((s) => s.share > 0).map((s, i) => (
          <circle key={s.label} cx={size / 2} cy={size / 2} r={r} fill="none" stroke={DONUT_COLORS[i % DONUT_COLORS.length]} strokeWidth={stroke} strokeDasharray={`${s.share * c} ${c}`} strokeDashoffset={-s.start * c} transform={`rotate(-90 ${size / 2} ${size / 2})`} />
        ))}
      </svg>
      <div className="donut__center">
        <strong>{center}</strong>
        <span>{caption}</span>
      </div>
    </div>
  )
}
