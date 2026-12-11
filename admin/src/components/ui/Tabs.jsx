import { useId } from 'react'

// Accessible tab strip. The caller renders the active panel; `idPrefix` ties them together.
//   <Tabs label="Settings sections" tabs={[{ id, label }]} value={tab} onChange={setTab} />
export default function Tabs({ tabs, value, onChange, label }) {
  const prefix = useId()
  function onKeyDown(event) {
    const index = tabs.findIndex((t) => t.id === value)
    const step = { ArrowRight: 1, ArrowLeft: -1 }[event.key]
    if (!step) return
    event.preventDefault()
    onChange(tabs[(index + step + tabs.length) % tabs.length].id)
  }
  return (
    <div className="tabs" role="tablist" aria-label={label} onKeyDown={onKeyDown}>
      {tabs.map((t) => (
        <button key={t.id} id={`${prefix}-${t.id}`} type="button" role="tab" className="tab" aria-selected={value === t.id} tabIndex={value === t.id ? 0 : -1} onClick={() => onChange(t.id)}>
          {t.label}
        </button>
      ))}
    </div>
  )
}
