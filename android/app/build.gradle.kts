import java.util.Properties
import java.io.File

plugins {
    id("com.android.application")

    // Firebase Google Services
    id("com.google.gms.google-services")

    // Flutter Gradle plugin
    id("dev.flutter.flutter-gradle-plugin")
}

val veygoReleaseProperties = Properties()

val veygoReleasePropertiesFile = File(
    System.getProperty("user.home"),
    ".veygo-signing/release-signing.properties"
)

val veygoReleaseSigningAvailable =
    veygoReleasePropertiesFile.isFile

if (veygoReleaseSigningAvailable) {
    veygoReleasePropertiesFile.inputStream().use {
        veygoReleaseProperties.load(it)
    }
}

android {
    namespace = "com.example.veygo_ride"

    compileSdk = maxOf(flutter.compileSdkVersion, 37)

    ndkVersion = flutter.ndkVersion

    buildFeatures {
    buildConfig = true
}

    compileOptions {
        isCoreLibraryDesugaringEnabled = true

        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.example.veygo_ride"

        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion

        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("veygoRelease") {
            if (veygoReleaseSigningAvailable) {
                storeFile = file(
                    requireNotNull(
                        veygoReleaseProperties.getProperty("storeFile")
                    )
                )
                storePassword = requireNotNull(
                    veygoReleaseProperties.getProperty("storePassword")
                )
                keyAlias = requireNotNull(
                    veygoReleaseProperties.getProperty("keyAlias")
                )
                keyPassword = requireNotNull(
                    veygoReleaseProperties.getProperty("keyPassword")
                )
                storeType = "PKCS12"
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("veygoRelease")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget =
            org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring(
        "com.android.tools:desugar_jdk_libs:2.1.4"
    )
}

flutter {
    source = "../.."
}
