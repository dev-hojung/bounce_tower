pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    // #474: 8.11.1 → 8.13.2. android.r8.optimizedResourceShrinking(gradle.properties)을
    //   쓰려면 8.12 이상이 필요하다. AGP 9는 built-in Kotlin·새 DSL 전환이 필요해 보류
    //   (docs/android15_edge_to_edge.md 4장). Gradle 8.14(wrapper)는 8.13 요구 조건(8.13+) 충족.
    id("com.android.application") version "8.13.2" apply false
    // START: FlutterFire Configuration
    id("com.google.gms.google-services") version("4.4.4") apply false
    // Crashlytics: 난독화된 릴리스 빌드의 스택트레이스를 심볼화하려면 필요.
    id("com.google.firebase.crashlytics") version("3.0.6") apply false
    // END: FlutterFire Configuration
    id("org.jetbrains.kotlin.android") version "2.2.20" apply false
}

include(":app")
