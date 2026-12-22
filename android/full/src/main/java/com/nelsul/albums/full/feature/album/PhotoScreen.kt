package com.nelsul.albums.full.feature.album

import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.runtime.derivedStateOf
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.compose.PlayerSurface
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.Trips
import com.nelsul.albums.full.feature.map.Pin
import com.nelsul.albums.full.feature.map.PinMap
import com.nelsul.albums.full.feature.people.PersonRef
import com.nelsul.albums.full.feature.people.PersonSheet
import com.nelsul.albums.full.feature.roteiro.Sheet
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.MediaImage
import com.nelsul.albums.full.ui.Placeholder
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.full.ui.sharedMedia
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate

private val heartRed = Color(0xFFFF5C7A)

/**
 * Photos and videos full screen, like Reels: swipe up for the next. Who sent it and the caption at the bottom
 * left; likes, comments, the map and saving on the right. A tap hides everything, a double tap likes. Videos
 * play in the app, with sound (even on silent, the phone's media volume), and controls.
 */
@OptIn(UnstableApi::class)
@Composable
fun PhotoScreen(albumId: String, mediaId: String, day: String?, onBack: () -> Unit, onProfile: () -> Unit) {
	val feeds by Repo.feeds.collectAsState()
	val albums by Repo.albums.collectAsState()
	val me by Repo.me.collectAsState()
	val album = albums?.firstOrNull { it.id == albumId }
	val start = Trips.parse(album?.startsOn)
	val end = Trips.parse(album?.endsOn ?: album?.startsOn)
	val all = feeds[albumId].orEmpty()
	val theDay = day?.let { runCatching { LocalDate.parse(it) }.getOrNull() }
	// The same photos as the grid it came from: the day's, or the whole album.
	val items = remember(all, theDay) { if (theDay == null) all else byDay(all, start, end)[theDay].orEmpty() }
	val p = paletteOf(album?.albumKind ?: com.nelsul.albums.core.AlbumKind.Other)

	if (feeds[albumId] == null) {
		Box(Modifier.fillMaxSize().background(Color.Black))
		LaunchedEffect(albumId) {
			runCatching { Repo.loadAlbum(albumId) }
			// Only a real failure goes back (not the screen leaving while it loads).
			try { Repo.openFeed(albumId) } catch (e: com.nelsul.albums.core.ApiError) { onBack() }
		}
		return
	}
	if (items.isEmpty()) { LaunchedEffect(Unit) { onBack() }; return }

	val startIndex = remember { items.indexOfFirst { it.id == mediaId }.coerceAtLeast(0) }
	val pager = rememberPagerState(initialPage = startIndex) { items.size }
	var chrome by remember { mutableStateOf(true) }
	var confirm by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	var person by remember { mutableStateOf<PersonRef?>(null) }
	var commentsFor by remember { mutableStateOf<String?>(null) }
	var likesFor by remember { mutableStateOf<String?>(null) }
	var mapFor by remember { mutableStateOf<Media?>(null) }
	var saving by remember { mutableStateOf<Media?>(null) }
	var captioning by remember { mutableStateOf<Media?>(null) }
	var caption by remember { mutableStateOf("") }
	var burst by remember { mutableIntStateOf(0) }
	var menu by remember { mutableStateOf(false) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val current = items[pager.currentPage.coerceIn(0, items.size - 1)]
	val canDelete = current.uploader.id == me?.id || album?.isOwner == true

	// One player for the screen: the video on screen plays, anything else stops it.
	val player = remember {
		ExoPlayer.Builder(ctx).build().apply {
			setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build(), true)
			repeatMode = Player.REPEAT_MODE_ONE
			// The sound choice is remembered, like Reels: muted once, every video after starts muted.
			volume = if (videoMuted(ctx)) 0f else 1f
		}
	}
	// Sideways for the photos and videos (a phone keeps the rest of the app upright).
	val activity = ctx as? android.app.Activity
	DisposableEffect(activity) {
		if (activity != null) com.nelsul.albums.full.Upright.photoShown(activity)
		onDispose { if (activity != null) com.nelsul.albums.full.Upright.photoHidden(activity) }
	}
	// Liked with a double tap: a moment to take it back.
	var undoLike by remember { mutableStateOf<Media?>(null) }
	LaunchedEffect(undoLike) { if (undoLike != null) { delay(2500); undoLike = null } }
	// The controls step aside while a video plays (not for someone using TalkBack, who needs them there).
	val a11y = remember { ctx.getSystemService(android.view.accessibility.AccessibilityManager::class.java) }
	var touchedAt by remember { mutableLongStateOf(0L) }
	var rendered by remember { mutableStateOf(false) }
	var videoFailed by remember { mutableStateOf(false) }
	val landscape = androidx.compose.ui.platform.LocalConfiguration.current.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
	// The video's own shape (the API's width and height can be the file's, before rotation).
	var videoAspect by remember { mutableStateOf<Float?>(null) }
	DisposableEffect(player) {
		val l = object : Player.Listener {
			override fun onRenderedFirstFrame() { rendered = true }
			// (Null once it's tried again.)
			override fun onPlayerErrorChanged(error: androidx.media3.common.PlaybackException?) { videoFailed = error != null }
			override fun onVideoSizeChanged(size: androidx.media3.common.VideoSize) {
				if (size.width > 0 && size.height > 0) videoAspect = size.width * size.pixelWidthHeightRatio / size.height
			}
		}
		player.addListener(l)
		onDispose { player.removeListener(l); player.release() }
	}
	// With videos that don't start by themselves (Perfil › Desempenho), nothing is fetched before the tap.
	var started by remember(current.id) { mutableStateOf(com.nelsul.albums.full.Tuning.autoplay) }
	LaunchedEffect(current.id, started) {
		rendered = false
		videoFailed = false
		videoAspect = null
		if (started && current.isVideo && current.playUrl.isNotEmpty()) {
			player.setMediaItem(MediaItem.fromUri(current.playUrl))
			player.prepare()
			player.play()
		} else player.stop()
	}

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
	LaunchedEffect(burst) { if (burst > 0) { delay(650); burst = 0 } }

	Box(Modifier.fillMaxSize().background(Color.Black)) {
		VerticalPager(pager, Modifier.fillMaxSize(), key = { items[it].id }, beyondViewportPageCount = 1) { i ->
			val m = items[i]
			// Zoomed with a pinch and, once zoomed, moved with a finger, like the gallery app. Off the
			// screen the page goes back to its size; zooming hides the buttons, as a tap does.
			val zoom = remember(m.id) { PageZoom() }
			val zoomed by remember(zoom) { derivedStateOf { zoom.scale > 1.01f } }
			LaunchedEffect(pager.currentPage) { if (i != pager.currentPage) zoom.reset() }
			Box(Modifier.fillMaxSize().pointerInput(m.id) {
				detectTapGestures(onTap = { chrome = !chrome; touchedAt = android.os.SystemClock.uptimeMillis() }, onDoubleTap = {
					// The photo as it is now (the gesture outlives the item it started with: liked since?).
					val now = Repo.feeds.value[albumId]?.firstOrNull { it.id == m.id } ?: m
					if (!now.liked) undoLike = now
					toggleLike(now, only = true); burst++
				})
			}.pointerInput(m.id) {
				zoomGestures(zoom, onZoomed = { chrome = false }, onRelease = { scope.launch { zoom.settle() } })
			}.graphicsLayer {
				scaleX = zoom.scale; scaleY = zoom.scale
				translationX = zoom.offset.x; translationY = zoom.offset.y
			}, contentAlignment = Alignment.Center) {
				val aspect = (if (m.isVideo && i == pager.currentPage) videoAspect else null) ?: m.aspect ?: 1f
				// Upright, as wide as the screen; sideways, whole within the screen (a portrait photo was cut).
				Box((if (landscape) Modifier.aspectRatio(aspect) else Modifier.fillMaxWidth().aspectRatio(aspect)).onSizeChanged { zoom.picture = it }.sharedMedia(m.id, enabled = i == startIndex)) {
					if (m.placeholder.isNotEmpty()) Placeholder(m.placeholder, Modifier.fillMaxSize(), ContentScale.Crop, blur = true)
					if (m.gridUrl.isNotEmpty()) MediaImage(m.gridUrl, Modifier.fillMaxSize(), sizePx = 480, contentScale = ContentScale.Crop)
					if (m.fullUrl.isNotEmpty()) MediaImage(m.fullUrl, Modifier.fillMaxSize(), sizePx = com.nelsul.albums.full.Tuning.photoPx(ctx).let { if (zoomed) maxOf(it, 1600) else it }, contentScale = ContentScale.Crop, description = (if (m.isVideo) "Vídeo de " else "Foto de ") + m.uploader.name.ifEmpty { "alguém" })
					if (m.isVideo && i == pager.currentPage && m.playUrl.isNotEmpty() && started) {
						// A TextureView: it zooms and fades with the page (a SurfaceView is a window of its own).
						PlayerSurface(player, Modifier.fillMaxSize().graphicsLayer { alpha = if (rendered) 1f else 0f }, surfaceType = androidx.media3.ui.compose.SURFACE_TYPE_TEXTURE_VIEW)
					}
				}
				if (m.isVideo && i == pager.currentPage && m.playUrl.isNotEmpty() && !started) Glass(
					Modifier.size(76.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Tocar o vídeo") { started = true }, CircleShape, color = Color(0x99000000)) {
					Icon(Icons.play, "Tocar o vídeo", Modifier.align(Alignment.Center).size(30.dp), tint = Color.White)
				}
				if (m.isVideo && i == pager.currentPage && videoFailed) Glass(Modifier.clip(CircleShape), CircleShape) {
					Text("Não deu para tocar este vídeo.", style = Type.label, color = Color.White, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp))
				}
				if (m.isVideo && m.playUrl.isEmpty()) Glass(Modifier.clip(CircleShape), CircleShape) {
					Text(if (m.processing == "failed") "Não deu para preparar este vídeo" else "Preparando o vídeo…",
						style = Type.label, color = Color.White, modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp))
				}
			}
		}

		AnimatedVisibility(chrome, Modifier.align(Alignment.TopCenter), enter = fadeIn(), exit = fadeOut()) {
			Row(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color(0x88000000), Color.Transparent))).statusBarsPadding().padding(horizontal = 16.dp, vertical = 6.dp),
				verticalAlignment = Alignment.CenterVertically) {
				Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Fechar", onClick = onBack), CircleShape, color = Color(0x66000000)) {
					Icon(Icons.close, "Fechar", Modifier.align(Alignment.Center).size(20.dp), tint = Color.White)
				}
				Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
					Text(current.whenText, style = Type.label.copy(fontWeight = FontWeight.Bold), color = Color.White, maxLines = 1)
					val where = "${(pager.currentPage + 1).formatted()} de ${items.size.formatted()}"
					Text(Trips.dayNumber(start, end, current.moment)?.let { "Dia $it · $where" } ?: where, style = Type.small, color = Color.White.copy(alpha = 0.75f), maxLines = 1)
				}
				Box {
					Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Mais opções") { menu = true }, CircleShape, color = Color(0x66000000)) {
						Icon(Icons.more, "Mais opções", Modifier.align(Alignment.Center).size(20.dp), tint = Color.White)
					}
					DropdownMenu(menu, { menu = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
						if (album?.isOwner == true && album.coverMediaId != current.id) DropdownMenuItem({ Text("Usar como capa", color = p.text) }, {
							menu = false
							scope.launch { try { Repo.put(Api.setCover(albumId, current.id)) } catch (e: ApiError) { error = e.message } }
						}, leadingIcon = { Icon(Icons.image, null, tint = p.text) })
						if (current.uploader.id == me?.id) DropdownMenuItem({ Text("Editar legenda", color = p.text) }, { menu = false; caption = current.caption; captioning = current },
							leadingIcon = { Icon(Icons.edit, null, tint = p.text) })
						if (canDelete) DropdownMenuItem({ Text("Apagar para todo mundo", color = AppColors.error) }, { menu = false; confirm = true },
							leadingIcon = { Icon(Icons.trash, null, tint = AppColors.error) })
					}
				}
			}
		}

		AnimatedVisibility(chrome, Modifier.align(Alignment.BottomCenter), enter = fadeIn(), exit = fadeOut()) {
			Column(Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0x8C000000)))).navigationBarsPadding().padding(start = 16.dp, end = 16.dp, bottom = 16.dp, top = 40.dp)) {
				Row(verticalAlignment = Alignment.Bottom) {
					Row(Modifier.weight(1f), verticalAlignment = Alignment.Top) {
						Box(Modifier.clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Ver ${current.uploader.name}") {
							person = current.uploader.let { u -> PersonRef(u.name, u.handle, u.avatarUrl, u.id) }
						}) { Avatar(current.uploader.name, current.uploader.id, current.uploader.avatarUrl, 40.dp) }
						Column(Modifier.padding(start = 10.dp)) {
							Text(current.uploader.name.ifEmpty { "Alguém" }, style = Type.label.copy(fontSize = 15.sp, fontWeight = FontWeight.Bold), color = Color.White)
							if (current.caption.isNotEmpty()) {
								var open by remember(current.id) { mutableStateOf(false) }
								var more by remember(current.id) { mutableStateOf(false) }
								Text(current.caption, style = Type.body.copy(fontSize = 14.sp), color = Color.White.copy(alpha = 0.92f), maxLines = if (open) 12 else 3,
									overflow = TextOverflow.Ellipsis, onTextLayout = { if (!open) more = it.hasVisualOverflow },
									modifier = Modifier.clickable(enabled = more && !open, onClickLabel = "Ler tudo") { open = true })
								if (more && !open) Text("mais", style = Type.label.copy(fontWeight = FontWeight.Bold), color = Color.White,
									modifier = Modifier.heightIn(min = 44.dp).clickable(role = Role.Button, onClickLabel = "Ler a legenda inteira") { open = true }.padding(vertical = 12.dp))
							}
							error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C)) }
						}
					}
					val actions: @Composable () -> Unit = {
						Action(if (current.liked) Icons.heartFilled else Icons.heart, "${current.likeCount}", if (current.liked) heartRed else Color.White,
							if (current.liked) "Descurtir" else "Curtir", onLong = { likesFor = current.id },
							onCount = if (current.likeCount > 0) ({ likesFor = current.id }) else null) { toggleLike(current) }
						Action(Icons.comment, "${current.commentCount}", Color.White, "Comentários") { commentsFor = current.id }
						if (com.nelsul.albums.full.Tuning.maps && current.lat != null && current.lng != null) Action(Icons.pin, null, Color.White, "Ver no mapa") { mapFor = current }
						if (current.canSave) Action(Icons.download, null, Color.White, "Salvar original na galeria") {
							saving = current
						}
					}
					// Sideways the screen is short: in a row, clear of the top bar's menu.
					if (landscape) Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Bottom) { actions() }
					else Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) { actions() }
				}
				if (current.isVideo && current.playUrl.isNotEmpty()) VideoControls(player, p, videoFailed) { touchedAt = android.os.SystemClock.uptimeMillis() }
			}
		}
		LaunchedEffect(current.id, chrome, touchedAt) {
			if (!chrome || !current.isVideo || a11y?.isTouchExplorationEnabled == true) return@LaunchedEffect
			// Counted from when it plays (a video still loading keeps its controls).
			while (!player.isPlaying) delay(300)
			delay(3500)
			if (player.isPlaying) chrome = false
		}

		// "Curtido · Desfazer": a double tap likes at once; this takes it back.
		undoLike?.let { m ->
			Glass(Modifier.align(Alignment.Center).padding(top = 200.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Desfazer a curtida") {
				undoLike = null
				items.firstOrNull { it.id == m.id }?.let { toggleLike(it, only = false) }
			}, CircleShape, color = Color(0x99000000)) {
				Text("Curtido · Desfazer", style = Type.label.copy(fontWeight = FontWeight.Bold), color = Color.White, modifier = Modifier.padding(horizontal = 18.dp, vertical = 12.dp))
			}
		}

		val pop by animateFloatAsState(if (burst > 0) 1f else 0f, tween(if (burst > 0) 180 else 260), label = "heart")
		if (pop > 0f) Icon(Icons.heartFilled, null, Modifier.align(Alignment.Center).size(110.dp).graphicsLayer { scaleX = 0.6f + 0.4f * pop; scaleY = scaleX; alpha = pop }, tint = heartRed)
	}

	commentsFor?.let { id ->
		CommentsSheet(id, me?.id, canDelete, p, onClose = { commentsFor = null }, onPerson = { person = it },
			onCount = { n -> Repo.patch(albumId, id) { it.copy(commentCount = n) } })
	}
	likesFor?.let { id -> LikesSheet(id, p, onClose = { likesFor = null }, onPerson = { person = it }) }
	person?.let { PersonSheet(it, onClose = { person = null }, onProfile = { person = null; onProfile() }) }
	mapFor?.let { m -> ItemMap(m, p) { mapFor = null } }
	saving?.let { m -> SaveChoice(listOf(m), onDismiss = { saving = null }) }

	captioning?.let { m ->
		AlertDialog(
			onDismissRequest = { captioning = null },
			title = { Text("Legenda") },
			text = {
				androidx.compose.material3.OutlinedTextField(caption, { caption = it.take(2000) }, Modifier.fillMaxWidth(),
					placeholder = { Text("Escreva uma legenda") }, maxLines = 6)
			},
			confirmButton = {
				TextButton(onClick = {
					captioning = null
					val text = caption.trim()
					if (text != m.caption) scope.launch {
						error = null
						try { val saved = Api.setCaption(m.id, text); Repo.patch(albumId, m.id) { it.copy(caption = saved.caption) } } catch (e: ApiError) { error = e.message }
					}
				}) { Text("Salvar") }
			},
			dismissButton = { TextButton(onClick = { captioning = null }) { Text("Cancelar") } },
		)
	}

	if (confirm) AlertDialog(
		onDismissRequest = { confirm = false },
		title = { Text("Apagar para todo mundo?") },
		text = { Text("Some do álbum para todos, com curtidas e comentários.") },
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
private fun Action(icon: androidx.compose.ui.graphics.vector.ImageVector, count: String?, tint: Color, label: String, onLong: (() -> Unit)? = null, onCount: (() -> Unit)? = null, onClick: () -> Unit) {
	Column(horizontalAlignment = Alignment.CenterHorizontally) {
		Box(Modifier.size(48.dp).clip(CircleShape).background(Color(0x40000000))
			.combinedClickable(role = Role.Button, onClickLabel = label, onLongClick = onLong, onLongClickLabel = onLong?.let { "Ver quem curtiu" }, onClick = onClick),
			contentAlignment = Alignment.Center) { Icon(icon, label, Modifier.size(26.dp), tint = tint) }
		// The number of likes opens who liked.
		// (The same height with no likes yet: the first one moved the heart up, and a second tap in the same
		// place opened the list.)
		if (count != null) Text(count, style = Type.small.copy(fontWeight = FontWeight.Bold), color = Color.White,
			modifier = if (onLong != null) Modifier.sizeIn(minWidth = 44.dp, minHeight = 44.dp).clip(CircleShape)
				.then(if (onCount != null) Modifier.clickable(role = Role.Button, onClickLabel = "Ver quem curtiu", onClick = onCount) else Modifier).wrapContentSize() else Modifier)
	}
}

private fun videoMuted(ctx: android.content.Context) = ctx.getSharedPreferences("video", 0).getBoolean("muted", false)
private fun Int.formatted(): String = java.text.NumberFormat.getIntegerInstance(java.util.Locale.forLanguageTag("pt-BR")).format(this)

/** Play and pause, the sound, and where the video is, which can be dragged. */
@Composable
private fun VideoControls(player: ExoPlayer, p: AlbumPalette, failed: Boolean, onTouch: () -> Unit) {
	val ctx = LocalContext.current
	var playing by remember { mutableStateOf(player.isPlaying) }
	var muted by remember { mutableStateOf(player.volume == 0f) }
	var pos by remember { mutableFloatStateOf(0f) }
	var dragging by remember { mutableStateOf(false) }
	LaunchedEffect(player) {
		while (true) {
			playing = player.isPlaying || player.playWhenReady
			val d = player.duration
			if (!dragging && d > 0) pos = (player.currentPosition.toFloat() / d).coerceIn(0f, 1f)
			delay(250)
		}
	}
	Row(Modifier.fillMaxWidth().padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
		// A video that failed: the same button tries again.
		Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = if (failed) "Tentar de novo" else if (playing) "Pausar" else "Tocar") {
			if (failed) { player.prepare(); player.play() } else if (player.playWhenReady) player.pause() else player.play()
			playing = player.playWhenReady; onTouch()
		}, contentAlignment = Alignment.Center) {
			Icon(if (failed) Icons.retry else if (playing) Icons.pause else Icons.play, if (failed) "Tentar de novo" else if (playing) "Pausar" else "Tocar", Modifier.size(20.dp), tint = Color.White)
		}
		Slider(pos, { dragging = true; pos = it; onTouch() }, Modifier.weight(1f).height(44.dp), onValueChangeFinished = {
			if (player.duration > 0) player.seekTo((pos * player.duration).toLong()); dragging = false
		}, colors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = p.accent, inactiveTrackColor = Color(0x55FFFFFF)))
		Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = if (muted) "Ligar o som" else "Tirar o som") {
			player.volume = if (muted) 1f else 0f; muted = !muted; onTouch()
			ctx.getSharedPreferences("video", 0).edit().putBoolean("muted", muted).apply()
		}, contentAlignment = Alignment.Center) { Icon(if (muted) Icons.mute else Icons.sound, if (muted) "Som desligado" else "Som ligado", Modifier.size(20.dp), tint = Color.White) }
	}
}

