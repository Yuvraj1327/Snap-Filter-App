import ProtectedRoute from '../components/ProtectedRoute.jsx'
import AdminLayout from '../layouts/AdminLayout.jsx'
import LoginPage from '../pages/LoginPage.jsx'

// Admin pages are loaded on demand (one chunk per page) so the login screen and the first
// page do not download every module. The login page stays in the main bundle.
const lazyPage = (load) => ({ lazy: async () => ({ Component: (await load()).default }) })
const pages = {
  Dashboard: lazyPage(() => import('../pages/DashboardPage.jsx')),
  Filters: lazyPage(() => import('../pages/FiltersPage.jsx')),
  Categories: lazyPage(() => import('../pages/CategoriesPage.jsx')),
  Users: lazyPage(() => import('../pages/UsersPage.jsx')),
  Subscriptions: lazyPage(() => import('../pages/SubscriptionsPage.jsx')),
  Notifications: lazyPage(() => import('../pages/NotificationsPage.jsx')),
  Reports: lazyPage(() => import('../pages/ReportsPage.jsx')),
  Settings: lazyPage(() => import('../pages/SettingsPage.jsx')),
  NotFound: lazyPage(() => import('../pages/NotFoundPage.jsx')),
}
const page = (name) => pages[name]

// Central route table. Everything except /login sits behind ProtectedRoute.
export const routes = [
  { path: '/login', element: <LoginPage /> },
  {
    element: <ProtectedRoute />,
    children: [
      {
        element: <AdminLayout />,
        children: [
          { index: true, ...page('Dashboard') },
          { path: 'filters', ...page('Filters') },
          { path: 'categories', ...page('Categories') },
          { path: 'users', ...page('Users') },
          { path: 'subscriptions', ...page('Subscriptions') },
          { path: 'notifications', ...page('Notifications') },
          { path: 'reports', ...page('Reports') },
          { path: 'settings', ...page('Settings') },
          { path: '*', ...page('NotFound') },
        ],
      },
    ],
  },
]
