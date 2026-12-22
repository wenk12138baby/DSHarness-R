// ── 仅 arm64-v8a（用户 2026-11-27 确认）────────────────────────────────────────
// FlutterPlugin.apply() 在第 177 行用 getTargetPlatforms(project) 读 "target-platform" 属性来决定
// 打包哪些 libflutter.so / libapp.so，但 gradle.properties 的项目属性要到 projectsLoaded 之后才可见，
// 所以写在 gradle.properties 里对 Flutter 3.50 + AGP 9 不生效（APK 会变成三 ABI 的 fat 包）。
// 这里在 settings 阶段（早于任何 apply）把它塞进 startParameter，等价于命令行 -Ptarget-platform=...。
// 同一个值也在 gradle.properties 里保留一份，供 gradle 命令行单独调用时兜底。
run {
    val props = gradle.startParameter.projectProperties
    if (!props.containsKey("target-platform")) {
        // startParameter.projectProperties 是不可变 Map，必须整体替换
        val mutable = java.util.HashMap(props)
        mutable["target-platform"] = "android-arm64"
        gradle.startParameter.projectProperties = mutable
    }
}

pluginManagement {
    // 工作区路径含中文（如 /中文目录/工具链）。这里用 UTF-8 读 local.properties 以正确拿到 Flutter SDK 路径。
    // ⚠️ Flutter 工具链自带的 FlutterAppPluginLoaderPlugin 仍按 ISO-8859-1 读同一文件，
    //    因此 local.properties 中的中文路径必须保持 \uXXXX 转义形式（由 tool/build-apk.sh 维护）。
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(java.io.InputStreamReader(it, Charsets.UTF_8)) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        // 阿里云镜像优先，官方源兜底（面向国内网络环境）。
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

// 依赖仓库同样走阿里云镜像优先。
dependencyResolutionManagement {
    repositories {
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        google()
        mavenCentral()
    }
}

include(":app")
