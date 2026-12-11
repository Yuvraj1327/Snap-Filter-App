import { Card } from '../../components/ui/Card.jsx'
import { useToast } from '../../components/ui/toastContext.js'
import { useTheme } from '../../context/themeContext.js'
import { accountService } from '../../services/accountService.js'
import { errorMessage } from '../../utils/errors.js'

const OPTIONS = [
  { id: 'light', label: 'Light', hint: 'Bright surfaces' },
  { id: 'dark', label: 'Dark', hint: 'Easier on the eyes at night' },
  { id: 'system', label: 'System default', hint: 'Match this device' },
]

export default function AppearanceSection() {
  const { theme, resolved, setTheme } = useTheme()
  const toast = useToast()

  async function choose(id) {
    setTheme(id) // applies at once and is remembered in this browser
    try {
      await accountService.savePreferences({ theme: id }) // and for your next browser
    } catch (error) {
      toast.error(`Theme applied, but it could not be saved to your account: ${errorMessage(error)}`)
    }
  }

  return (
    <Card title="Theme">
      <div className="choice-grid" role="radiogroup" aria-label="Theme">
        {OPTIONS.map((o) => (
          <button key={o.id} type="button" role="radio" aria-checked={theme === o.id} className="choice" onClick={() => choose(o.id)}>
            <div className={`choice__swatch choice__swatch--${o.id}`} aria-hidden="true" />
            <strong>{o.label}</strong>
            <div className="muted">{o.hint}</div>
          </button>
        ))}
      </div>
      <p className="muted" style={{ marginTop: 16 }}>
        Currently showing the <strong>{resolved}</strong> theme. Your choice is saved in this browser and to your account.
      </p>
    </Card>
  )
}
