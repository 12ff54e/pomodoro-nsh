plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.pomodoro.nsh"
    compileSdk = 35
    ndkVersion = "27.0.12077973"

    defaultConfig {
        applicationId = "com.pomodoro.nsh"
        minSdk = 23
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildTypes {
        release {
            // Installable local builds. Use a private upload key for store releases.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

// Flutter passes the selected architectures to Gradle, including for flutter run.
data class RustTarget(val abi: String, val triple: String, val clangTriple: String = triple)
val rustTargets = mapOf(
    "android-arm" to RustTarget("armeabi-v7a", "armv7-linux-androideabi", "armv7a-linux-androideabi"),
    "android-arm64" to RustTarget("arm64-v8a", "aarch64-linux-android"),
    "android-x64" to RustTarget("x86_64", "x86_64-linux-android"),
)
val platforms = providers.gradleProperty("target-platform").orNull?.split(",") ?: rustTargets.keys
val projectRoot = rootProject.projectDir.parentFile
val cargoDir = rootProject.layout.buildDirectory.dir("cargo").get().asFile
val jniDir = layout.buildDirectory.dir("generated/rustJniLibs")
val ndk = androidComponents.sdkComponents.ndkDirectory
val host = System.getProperty("os.name")
val hostTag = when {
    host.startsWith("Windows") -> "windows-x86_64"
    host.startsWith("Mac") -> "darwin-x86_64"
    else -> "linux-x86_64"
}
val clang = if (host.startsWith("Windows")) "clang.exe" else "clang"
val apiLevel = android.defaultConfig.minSdk!!
val rustLibs = tasks.register<Sync>("collectRustLibs") { into(jniDir) }

for (platform in platforms) {
    val target = rustTargets[platform] ?: error("Unsupported Android target: $platform")
    val library = cargoDir.resolve("${target.triple}/release/libpomodoro.so")
    val buildRust = tasks.register<Exec>("buildRust_${target.abi}") {
        workingDir(projectRoot)
        val linker = ndk.get().file("toolchains/llvm/prebuilt/$hostTag/bin/$clang").asFile
        // Cargo checks its inputs and reuses compiled dependencies between builds.
        commandLine(
            "cargo", "rustc", "--locked", "--release", "--no-default-features",
            "--lib", "--crate-type", "cdylib", "--target", target.triple,
            "--target-dir", cargoDir, "--",
            "-C", "linker=$linker",
            "-C", "link-arg=--target=${target.clangTriple}$apiLevel",
            "-C", "link-arg=-Wl,-z,max-page-size=16384",
        )
    }
    rustLibs.configure {
        dependsOn(buildRust)
        from(library) { into(target.abi) }
    }
}

android.sourceSets.getByName("main").jniLibs.srcDir(jniDir)
tasks.named("preBuild") { dependsOn(rustLibs) }