/** Where a photo was taken, on the map, with a way there in Google Maps. */
@Composable
private fun ItemMap(m: Media, p: AlbumPalette, onClose: () -> Unit) {
	val ctx = LocalContext.current
	Sheet(p, onClose) {
		Column(Modifier.fillMaxWidth().padding(bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
			Box(Modifier.fillMaxWidth().height(360.dp)) {
				PinMap(listOf(Pin(m.id, m.lat!!, m.lng!!, m.gridUrl)), Modifier.fillMaxSize(), accent = p.accent.toArgb())
			}
			Text("Abrir no Google Maps", style = Type.button, color = p.accentInk, modifier = Modifier.padding(horizontal = 20.dp).height(48.dp).clip(CircleShape).background(p.accent)
				.clickable(role = Role.Button) {
					runCatching { ctx.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://www.google.com/maps/search/?api=1&query=${m.lat},${m.lng}"))) }
				}.padding(horizontal = 20.dp, vertical = 13.dp))
		}
	}
}

/** How much a full-screen page is zoomed and where it was dragged to. */
@androidx.compose.runtime.Stable
private class PageZoom {
	var scale by androidx.compose.runtime.mutableFloatStateOf(1f)
	var offset by mutableStateOf(androidx.compose.ui.geometry.Offset.Zero)

	/** The picture's size on the page at zoom 1 (the page is the screen; the rest of it is black). */
	var picture = androidx.compose.ui.unit.IntSize.Zero

	/**
	 * A pinch ([zoomBy]) around the fingers ([centroid]) and a drag ([pan]), kept between 1 and 5 times.
	 * It moves as far as the picture goes, not into the black around it; while the picture is still
	 * shorter (or narrower) than the screen it stays in the middle.
	 */
	fun transform(zoomBy: Float, pan: androidx.compose.ui.geometry.Offset, centroid: androidx.compose.ui.geometry.Offset, size: androidx.compose.ui.unit.IntSize) {
		val next = (scale * zoomBy).coerceIn(1f, 5f)
		val z = next / scale
		val center = androidx.compose.ui.geometry.Offset(size.width / 2f, size.height / 2f)
		// What's under the fingers stays under them: the page scales around its middle, so it shifts.
		val moved = offset * z + (centroid - center) * (1 - z) + pan
		val shown = if (picture.width > 0 && picture.height > 0) picture else size
		val maxX = ((shown.width * next - size.width) / 2f).coerceAtLeast(0f)
		val maxY = ((shown.height * next - size.height) / 2f).coerceAtLeast(0f)
		scale = next
		offset = androidx.compose.ui.geometry.Offset(moved.x.coerceIn(-maxX, maxX), moved.y.coerceIn(-maxY, maxY))
	}

	/** The fingers lifted barely zoomed: back to its size. */
	suspend fun settle() {
		if (scale >= 1.05f) return
		val from = scale
		val start = offset
		androidx.compose.animation.core.animate(0f, 1f) { t, _ ->
			scale = from + (1f - from) * t
			offset = start * (1 - t)
		}
		reset()
	}

	fun reset() { scale = 1f; offset = androidx.compose.ui.geometry.Offset.Zero }
}

/**
 * Two fingers zoom and move the page; one finger moves it once it's zoomed. At its normal size a
 * one-finger drag is left alone (the pager takes it: the next photo); zoomed, every drag is the
 * picture's, as on iOS: back to its size first, then the next photo. A sideways drag does nothing, but
 * it's taken here, or it would end as a tap and hide the buttons.
 */
private suspend fun androidx.compose.ui.input.pointer.PointerInputScope.zoomGestures(zoom: PageZoom, onZoomed: () -> Unit, onRelease: () -> Unit) {
	awaitEachGesture {
		awaitFirstDown(requireUnconsumed = false)
		// Left barely zoomed by a gesture that was cut short (a call coming in): its size again, or one
		// finger couldn't change photos.
		if (zoom.scale < 1.05f) zoom.reset()
		var moved = androidx.compose.ui.geometry.Offset.Zero
		/** Which way the drag went, once it went far enough to tell. */
		var sideways: Boolean? = null
		try {
			do {
				val event = awaitPointerEvent()
				val pressed = event.changes.count { it.pressed }
				if (pressed >= 2 || zoom.scale > 1f) {
					val zoomBy = if (pressed >= 2) event.calculateZoom() else 1f
					val pan = event.calculatePan()
					if (zoomBy != 1f || pan != androidx.compose.ui.geometry.Offset.Zero) {
						zoom.transform(zoomBy, pan, event.calculateCentroid(useCurrent = false), size)
						if (zoom.scale > 1.01f) onZoomed()
						event.changes.forEach { if (it.positionChanged()) it.consume() }
					}
				} else if (pressed == 1) {
					moved += event.calculatePan()
					if (sideways == null && moved.getDistance() > viewConfiguration.touchSlop) sideways = kotlin.math.abs(moved.x) > kotlin.math.abs(moved.y)
					if (sideways == true) event.changes.forEach { if (it.positionChanged()) it.consume() }
				}
			} while (event.changes.any { it.pressed })
		} finally {
			onRelease()
		}
	}
}
