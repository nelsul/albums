package com.nelsul.albums.lite

import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import com.nelsul.albums.core.Accounts
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.lite.feature.album.AlbumScreen
import com.nelsul.albums.lite.feature.album.MembersScreen
import com.nelsul.albums.lite.feature.album.PhotoScreen
import com.nelsul.albums.lite.feature.album.UploadScreen
import com.nelsul.albums.lite.feature.create.AlbumFormScreen
import com.nelsul.albums.lite.feature.home.HomeScreen
import com.nelsul.albums.lite.feature.people.FriendsScreen
import com.nelsul.albums.lite.feature.people.NewProfileScreen
import com.nelsul.albums.lite.feature.people.ProfileScreen
import com.nelsul.albums.lite.feature.welcome.WelcomeScreen
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable object WelcomeRoute
@Serializable object HomeRoute
@Serializable object NewAlbumRoute
@Serializable data class EditAlbumRoute(val albumId: String)
@Serializable data class AlbumRoute(val id: String)
@Serializable data class PhotoRoute(val albumId: String, val mediaId: String)
@Serializable data class UploadRoute(val albumId: String)
@Serializable data class MembersRoute(val albumId: String)
@Serializable object ProfileRoute
@Serializable object FriendsRoute
@Serializable object NewProfileRoute
@Serializable object NotificationsRoute

@Composable
fun AlbumsApp(openNotifications: Boolean = false) {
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
	// A new account that closed the app halfway comes back to finish its profile. A tap on a system
	// notification opens the list.
	androidx.compose.runtime.LaunchedEffect(Unit) {
		if (TokenStore.token != null && runCatching { Repo.loadAccount() }.getOrDefault(false)) {
			nav.navigate(NewProfileRoute) { popUpTo(0) { inclusive = true } }
		} else if (TokenStore.token != null && openNotifications) {
			nav.navigate(NotificationsRoute)
		}
	}
	NavHost(nav, startDestination = if (TokenStore.token != null) HomeRoute else WelcomeRoute) {
		composable<WelcomeRoute> {
			WelcomeScreen(onSignedIn = { needsProfile ->
				nav.navigate(if (needsProfile) NewProfileRoute else HomeRoute) { popUpTo(0) { inclusive = true } }
			})
		}
		composable<NewProfileRoute> {
			NewProfileScreen(
				onDone = { nav.navigate(HomeRoute) { popUpTo(0) { inclusive = true } } },
				onSignOut = signOut,
				onExpired = expired,
			)
		}
		composable<HomeRoute> {
			HomeScreen(
				onOpen = { nav.navigate(AlbumRoute(it)) },
				onNewAlbum = { nav.navigate(NewAlbumRoute) },
				onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } },
				onNotifications = { nav.navigate(NotificationsRoute) { launchSingleTop = true } },
				onExpired = expired,
			)
		}
		composable<NotificationsRoute> {
			com.nelsul.albums.lite.feature.notifications.NotificationsScreen(
				onBack = { nav.popBackStack() },
				onPhoto = { albumId, mediaId -> nav.navigate(AlbumRoute(albumId)); nav.navigate(PhotoRoute(albumId, mediaId)) },
				onAlbum = { nav.navigate(AlbumRoute(it)) },
				onInvites = { nav.navigate(HomeRoute) { popUpTo(HomeRoute) { inclusive = true } } },
				onPeople = { nav.navigate(AlbumRoute(it)); nav.navigate(MembersRoute(it)) },
				onExpired = expired,
			)
		}
		composable<NewAlbumRoute> {
			AlbumFormScreen(
				onBack = { nav.popBackStack() },
				onDone = { id -> nav.navigate(AlbumRoute(id)) { popUpTo(HomeRoute) } },
				onExpired = expired,
			)
		}
		composable<EditAlbumRoute> { entry ->
			AlbumFormScreen(
				albumId = entry.toRoute<EditAlbumRoute>().albumId,
				onBack = { nav.popBackStack() },
				onDone = { nav.popBackStack() },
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
				onPeople = { nav.navigate(MembersRoute(id)) },
				onEdit = { nav.navigate(EditAlbumRoute(id)) },
				onExpired = expired,
			)
		}
		composable<PhotoRoute> { entry ->
			val r = entry.toRoute<PhotoRoute>()
			PhotoScreen(albumId = r.albumId, mediaId = r.mediaId, onBack = { nav.popBackStack() }, onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } })
		}
		composable<MembersRoute> { entry ->
			MembersScreen(
				albumId = entry.toRoute<MembersRoute>().albumId,
				onBack = { nav.popBackStack() },
				onLeft = { nav.navigate(HomeRoute) { popUpTo(HomeRoute) { inclusive = true } } },
				onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } },
				onExpired = expired,
			)
		}
		composable<ProfileRoute> {
			ProfileScreen(
				onBack = { nav.popBackStack() },
				onFriends = { nav.navigate(FriendsRoute) { launchSingleTop = true } },
				onSignOut = signOut,
				onExpired = expired,
			)
		}
		composable<FriendsRoute> {
			FriendsScreen(
				onBack = { nav.popBackStack() },
				onProfile = { nav.navigate(ProfileRoute) { popUpTo(ProfileRoute) { inclusive = true } } },
				onExpired = expired,
			)
		}
		composable<UploadRoute> { entry ->
			UploadScreen(albumId = entry.toRoute<UploadRoute>().albumId, onBack = { nav.popBackStack() })
		}
	}
}
