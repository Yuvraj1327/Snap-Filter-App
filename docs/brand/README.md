# New Looks brand assets

`logo-original.png`: the supplied logo (1254x1254, a blue rounded square with a white camera, on a white background).
`logo-transparent.png`: the same logo cut out with a transparent background (1024x1024). Everything else is generated
from `logo-original.png`:

| Where | Files |
|---|---|
| Mobile in-app logo | `mobile/assets/images/logo.png` (via `AppBranding.logoAsset`), transparent |
| Android launcher icons | `mobile/android/app/src/main/res/mipmap-*/ic_launcher.png`, the rounded square on transparent |
| Android launch screen | `mobile/android/app/src/main/res/drawable/launch_logo.png` |
| iOS app icons | `mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset/*`, full-bleed blue and opaque (iOS adds the rounded corners; the App Store forbids transparency) |
| iOS launch screen | `mobile/ios/Runner/Assets.xcassets/LaunchImage.imageset/*` |
| Admin panel | `admin/public/logo.png`, `favicon.png`, `apple-touch-icon.png` |
| Website | `website/public/logo.png`, `favicon.png`, `apple-touch-icon.png` |
| Admin banner and sign-in artwork | `dashboard-banner.png` (-> `admin/public/dashboard-banner.jpg`) and `login-design-original.png` (-> `login-bg.jpg`) are separate supplied artwork. The banner still shows the **earlier** logo inside its picture |

To change the logo, replace `logo-original.png` and regenerate these files: cut the white margin away (the margin is the
near-white area connected to the image border), crop to the square, and resize. For the iOS icons, extend the blue into
the rounded corners smoothly so the result is a full square.
