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
// :core is shared by both apps (API, login, uploads, Repo); :lite is Albums Lite (Android 11+).
include(":core")
include(":lite")
// :full is Albums, Android 16+.
include(":full")
