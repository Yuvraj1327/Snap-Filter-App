import { useState } from 'react'

import { validateRange } from '../../utils/dateRange.js'
import Button from './Button.jsx'

// Applies a UTC date range. Invalid ranges are explained and never sent to the backend.
export default function DateRangeFilter({ value, onApply }) {
  const [draft, setDraft] = useState(value)
  const error = validateRange(draft)
  return (
    <form
      className="row"
      onSubmit={(e) => {
        e.preventDefault()
        if (!error) onApply(draft)
      }}
    >
      <label className="row">
        <span className="muted">From</span>
        <input className="input" type="date" value={draft.from} onChange={(e) => setDraft({ ...draft, from: e.target.value })} style={{ width: 'auto' }} />
      </label>
      <label className="row">
        <span className="muted">To</span>
        <input className="input" type="date" value={draft.to} onChange={(e) => setDraft({ ...draft, to: e.target.value })} style={{ width: 'auto' }} />
      </label>
      <Button type="submit" variant="primary" disabled={Boolean(error)}>
        Apply
      </Button>
      <span className="muted">Dates are UTC.</span>
      {error && (
        <span className="field__error" role="alert">
          {error}
        </span>
      )}
    </form>
  )
}
