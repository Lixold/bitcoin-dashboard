import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing (#127). The upload key is read from android/key.properties,
// never committed: the maintainer writes it by hand, the release workflow
// writes it from the secrets of the `production` environment. Format:
// android/key.properties.example. A release build without a complete file
// fails before any task runs; there is no fallback to the debug key, because
// the Play Store rejects a debug-signed bundle. Debug builds, and so PR CI,
// do not need the file.
val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties =
    Properties().apply {
        if (keyPropertiesFile.isFile) keyPropertiesFile.inputStream().use { load(it) }
    }
val signingKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingSigningKeys = signingKeys.filter { keyProperties.getProperty(it).isNullOrBlank() }
// storeFile is absolute or relative to android/, the directory key.properties sits in.
val uploadKeystore = keyProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }?.let { rootProject.file(it) }
val releaseSigningProblem: String? =
    when {
        !keyPropertiesFile.isFile ->
            "${keyPropertiesFile.path} does not exist."
        missingSigningKeys.isNotEmpty() ->
            "${keyPropertiesFile.path} lacks ${missingSigningKeys.joinToString()}."
        uploadKeystore?.isFile != true ->
            "storeFile in ${keyPropertiesFile.path} points to ${uploadKeystore?.path}, which does not exist."
        else -> null
    }
val releaseBuildRequested =
    gradle.startParameter.taskNames.any { it.substringAfterLast(':').contains("Release") }
fun releaseSigningFailure() =
    GradleException(
        "Release signing is not configured: $releaseSigningProblem " +
            "Create android/key.properties from android/key.properties.example " +
            "(docs/deployment/distribution.md, \"Android signing\").",
    )
// Every `flutter` command that builds a release names a *Release task, so it
// stops here, before configuration finishes.
if (releaseBuildRequested && releaseSigningProblem != null) throw releaseSigningFailure()
// Backstop for Gradle runs that reach a release variant without naming it
// (`./gradlew assemble`, abbreviated task names): stop before any task runs
// rather than write an unsigned artifact.
gradle.taskGraph.whenReady {
    if (releaseSigningProblem != null &&
        allTasks.any { it.project == project && it.name in setOf("packageRelease", "signReleaseBundle") }
    ) {
        throw releaseSigningFailure()
    }
}

android {
    namespace = "app.bitcoindashboard"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // The store id, the same on every platform (#127). It cannot change
        // after the first store release.
        applicationId = "app.bitcoindashboard"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Pinned rather than taken from flutter.minSdkVersion, so a Flutter
        // upgrade cannot move the documented minimum silently (#128).
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningProblem == null) {
            create("release") {
                storeFile = uploadKeystore
                storeType = "PKCS12"
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // The upload key, or none: never the debug key.
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

flutter {
    source = "../.."
}
