import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Plugin Google Services diterapkan kondisional: tanpa google-services.json,
// Firebase tidak dapat diinisialisasi tetapi aplikasi tetap bisa dibangun.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

// Signing rilis dibaca dari android/key.properties (tidak di-commit; lihat
// android/.gitignore). Bila file itu tidak ada — mis. build debug di mesin
// pengembang atau CI tanpa keystore — build rilis tetap jalan dengan keystore
// debug DAN mencetak peringatan jelas agar tidak dirilis ke Play Store
// secara tidak sengaja.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.example.sigap"
    // permission_handler_android 14.x mensyaratkan compileSdk 37; SDK Flutter
    // masih default 36 sehingga nilai ini di-override eksplisit.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    androidResources {
        noCompress += listOf("tflite", "lite")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (sebelum publikasi store,
        // google-services.json harus dibuat ulang untuk ID final).
        applicationId = "com.example.sigap"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Rilis resmi: keystore dari key.properties. Tanpa itu, jatuh ke
            // keystore debug dengan peringatan agar tidak lolos ke store.
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "PERINGATAN: key.properties tidak ditemukan. APK/AAB rilis " +
                        "ditandatangani dengan keystore DEBUG dan TIDAK boleh " +
                        "diunggah ke Play Store."
                )
                signingConfigs.getByName("debug")
            }
            // R8 mengecilkan & meng-obfuscate. Aturan keep ada di
            // proguard-rules.pro untuk plugin yang memakai refleksi.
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
