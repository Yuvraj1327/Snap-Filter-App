import StyleManager from '../components/styles/StyleManager.jsx'
import { hairstylesService } from '../services/stylesService.js'
import { SECTIONS } from '../utils/styles.js'

export default function HairstylesPage() {
  return <StyleManager section={SECTIONS.hair} service={hairstylesService} />
}
