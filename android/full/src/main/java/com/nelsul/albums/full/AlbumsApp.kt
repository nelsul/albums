package com.nelsul.albums.full

import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import com.nelsul.albums.core.Accounts
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.full.feature.album.AlbumScreen
import com.nelsul.albums.full.feature.album.MembersScreen
import com.nelsul.albums.full.feature.album.PhotoScreen
import com.nelsul.albums.full.feature.album.UploadScreen
import com.nelsul.albums.full.feature.create.AlbumFormScreen
import com.nelsul.albums.full.feature.home.HomeScreen
import com.nelsul.albums.full.feature.notifications.NotificationsScreen
import com.nelsul.albums.full.feature.people.FriendsScreen
import com.nelsul.albums.full.feature.people.NewProfileScreen
import com.nelsul.albums.full.feature.people.ProfileScreen
import com.nelsul.albums.full.feature.welcome.WelcomeScreen
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.LocalNavScope
import com.nelsul.albums.full.ui.LocalShared
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

@Serializable object WelcomeRoute
@Serializable data class TabsRoute(val tab: Int = 0)
@Serializable object NewAlbumRoute
@Serializable data class EditAlbumRoute(val id: String)
@Serializable data class AlbumRoute(val id: String, val pick: Boolean = false)
@Serializable data class PhotoRoute(val albumId: String, val mediaId: String, val day: String? = null)
@Serializable data class UploadRoute(val albumId: String)
@Serializable data class MembersRoute(val albumId: String)
@Serializable object ProfileRoute
@Serializable object FriendsRoute
@Serializable object PerformanceRoute
@Serializable object StorageRoute
@Serializable object NewProfileRoute

/**
 * Leaving a photo: its black page fades away at the pace the photo shrinks back into its tile (the shared
 * bounds' default spring), like Photos. The page itself doesn't move or shrink.
 */
private val photoExit = fadeOut(spring(stiffness = Spring.StiffnessMediumLow))

/** Where something outside the app asked to go: a notification, the widget, a shortcut, a share. */
sealed interface Entry {
	data object Activity : Entry
	data class Album(val id: String, val pick: Boolean = false) : Entry
	data class Photo(val albumId: String, val mediaId: String) : Entry
}

