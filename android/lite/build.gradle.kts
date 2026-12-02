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
	namespace = "com.nelsul.albums.lite"
	compileSdk = 37

	defaultConfig {
		applicationId = "com.nelsul.albums.lite"
		// Albums Lite: Android 11 and up, designed for 4.7" 720p phones (360×640 dp).
		minSdk = 30
		targetSdk = 37
		versionCode = 2
		versionName = "0.1.1"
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
}
