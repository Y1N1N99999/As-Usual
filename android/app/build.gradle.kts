plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val previewBuild = (project.findProperty("target") as? String)
    ?.replace('\\', '/')?.endsWith("tool/preview.dart") == true

android {
    namespace = "com.example.as_usual"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = if (previewBuild) "com.example.as_usual.preview" else "com.example.as_usual"
        manifestPlaceholders["ruchangLabel"] = if (previewBuild) "如常预览" else "如常"
        manifestPlaceholders["ruchangScheme"] = if (previewBuild) "com.example.asusual.preview" else "com.example.asusual"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = "1.0"
    }

    buildTypes {
        release {
            // 仍用调试签名，这样 `flutter run --release` 能装到手机。正式上架要换成自己的签名。
            signingConfig = signingConfigs.getByName("debug")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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

fun findPythonCommand(): List<String> {
    val candidates = listOf(
        listOf("python"),
        listOf("py", "-3"),
        listOf("python3"),
    )
    for (candidate in candidates) {
        try {
            val process = ProcessBuilder(candidate + "--version")
                .redirectErrorStream(true)
                .start()
            if (process.waitFor() == 0) return candidate
        } catch (_: Exception) {
        }
    }
    throw GradleException(
        "字体预检需要 Python 3。请安装后确认 python、py -3 或 python3 能运行。",
    )
}

val checkClaimFont by tasks.registering(Exec::class) {
    workingDir = rootProject.projectDir.parentFile
    commandLine(findPythonCommand() + "tools/check_claim_font.py")
}

tasks.named("preBuild").configure {
    dependsOn(checkClaimFont)
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
