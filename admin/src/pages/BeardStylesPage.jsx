import StyleManager from '../components/styles/StyleManager.jsx'
import { beardStylesService } from '../services/stylesService.js'
import { SECTIONS } from '../utils/styles.js'

export default function BeardStylesPage() {
  return <StyleManager section={SECTIONS.beard} service={beardStylesService} />
}
