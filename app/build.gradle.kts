plugins {
    id("com.android.application")
}

android {
    namespace = "kr.pe.teamzzazan.stock"
    compileSdk = 36

    defaultConfig {
        applicationId = "kr.pe.teamzzazan.stock"
        minSdk = 24
        targetSdk = 35
        versionCode = 91
        versionName = "V91-update-host-fix"
    }

    signingConfigs {
        create("prototype") {
            storeFile = file("../teamzzazan-test.keystore")
            storePassword = "teamzzazan2026"
            keyAlias = "teamzzazan"
            keyPassword = "teamzzazan2026"
        }
    }

    buildTypes {
        getByName("debug") {
            signingConfig = signingConfigs.getByName("prototype")
        }
        getByName("release") {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("prototype")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("com.google.androidbrowserhelper:androidbrowserhelper:2.7.3")
    implementation("org.eclipse.jdt.core.compiler:ecj:4.6.1")
    implementation("com.android.tools:r8:8.13.23")
}
