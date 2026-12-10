# Snap Filter App: website

Public, responsive information website for the app: Home, Features, About Us, Contact Us,
Help & Support, Terms & Conditions and Privacy Policy.

> **Status (Step 9):** built and tested. Nothing is deployed. It needs the client's real store links,
> contact details, company information and approved legal text (see [What the client must supply](#what-the-client-must-supply)).
> Until they are configured the site says so on the page instead of inventing anything, and keeps itself out of search engines.

## Framework and dependencies

- **Astro 6** (approved for the website in Step 9; the admin panel remains React/Vite). Static output: one HTML file per page,
  **no client JavaScript bundle** (only a ~600-byte inline script that closes the mobile menu on Escape / link click).
- Plain JavaScript; no CSS framework, no UI library. Runtime/dev dependency: **`astro` only**.
- Node ≥ 22.12 (same as the admin panel). Note: `npm audit` reports advisories against Astro 6.x whose fixes
  ship only in Astro 7 (needs Node ≥ 22.23.4). They concern features this site does not use (View Transition
  directives, AVIF image optimisation, JSX/MDX, `@astrojs/node`). Upgrade Node and Astro before deployment if
  you want a clean audit.
- Astro sends anonymous telemetry by default. Disable with `npx astro telemetry disable` or `ASTRO_TELEMETRY_DISABLED=1`.

## Run it

```bash
cd website
npm install
cp .env.example .env        # fill in the values you have (all optional)
npm run dev                 # http://localhost:4321
```

| Command | Purpose |
|---|---|
| `npm run dev` | Dev server with hot reload |
| `npm run build` | Production build into `dist/` (static files) |
| `npm run preview` | Serve `dist/` locally |
| `npm test` | 42 tests: config validation, every page's HTML (built for real), SEO, links, store links, contact links, legal pages, a11y colour contrast, responsive CSS |

## Configuration (environment variables)

All configuration is read in one place, `src/config/site.js`, from `PUBLIC_*` variables (see `.env.example`). Everything is
rendered into public HTML: **never put a secret here.** Every value is optional; empty values are left out of the pages.
Invalid values are ignored and reported in the build log (for example `[site config] PUBLIC_APP_STORE_URL looks like a placeholder`).

| Variable | Used for |
|---|---|
| `PUBLIC_SITE_URL` | Canonical URLs, Open Graph URLs, `robots.txt`, `sitemap.xml`. **Required for production** |
| `PUBLIC_APP_NAME` | Name shown everywhere (default `Snap Filter App`, same as the mobile app) |
| `PUBLIC_GOOGLE_PLAY_URL`, `PUBLIC_APP_STORE_URL` | Download buttons (home page hero and download section, every footer) |
| `PUBLIC_SUPPORT_EMAIL`, `PUBLIC_CONTACT_EMAIL`, `PUBLIC_CONTACT_PHONE`, `PUBLIC_SUPPORT_URL`, `PUBLIC_INSTAGRAM_URL` | Contact, Support and footer links |
| `PUBLIC_COMPANY_NAME`, `PUBLIC_COMPANY_DESCRIPTION`, `PUBLIC_COMPANY_ADDRESS` | About page and footer copyright |
| `PUBLIC_TERMS_URL`, `PUBLIC_PRIVACY_URL` | Link to legal documents hosted elsewhere |
| `PUBLIC_OG_IMAGE_URL` | Social sharing image (omitted when empty) |

### Store links

Both URLs are independent. A button becomes a link only if the URL is `https://` on `play.google.com` (Google Play) or
`apps.apple.com` / `itunes.apple.com` (App Store) and is not a placeholder such as `example.com`. Otherwise the button is shown
as **"Coming soon on …"** and is not a link. No fake URL is ever generated. Links open in a new tab with `rel="noopener noreferrer"`.
The buttons are plain text buttons: Google's and Apple's official badge artwork is not bundled, because their brand guidelines
require downloading it from them (add it in `src/components/StoreButtons.astro` when ready).

### Legal pages (Terms, Privacy Policy)

The website never writes legal text. For each document it shows, in order:

1. **Approved text** from `src/content/legal/terms.md` / `privacy.md`, only when the file has `approved: true` in its front matter
   and a body. Use `##` and smaller headings (the page title is the H1). Optionally set `lastUpdated`.
2. Otherwise a **link** to `PUBLIC_TERMS_URL` / `PUBLIC_PRIVACY_URL`.
3. Otherwise a notice that the document will be published once approved. These placeholder pages are `noindex` and left out of the sitemap.

If both approved text and a URL exist, the text is shown with an "Also available at" link.

### Other editable content (`src/content/`)

| File | Content |
|---|---|
| `features.json` | The nine features and their status (`available` / `in-development`). **Check these before launch**: set `available` only when the feature really works for users |
| `copy.json` | Tagline, intro, home highlights, About text |
| `faq.json` | FAQ for the Support page: shown only when `approved: true` and `items` is not empty (`{question, answer}`) |

The Support page's "Using the app" tips are taken from the app's own screens (email verification, camera permission, Settings → Language,
Settings → Refer & invite). No support policy, response time or refund claim is made.

## Project structure

| Path | Purpose |
|---|---|
| `astro.config.mjs` | Static output, trailing-slash URLs (`/features/`) |
| `src/config/site.js` | The only reader of environment configuration (pure `loadSiteConfig`, unit-tested) |
| `src/config/pages.js` | Page map: navigation, footer, sitemap and per-page title/description all derive from it |
| `src/layouts/BaseLayout.astro` | Document shell: title, description, canonical, robots, Open Graph, Twitter card |
| `src/components/` | Header (desktop nav + `<details>` mobile menu), Footer, StoreButtons, Logo, PageHero, Notice |
| `src/pages/` | `index`, `features`, `about`, `contact`, `support`, `terms`, `privacy`, `404`, `robots.txt.js`, `sitemap.xml.js` |
| `src/content/`, `src/lib/legal.js` | Editable content and the approved-legal-content gate |
| `src/styles/global.css` | One stylesheet: brand colours, mobile-first layout, breakpoints at 640px and 900px |
| `public/favicon.svg` | **Placeholder** monogram (see below) |
| `test/` | `node --test` suites (they build the site in a temp copy with different configuration) |

## SEO

Per page: unique `<title>` and meta description, one `<h1>` with a non-skipping heading hierarchy, canonical URL, Open Graph and Twitter
tags (an image only when `PUBLIC_OG_IMAGE_URL` is set), `lang="en"`, favicon, `theme-color`. `sitemap.xml` and `robots.txt` are generated
from the page map. Until `PUBLIC_SITE_URL` is set, all pages are `noindex`, `robots.txt` says `Disallow: /` and the sitemap is empty.
URLs are clean and directory-style (`/features/`, `/about/`, ...). Metadata only states what the app does today.

## Production build and deployment requirements

```bash
PUBLIC_SITE_URL=https://www.your-domain.com \
PUBLIC_GOOGLE_PLAY_URL=... PUBLIC_APP_STORE_URL=... \
npm run build            # static files in dist/
```

Requirements (deployment itself is not part of this step):

- Any static host (Netlify, Cloudflare Pages, S3 + CDN, nginx, ...) serving `dist/` **at the domain root**.
- HTTPS, and `PUBLIC_SITE_URL` set to the final origin when building.
- A custom `404.html` is generated; configure the host to serve it for unknown paths.
- No backend: the site does not call FastAPI or Supabase and holds no credentials. If a contact form is approved later it would need a
  backend endpoint plus its origin added to the backend's `CORS_ORIGINS`.

## What the client must supply

- **Store URLs** (Google Play and App Store pages) once the app is published.
- **Real logo and brand assets** (a placeholder "S" monogram in the mobile app's `#6C4DFF` is used, also as favicon), plus optionally an Open Graph image,
  app screenshots and the official store badges. The site has no screenshots or mockups because none exist.
- **Contact details**: support email (at least), and any phone/address/support site/Instagram. **Company information** for About.
- **Approved Terms and Privacy Policy** (text or public URLs). **Approved FAQ** if wanted.
- **Confirmation of the feature statuses** in `features.json`.

## Testing notes

`npm test` builds the real site several times (unconfigured, fully configured, partially configured) and checks the generated files; it also verifies
WCAG AA colour contrast and the responsive CSS rules. **Not covered by automated tests:** real browsers and devices. The layout was inspected by the
developer in headless Chrome at 390px, 768px and 1280px widths only; Safari, Firefox, Edge and real phones/tablets have not been tried. The code
avoids very new CSS and uses ES5 for its one inline script, to keep older browsers working.
