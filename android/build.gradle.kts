allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

// AGP 9.3 的 lint 内嵌 Kotlin 编译器调用 Java 21 API（List.removeLast()），本工具链为 JDK 17 时
// 各插件模块的 lintVitalAnalyzeRelease 会以 NoSuchMethodError 崩溃。
// 这里对所有 Android 子项目关闭 release 的 lintVital 检查（Dart/Kotlin 编译不受影响）。
// 跑 lint 请换 JDK 21 后手动执行 `./gradlew lint`。
subprojects {
    plugins.withId("com.android.library") {
        extensions.configure<com.android.build.gradle.LibraryExtension> {
            lint {
                checkReleaseBuilds = false
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
