import { useRef, useState } from 'react'

import { Badge } from '../ui/Badge.jsx'
import Button from '../ui/Button.jsx'
import { Card } from '../ui/Card.jsx'
import { Field, TextAreaField, TextField } from '../ui/Form.jsx'
import { ConfirmDialog } from '../ui/Modal.jsx'
import { Notice } from '../ui/States.jsx'
import Toggle from '../ui/Toggle.jsx'
import { useToast } from '../ui/toastContext.js'
import { useAction } from '../../hooks/useAction.js'
import { appConfigService } from '../../services/appConfigService.js'
import { errorMessage, fieldErrors } from '../../utils/errors.js'
import { validateAppSettings, validateImageFile } from '../../utils/validation.js'

// Each section edits a slice of the single app-settings record and PATCHes only that slice,
// so two sections can never overwrite each other's fields. Settings -> Application and
// App Configuration render the same sections over the same data.

const initial = (settings, fields) => Object.fromEntries(fields.map((k) => [k, typeof settings[k] === 'boolean' ? settings[k] : (settings[k] ?? '')]))

function useSection(settings, fields, onSaved) {
  const [values, setValues] = useState(() => initial(settings, fields))
  const [errors, setErrors] = useState({})
  const { run, busy } = useAction()
  const set = (key) => (value) => setValues((v) => ({ ...v, [key]: value }))
  const dirty = fields.some((k) => (typeof settings[k] === 'boolean' ? settings[k] : (settings[k] ?? '')) !== values[k])

  // Returns the saved settings, or undefined when validation / the server refused.
  async function save(message = 'Saved') {
    const problems = validateAppSettings({ ...settings, ...values })
    const mine = Object.fromEntries(Object.entries(problems).filter(([k]) => fields.includes(k)))
    setErrors(mine)
    if (Object.keys(mine).length) return undefined
    const body = Object.fromEntries(fields.map((k) => [k, typeof values[k] === 'string' ? values[k].trim() : values[k]]))
    const saved = await run(() => appConfigService.updateSettings(body), message, { onError: (e) => setErrors(fieldErrors(e)) })
    if (saved) {
      setValues(initial(saved, fields))
      onSaved(saved)
    }
    return saved ?? undefined
  }
  return { values, set, errors, busy, dirty, save, reset: () => (setValues(initial(settings, fields)), setErrors({})) }
}

function SaveBar({ form, label = 'Save changes' }) {
  return (
    <div className="form__actions">
      <Button onClick={form.reset} disabled={form.busy || !form.dirty}>
        Discard
      </Button>
      <Button type="submit" variant="primary" loading={form.busy} disabled={!form.dirty}>
        {label}
      </Button>
    </div>
  )
}

// ------------------------------------------------------------------ branding
const BRANDING = ['app_name']

