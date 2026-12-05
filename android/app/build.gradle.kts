import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.axiontrack.technology"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications: it uses java.time APIs
        // (java.time.* / desugared java.time) that are only in the platform on
        // API 26+. Without this the release build fails at
        // :app:checkReleaseAarMetadata with
        //   "Dependency ':flutter_local_notifications' requires core library
        //    desugaring to be enabled for :app."
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.axiontrack.technology"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Additional R8 optimizations for maximum obfuscation of Java/Kotlin glue code
            matchingFallbacks.add("release")
        }
        // Ensure debug builds also get basic optimization (helps catch R8 issues early)
        debug {
            isMinifyEnabled = false
            isShrinkResources = false
            matchingFallbacks.add("debug")
        }
    }
}

// AGP 9 removed the `android.kotlinOptions` DSL. Kotlin compiler options now
// live on the Kotlin extension's `compilerOptions` block. The value is
// unchanged: JVM 17, matching `compileOptions` above.
kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Paired with `isCoreLibraryDesugaringEnabled = true` in compileOptions.
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
