import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.rmonroy.ajolote"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    packaging {
        jniLibs {
            excludes += listOf("lib/armeabi-v7a/**", "lib/x86/**")
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.rmonroy.ajolote"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // 64-bit only: ONNX Runtime (background removal) has no 32-bit Android build.
        // (Flutter's plugin re-adds 32-bit ABIs, so they are also excluded in packaging below.)
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
    }

    // Release key: android/key.properties (never in git; CI writes it from secrets). Without it,
    // release builds fall back to the debug key so `flutter run --release` still works.
    val keyProps = Properties().apply {
        rootProject.file("key.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }
    signingConfigs {
        if (keyProps.containsKey("storeFile")) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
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

// ONNX Runtime (linked into the Rust library) needs the NDK's shared C++ runtime at run time.
val cxxSharedDir = layout.buildDirectory.dir("cxxShared").get().asFile
val copyCxxShared by tasks.registering(Copy::class) {
    val prebuilt = android.ndkDirectory.resolve("toolchains/llvm/prebuilt")
    val sysroot = (prebuilt.listFiles()?.firstOrNull() ?: prebuilt).resolve("sysroot/usr/lib")
    for ((abi, triple) in listOf("arm64-v8a" to "aarch64-linux-android", "x86_64" to "x86_64-linux-android")) {
        from(sysroot.resolve("$triple/libc++_shared.so")) { into(abi) }
    }
    into(cxxSharedDir)
}
android.sourceSets["main"].jniLibs.srcDir(cxxSharedDir)
tasks.named("preBuild") { dependsOn(copyCxxShared) }
