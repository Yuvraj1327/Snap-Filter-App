# New Looks brand assets

`logo-original.png`: the supplied logo (1254x1254, transparent background). Everything else is generated from it
by cropping to the artwork and fitting it into each size:

| Where | Files |
|---|---|
| Mobile in-app logo | `mobile/assets/images/logo.png` (via `AppBranding.logoAsset`) |
| Android launcher icons | `mobile/android/app/src/main/res/mipmap-*/ic_launcher.png` (logo on white) |
| Android launch screen | `mobile/android/app/src/main/res/drawable/launch_logo.png` |
| iOS app icons | `mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset/*` (opaque, as the App Store requires) |
| iOS launch screen | `mobile/ios/Runner/Assets.xcassets/LaunchImage.imageset/*` |
| Admin panel | `admin/public/logo.png`, `favicon.png`, `apple-touch-icon.png`, `dashboard-banner.jpg` (JPEG of `dashboard-banner.png`, 2172x724), `login-bg.jpg` (the sign-in artwork from `login-design-original.png` with its baked-in card painted out) |
| Website | `website/public/logo.png`, `favicon.png`, `apple-touch-icon.png` |

To change the logo, replace `logo-original.png` and regenerate these files (any image tool; keep the transparent
background for the `logo.png` files and a white, alpha-free background for the app icons).
