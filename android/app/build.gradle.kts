import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Use the same host for Dart's invitation parser and Android's intent filter.
val sharingOptions = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',')
    .mapNotNull { value ->
        runCatching { String(Base64.getDecoder().decode(value), Charsets.UTF_8) }.getOrNull()
    }
    .filter { it.startsWith("SHARED_INVITE_HOST=") || it.startsWith("USE_SHARED_EMULATORS=") }
val sharedEmulatorBuild = "USE_SHARED_EMULATORS=true" in sharingOptions
val dartInviteHost = sharingOptions.lastOrNull { it.startsWith("SHARED_INVITE_HOST=") }
    ?.substringAfter('=')
val gradleInviteHost = providers.gradleProperty("sharedInviteHost").orNull
require(dartInviteHost == null || gradleInviteHost == null || dartInviteHost == gradleInviteHost) {
    "SHARED_INVITE_HOST and sharedInviteHost must match."
}

android {
    namespace = "com.example.chaenggyeotshot"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.chaenggyeotshot"
        manifestPlaceholders["sharedInviteHost"] =
            dartInviteHost ?: gradleInviteHost ?: "invite.chaenggyeotshot.invalid"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            if (sharedEmulatorBuild) {
                applicationIdSuffix = ".sharedemulator"
            }
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
