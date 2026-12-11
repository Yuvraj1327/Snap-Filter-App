// Sidebar structure. Groups are headings only; every item is a real route.
export const NAV_GROUPS = [
  { label: 'Overview', items: [{ to: '/', label: 'Dashboard', icon: '▦', end: true }] },
  {
    label: 'App Management',
    items: [
      { to: '/filters', label: 'Filter Management', icon: '✦' },
      { to: '/categories', label: 'Categories', icon: '☰' },
      { to: '/featured', label: 'Featured Filters', icon: '⭐' },
      { to: '/app-config', label: 'App Configuration', icon: '🛠' },
    ],
  },
  {
    label: 'Users & Growth',
    items: [
      { to: '/users', label: 'Users', icon: '👤' },
      { to: '/referrals', label: 'Referrals', icon: '🔗' },
      { to: '/subscriptions', label: 'Subscriptions', icon: '★' },
    ],
  },
  {
    label: 'Engagement',
    items: [
      { to: '/notifications', label: 'Notifications', icon: '🔔' },
      { to: '/feedback', label: 'Feedback & Support', icon: '💬' },
    ],
  },
  { label: 'Analytics', items: [{ to: '/reports', label: 'Reports', icon: '📈' }] },
  { label: 'System', items: [{ to: '/settings', label: 'Settings', icon: '⚙' }] },
]

export const NAV_ITEMS = NAV_GROUPS.flatMap((group) => group.items)
