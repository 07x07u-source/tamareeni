import com.android.build.gradle.LibraryExtension

val prebuiltJni = System.getenv("TAMAREENI_PREBUILT_JNI")?.let { file(it) }
if (prebuiltJni != null) {
    check(prebuiltJni.resolve("provenance.json").isFile) { "Verified JNI provenance is required" }
}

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
    if (name == "jni" && prebuiltJni != null) {
        // JNI sources/version are unchanged. This optional path uses our own
        // verified native output and still compiles the plugin's Java sources.
        afterEvaluate {
            extensions.configure<LibraryExtension> {
                externalNativeBuild.cmake.path = null
                sourceSets.getByName("main").jniLibs.srcDir(prebuiltJni)
                packagingOptions.jniLibs.keepDebugSymbols.add("**/*.so")
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
