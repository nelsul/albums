pluginManagement {
	repositories {
		google()
		mavenCentral()
		gradlePluginPortal()
	}
}
dependencyResolutionManagement {
	repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
	repositories {
		google()
		mavenCentral()
	}
}
rootProject.name = "Albums"
// :core is the layer under the screens (API, login, uploads, Repo); :full is Albums (Android 11+).
// Albums Lite (:lite) was removed on 2026-12-19, when the full app took Android 11.
include(":core")
include(":full")
