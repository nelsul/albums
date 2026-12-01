package com.nelsul.albums.lite.feature.album

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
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
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.formatMoment
import com.nelsul.albums.lite.feature.people.PersonRef
import com.nelsul.albums.lite.feature.people.PersonSheet
import com.nelsul.albums.lite.ui.AppColors
import com.nelsul.albums.lite.ui.Avatar
import com.nelsul.albums.lite.ui.Glass
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.ProgressiveImage
import com.nelsul.albums.lite.ui.Sticker
import com.nelsul.albums.lite.ui.Stickers
import com.nelsul.albums.lite.ui.TripColors
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.launch

private val heartRed = Color(0xFFFF5C7A)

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
	var commentsFor by remember { mutableStateOf<String?>(null) }
	var likesFor by remember { mutableStateOf<String?>(null) }
	var burst by remember { mutableIntStateOf(0) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val p = paletteOf(album?.albumKind ?: com.nelsul.albums.core.AlbumKind.Trip)

	// Opened from a notification, the album may not be loaded yet: load it, then show the photo.
	if (feeds[albumId] == null) {
		Box(Modifier.fillMaxSize().background(Color.Black))
		LaunchedEffect(albumId) {
			runCatching { Repo.loadAlbum(albumId) }
			// Only a real failure goes back (not the screen leaving while it loads).
			try { Repo.openFeed(albumId) } catch (e: com.nelsul.albums.core.ApiError) { onBack() }
		}
		return
	}
	if (items.isEmpty()) {
		Box(Modifier.fillMaxSize().background(Color.Black)) { LaunchedBack(onBack) }
		return
	}
	// The pager may have been made before the photos arrived: put it on the photo asked for, once.
	var positioned by rememberSaveable { mutableStateOf(false) }
	LaunchedEffect(Unit) {
		if (!positioned) {
			if (pager.currentPage != startIndex) pager.scrollToPage(startIndex)
			positioned = true
		}
	}
	val current = items[pager.currentPage.coerceIn(0, items.size - 1)]
	val start = Trips.parse(album?.startsOn)
	val end = Trips.parse(album?.endsOn ?: album?.startsOn)
	val day = Trips.dayNumber(start, end, current.moment)
	val canDelete = current.uploader.id == me?.id || album?.isOwner == true

	// Likes show at once and are sent behind; if sending fails, they go back.
	fun toggleLike(m: Media, only: Boolean? = null) {
		val like = only ?: !m.liked
		if (like == m.liked) return
		Repo.patch(albumId, m.id) { it.copy(liked = like, likeCount = (it.likeCount + if (like) 1 else -1).coerceAtLeast(0)) }
		scope.launch {
			try {
				val st = if (like) Api.like(m.id) else Api.unlike(m.id)
				Repo.patch(albumId, m.id) { it.copy(liked = st.liked, likeCount = st.likeCount) }
			} catch (e: ApiError) {
				Repo.patch(albumId, m.id) { it.copy(liked = m.liked, likeCount = m.likeCount) }
				error = e.message
			}
		}
	}
	LaunchedEffect(burst) { if (burst > 0) { kotlinx.coroutines.delay(650); burst = 0 } }

	Box(Modifier.fillMaxSize().background(Color.Black)) {
		HorizontalPager(pager, Modifier.fillMaxSize(), key = { items[it].id }) { i ->
			val m = items[i]
			Box(Modifier.fillMaxSize().pointerInput(m.id) {
				detectTapGestures(onDoubleTap = { toggleLike(m, only = true); burst++ })
			}, contentAlignment = Alignment.Center) {
				// Low-res first, sharp on top: the placeholder, the quick version, then the display version.
				ProgressiveImage(m, full = true, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
				if (m.isVideo && m.playUrl.isNotEmpty()) {
					// Lite plays videos in the phone's own player (no player library, a smaller app), from the
					// light 720p version when it's ready.
					Glass(Modifier.size(84.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Assistir") {
						runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse(m.playUrl), "video/mp4")) }
					}, CircleShape) { Icon(Icons.play, "Assistir", Modifier.align(Alignment.Center).size(34.dp), tint = Color.White) }
				} else if (m.isVideo) {
					PreparingVideo(m.processing == "failed")
				}
			}
		}

		Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
			Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Fechar", onClick = onBack), CircleShape, color = p.glass) {
				Icon(Icons.close, "Fechar", Modifier.align(Alignment.Center).size(20.dp), tint = Color.White)
			}
			Spacer(Modifier.weight(1f))
			Glass(Modifier.height(32.dp), CircleShape, color = p.glass) {
				Text("${pager.currentPage + 1} de ${items.size}", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = Color.White, modifier = Modifier.align(Alignment.Center).padding(horizontal = 12.dp))
			}
			Spacer(Modifier.weight(1f))
			Spacer(Modifier.size(44.dp))
		}

		Glass(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(10.dp).fillMaxWidth(), RoundedCornerShape(26.dp), color = p.glass) {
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
						Text(formatMoment(current.moment), style = Type.small, color = p.soft)
					}
					day?.let { Sticker("Dia $it", Stickers.peach, rotation = 3f) }
				}
				// The caption, short on the photo; a tap shows all of it.
				if (current.caption.isNotEmpty()) {
					var open by remember(current.id) { mutableStateOf(false) }
					Text(
						current.caption, style = Type.body, color = p.text, maxLines = if (open) 12 else 2, overflow = TextOverflow.Ellipsis,
						modifier = Modifier.padding(top = 10.dp).clickable(enabled = !open) { open = true },
					)
				}
				error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.padding(top = 8.dp)) }
				Row(Modifier.padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically) {
					// The heart likes; the number next to it shows who liked.
					Row(Modifier.height(44.dp).clip(CircleShape).background(p.surface), verticalAlignment = Alignment.CenterVertically) {
						Box(
							Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = if (current.liked) "Descurtir" else "Curtir") { toggleLike(current) },
							contentAlignment = Alignment.Center,
						) {
							Icon(if (current.liked) Icons.heartFilled else Icons.heart, if (current.liked) "Curtido" else "Curtir", Modifier.size(22.dp), tint = if (current.liked) heartRed else p.text)
						}
						if (current.likeCount > 0) Text(
							"${current.likeCount}", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text,
							modifier = Modifier.height(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Ver quem curtiu") { likesFor = current.id }
								.padding(start = 2.dp, end = 14.dp).wrapContentHeight(),
						)
					}
					Spacer(Modifier.width(8.dp))
					Row(
						Modifier.height(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button, onClickLabel = "Comentários") { commentsFor = current.id }
							.padding(start = 12.dp, end = if (current.commentCount > 0) 14.dp else 12.dp),
						verticalAlignment = Alignment.CenterVertically,
					) {
						Icon(Icons.comment, "Comentários", Modifier.size(21.dp), tint = p.text)
						if (current.commentCount > 0) Text("${current.commentCount}", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.padding(start = 6.dp))
					}
					Spacer(Modifier.weight(1f))
					// Anyone can save the original (full quality, as sent) to their gallery.
					if (current.canSave) Box(
						Modifier.padding(end = 8.dp).size(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button, onClickLabel = "Salvar na galeria") {
							android.widget.Toast.makeText(ctx, com.nelsul.albums.core.Saver.message(com.nelsul.albums.core.Saver.save(ctx, listOf(current)), 1), android.widget.Toast.LENGTH_SHORT).show()
						},
						contentAlignment = Alignment.Center,
					) { Icon(Icons.download, "Salvar na galeria", Modifier.size(20.dp), tint = p.text) }
					// The owner can make this photo the album's cover.
					if (album?.isOwner == true) {
						val isCover = album.coverMediaId == current.id
						Box(
							Modifier.padding(end = 8.dp).size(44.dp).clip(CircleShape).background(if (isCover) p.accent else p.surface)
								.clickable(enabled = !isCover, role = Role.Button, onClickLabel = "Usar como capa") {
									scope.launch {
										try { Repo.put(Api.setCover(albumId, current.id)); error = null } catch (e: ApiError) { error = e.message }
									}
								},
							contentAlignment = Alignment.Center,
						) { Icon(Icons.image, if (isCover) "É a capa" else "Usar como capa", Modifier.size(19.dp), tint = if (isCover) p.accentInk else p.text) }
					}
					if (canDelete) Box(
						Modifier.size(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button, onClickLabel = "Apagar") { confirm = true },
						contentAlignment = Alignment.Center,
					) { Icon(Icons.trash, "Apagar", Modifier.size(19.dp), tint = p.text) }
				}
			}
		}

		// Double tap likes, with a heart that pops over the photo.
		val pop by animateFloatAsState(if (burst > 0) 1f else 0f, tween(if (burst > 0) 180 else 260), label = "heart")
		if (pop > 0f) Icon(Icons.heartFilled, null, Modifier.align(Alignment.Center).size(110.dp).graphicsLayer { scaleX = 0.6f + 0.4f * pop; scaleY = scaleX; alpha = pop }, tint = heartRed)
	}

	commentsFor?.let { id ->
		CommentsSheet(
			id, me?.id, canDelete, p,
			onClose = { commentsFor = null },
			onPerson = { person = it },
			onCount = { n -> Repo.patch(albumId, id) { it.copy(commentCount = n) } },
		)
	}
	likesFor?.let { id -> LikesSheet(id, p, onClose = { likesFor = null }, onPerson = { person = it }) }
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
			}) { Text("Apagar", color = AppColors.error) }
		},
		dismissButton = { TextButton(onClick = { confirm = false }) { Text("Cancelar") } },
	)
}

@Composable
private fun LaunchedBack(onBack: () -> Unit) {
	androidx.compose.runtime.LaunchedEffect(Unit) { onBack() }
}

/** A video the server hasn't made the light version of yet: the app never plays the original. */
@Composable
private fun PreparingVideo(failed: Boolean) {
	Glass(Modifier.clip(CircleShape), CircleShape) {
		Text(
			if (failed) "Não deu para preparar este vídeo" else "Preparando o vídeo…",
			style = Type.label, color = Color.White, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
		)
	}
}
