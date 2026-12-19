import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties (git-ignored; see docs/DEPLOYMENT.md):
//   storeFile=/absolute/path/to/upload-keystore.jks
//   storePassword=...   keyAlias=...   keyPassword=...
// Without that file the release bundle is built UNSIGNED so it can never be mistaken for a
// publishable build. Pass -PDEBUG_SIGNED_RELEASE=true to sign with the debug key for local
// `flutter run --release` testing only.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

// Snap Camera Kit credentials come from android/snap.properties (git-ignored; template:
// snap.properties.example). Debug/profile builds read the STAGING values, release builds ONLY the
// production values, so a staging token never ships and a production token is never used while
// developing. A missing/empty token just switches Camera Kit off (the app uses the 2D engine).
// Values are never printed.
val snapProperties = Properties().apply {
    val file = rootProject.file("snap.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
fun snapProperty(key: String): String = (snapProperties.getProperty(key) ?: "").trim()

// One version for every Camera Kit artifact (they are published together).
val cameraKitVersion = "1.51.0"

android {
    namespace = "com.newlooks.hairbeard"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.newlooks.hairbeard"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // AdMob app id for the manifest. Defaults to Google's public TEST app id so debug
        // builds never touch real ads. Release builds must set their own (see below).
        // Pass with: -PADMOB_APP_ID=ca-app-pub-XXXX~YYYY or in ~/.gradle/gradle.properties.
        manifestPlaceholders["admobAppId"] =
            (project.findProperty("ADMOB_APP_ID") as String?) ?: "ca-app-pub-3940256099942544~3347511713"

        // Camera Kit: staging by default (debug/profile); the release build type overrides these.
        manifestPlaceholders["cameraKitApiToken"] = snapProperty("snap.camerakit.staging.apiToken")
        manifestPlaceholders["cameraKitLensGroupIds"] = snapProperty("snap.camerakit.staging.lensGroupIds")
    }

    signingConfigs {
        if (keystoreProperties.isNotEmpty()) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Production values only, unless a LOCAL test build explicitly opts in with
            // -PSNAP_STAGING_IN_RELEASE=true (or the env var ORG_GRADLE_PROJECT_SNAP_STAGING_IN_RELEASE=true):
            // that gives a small, optimised APK for phone testing with the staging token. Never publish it.
            val stagingInRelease = project.hasProperty("SNAP_STAGING_IN_RELEASE")
            val tier = if (stagingInRelease) "staging" else "production"
            manifestPlaceholders["cameraKitApiToken"] = snapProperty("snap.camerakit.$tier.apiToken")
            manifestPlaceholders["cameraKitLensGroupIds"] = snapProperty("snap.camerakit.$tier.lensGroupIds")
            signingConfig = when {
                keystoreProperties.isNotEmpty() -> signingConfigs.getByName("release")
                project.hasProperty("DEBUG_SIGNED_RELEASE") -> signingConfigs.getByName("debug")
                else -> null // unsigned: not publishable
            }
        }
    }
}

// A release build must not silently ship Google's test app id.
gradle.taskGraph.whenReady {
    val releaseBuild = allTasks.any { it.name.contains("Release", ignoreCase = true) && it.project == project }
    if (releaseBuild && !project.hasProperty("ADMOB_APP_ID")) {
        throw GradleException(
            "ADMOB_APP_ID is not set. Pass -PADMOB_APP_ID=ca-app-pub-XXXX~YYYY for release builds " +
                "(use Google's test id ca-app-pub-3940256099942544~3347511713 for a release-mode test build).",
        )
    }
}

dependencies {
    // Snap Camera Kit: the minimal set from Snap's official Android guide. `camerakit-kotlin` has the
    // Kotlin extensions, `lenses-bundle` the built-in lens resources, `support-camerax` the camera input.
    implementation("com.snap.camerakit:camerakit:$cameraKitVersion")
    implementation("com.snap.camerakit:camerakit-kotlin:$cameraKitVersion")
    implementation("com.snap.camerakit:lenses-bundle:$cameraKitVersion")
    implementation("com.snap.camerakit:support-camerax:$cameraKitVersion")
}

flutter {
    source = "../.."
}
