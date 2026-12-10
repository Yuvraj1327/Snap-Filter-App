import { defineConfig } from 'astro/config'

// Plain static output: one HTML file per page, no server and no client framework.
// Site configuration (store links, contact details, ...) is read from PUBLIC_* variables in
// src/config/site.js, not here.
export default defineConfig({
  output: 'static',
  trailingSlash: 'always',
  build: { format: 'directory' },
  devToolbar: { enabled: false },
})
