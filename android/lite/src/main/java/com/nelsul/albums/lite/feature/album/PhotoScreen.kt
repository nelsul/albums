package com.nelsul.albums.lite.feature.album

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Trips
import com.nelsul.albums.lite.Repo
import com.nelsul.albums.lite.formatMoment
import com.nelsul.albums.lite.feature.people.PersonRef
import com.nelsul.albums.lite.feature.people.PersonSheet
import com.nelsul.albums.lite.ui.Avatar
import com.nelsul.albums.lite.ui.Glass
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.ProgressiveImage
import com.nelsul.albums.lite.ui.Sticker
import com.nelsul.albums.lite.ui.Stickers
import com.nelsul.albums.lite.ui.TripColors
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.launch

/** One photo or video at a time, full screen; swipe for the next. */
@Composable
fun PhotoScreen(albumId: String, mediaId: String, onBack: () -> Unit, onProfile: () -> Unit) {
	val feeds by Repo.feeds.collectAsState()
	val albums by Repo.albums.collectAsState()
	val me by Repo.me.collectAsState()
	val items = feeds[albumId].orEmpty()
	val album = albums?.firstOrNull { it.id == albumId }
	val startIndex = items.indexOfFirst { it.id == mediaId }.coerceAtLeast(0)
	val pager = rememberPagerState(initialPage = startIndex) { items.size }
	var confirm by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	var person by remember { mutableStateOf<PersonRef?>(null) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val p = paletteOf(album?.albumKind ?: com.nelsul.albums.core.AlbumKind.Trip)

	if (items.isEmpty()) {
		Box(Modifier.fillMaxSize().background(Color.Black)) { LaunchedBack(onBack) }
		return
	}
	val current = items[pager.currentPage.coerceIn(0, items.size - 1)]
	val start = Trips.parse(album?.startsOn)
	val end = Trips.parse(album?.endsOn ?: album?.startsOn)
	val day = Trips.dayNumber(start, end, current.moment)
	val canDelete = current.uploader.id == me?.id || album?.isOwner == true

	Box(Modifier.fillMaxSize().background(Color.Black)) {
		HorizontalPager(pager, Modifier.fillMaxSize(), key = { items[it].id }) { i ->
			val m = items[i]
			Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
				// Low-res first, sharp on top: the placeholder, the quick version, then the display version.
				ProgressiveImage(m, full = true, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
				if (m.isVideo && m.playUrl.isNotEmpty()) {
					// Lite plays videos in the phone's own player (no player library, a smaller app), from the
					// light 720p version when it's ready.
					Glass(Modifier.size(84.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Assistir") {
						runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(m.playUrl), if (m.videoUrl.isNotEmpty()) "video/mp4" else m.contentType.ifEmpty { "video/*" })) }
					}, CircleShape) { Icon(Icons.play, "Assistir", Modifier.align(Alignment.Center).size(34.dp), tint = Color.White) }
				}
			}
		}

		Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
			Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Fechar", onClick = onBack), CircleShape, color = TripColors.glass) {
				Icon(Icons.close, "Fechar", Modifier.align(Alignment.Center).size(20.dp), tint = Color.White)
			}
			Spacer(Modifier.weight(1f))
			Glass(Modifier.height(32.dp), CircleShape, color = TripColors.glass) {
				Text("${pager.currentPage + 1} de ${items.size}", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = Color.White, modifier = Modifier.align(Alignment.Center).padding(horizontal = 12.dp))
			}
			Spacer(Modifier.weight(1f))
			Spacer(Modifier.size(44.dp))
		}

		Glass(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(10.dp).fillMaxWidth(), RoundedCornerShape(26.dp), color = TripColors.glass) {
			Column(Modifier.padding(14.dp)) {
				Row(
					Modifier.clip(RoundedCornerShape(16.dp)).clickable(role = Role.Button, onClickLabel = "Ver ${current.uploader.name}") {
						person = current.uploader.let { u -> PersonRef(u.name, u.handle, u.avatarUrl, u.id) }
					},
					verticalAlignment = Alignment.CenterVertically,
				) {
					Avatar(current.uploader.name, current.uploader.id, current.uploader.avatarUrl, 40.dp)
					Column(Modifier.weight(1f).padding(start = 10.dp)) {
						Text(current.uploader.name.ifEmpty { "Alguém" }, style = Type.heading.copy(fontWeight = FontWeight.ExtraBold), color = p.text)
						Text(formatMoment(current.moment), style = Type.small, color = TripColors.soft)
					}
					day?.let { Sticker("Dia $it", Stickers.peach, rotation = 3f) }
				}
				error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.padding(top = 8.dp)) }
				if (canDelete) {
					Row(Modifier.padding(top = 12.dp)) {
						Box(
							Modifier.height(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button) { confirm = true }.padding(horizontal = 16.dp),
							contentAlignment = Alignment.Center,
						) {
							Row(verticalAlignment = Alignment.CenterVertically) {
								Icon(Icons.trash, null, Modifier.size(18.dp), tint = p.text)
								Text("Apagar", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.padding(start = 6.dp))
							}
						}
					}
				}
			}
		}
	}

	person?.let { PersonSheet(it, onClose = { person = null }, onProfile = { person = null; onProfile() }) }

	if (confirm) AlertDialog(
		onDismissRequest = { confirm = false },
		title = { Text("Apagar ${if (current.isVideo) "este vídeo" else "esta foto"}?") },
		text = { Text("Ela some do álbum para todo mundo. Não dá para desfazer.") },
		confirmButton = {
			TextButton(onClick = {
				confirm = false
				scope.launch {
					try {
						Api.deleteMedia(current.id)
						Repo.forget(current.id, albumId)
						if (items.size <= 1) onBack()
					} catch (e: ApiError) { error = e.message }
				}
			}) { Text("Apagar") }
		},
		dismissButton = { TextButton(onClick = { confirm = false }) { Text("Cancelar") } },
	)
}

@Composable
private fun LaunchedBack(onBack: () -> Unit) {
	androidx.compose.runtime.LaunchedEffect(Unit) { onBack() }
}
