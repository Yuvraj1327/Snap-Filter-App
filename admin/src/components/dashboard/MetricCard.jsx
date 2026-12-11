import Icon from '../ui/Icon.jsx'

// One headline figure with a coloured icon tile. `trend` is { percent } or null; it is only
// passed when the backend gave something to compare with, so nothing is ever invented.
export default function MetricCard({ icon, tone = 'blue', label, value, hint, trend }) {
  return (
    <div className="card metric">
      <span className={`metric__icon metric__icon--${tone}`} aria-hidden="true">
        <Icon name={icon} size={24} />
      </span>
      <div className="metric__body">
        <div className="metric__label">{label}</div>
        <div className="metric__row">
          <span className="metric__value">{value}</span>
          {trend && (
            <span className={`metric__trend metric__trend--${trend.percent >= 0 ? 'up' : 'down'}`} title="Compared with the previous 7 days">
              <Icon name={trend.percent >= 0 ? 'arrow-up' : 'arrow-down'} size={12} strokeWidth={2.4} />
              {trend.percent >= 0 ? '+' : ''}{trend.percent}%
            </span>
          )}
        </div>
        {hint && <div className="metric__hint">{hint}</div>}
      </div>
    </div>
  )
}
