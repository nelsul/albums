import java.util.Properties

plugins {
	alias(libs.plugins.android.application)
	alias(libs.plugins.kotlin.compose)
	alias(libs.plugins.kotlin.serialization)
}

// The release key lives only on Nelson's Mac (git-ignored keystore.properties + keystore). Without
// it, release builds are signed with this machine's debug key: fine to install for testing, but a
// phone must uninstall that build before installing one signed with the real key.
val keystoreProps = Properties().apply {
	rootProject.file("keystore.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

android {
	namespace = "com.nelsul.albums.full"
	compileSdk = 37

	defaultConfig {
		applicationId = "com.nelsul.albums"
		// Albums: Android 11 and up, designed for 360×640 dp first. What newer systems have (live blur from 12,
		// Live Updates in 16) is used where it's there, with what older ones show instead.
		minSdk = 30
		targetSdk = 37
		versionCode = 6
		versionName = "0.2.2"
		// 64-bit and 32-bit ARM (cheap Android 11 phones are often 32-bit). MapLibre's native code is most
		// of the app, so the emulator's x86_64 goes only in debug builds.
		ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
	}

	signingConfigs {
		if (keystoreProps.getProperty("storeFile") != null) {
			create("release") {
				storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
				storePassword = keystoreProps.getProperty("storePassword")
				keyAlias = keystoreProps.getProperty("keyAlias")
				keyPassword = keystoreProps.getProperty("keyPassword")
			}
		}
	}

	buildTypes {
		debug {
			applicationIdSuffix = ".debug"
			ndk { abiFilters += "x86_64" }
		}
		release {
			isMinifyEnabled = true
			isShrinkResources = true
			proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
			signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
		}
	}

	buildFeatures {
		compose = true
		buildConfig = true
	}
}

dependencies {
	implementation(project(":core"))
	implementation(libs.androidx.core.ktx)
	implementation(libs.androidx.activity.compose)
	implementation(libs.androidx.lifecycle.runtime.compose)
	implementation(libs.androidx.lifecycle.viewmodel.compose)
	implementation(libs.androidx.navigation.compose)
	implementation(platform(libs.compose.bom))
	implementation(libs.compose.ui)
	implementation(libs.compose.foundation)
	implementation(libs.compose.material3)
	implementation(libs.compose.ui.tooling.preview)
	debugImplementation(libs.compose.ui.tooling)
	implementation(libs.coil.compose)
	implementation(libs.coil.network.okhttp)
	implementation(libs.media3.exoplayer)
	implementation(libs.media3.ui.compose)
	implementation(libs.maplibre)
}
