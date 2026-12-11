// Shapes the backend's search answers into the grouped rows of the top-bar search.

export const LIMIT = 4
export const MIN_QUERY = 2

// Pure: turns the three backend answers into the grouped rows the dropdown shows.
export function buildResults({ users = [], filters = [], categories = [] }, query) {
  const q = query.trim().toLowerCase()
  const groups = [
    {
      label: 'Users',
      items: users.slice(0, LIMIT).map((u) => ({ key: `u-${u.id}`, title: u.full_name || u.email || 'User', hint: u.full_name ? u.email : null, to: `/users?q=${encodeURIComponent(u.email || u.full_name || '')}` })),
    },
    {
      label: 'Filters',
      items: filters.slice(0, LIMIT).map((f) => ({ key: `f-${f.id}`, title: f.name, hint: f.category_name, to: `/filters?q=${encodeURIComponent(f.name)}` })),
    },
    {
      label: 'Categories',
      items: categories.filter((c) => c.name.toLowerCase().includes(q)).slice(0, LIMIT).map((c) => ({ key: `c-${c.id}`, title: c.name, hint: `${c.filter_count} filter(s)`, to: `/filters?category_id=${c.id}` })),
    },
  ]
  return groups.filter((g) => g.items.length > 0)
}
