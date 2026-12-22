plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.wallforge"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        buildConfig = true
    }

    for (variant in listOf("debug", "release", "profile")) {
        buildTypes.maybeCreate(variant).apply {
            buildConfigField("boolean", "TRANSFER_LOGS", "false")
            buildConfigField("boolean", "PRIVATE_NAMES", "false")
            buildConfigField("boolean", "PRIVATE_DIAGNOSTICS", "false")
        }
        sourceSets.getByName(variant).apply {
            java.srcDir("src/publicDiagnostics")
            java.srcDir("src/noPrivacyDiagnostics")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.wallforge.store"
        minSdk = 28
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Replace with your own release signing config for public APK distribution.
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

dependencies {
    implementation("in.dragonbra:javasteam:1.8.0")
    implementation("io.ktor:ktor-client-core:3.3.3")
    implementation("io.ktor:ktor-client-cio:3.3.3")
    implementation("io.ktor:ktor-client-websockets:3.3.3")
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("com.squareup.okhttp3:okhttp-coroutines:5.3.2")
    implementation("com.google.protobuf:protobuf-java:4.31.1")
    implementation("com.madgag.spongycastle:prov:1.58.0.0")
    implementation("org.tukaani:xz:1.10")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("com.github.luben:zstd-jni:1.5.7-6@aar")
}