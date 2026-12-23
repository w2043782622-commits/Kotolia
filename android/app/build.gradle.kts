plugins {
    id("com.android.application") version "9.3.1"
    id("org.jetbrains.kotlin.plugin.compose") version "2.3.20"
}

val audioAbis = providers.gradleProperty("kotoliaAbis").orElse("arm64-v8a")
    .get().split(',').toSet()
require(audioAbis.all { it in setOf("arm64-v8a", "armeabi-v7a", "x86_64") })

android {
    namespace = "com.siulyn.kotolia"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.siulyn.kotolia"
        minSdk = 24
        targetSdk = 36
        versionCode = 9
        versionName = rootProject.file("../VERSION.txt").readText().trim()
        ndk { abiFilters += audioAbis }
    }
    buildTypes {
        debug {
            // Keep development installs separate from release data and isolated UI fixtures.
            applicationIdSuffix = if (providers.gradleProperty("kotoliaViewingTest").orNull == "true")
                ".viewing" else ".scrubprobe"
        }
    }
    buildFeatures { compose = true }
    sourceSets["test"].resources.srcDir("../../native/tests/contracts")
    sourceSets["main"].assets.directories.add("../../native/resources/web")
    sourceSets["main"].assets.directories.add("../../native/licenses/remote")
    sourceSets["main"].jniLibs.directories.add("../../native/build/jniLibs")
    if ("arm64-v8a" in audioAbis) {
        sourceSets["main"].assets.directories.add("../../native/build/acceleratorAssets")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

val audioRoot = rootProject.file("../native")
audioAbis.forEach { abi ->
    val buildAudio = tasks.register<Exec>("buildAudio_$abi") {
        inputs.files(listOf("core.cmake", "resources", "remote", "src", "include", "android", "scripts", "tests", "CMakeLists.txt")
            .map { audioRoot.resolve(it) })
        outputs.file(audioRoot.resolve("build/jniLibs/$abi/libkotolia_audio_jni.so"))
        outputs.file(audioRoot.resolve("build/jniLibs/$abi/libkotolia_remote.so"))
        outputs.file(audioRoot.resolve("build/jniLibs/$abi/libsherpa-onnx-c-api.so"))
        outputs.file(audioRoot.resolve("build/jniLibs/$abi/libonnxruntime.so"))
        if (abi == "arm64-v8a") {
            listOf("llama", "ggml", "ggml-base", "ggml-cpu", "ggml-vulkan", "ggml-opencl", "ggml-hexagon", "c++_shared").forEach {
                outputs.file(audioRoot.resolve("build/jniLibs/$abi/lib$it.so"))
            }
            outputs.dir(audioRoot.resolve("build/acceleratorAssets"))
        }
        workingDir(audioRoot)
        commandLine("bash", "scripts/build.sh", "android-$abi")
    }
    tasks.named("preBuild") { dependsOn(buildAudio) }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.10.01"))
    implementation("androidx.webkit:webkit:1.14.0")
    implementation("androidx.appcompat:appcompat:1.7.1")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.window:window:1.2.0")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.media3:media3-exoplayer:1.8.0")
    implementation("androidx.media3:media3-ui:1.8.0")
    implementation("androidx.media3:media3-exoplayer-hls:1.8.0")
    implementation("androidx.compose.material:material-icons-extended:1.7.8")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.9.4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
