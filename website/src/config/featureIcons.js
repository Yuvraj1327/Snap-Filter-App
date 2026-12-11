// Which icon goes with which feature id (src/content/features.json). Unknown ids get a sparkle.
export const FEATURE_ICONS = {
  camera: 'camera',
  'face-tracking': 'face',
  'live-preview': 'eye',
  filters: 'sparkles',
  'photo-capture': 'image',
  categories: 'layers',
  subscriptions: 'crown',
  referral: 'link',
  languages: 'globe',
}
export const featureIcon = (id) => FEATURE_ICONS[id] ?? 'sparkles'

// Icons for the four home-page highlights, in the order of src/content/copy.json.
export const HIGHLIGHT_ICONS = ['camera', 'face', 'phone', 'link']
