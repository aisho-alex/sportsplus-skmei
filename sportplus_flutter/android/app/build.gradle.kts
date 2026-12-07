plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeystore = providers.environmentVariable("SPORTPLUS_KEYSTORE")

android {
    namespace = "com.sportplus.sportplus"
    // permission_handler_android 13.0.2 требует compileSdk 37; flutter.compileSdkVersion
    // пока даёт 36. AGP 9.0.1 официально тестировался до 36 — см. suppress-флаг
    // в gradle.properties.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    packaging {
        jniLibs {
            // NDK strip в release превращает libdartjni.so в 24-байтовый стаб,
            // из-за чего JniPlugin падает с UnsatisfiedLinkError и прерывает
            // автоматическую регистрацию остальных плагинов
            // (MissingPluginException на любой вызов). Стриппинг отключён
            // и здесь, и для модуля :jni в android/build.gradle.kts.
            keepDebugSymbols.add("**/libdartjni.so")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.sportplus.sportplus"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKeystore.isPresent) {
            create("release") {
                storeFile = file(releaseKeystore.get())
                storePassword = providers.environmentVariable("SPORTPLUS_KEYSTORE_PASSWORD").get()
                keyAlias = providers.environmentVariable("SPORTPLUS_KEY_ALIAS").get()
                keyPassword = providers.environmentVariable("SPORTPLUS_KEY_PASSWORD").get()
            }
        }
    }

    buildTypes {
        release {
            // AGP 9 включает R8 в release по умолчанию. Full-mode R8 вырезает
            // части Flutter-плагинов (permission_handler: onAttachedToEngine,
            // methodChannel), поэтому минификацию отключаем — надёжность
            // регистрации плагинов важнее размера APK.
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = if (releaseKeystore.isPresent) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}

flutter {
    source = "../.."
}