export function BrandingSection({ settings, onSaved }) {
  const form = useSection(settings, BRANDING, onSaved)
  const toast = useToast()
  const fileRef = useRef(null)
  const [file, setFile] = useState(null)
  const [fileError, setFileError] = useState(null)
  const [removing, setRemoving] = useState(false)
  const { run, busy: uploading } = useAction()

  async function upload() {
    const problem = validateImageFile(file, 'logo')
    setFileError(problem)
    if (problem) return
    const saved = await run(() => appConfigService.uploadLogo(file), 'Logo updated', { onError: (e) => setFileError(errorMessage(e)) })
    if (saved) {
      setFile(null)
      if (fileRef.current) fileRef.current.value = ''
      onSaved(saved)
    }
  }
  async function remove() {
    const saved = await run(() => appConfigService.removeLogo(), 'Logo removed')
    setRemoving(false)
    if (saved) onSaved(saved)
    else toast.error('The logo could not be removed.')
  }

  return (
    <Card title="App name & logo">
      <form className="form" onSubmit={(e) => (e.preventDefault(), form.save('App name saved'))} noValidate>
        <TextField label="App name" value={form.values.app_name} onChange={form.set('app_name')} error={form.errors.app_name} maxLength={100} />
        <SaveBar form={form} label="Save name" />
      </form>
      <hr style={{ border: 0, borderTop: '1px solid var(--border)', margin: 'var(--space-5) 0' }} />
      <div className="stack" style={{ gap: 'var(--space-3)' }}>
        <strong>Logo</strong>
        {settings.logo_url ? <img className="logo-preview" src={settings.logo_url} alt={`${settings.app_name} logo`} /> : <span className="muted">{settings.logo_path ? 'The logo could not be loaded right now.' : 'No custom logo uploaded. The app uses its built-in New Looks logo.'}</span>}
        <Field label="Upload a new logo" hint="PNG, JPEG, WebP or SVG, up to 2 MB." error={fileError}>
          {(a11y) => <input ref={fileRef} className="input" type="file" accept="image/png,image/jpeg,image/webp,image/svg+xml" onChange={(e) => (setFile(e.target.files?.[0] ?? null), setFileError(null))} {...a11y} />}
        </Field>
        <div className="row">
          <Button variant="primary" onClick={upload} loading={uploading} disabled={!file}>
            Upload logo
          </Button>
          {settings.logo_path && (
            <Button variant="danger" onClick={() => setRemoving(true)} disabled={uploading}>
              Remove logo
            </Button>
          )}
        </div>
      </div>
      {removing && (
        <ConfirmDialog title="Remove the logo?" confirmLabel="Remove" busy={uploading} onCancel={() => setRemoving(false)} onConfirm={remove}>
          <p>The current logo file will be deleted from storage. The app falls back to no logo until you upload another.</p>
        </ConfirmDialog>
      )}
    </Card>
  )
}

// ------------------------------------------------------------------ contact & links
const LINKS = ['support_email', 'website_url', 'facebook_url', 'instagram_url', 'twitter_url', 'youtube_url', 'terms_url', 'privacy_url']

export function ContactLinksSection({ settings, onSaved }) {
  const form = useSection(settings, LINKS, onSaved)
  const { values, set, errors } = form
  return (
    <Card title="Support, links & legal">
      <form className="form" onSubmit={(e) => (e.preventDefault(), form.save('Links saved'))} noValidate>
        <TextField label="Support email" type="email" value={values.support_email} onChange={set('support_email')} error={errors.support_email} hint="Shown to customers who need help." />
        <div className="form__grid">
          <TextField label="Website" type="url" value={values.website_url} onChange={set('website_url')} error={errors.website_url} placeholder="https://" />
          <TextField label="Facebook" type="url" value={values.facebook_url} onChange={set('facebook_url')} error={errors.facebook_url} placeholder="https://" />
          <TextField label="Instagram" type="url" value={values.instagram_url} onChange={set('instagram_url')} error={errors.instagram_url} placeholder="https://" />
          <TextField label="X / Twitter" type="url" value={values.twitter_url} onChange={set('twitter_url')} error={errors.twitter_url} placeholder="https://" />
          <TextField label="YouTube" type="url" value={values.youtube_url} onChange={set('youtube_url')} error={errors.youtube_url} placeholder="https://" />
        </div>
        <div className="form__grid">
          <TextField label="Terms of service URL" type="url" value={values.terms_url} onChange={set('terms_url')} error={errors.terms_url} placeholder="https://" />
          <TextField label="Privacy policy URL" type="url" value={values.privacy_url} onChange={set('privacy_url')} error={errors.privacy_url} placeholder="https://" />
        </div>
        <SaveBar form={form} />
      </form>
    </Card>
  )
}

// ------------------------------------------------------------------ maintenance mode
const MAINTENANCE = ['maintenance_mode', 'maintenance_message']

