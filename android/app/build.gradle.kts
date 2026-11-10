import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式签名配置的查找顺序（v0.4.0 起）：
//   1. 环境变量 MINDCOUNCIL_KEY_PROPERTIES 指向的绝对路径 —— 推荐用法。
//      这样口令与 keystore 都放在项目目录**之外**（%USERPROFILE%\MindCouncil-Signing\），
//      仓储与构建目录里永远不会出现密钥材料。
//   2. 否则回退 android/key.properties（CI 用 secrets 写在这里；该文件被 .gitignore 排除）。
//
// 两者都找不到时回退 debug 签名，保证 `flutter build apk --release` 在任意机器上
// 仍能出包用于自测；但 CI 的发布闸门会强制要求正式密钥，不会把 debug 包当正式版发出去。
val keystoreProperties = Properties()
val keystorePropertiesPath: String? =
    System.getenv("MINDCOUNCIL_KEY_PROPERTIES")?.takeIf { it.isNotBlank() }
val keystorePropertiesFile: File = if (keystorePropertiesPath != null) {
    val external = File(keystorePropertiesPath)
    if (!external.exists()) {
        throw GradleException(
            "MINDCOUNCIL_KEY_PROPERTIES 指向的文件不存在：$keystorePropertiesPath"
        )
    }
    external
} else {
    rootProject.file("key.properties")
}
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
    logger.lifecycle("签名配置来源：${keystorePropertiesFile.absolutePath}")
} else {
    logger.lifecycle("签名配置来源：未找到，本次将使用 debug 签名（仅限自测）")
}

android {
    namespace = "com.mindcouncil.mind_council"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.mindcouncil.mind_council"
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
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            // 有正式签名配置就用正式证书；没有则回退 debug，仅用于本地验证构建。
            signingConfig = if (keystorePropertiesFile.exists()) {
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

flutter {
    source = "../.."
}
