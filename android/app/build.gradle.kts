import java.util.Base64
import java.util.Properties

buildscript {
    if (file("google-services.json").isFile) {
        repositories { google() }
        dependencies { classpath("com.google.gms:google-services:4.4.4") }
    }
}

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Keep the local Firebase configuration out of Dev and production builds.
val stagingFirebase = (findProperty("dart-defines") as String?)
    .orEmpty()
    .split(',')
    .any { encoded ->
        runCatching {
            String(Base64.getDecoder().decode(encoded), Charsets.UTF_8) == "APP_ENV=staging"
        }.getOrDefault(false)
    }
if (stagingFirebase && file("google-services.json").isFile) {
    apply(plugin = "com.google.gms.google-services")
}

val releaseSigningFile = rootProject.file("key.properties")
val releaseSigning = Properties().apply {
    if (releaseSigningFile.exists()) {
        releaseSigningFile.inputStream().use { load(it) }
    }
}
val releaseRequested = gradle.startParameter.taskNames.any {
    it.contains("release", ignoreCase = true)
}
if (releaseRequested && !releaseSigningFile.exists()) {
    throw GradleException("Release signing is not configured. Create local android/key.properties from key.properties.example. Debug signing is never used for beta release builds.")
}
fun signingValue(name: String): String = releaseSigning.getProperty(name)
    ?.takeIf { it.isNotBlank() }
    ?: throw GradleException("Missing release signing property: $name")

android {
    namespace = "com.venkoi.mitzone"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.venkoi.mitzone"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningFile.exists()) {
            create("release") {
                keyAlias = signingValue("keyAlias")
                keyPassword = signingValue("keyPassword")
                storeFile = rootProject.file(signingValue("storeFile"))
                storePassword = signingValue("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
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
