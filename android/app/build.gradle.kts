plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.wenkbaby.deepseek_harness_r"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // applicationId 上架后不可更改。老版 DSH R 用 com.wenkbaby.dshr，本版换新 ID，用户需卸载重装。
        applicationId = "com.wenkbaby.dshr2"
        // 兼容目标：Android 8.0+，仅 arm64-v8a（用户 2026-11-27 确认）。
        // ⚠️ Flutter 的 so 由 gradle.properties / settings.gradle.kts 的 target-platform 控制；
        //    第三方 AAR 自带的 so（jni 的 libdartjni.so、datastore 等）要用 abiFilters 过滤。
        //    Flutter 插件会在 apply() 时 clear abiFilters，所以 abiFilters 放在 androidComponents 阶段再设。
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // 首版为 debug 签名内测包（用户 2026-11-27 确认）。换正式签名时内测用户需卸载重装。
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    lint {
        // AGP 9.3 的 lint 内嵌 Kotlin 编译器调用 Java 21 API（List.removeLast()），
        // 本工具链为 JDK 17 时 lintVitalAnalyzeRelease 会崩（NoSuchMethodError）。
        // 关闭 release 构建的 lint 门禁；需要跑 lint 时用 JDK 21 执行 `./gradlew lint`。
        checkReleaseBuilds = false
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

// 仅 arm64-v8a：过滤第三方 AAR 带进来的 v7a / x86_64 原生库。
// 必须在 Flutter 插件 apply() 之后执行（它会 clear defaultConfig.ndk.abiFilters），故放 androidComponents。
androidComponents {
    onVariants { variant ->
        variant.packaging.jniLibs.excludes.addAll(
            listOf("lib/armeabi-v7a/**", "lib/x86_64/**", "lib/x86/**", "lib/armeabi/**")
        )
    }
}
