import java.util.Properties
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyPropertiesFile = System.getenv("TAMAREENI_KEY_PROPERTIES")?.let { file(it) }
val keyProperties = Properties().apply {
    if (keyPropertiesFile?.isFile == true) keyPropertiesFile.inputStream().use { load(it) }
}
val standaloneStrip = System.getenv("TAMAREENI_LLVM_STRIP")?.let { file(it) }
if (standaloneStrip != null) check(standaloneStrip.isFile) { "Missing llvm-strip executable" }
val targetAbis = ((project.findProperty("target-platform") as String?)
    ?: "android-arm,android-arm64,android-x64").split(",").map {
    when(it) { "android-arm" -> "armeabi-v7a"; "android-arm64" -> "arm64-v8a"; "android-x64" -> "x86_64"; else -> error("Unsupported Android target: $it") }
}

val owner = (project.findProperty("dart-defines") as String?).orEmpty().split(",")
    .map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
    .firstOrNull { it.startsWith("TAMAREENI_OWNER_EMAIL=") }
    ?.substringAfter("=") ?: ""
require(owner.isEmpty() || owner.matches(Regex("[a-z0-9._+-]+@[a-z0-9.-]+[.][a-z]+")))
android {
    buildFeatures { buildConfig = true }
    namespace = "com.yaser.tamareeni"
    compileSdk = flutter.compileSdkVersion
    if (standaloneStrip == null) ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    packaging {
        jniLibs {
            useLegacyPackaging = true
            if (standaloneStrip != null) keepDebugSymbols.add("**/*.so")
            for (abi in listOf("armeabi-v7a", "arm64-v8a", "x86_64")) {
                if (abi !in targetAbis) excludes.add("**/$abi/*.so")
            }
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.yaser.tamareeni"
        ndk { abiFilters.addAll(targetAbis) }
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        buildConfigField("String", "OWNER_EMAIL", "\"" + owner + "\"")
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyPropertiesFile?.isFile == true) {
            create("personalRelease") {
                storeFile = file(keyProperties["storeFile"] as String)
                storePassword = keyProperties["storePassword"] as String
                keyAlias = keyProperties["keyAlias"] as String
                keyPassword = keyProperties["keyPassword"] as String
            }
        }
    }
    buildTypes {
        release {
            ndk.debugSymbolLevel = "none"
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.findByName("personalRelease")
            if (gradle.startParameter.taskNames.any { it.contains("release", ignoreCase = true) }) {
                check(owner.isNotEmpty()) { "Missing TAMAREENI_OWNER_EMAIL in client config" }
                check(keyPropertiesFile?.isFile == true) { "A private release signing configuration is required." }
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

// Prebuilt native libraries can be stripped by an official standalone LLVM tool.
// Regular builds retain AGP's NDK strip task.
if (standaloneStrip != null) {
    tasks.matching { it.name == "mergeReleaseNativeLibs" }.configureEach {
        inputs.file(standaloneStrip)
        doLast {
            val nativeDir = layout.buildDirectory.dir(
                "intermediates/merged_native_libs/release/mergeReleaseNativeLibs/out/lib"
            ).get().asFile
            val libraries = fileTree(nativeDir) { include("**/*.so") }.files
            check(libraries.isNotEmpty()) { "No native libraries to strip" }
            libraries.filter { it.name != "libdartjni.so" || System.getenv("TAMAREENI_PREBUILT_JNI") == null }.forEach { library ->
                providers.exec {
                    commandLine(standaloneStrip.absolutePath, "--strip-unneeded", library.absolutePath)
                }.result.get().assertNormalExitValue()
            }
        }
    }
}

