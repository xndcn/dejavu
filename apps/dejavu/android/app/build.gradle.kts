plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.dejavu.reader"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.dejavu.reader"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Release builds derive this from SemVer without an ABI offset.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Keep only zh/en Android resources; drops unused AppCompat/Material translations.
        resourceConfigurations += listOf("zh", "en")
    }

    buildTypes {
        release {
            // CI signs the aligned APK in a separate job after all checks pass.
            if (System.getenv("DEJAVU_UNSIGNED_APK") != "true") {
                signingConfig = signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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

dependencies {
    // onnxruntime_v2 pins 1.23.2, which dies with SIGILL on SME1-only chips such as
    // Snapdragon 8 Elite Gen 5 (microsoft/onnxruntime#26377, #27282).
    // 1.28.0 has that fix and the PP-OCR convolution slowdown fix (#28571).
    // Strict, because 1.29+ AARs add a telemetry ContentProvider and upload endpoint.
    implementation("com.microsoft.onnxruntime:onnxruntime-android") {
        version { strictly("1.28.0") }
    }
}
