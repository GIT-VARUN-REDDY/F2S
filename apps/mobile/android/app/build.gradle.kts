import java.io.FileInputStream
import java.util.Properties
import java.security.KeyStore
import java.security.MessageDigest
import org.gradle.api.GradleException

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val pushQa = providers.environmentVariable("PAIRZEE_PUSH_QA").orNull == "1"
val sideBySideSmoke = providers.environmentVariable("PAIRZEE_SIDE_BY_SIDE_SMOKE").orNull == "1"
check(!(pushQa && sideBySideSmoke)) { "Select only one Android smoke identity." }
val keystoreProps = Properties()
val keystorePropsFile = File(System.getProperty("user.home"), ".pairzee-keystore/key.properties")
if (keystorePropsFile.exists()) {
    FileInputStream(keystorePropsFile).use { keystoreProps.load(it) }
} else {
    val localProps = rootProject.file("key.properties")
    if (localProps.exists()) {
        FileInputStream(localProps).use { keystoreProps.load(it) }
    }
}

// Keep in sync with AppConfig.expectedCertSha256. This is the new signer for
// fresh installs from v1.0.1 onward; it cannot upgrade v1.0.0.
val officialSignerSha256 = "1746da72c6d7126763ee08d138491d4a942393b30c98a6f4f5f6d483fd518a29"
val releaseKeyFields = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val hasReleaseKey = releaseKeyFields.all { !keystoreProps.getProperty(it).isNullOrBlank() }
val releaseStore = keystoreProps.getProperty("storeFile")?.takeIf { it.isNotBlank() }?.let { file(it) }

val verifyPairzeeReleaseSigning = tasks.register("verifyPairzeeReleaseSigning") {
    group = "verification"
    description = "Require the official signing identity before packaging a Pairzee release."
    doLast {
        val store = releaseStore
        check(!sideBySideSmoke) { "The side-by-side smoke identity must not produce a release." }
        if (!hasReleaseKey || store == null || !store.isFile) {
            throw GradleException("Pairzee release signing is not configured. Supply the official keystore and key.properties.")
        }
        val fingerprint = try {
            val storePassword = keystoreProps.getProperty("storePassword").toCharArray()
            val keyPassword = keystoreProps.getProperty("keyPassword").toCharArray()
            try {
                val keys = KeyStore.getInstance(store, storePassword)
                val alias = keystoreProps.getProperty("keyAlias")
                check(keys.isKeyEntry(alias))
                check(keys.getKey(alias, keyPassword) != null)
                val certificate = checkNotNull(keys.getCertificate(alias))
                MessageDigest.getInstance("SHA-256").digest(certificate.encoded)
                    .joinToString("") { "%02x".format(it.toInt() and 0xff) }
            } finally {
                storePassword.fill('\u0000')
                keyPassword.fill('\u0000')
            }
        } catch (_: Exception) {
            throw GradleException("Pairzee release keystore or alias could not be opened; verify signing configuration.")
        }
        if (fingerprint != officialSignerSha256) {
            throw GradleException("Pairzee release certificate does not match the official Android signer.")
        }
    }
}

tasks.configureEach {
    if (name in setOf("preReleaseBuild", "assembleRelease", "packageRelease", "bundleRelease", "signReleaseBundle")) {
        dependsOn(verifyPairzeeReleaseSigning)
    }
}

android {
    namespace = "app.pairzee.pairzee"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.pairzee.pairzee"
        testInstrumentationRunner = "app.pairzee.pairzee.NativeCallSmokeInstrumentation"
        manifestPlaceholders["pairzeeAppLabel"] = "Pairzee"
        minSdk = 24
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
                storeFile = releaseStore
                storePassword = keystoreProps.getProperty("storePassword")
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        getByName("debug") {
            if (sideBySideSmoke) {
                applicationIdSuffix = ".next.smoke"
                manifestPlaceholders["pairzeeAppLabel"] = "Pairzee Install Check"
            } else if (pushQa) {
                applicationIdSuffix = ".pushqa"
                manifestPlaceholders["pairzeeAppLabel"] = "Pairzee Push QA"
            }
        }

        release {
            isMinifyEnabled = true
            isShrinkResources = true
            isDebuggable = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = signingConfigs.findByName("release")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

if (file("google-services.json").exists() || (pushQa && file("src/debug/google-services.json").exists())) {
    apply(plugin = "com.google.gms.google-services")
}
