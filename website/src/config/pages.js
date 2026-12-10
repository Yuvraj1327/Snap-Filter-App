// The website's page map: one entry per page. Navigation, footer, sitemap and per-page SEO all
// derive from it, so a page can never be linked without existing here (and vice versa).

export const PAGES = [
  {
    key: 'home',
    path: '/',
    label: 'Home',
    title: (app) => `${app}: AR camera filters for your phone`,
    description: (app) => `${app} is a camera app with real-time AR face filters for Android and iOS. See what is available now, what is still in development, and where to download it.`,
  },
  {
    key: 'features',
    path: '/features/',
    label: 'Features',
    title: (app) => `Features | ${app}`,
    description: (app) => `What ${app} offers: live camera, face detection and tracking, AR filters, photo capture, categories, subscriptions, referrals and languages, with the status of each feature.`,
  },
  {
    key: 'about',
    path: '/about/',
    label: 'About Us',
    title: (app) => `About Us | ${app}`,
    description: (app) => `About ${app}: what the app is, the project behind it and who makes it.`,
  },
  {
    key: 'contact',
    path: '/contact/',
    label: 'Contact Us',
    title: (app) => `Contact Us | ${app}`,
    description: (app) => `How to contact the ${app} team: support email and other contact details.`,
  },
  {
    key: 'support',
    path: '/support/',
    label: 'Help & Support',
    title: (app) => `Help & Support | ${app}`,
    description: (app) => `Get help with ${app}: contact support and find answers about accounts, camera access, languages and referrals.`,
  },
  {
    key: 'terms',
    path: '/terms/',
    label: 'Terms & Conditions',
    title: (app) => `Terms & Conditions | ${app}`,
    description: (app) => `Read the Terms and Conditions that apply to using the ${app} mobile app.`,
  },
  {
    key: 'privacy',
    path: '/privacy/',
    label: 'Privacy Policy',
    title: (app) => `Privacy Policy | ${app}`,
    description: (app) => `Read the Privacy Policy for the ${app} mobile app.`,
  },
]

export const pageByKey = (key) => PAGES.find((p) => p.key === key)

// Builds an absolute URL on the configured site origin.
export const absoluteUrl = (siteUrl, path) => `${siteUrl.replace(/\/+$/, '')}${path}`
