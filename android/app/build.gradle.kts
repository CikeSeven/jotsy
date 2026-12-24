import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
    id("org.jetbrains.kotlin.plugin.compose")
}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")

if (localPropertiesFile.exists()) {
    localPropertiesFile.inputStream().use { localProperties.load(it) }
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")

if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

val amapWebApiKey = localProperties.getProperty("amap.web.api.key", "")
val escapedAmapWebApiKey = amapWebApiKey
    .replace("\\", "\\\\")
    .replace("\"", "\\\"")
val qWeatherCredentialId = localProperties.getProperty("qweather.credential_id", "")
val escapedQWeatherCredentialId = qWeatherCredentialId
    .replace("\\", "\\\\")
    .replace("\"", "\\\"")
val qWeatherApiKey = localProperties.getProperty("qweather.api_key", "")
val escapedQWeatherApiKey = qWeatherApiKey
    .replace("\\", "\\\\")
    .replace("\"", "\\\"")
val qWeatherApiHost = localProperties.getProperty("qweather.api_host", "")
val escapedQWeatherApiHost = qWeatherApiHost
    .replace("\\", "\\\\")
    .replace("\"", "\\\"")

android {
    namespace = "com.jotsy.diary"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        // flutter_local_notifications 的定时通知用到 java.time，旧系统要靠
        // 脱糖库补上。
        isCoreLibraryDesugaringEnabled = true
    }

    buildFeatures {
        buildConfig = true
        // 桌面小组件用 Jetpack Glance（Compose 写法生成 RemoteViews）。
        compose = true
    }

    defaultConfig {
        applicationId = "com.jotsy.diary"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        buildConfigField("String", "AMAP_WEB_API_KEY", "\"$escapedAmapWebApiKey\"")
        buildConfigField("String", "QWEATHER_CREDENTIAL_ID", "\"$escapedQWeatherCredentialId\"")
        buildConfigField("String", "QWEATHER_API_KEY", "\"$escapedQWeatherApiKey\"")
        buildConfigField("String", "QWEATHER_API_HOST", "\"$escapedQWeatherApiHost\"")
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties.getProperty("keyAlias")
            keyPassword = keystoreProperties.getProperty("keyPassword")
            storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
            storePassword = keystoreProperties.getProperty("storePassword")
            // minSdk ≥ 24 时 AGP 默认只签 v2、不签 v1，但鸿蒙与部分华为机型的
            // 安装器只认 META-INF 里的 v1 证书，缺了就报“该安装包未包含任何证书”。
            // 显式打开三种方案；证书不变，已安装的版本照常覆盖升级。
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
    }

    testOptions {
        // 桌面小组件的渲染测试要用到 Glance 自带的布局资源与本应用的资源。
        unitTests.isIncludeAndroidResources = true
    }

    packaging {
        jniLibs {
            // 原生库在 APK 里压缩存放，安装时再解压到应用目录。minSdk ≥ 23 时 AGP 默认
            // 原样存放（安装后直接映射、不另占一份），但安装包主要经 GitHub 直接下载，
            // 不像应用商店那样传输时再压缩：Dart 机器码 libapp.so、引擎 libflutter.so、
            // 扫码与 SQLite 的 .so 原样合计约 50MB，压缩后约 22MB，arm64 包由约 74MB
            // 降到约 46MB。代价是装机后多占一份解压出的原生库空间、首次安装略慢。
            useLegacyPackaging = true
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            // Flutter 插件已经开启 R8 并带上默认规则；应用自己的规则显式登记在这里，
            // 不依赖插件对同名文件的隐式回落。
            proguardFiles("proguard-rules.pro")
        }
        getByName("profile") {
            // A profile install must retain the installed release package's
            // signer, or Android rejects the replacement before touching data.
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

// 单元测试带上资源（上面的 testOptions）后，打包测试资源会读合并后的 assets，而 Flutter
// 插件的 copyFlutterAssets* 也往同一个目录写 flutter_assets（小组件的图标字体就在里面）：
// 显式声明依赖，Gradle 才不报隐式依赖、也保证测试拿得到这些字体。
tasks.configureEach {
    if (name.startsWith("package") && name.endsWith("UnitTestForUnitTest")) {
        dependsOn("copyFlutterAssets" + name.removePrefix("package").removeSuffix("UnitTestForUnitTest"))
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // 存储管理的视频压缩（DiaryVideoTools）。版本与 video_player_android /
    // audioplayers_android_exo 带进来的 Media3（ExoPlayer）保持一致：不同版本会被
    // Gradle 统一升到较高的那个，连带改变音视频播放器的实现。升级 video_player 或
    // audioplayers_android_exo 时一并核对。
    implementation("androidx.media3:media3-transformer:1.9.2")
    implementation("androidx.media3:media3-effect:1.9.2")
    implementation("androidx.media3:media3-common:1.9.2")
    // 桌面小组件。版本与 home_widget 插件以 api 带进来的 Glance 保持一致：不同
    // 版本会被 Gradle 统一升到较高的那个。升级 home_widget 时一并核对。
    implementation("androidx.glance:glance-appwidget:1.2.0")
    // 待办提醒的周期性自愈巡检（TodoReminderWatchdogWorker）。版本与 home_widget
    // 引入的 WorkManager 保持一致，升级 home_widget 时一并核对。
    implementation("androidx.work:work-runtime-ktx:2.11.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16.1")
}