@OptIn(ExperimentalSharedTransitionApi::class)
@Composable
fun AlbumsApp(entry: Entry? = null, onEntryUsed: () -> Unit = {}) {
	val nav = rememberNavController()
	val scope = rememberCoroutineScope()
	val signOut: () -> Unit = {
		scope.launch {
			// Before the session ends: what was on its way stops here, or the next person would send it as theirs.
			com.nelsul.albums.core.upload.Uploads.signOut()
			Accounts.logout()
			Repo.clear()
			// The next person on this phone doesn't find this one's photos on it.
			com.nelsul.albums.core.KeptPhotos.remove()
			nav.navigate(WelcomeRoute) { popUpTo(0) { inclusive = true } }
		}
	}
	val expired: () -> Unit = {
		TokenStore.clear()
		Repo.clear()
		nav.navigate(WelcomeRoute) { popUpTo(0) { inclusive = true } }
	}
	LaunchedEffect(Unit) {
		if (TokenStore.token != null && runCatching { Repo.loadAccount() }.getOrDefault(false)) {
			nav.navigate(NewProfileRoute) { popUpTo(0) { inclusive = true } }
		}
	}
	LaunchedEffect(entry) {
		if (entry == null || TokenStore.token == null) return@LaunchedEffect
		when (entry) {
			Entry.Activity -> nav.navigate(TabsRoute(1)) { popUpTo(0) { inclusive = true } }
			is Entry.Album -> nav.navigate(AlbumRoute(entry.id, entry.pick)) { popUpTo<TabsRoute>() }
			is Entry.Photo -> { nav.navigate(AlbumRoute(entry.albumId)) { popUpTo<TabsRoute>() }; nav.navigate(PhotoRoute(entry.albumId, entry.mediaId)) }
		}
		onEntryUsed()
	}

	SharedTransitionLayout {
		CompositionLocalProvider(LocalShared provides this) {
			NavHost(
				nav, startDestination = if (TokenStore.token != null) TabsRoute() else WelcomeRoute,
				// The back gesture's default shrinks the screen to 70%, still opaque: leaving a photo, that was a
				// black frame around the photo already back in its tile. A photo's page fades instead.
				predictivePopExitTransition = { if (initialState.destination.hasRoute<PhotoRoute>()) photoExit else scaleOut(targetScale = 0.7f) },
			) {
				composable<WelcomeRoute> {
					WelcomeScreen(onSignedIn = { needsProfile ->
						nav.navigate(if (needsProfile) NewProfileRoute else TabsRoute()) { popUpTo(0) { inclusive = true } }
					})
				}
				composable<NewProfileRoute> {
					NewProfileScreen(onDone = { nav.navigate(TabsRoute()) { popUpTo(0) { inclusive = true } } }, onSignOut = signOut, onExpired = expired)
				}
				composable<TabsRoute> { e ->
					CompositionLocalProvider(LocalNavScope provides this) { Tabs(nav, e.toRoute<TabsRoute>().tab, expired) }
				}
				composable<NewAlbumRoute> {
					AlbumFormScreen(null, onBack = { nav.popBackStack() }, onDone = { id -> nav.navigate(AlbumRoute(id)) { popUpTo<TabsRoute>() } }, onExpired = expired)
				}
				composable<EditAlbumRoute> { e ->
					val id = e.toRoute<EditAlbumRoute>().id
					val list by Repo.albums.collectAsState()
					val album = list?.firstOrNull { it.id == id }
					// Deleted from this very screen: it's already on its way to the home, nothing to go back from.
					var deleted by androidx.compose.runtime.remember { mutableStateOf(false) }
					if (album == null) { if (!deleted) LaunchedEffect(Unit) { nav.popBackStack() } }
					else AlbumFormScreen(album, onBack = { nav.popBackStack() }, onDone = { nav.popBackStack() }, onExpired = expired,
						onDeleted = { deleted = true; nav.navigate(TabsRoute()) { popUpTo(0) { inclusive = true } } })
				}
				composable<AlbumRoute> { e ->
					val r = e.toRoute<AlbumRoute>()
					CompositionLocalProvider(LocalNavScope provides this) {
						AlbumScreen(
							albumId = r.id,
							onBack = { nav.popBackStack() },
							onPhoto = { m, day -> nav.navigate(PhotoRoute(r.id, m, day?.toString())) },
							onUploads = { nav.navigate(UploadRoute(r.id)) },
							onPeople = { nav.navigate(MembersRoute(r.id)) },
							onEdit = { nav.navigate(EditAlbumRoute(r.id)) },
							onExpired = expired,
							pickNow = r.pick,
						)
					}
				}
				composable<PhotoRoute>(popExitTransition = { photoExit }) { e ->
					val r = e.toRoute<PhotoRoute>()
					CompositionLocalProvider(LocalNavScope provides this) {
						PhotoScreen(r.albumId, r.mediaId, r.day, onBack = { nav.popBackStack() }, onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } })
					}
				}
				composable<MembersRoute> { e ->
					MembersScreen(
						albumId = e.toRoute<MembersRoute>().albumId,
						onBack = { nav.popBackStack() },
						onLeft = { nav.navigate(TabsRoute()) { popUpTo(0) { inclusive = true } } },
						onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } },
						onExpired = expired,
					)
				}
				composable<ProfileRoute> {
					ProfileScreen(onBack = { nav.popBackStack() }, onFriends = { nav.navigate(FriendsRoute) { launchSingleTop = true } },
						onStorage = { nav.navigate(StorageRoute) { launchSingleTop = true } },
						onPerformance = { nav.navigate(PerformanceRoute) { launchSingleTop = true } }, onSignOut = signOut, onExpired = expired)
				}
				composable<StorageRoute> { com.nelsul.albums.full.feature.people.StorageScreen(onBack = { nav.popBackStack() }) }
				composable<PerformanceRoute> { com.nelsul.albums.full.feature.people.PerformanceScreen(onBack = { nav.popBackStack() }) }
				composable<FriendsRoute> {
					FriendsScreen(onBack = { nav.popBackStack() }, onProfile = { nav.navigate(ProfileRoute) { popUpTo(ProfileRoute) { inclusive = true } } }, onExpired = expired)
				}
				composable<UploadRoute> { e ->
					UploadScreen(albumId = e.toRoute<UploadRoute>().albumId, onBack = { nav.popBackStack() })
				}
			}
		}
	}
}

