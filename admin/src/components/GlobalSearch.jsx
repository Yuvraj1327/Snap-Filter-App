import { useCallback, useEffect, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'

import Icon from './ui/Icon.jsx'
import { useDismiss } from '../hooks/useDismiss.js'
import { listAllCategories } from '../services/categoriesService.js'
import { filtersService } from '../services/filtersService.js'
import { usersService } from '../services/usersService.js'
import { errorMessage } from '../utils/errors.js'
import { buildResults, LIMIT, MIN_QUERY } from '../utils/searchResults.js'

export default function GlobalSearch() {
  const navigate = useNavigate()
  const ref = useRef(null)
  const categoriesRef = useRef(null) // fetched once, filtered locally (the backend has no category search)
  const [text, setText] = useState('')
  const [open, setOpen] = useState(false)
  const [state, setState] = useState({ loading: false, error: null, groups: [] })
  const close = useCallback(() => setOpen(false), [])
  useDismiss(ref, open, close)

  const query = text.trim()
  const searchable = query.length >= MIN_QUERY

  useEffect(() => {
    if (!searchable) return undefined
    const controller = new AbortController()
    const timer = setTimeout(async () => {
      setState((s) => ({ ...s, loading: true, error: null }))
      try {
        categoriesRef.current ??= listAllCategories({ signal: controller.signal })
        const [users, filters, categories] = await Promise.all([
          usersService.list({ q: query, page_size: LIMIT }, { signal: controller.signal }),
          filtersService.list({ q: query, page_size: LIMIT }, { signal: controller.signal }),
          categoriesRef.current,
        ])
        setState({ loading: false, error: null, groups: buildResults({ users: users.items, filters: filters.items, categories }, query) })
      } catch (error) {
        if (controller.signal.aborted || error?.name === 'AbortError') return
        categoriesRef.current = null
        setState({ loading: false, error: errorMessage(error), groups: [] })
      }
    }, 300)
    return () => (clearTimeout(timer), controller.abort())
  }, [query, searchable])

  function go(to) {
    setOpen(false)
    setText('')
    navigate(to)
  }

  return (
    <div className="search" ref={ref} role="search">
      <Icon name="search" size={18} className="search__icon" />
      <input
        className="search__input"
        type="search"
        placeholder="Search users, filters, categories..."
        aria-label="Search users, filters and categories"
        value={text}
        maxLength={100}
        onChange={(e) => (setText(e.target.value), setOpen(true))}
        onFocus={() => setOpen(true)}
      />
      {open && searchable && (
        <div className="search__panel" role="listbox" aria-label="Search results">
          {state.loading && <div className="search__note">Searching…</div>}
          {state.error && <div className="search__note search__note--error" role="alert">{state.error}</div>}
          {!state.loading && !state.error && state.groups.length === 0 && <div className="search__note">No users, filters or categories match “{query}”.</div>}
          {!state.error && state.groups.map((group) => (
            <div key={group.label} role="group" aria-label={group.label}>
              <div className="search__group">{group.label}</div>
              {group.items.map((item) => (
                <button key={item.key} type="button" role="option" aria-selected="false" className="search__item" onClick={() => go(item.to)}>
                  <strong>{item.title}</strong>
                  {item.hint && <span className="muted">{item.hint}</span>}
                </button>
              ))}
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
