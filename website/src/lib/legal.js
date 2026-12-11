// Approved legal documents (Terms, Privacy Policy). The website never contains legal text of its
// own: a document is shown only when its markdown file is marked `approved: true` and has a body.
// Otherwise a configured public URL is linked, otherwise a "will be published" notice is shown.

import { site } from '../config/site.js'

const files = import.meta.glob('../content/legal/*.md', { eager: true })

const URLS = { terms: site.legal.termsUrl, privacy: site.legal.privacyUrl }

export function getLegal(kind) {
  const mod = files[`../content/legal/${kind}.md`]
  const externalUrl = URLS[kind] || ''
  const hasBody = Boolean(mod && mod.frontmatter?.approved === true && mod.rawContent().trim().length > 0)
  if (hasBody) {
    // Section headings (## in the markdown) become the "On this page" list; Astro gives each one an id.
    const sections = (mod.getHeadings?.() ?? []).filter((h) => h.depth === 2).map((h) => ({ slug: h.slug, text: h.text }))
    return { state: 'content', Content: mod.Content, updated: mod.frontmatter.lastUpdated ?? '', externalUrl, sections }
  }
  return { state: externalUrl ? 'link' : 'pending', Content: null, updated: '', externalUrl, sections: [] }
}

// Placeholder pages ("will be published") carry no information, so they are kept out of search.
export const isIndexable = (kind) => getLegal(kind).state !== 'pending'