/** Início, Atividade and Amigos, switched in a floating glass bar (Apple Invites' tab bar). */
@Composable
private fun Tabs(nav: NavHostController, initial: Int, expired: () -> Unit) {
	var tab by rememberSaveable { mutableStateOf(initial) }
	val unread by Repo.unread.collectAsState()
	val requests by Repo.requests.collectAsState()
	Box(Modifier.fillMaxSize().background(AppColors.bg)) {
		when (tab) {
			0 -> HomeScreen(
				onOpen = { nav.navigate(AlbumRoute(it)) },
				onPhoto = { a, m -> nav.navigate(PhotoRoute(a, m)) },
				onNewTrip = { nav.navigate(NewAlbumRoute) },
				onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } },
				onExpired = expired,
			)
			1 -> NotificationsScreen(
				onBack = null,
				onPhoto = { a, m -> nav.navigate(AlbumRoute(a)); nav.navigate(PhotoRoute(a, m)) },
				onAlbum = { nav.navigate(AlbumRoute(it)) },
				onInvites = { tab = 0 },
				onPeople = { nav.navigate(AlbumRoute(it)); nav.navigate(MembersRoute(it)) },
				onExpired = expired,
			)
			else -> FriendsScreen(onBack = null, onProfile = { nav.navigate(ProfileRoute) { launchSingleTop = true } }, onExpired = expired)
		}
		Glass(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 10.dp).height(62.dp), CircleShape, color = AppColors.glassStrong) {
			Row(Modifier.padding(5.dp), verticalAlignment = Alignment.CenterVertically) {
				TabButton("Início", Icons.home, tab == 0, 0) { tab = 0 }
				TabButton("Atividade", Icons.bell, tab == 1, if (tab == 1) 0 else unread) { tab = 1 }
				TabButton("Amigos", Icons.people, tab == 2, requests.incoming.size) { tab = 2 }
			}
		}
	}
}

@Composable
private fun TabButton(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector, on: Boolean, badge: Int, onClick: () -> Unit) {
	Box(Modifier.height(52.dp).clip(CircleShape).background(if (on) Color(0x26FFFFFF) else Color.Transparent).selectable(on, role = Role.Tab, onClick = onClick)
		.padding(horizontal = 18.dp), contentAlignment = Alignment.Center) {
		Column(horizontalAlignment = Alignment.CenterHorizontally) {
			Box {
				Icon(icon, null, Modifier.size(22.dp), tint = if (on) AppColors.text else AppColors.muted)
				if (badge > 0) Box(Modifier.align(Alignment.TopEnd).padding(start = 14.dp).size(16.dp).clip(CircleShape).background(AppColors.error), contentAlignment = Alignment.Center) {
					Text(if (badge > 9) "9+" else "$badge", style = Type.small.copy(fontSize = 9.sp, fontWeight = FontWeight.Bold), color = AppColors.pillInk)
				}
			}
			// Grows with the text size up to a point: the bar's height is fixed.
			Text(label, style = Type.small.copy(fontSize = com.nelsul.albums.full.ui.cappedSp(11f, 1.3f), fontWeight = if (on) FontWeight.Bold else FontWeight.Medium), color = if (on) AppColors.text else AppColors.muted, maxLines = 1)
		}
	}
}
