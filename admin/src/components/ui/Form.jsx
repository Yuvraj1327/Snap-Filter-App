import { useId } from 'react'

// Label + control + hint + error, wired together for accessibility.
// `children` is a render function receiving the props the control needs.
export function Field({ label, error, hint, children }) {
  const id = useId()
  const describedBy = [error && `${id}-err`, hint && `${id}-hint`].filter(Boolean).join(' ') || undefined
  return (
    <div className="field">
      <label className="field__label" htmlFor={id}>
        {label}
      </label>
      {children({ id, 'aria-invalid': error ? 'true' : undefined, 'aria-describedby': describedBy })}
      {hint && (
        <span id={`${id}-hint`} className="field__hint">
          {hint}
        </span>
      )}
      {error && (
        <span id={`${id}-err`} className="field__error" role="alert">
          {error}
        </span>
      )}
    </div>
  )
}

export function TextField({ label, error, hint, value, onChange, ...rest }) {
  return (
    <Field label={label} error={error} hint={hint}>
      {(a11y) => <input className="input" value={value ?? ''} onChange={(e) => onChange(e.target.value)} {...a11y} {...rest} />}
    </Field>
  )
}

export function TextAreaField({ label, error, hint, value, onChange, ...rest }) {
  return (
    <Field label={label} error={error} hint={hint}>
      {(a11y) => <textarea className="textarea" value={value ?? ''} onChange={(e) => onChange(e.target.value)} {...a11y} {...rest} />}
    </Field>
  )
}

export function SelectField({ label, error, hint, value, onChange, options, placeholder, ...rest }) {
  return (
    <Field label={label} error={error} hint={hint}>
      {(a11y) => (
        <select className="select" value={value ?? ''} onChange={(e) => onChange(e.target.value)} {...a11y} {...rest}>
          {placeholder !== undefined && <option value="">{placeholder}</option>}
          {options.map((o) => (
            <option key={o.value} value={o.value}>
              {o.label}
            </option>
          ))}
        </select>
      )}
    </Field>
  )
}
