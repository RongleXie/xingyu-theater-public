plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "studio.xingyu.xingyu"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    val signingStore = System.getenv("XINGYU_KEYSTORE_PATH")
    val signingStorePassword = System.getenv("XINGYU_KEYSTORE_PASSWORD")
    val signingAlias = System.getenv("XINGYU_KEY_ALIAS")
    val signingKeyPassword = System.getenv("XINGYU_KEY_PASSWORD")
    val hasReleaseSigning = listOf(
        signingStore,
        signingStorePassword,
        signingAlias,
        signingKeyPassword,
    ).all { !it.isNullOrBlank() }

    signingConfigs {
        create("xingyuRelease") {
            if (hasReleaseSigning) {
                storeFile = file(signingStore!!)
                storePassword = signingStorePassword
                keyAlias = signingAlias
                keyPassword = signingKeyPassword
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {

        applicationId = "studio.xingyu.xingyu"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Internal demo only. Never publish this build to a store.
            // Signing with the debug keys for now, so `flutter run --release` works.
            val requireReleaseSigning =
                System.getenv("XINGYU_RELEASE_SIGNING_REQUIRED") == "true"
            if (requireReleaseSigning && !hasReleaseSigning) {
                throw GradleException(
                    "Release signing is required but XINGYU_KEYSTORE_* variables are incomplete",
                )
            }
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("xingyuRelease")
            } else {
                signingConfigs.getByName("debug")
            }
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
