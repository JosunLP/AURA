import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// See docs/release.md. Without a key of its own, the app is only good for testing.
val signing = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

// `-P store=play` builds the version for Google Play, which can take voluntary payments. All others stay free of
// Google's library for that and show a page in the browser instead.
val forPlay = providers.gradleProperty("store").orNull == "play"

android {
    namespace = "app.aura.player"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.aura.player"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    sourceSets["main"].java.srcDir(if (forPlay) "src/play/kotlin" else "src/other/kotlin")

    signingConfigs {
        if (!signing.isEmpty) {
            create("release") {
                storeFile = rootProject.file(signing.getProperty("storeFile"))
                storePassword = signing.getProperty("storePassword")
                keyAlias = signing.getProperty("keyAlias")
                keyPassword = signing.getProperty("keyPassword")
            }
        }
    }

    // Only Google could read that.
    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (signing.isEmpty) "debug" else "release")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // The version audio_service uses.
    implementation("androidx.media:media:1.7.0")
    // The question for a fingerprint crashes with other themes on Android 8 and before.
    implementation("androidx.appcompat:appcompat:1.7.0")
    if (forPlay) implementation("com.android.billingclient:billing:9.2.1")
    // Flutter's integration_test puts old versions of these into debug builds, which tests may not exceed.
    for (library in listOf("androidx.test:runner:1.6.2", "androidx.test:rules:1.6.1", "androidx.test.ext:junit:1.2.1")) {
        debugImplementation(library)
        androidTestImplementation(library)
    }
}

flutter {
    source = "../.."
}
