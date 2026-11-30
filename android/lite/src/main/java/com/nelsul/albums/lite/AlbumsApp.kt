package com.nelsul.albums.lite

import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import com.nelsul.albums.core.Accounts
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.lite.feature.album.AlbumScreen
import com.nelsul.albums.lite.feature.album.PhotoScreen
import com.nelsul.albums.lite.feature.album.UploadScreen
import com.nelsul.albums.lite.feature.create.NewTripScreen
import com.nelsul.albums.lite.feature.home.HomeScreen
import com.nelsul.albums.lite.feature.welcome.WelcomeScreen
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable object WelcomeRoute
@Serializable object HomeRoute
@Serializable object NewTripRoute
@Serializable data class AlbumRoute(val id: String)
@Serializable data class PhotoRoute(val albumId: String, val mediaId: String)
@Serializable data class UploadRoute(val albumId: String)

@Composable
fun AlbumsApp() {
	val nav = rememberNavController()
	val scope = rememberCoroutineScope()
	val signOut: () -> Unit = {
		scope.launch {
			Accounts.logout()
			Repo.clear()
			nav.navigate(WelcomeRoute) { popUpTo(0) { inclusive = true } }
		}
	}
	// A 401 anywhere means the session is gone: back to the welcome screen.
	val expired: () -> Unit = {
		TokenStore.clear()
		Repo.clear()
		nav.navigate(WelcomeRoute) { popUpTo(0) { inclusive = true } }
	}
	NavHost(nav, startDestination = if (TokenStore.token != null) HomeRoute else WelcomeRoute) {
		composable<WelcomeRoute> {
			WelcomeScreen(onSignedIn = { nav.navigate(HomeRoute) { popUpTo(0) { inclusive = true } } })
		}
		composable<HomeRoute> {
			HomeScreen(
				onOpen = { nav.navigate(AlbumRoute(it)) },
				onNewTrip = { nav.navigate(NewTripRoute) },
				onSignOut = signOut,
				onExpired = expired,
			)
		}
		composable<NewTripRoute> {
			NewTripScreen(
				onBack = { nav.popBackStack() },
				onCreated = { id -> nav.navigate(AlbumRoute(id)) { popUpTo(HomeRoute) } },
				onExpired = expired,
			)
		}
		composable<AlbumRoute> { entry ->
			val id = entry.toRoute<AlbumRoute>().id
			AlbumScreen(
				albumId = id,
				onBack = { nav.popBackStack() },
				onPhoto = { nav.navigate(PhotoRoute(id, it)) },
				onUploads = { nav.navigate(UploadRoute(id)) },
				onExpired = expired,
			)
		}
		composable<PhotoRoute> { entry ->
			val r = entry.toRoute<PhotoRoute>()
			PhotoScreen(albumId = r.albumId, mediaId = r.mediaId, onBack = { nav.popBackStack() })
		}
		composable<UploadRoute> { entry ->
			UploadScreen(albumId = entry.toRoute<UploadRoute>().albumId, onBack = { nav.popBackStack() })
		}
	}
}