export function MaintenanceSection({ settings, onSaved }) {
  const form = useSection(settings, MAINTENANCE, onSaved)
  const [confirming, setConfirming] = useState(false)
  const turningOn = form.values.maintenance_mode && !settings.maintenance_mode

  async function submit(event) {
    event.preventDefault()
    if (turningOn) return setConfirming(true) // switching ON affects every customer: always confirm
    await form.save(form.values.maintenance_mode ? 'Maintenance message saved' : 'Maintenance mode is off')
  }
  async function confirm() {
    await form.save('Maintenance mode is ON')
    setConfirming(false)
  }

  return (
    <Card title="Maintenance mode" actions={<Badge tone={settings.maintenance_mode ? 'warning' : 'success'}>{settings.maintenance_mode ? 'ON' : 'Off'}</Badge>}>
      <form className="form" onSubmit={submit} noValidate>
        <Toggle label="Put the app in maintenance mode" hint="The app reads this setting and shows your message instead of its normal screens." checked={form.values.maintenance_mode} onChange={form.set('maintenance_mode')} />
        <TextAreaField label="Message shown to customers" value={form.values.maintenance_message} onChange={form.set('maintenance_message')} error={form.errors.maintenance_message} maxLength={500} placeholder="We are making improvements and will be back shortly." />
        <SaveBar form={form} />
      </form>
      {confirming && (
        <ConfirmDialog title="Turn maintenance mode on?" confirmLabel="Turn on" busy={form.busy} onCancel={() => setConfirming(false)} onConfirm={confirm}>
          <p>Customers will be told the app is unavailable until you turn this off again.</p>
        </ConfirmDialog>
      )}
    </Card>
  )
}

// ------------------------------------------------------------------ versions & forced update
const VERSIONS = [
  'min_supported_version_android', 'latest_version_android', 'store_url_android',
  'min_supported_version_ios', 'latest_version_ios', 'store_url_ios',
  'force_update', 'update_message',
] // fmt: skip

export function VersionSection({ settings, onSaved }) {
  const form = useSection(settings, VERSIONS, onSaved)
  const [confirming, setConfirming] = useState(false)
  const { values, set, errors } = form
  const turningOn = values.force_update && !settings.force_update

  async function submit(event) {
    event.preventDefault()
    if (turningOn && !Object.keys(validateAppSettings({ ...settings, ...values })).length) return setConfirming(true)
    await form.save('Version policy saved')
  }
  async function confirm() {
    await form.save('Forced update is ON')
    setConfirming(false)
  }

  return (
    <Card title="App versions & forced update">
      <form className="form" onSubmit={submit} noValidate>
        <Notice>Customers on a version below the <strong>minimum supported</strong> version must update. With <strong>force update</strong> on, anyone below the <strong>latest</strong> version must update too; otherwise they are only offered the update.</Notice>
        <div className="form__grid">
          <div className="form">
            <strong>Android</strong>
            <TextField label="Minimum supported version" value={values.min_supported_version_android} onChange={set('min_supported_version_android')} error={errors.min_supported_version_android} placeholder="1.0.0" />
            <TextField label="Latest version" value={values.latest_version_android} onChange={set('latest_version_android')} error={errors.latest_version_android} placeholder="1.2.0" />
            <TextField label="Play Store link" type="url" value={values.store_url_android} onChange={set('store_url_android')} error={errors.store_url_android} placeholder="https://" />
          </div>
          <div className="form">
            <strong>iOS</strong>
            <TextField label="Minimum supported version" value={values.min_supported_version_ios} onChange={set('min_supported_version_ios')} error={errors.min_supported_version_ios} placeholder="1.0.0" />
            <TextField label="Latest version" value={values.latest_version_ios} onChange={set('latest_version_ios')} error={errors.latest_version_ios} placeholder="1.2.0" />
            <TextField label="App Store link" type="url" value={values.store_url_ios} onChange={set('store_url_ios')} error={errors.store_url_ios} placeholder="https://" />
          </div>
        </div>
        <Toggle label="Force update" hint="Everyone below the latest version must update before using the app." checked={values.force_update} onChange={set('force_update')} error={errors.force_update} />
        <TextAreaField label="Update message (optional)" value={values.update_message} onChange={set('update_message')} error={errors.update_message} maxLength={500} />
        <SaveBar form={form} />
      </form>
      {confirming && (
        <ConfirmDialog title="Force everyone to update?" confirmLabel="Force update" busy={form.busy} onCancel={() => setConfirming(false)} onConfirm={confirm}>
          <p>Customers on any version below the latest will be blocked until they update. Make sure the new version is live in the stores first.</p>
        </ConfirmDialog>
      )}
    </Card>
  )
}

