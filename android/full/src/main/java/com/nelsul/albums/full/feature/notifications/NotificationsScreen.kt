package com.nelsul.albums.full.feature.notifications

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Notification
import com.nelsul.albums.core.NotificationCheck
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.formatAgo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.MediaImage
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.launch

/**
 * What happened in my albums, newest first: likes and comments on my photos, new photos, people
 * joining, invites and requests to join. Opening it marks everything read; a tap opens the photo, the
 * album, the album's people (a request) or the home screen (an invite, answered there).
 */
@Composable
fun NotificationsScreen(onBack: (() -> Unit)?, onPhoto: (albumId: String, mediaId: String) -> Unit, onAlbum: (String) -> Unit, onInvites: () -> Unit, onPeople: (String) -> Unit, onExpired: () -> Unit) {
	val ctx = LocalContext.current
	var items by remember { mutableStateOf<List<Notification>?>(null) }
	var next by remember { mutableStateOf<String?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	var person by remember { mutableStateOf<com.nelsul.albums.full.feature.people.PersonRef?>(null) }
	var unread by remember { mutableIntStateOf(0) }

	LaunchedEffect(Unit) {
		try {
			val list = Api.notifications()
			items = list.items
			next = list.next
			unread = list.unread
			list.items.firstOrNull()?.let { NotificationCheck.markShown(ctx, it.createdAt) }
		} catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	// What's new stays marked while it's on screen; it's read once the person leaves the list.
	DisposableEffect(Unit) {
		onDispose {
			if (unread > 0) {
				Repo.unread.value = 0
				kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.Dispatchers.IO).launch { runCatching { Api.readNotifications() } }
			}
		}
	}

	Column(Modifier.fillMaxSize().background(AppColors.bg).statusBarsPadding()) {
		Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
			// A tab of its own: a big title like the home screen's.
			Text("Atividade", style = Type.title.copy(fontSize = 34.sp), color = AppColors.text, modifier = Modifier.weight(1f).padding(vertical = 4.dp))
			if (onBack != null) GlassIconButton(Icons.close, "Fechar", onBack)
		}
		error?.let { Text(it, style = Type.label, color = AppColors.error, modifier = Modifier.padding(20.dp)) }
		val list = items
		// As a tab, the last row scrolls clear of the floating tab bar.
		LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + if (onBack == null) 96.dp else 24.dp)) {
			when {
				list == null -> if (error == null) item { Hint("Carregando…") }
				list.isEmpty() -> item { Hint("Nada por aqui ainda. Quando alguém curtir, comentar ou enviar fotos nos seus álbuns, aparece aqui.") }
				else -> {
					items(list, key = { it.id }) { n ->
						Row(
							Modifier.fillMaxWidth().clickable(role = Role.Button) {
								val m = n.mediaId
								when {
									// Not about an album (a friend request): the person's card.
									n.albumId.isEmpty() -> person = n.actor.let { a -> com.nelsul.albums.full.feature.people.PersonRef(a.name, a.handle, a.avatarUrl, a.id) }
									n.kind == "invite" -> onInvites()
									n.kind == "request" -> onPeople(n.albumId)
									m != null && n.kind != "media" -> onPhoto(n.albumId, m)
									else -> onAlbum(n.albumId)
								}
							}.background(if (n.read) AppColors.bg else AppColors.field).padding(horizontal = 16.dp, vertical = 10.dp),
							verticalAlignment = Alignment.CenterVertically,
						) {
							Avatar(n.actor.name, n.actor.id, n.actor.avatarUrl, 44.dp)
							Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
								Text(n.text, style = Type.body.copy(fontSize = 14.sp, fontWeight = if (n.read) FontWeight.Normal else FontWeight.SemiBold), color = AppColors.text, maxLines = 3)
								Text(formatAgo(n.createdAt), style = Type.small, color = AppColors.muted, modifier = Modifier.padding(top = 2.dp))
							}
							if (n.thumbUrl.isNotEmpty()) MediaImage(n.thumbUrl, Modifier.size(48.dp).clip(RoundedCornerShape(10.dp)), sizePx = 144)
						}
					}
					next?.let { cursor ->
						item {
							Text("Ver mais", style = Type.label, color = AppColors.muted, textAlign = TextAlign.Center,
								modifier = Modifier.fillMaxWidth().clip(CircleShape).clickable(role = Role.Button) {
									next = null
									scope.launch {
										runCatching { Api.notifications(cursor) }.getOrNull()?.let { more -> items = list + more.items; next = more.next }
									}
								}.padding(16.dp))
						}
					}
				}
			}
		}
	}
	person?.let { com.nelsul.albums.full.feature.people.PersonSheet(it, onClose = { person = null }, onProfile = { person = null }) }
}

@Composable
private fun Hint(text: String) {
	Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
		Text(text, style = Type.body.copy(fontSize = 14.sp), color = AppColors.muted, textAlign = TextAlign.Center)
	}
}
