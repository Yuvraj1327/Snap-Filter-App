// Sidebar structure. Groups are headings only; every item is a real route.
// `tab` marks an item that points at one tab of a page that other items share (Reports).
export const NAV_GROUPS = [
  { label: 'Overview', items: [{ to: '/', label: 'Dashboard', icon: 'home', end: true }] },
  {
    label: 'App Management',
    items: [
      { to: '/filters', label: 'Filter Management', icon: 'layers' },
      { to: '/hairstyles', label: 'Hairstyles', icon: 'scissors' },
      { to: '/beard-styles', label: 'Beards & Moustaches', icon: 'mustache' },
      { to: '/categories', label: 'Categories', icon: 'grid' },
      { to: '/featured', label: 'Featured Filters', icon: 'star' },
      { to: '/app-config', label: 'App Configuration', icon: 'sliders' },
    ],
  },
  {
    label: 'Users & Growth',
    items: [
      { to: '/users', label: 'Users', icon: 'user' },
      { to: '/referrals', label: 'Referrals', icon: 'link' },
      { to: '/subscriptions', label: 'Subscriptions', icon: 'crown' },
      { to: '/revenue', label: 'Revenue', icon: 'wallet' },
    ],
  },
  {
    label: 'Engagement',
    items: [
      { to: '/notifications', label: 'Notifications', icon: 'bell' },
      { to: '/feedback', label: 'Feedback & Support', icon: 'message', badge: 'feedback' },
    ],
  },
  {
    label: 'Analytics',
    items: [
      { to: '/reports', label: 'Reports', icon: 'bar-chart', otherTabs: ['filter-analytics'] },
      { to: '/reports', label: 'Filter Analytics', icon: 'pie', tab: 'filter-analytics' },
    ],
  },
  // `pinned`: drawn in the sidebar footer, so it stays at the bottom however long the menu is.
  { label: 'System', pinned: true, items: [{ to: '/settings', label: 'Settings', icon: 'settings' }] },
]

export const NAV_ITEMS = NAV_GROUPS.flatMap((group) => group.items)

// Whether `item` is the current page. Two items may share a path (Reports / Filter
// Analytics); the `tab` query parameter tells them apart.
export function isItemActive(item, pathname, search = '') {
  const onPath = item.end ? pathname === item.to : pathname === item.to || pathname.startsWith(`${item.to}/`)
  if (!onPath) return false
  const tab = new URLSearchParams(search).get('tab')
  if (item.tab) return tab === item.tab
  if (item.otherTabs) return !item.otherTabs.includes(tab)
  return true
}

export function currentItem(pathname, search = '') {
  return NAV_ITEMS.find((item) => isItemActive(item, pathname, search))
}
