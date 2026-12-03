plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The standalone "Course Folder Application" build (COURSE_FOLDER_APP=1) is a
// separate, offline app: different applicationId + label, and it does NOT use
// Firebase — so the google-services plugin (which would fail validating the new
// id against google-services.json) is only applied for the main portal build.
val cfApp = System.getenv("COURSE_FOLDER_APP") == "1"
if (!cfApp) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    namespace = "com.example.fahad1"
    // compileSdk 36 is REQUIRED by plugins (mobile_scanner, sqflite, androidx
    // core 1.18). Force the STABLE 36.0.0 build-tools (not the rc preview).
    compileSdk = 36
    buildToolsVersion = "36.0.0"
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // Portal app keeps its id; the Course Folder app installs alongside it.
        applicationId = if (cfApp) "com.example.coursefolder" else "com.example.fahad1"
        // App name shown in the launcher (see AndroidManifest android:label).
        manifestPlaceholders["appLabel"] =
            if (cfApp) "Course Folder Application" else "AUST Student Portal"
        // Launcher icon: the Course Folder app uses the green folder icon.
        manifestPlaceholders["appIcon"] =
            if (cfApp) "@mipmap/ic_launcher_cf" else "@mipmap/ic_launcher"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // minSdk 23 (Android 6): wider device support AND it makes the build
        // tools include v1 (JAR) signing, which v2-only APKs lack — the cause
        // of "There was a problem parsing the package" on some phones.
        minSdk = flutter.minSdkVersion
        // Stable target (Android 15) — not the API 36 preview.
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        getByName("debug") {
            // Force v1 (JAR) signing back ON. With minSdk 24 the build tools
            // otherwise drop v1 and sign with v2 only, which makes some phones
            // reject the APK with "There was a problem parsing the package".
            enableV1Signing = true
            enableV2Signing = true
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
