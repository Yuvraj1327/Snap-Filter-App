import { useId } from 'react'

// A labelled on/off checkbox with optional help text.
export default function Toggle({ label, hint, checked, onChange, disabled, error }) {
  const id = useId()
  return (
    <div>
      <label className="toggle" htmlFor={id}>
        <input id={id} type="checkbox" checked={Boolean(checked)} disabled={disabled} onChange={(e) => onChange(e.target.checked)} aria-describedby={hint ? `${id}-hint` : undefined} />
        <span className="toggle__text">
          <strong>{label}</strong>
          {hint && (
            <span id={`${id}-hint`} className="toggle__hint">
              {hint}
            </span>
          )}
        </span>
      </label>
      {error && (
        <span className="field__error" role="alert">
          {error}
        </span>
      )}
    </div>
  )
}
