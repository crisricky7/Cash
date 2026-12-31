group = "io.github.crisricky7.text_reader"
version = "1.0"

plugins {
    id("com.android.library")
}

android {
    namespace = "io.github.crisricky7.text_reader"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // With the model inside, it works without a connection and on phones without Google Play.
    implementation("com.google.mlkit:text-recognition:16.0.1")
}
