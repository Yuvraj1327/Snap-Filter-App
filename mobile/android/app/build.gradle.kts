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

android {
    namespace = "com.example.snap_filter_app"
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
        applicationId = "com.example.snap_filter_app"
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

flutter {
    source = "../.."
}
