package com.nelsul.albums.lite.feature.album

import android.Manifest
import android.content.Intent
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.layout.layout
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.upload.MediaReader
import com.nelsul.albums.core.upload.UploadJob
import com.nelsul.albums.core.upload.Uploads
import androidx.compose.material3.CircularProgressIndicator
import com.nelsul.albums.core.upload.LocalThumbs
import androidx.compose.ui.graphics.asImageBitmap
import com.nelsul.albums.lite.ui.ProgressiveImage
import com.nelsul.albums.core.Repo
import com.nelsul.albums.lite.ui.AppColors
import com.nelsul.albums.lite.ui.Cover
import com.nelsul.albums.lite.ui.Glass
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.Sticker
import com.nelsul.albums.lite.ui.StickerColor
import com.nelsul.albums.lite.ui.Stickers
import com.nelsul.albums.lite.ui.TactileButton
import com.nelsul.albums.lite.ui.TactileCircle
import com.nelsul.albums.lite.ui.TripColors
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The colors of an album's screens. Trips and Christmas have their own; the other kinds use the app's (iOS: AlbumPalette in Theme.swift). */
data class AlbumPalette(
	val bg: Color, val surface: Color, val text: Color, val muted: Color, val dashed: Color,
	val accent: Color, val accentInk: Color, val accentEdge: Color, val ticketEdge: Color,
	/** Floating controls over the photos. */
	val glass: Color,
	/** Secondary text over photos (the place, the moment). */
	val soft: Color,
	/** Photo tiles and cards. */
	val tile: Color,
	val line: Color,
	/** What's chosen: the day ticket, the photos picked to download. Trips: butter, so blue stays the main button's. */
	val pick: Color, val pickEdge: Color, val pickInk: Color,
	/** Word buttons (Selecionar, Todas, Cancelar) and the "Foto" square. */
	val link: Color,
	/** Saying yes to someone (Aprovar). */
	val ok: Color, val okInk: Color,
	/** Words in the accent's place ("Escolher" a date): the accent, unless it's too dark to read as text (Christmas red). */
	val accentText: Color = accent,
	// Each kind's dress (the same as the full app's AlbumPalette and the iOS apps').
	/** The people tag on the cover; the dates tag is [pick]. */
	val second: StickerColor = Stickers.peach,
	/** Solid cards for the day tickets (a trip's cream paper); the surface otherwise. */
	val card: StickerColor? = null,
	/** The title in a serif (weddings). */
	val serif: Boolean = false,
	/** Heavy letters for the title and labels (a trip). */
	val rounded: Boolean = false,
	/** The title's colors, top to bottom (gold leaf at a wedding). */
	val titleFill: List<Color>? = null,
	/** A glow behind the title (night out). */
	val glow: Color? = null,
	/** How tall the cover's themed edge is ([CoverEdge]), in dp: 0 for none. */
	val edge: Int = 0,
	/** The cover fades into the page at the bottom; under a silhouette it only darkens. */
	val fades: Boolean = true,
	/** Pale dots behind the days (a trip's printed paper). */
	val dotted: Boolean = false,
) {
	/** The album's title type. */
	fun display(size: Int): androidx.compose.ui.text.TextStyle = when {
		serif -> androidx.compose.ui.text.TextStyle(fontFamily = androidx.compose.ui.text.font.FontFamily.Serif, fontWeight = FontWeight.SemiBold, fontSize = size.sp, lineHeight = (size * 1.08).sp)
		rounded -> Type.display.copy(fontWeight = FontWeight.Black, fontSize = size.sp, letterSpacing = (-0.5).sp, lineHeight = (size * 1.06).sp)
		else -> Type.display.copy(fontSize = size.sp, lineHeight = (size * 1.06).sp)
	}

	/** Small words in a shape (a tag, a ticket). */
	fun label(size: Float, weight: FontWeight = FontWeight.ExtraBold): androidx.compose.ui.text.TextStyle =
		Type.label.copy(fontWeight = if (rounded && weight == FontWeight.ExtraBold) FontWeight.Black else weight, fontSize = size.sp, lineHeight = (size * 1.25f).sp)
}

/**
 * An island getaway, in the spirit of Animal Crossing: New Horizons: sea-green pages, cream paper day tickets with brown
 * ink, sunny yellow, leaf green, heavy letters, waves under the cover. The same as the full app and the iOS apps.
 */
val TripPalette = AlbumPalette(
	bg = Color(0xFF0B6A63), surface = Color(0xFF167A72), text = Color(0xFFFFFBEA), muted = Color(0xFFC8EFE6), dashed = Color(0xFF5FB8AE),
	accent = Color(0xFFFFD23F), accentInk = Color(0xFF5B4420), accentEdge = Color(0xFFC9980F), ticketEdge = Color(0xFF07504A),
	glass = Color(0x99074E48), soft = Color(0xFFE6F7F2), tile = Color(0xFF0E5E58), line = Color(0xFF2A8C83),
	pick = Color(0xFFFFD23F), pickEdge = Color(0xFFC9980F), pickInk = Color(0xFF5B4420),
	link = Color(0xFFFFD23F), ok = Stickers.mint.fill, okInk = Stickers.mint.ink,
	second = StickerColor(Color(0xFF9BDB6E), Color(0xFF5FA33B), Color(0xFF21430F)),
	card = StickerColor(Color(0xFFFBF4DA), Color(0xFFC9B98C), Color(0xFF6B5333)),
	rounded = true, edge = 40, fades = false, dotted = true,
)
val PlainPalette = AlbumPalette(AppColors.bg, Color(0xFF1C1C22), AppColors.text, AppColors.muted, Color(0xFF3A3A44), AppColors.pill, AppColors.pillInk, Color(0xFF9A9AA4), Color(0xFF0E0E12),
	AppColors.glass, Color(0xFFD1D1D6), Color(0xFF16161C), Color(0xFF2A2A32),
	AppColors.pill, Color(0xFF9A9AA4), AppColors.pillInk, AppColors.text, AppColors.pill, AppColors.pillInk)

/** Christmas: a pine-green night, Christmas red for the main button, gold for what's picked and for words to tap. */
val ChristmasPalette = AlbumPalette(
	bg = Color(0xFF0B1A12), surface = Color(0xFF1F2C24), text = Color(0xFFFFF8EC), muted = Color(0xFFB9C9B4), dashed = Color(0xFF3F4A40),
	accent = Color(0xFFD7263D), accentInk = Color(0xFFFFF8EC), accentEdge = Color(0xFFA01B2D), ticketEdge = Color(0xFF111F17),
	glass = Color(0x990B1A12), soft = Color(0xFFC8C6BB), tile = Color(0xFF17251C), line = Color(0xFF2C382F),
	pick = Color(0xFFF2C14E), pickEdge = Color(0xFFB8891F), pickInk = Color(0xFF2A1C00),
	link = Color(0xFFF2C14E), ok = Stickers.mint.fill, okInk = Stickers.mint.ink, accentText = Color(0xFFF2C14E),
	second = StickerColor(Color(0xFFC41E34), Color(0xFFA01B2D), Color(0xFFFFF8EC)), edge = 34,
)

/** A kind's palette from its few colors: the surfaces are the background lifted toward the text (as the full app's). */
private fun made(bg: Long, accent: Long, accentEdge: Long, accentInk: Long, text: Long, muted: Long, pick: StickerColor, second: StickerColor) : AlbumPalette {
	val b = Color(bg)
	val t = Color(text)
	fun lift(f: Float) = androidx.compose.ui.graphics.lerp(b, t, f)
	return AlbumPalette(
		bg = b, surface = lift(0.10f), text = t, muted = Color(muted), dashed = lift(0.25f),
		accent = Color(accent), accentInk = Color(accentInk), accentEdge = Color(accentEdge), ticketEdge = lift(0.03f),
		glass = b.copy(alpha = 0.6f), soft = lift(0.8f), tile = lift(0.06f), line = lift(0.16f),
		pick = pick.fill, pickEdge = pick.edge, pickInk = pick.ink, link = Color(accent), ok = Stickers.mint.fill, okInk = Stickers.mint.ink, second = second,
	)
}

/** An invitation: warm darks, champagne and gold leaf, a serif title, petals, a gold rule. */
val WeddingPalette = made(0xFF15110C, 0xFFD9B45A, 0xFFA2802F, 0xFF241A05, 0xFFF6EEDF, 0xFFC9B99B,
	StickerColor(Color(0xFFF3E3C3), Color(0xFFC9B38A), Color(0xFF2A2010)), StickerColor(Color(0xFFD9B45A), Color(0xFFA2802F), Color(0xFF241A05)))
	.copy(serif = true, titleFill = listOf(Color(0xFFFFF3D6), Color(0xFFE9C877), Color(0xFFC79A3E)), edge = 22)
/** Party: deep purple, hot pink, butter, confetti and balloons, bunting under the cover. */
val BirthdayPalette = made(0xFF170D22, 0xFFFF5FA2, 0xFFC2306F, 0xFF3A0A1E, 0xFFFFF4FB, 0xFFCDB3DA, Stickers.butter,
	StickerColor(Color(0xFF9CCBFF), Color(0xFF5F95D0), Color(0xFF0B1B33))).copy(edge = 32)
/** A day at the park: deep green, mint, sky-blue picks, hills with the sun behind them. */
val DayOutPalette = made(0xFF0B1712, 0xFF7EE0B0, 0xFF48A87C, 0xFF0A2A1A, 0xFFF1FBF5, 0xFFA6C7B6,
	StickerColor(Color(0xFF9CCBFF), Color(0xFF5F95D0), Color(0xFF0B1B33)), Stickers.butter).copy(edge = 70, fades = false)
/** Neon: near black, pink and cyan, a glowing title over a skyline. */
val NightOutPalette = made(0xFF07050E, 0xFFFF2E93, 0xFFB0105F, 0xFF2B0016, 0xFFFFF2FA, 0xFFB9A7C9,
	StickerColor(Color(0xFF3BF0FF), Color(0xFF0FA8B8), Color(0xFF00262B)), StickerColor(Color(0xFFFF2E93), Color(0xFFB0105F), Color(0xFFFFF2FA)))
	.copy(glow = Color(0xFFFF2E93), edge = 44, fades = false)

fun paletteOf(kind: AlbumKind) = when (kind) {
	AlbumKind.Trip -> TripPalette
	AlbumKind.Christmas -> ChristmasPalette
	AlbumKind.Wedding -> WeddingPalette
	AlbumKind.Birthday -> BirthdayPalette
	AlbumKind.DayOut -> DayOutPalette
	AlbumKind.NightOut -> NightOutPalette
	AlbumKind.Other -> PlainPalette
}

@Composable
fun AlbumScreen(albumId: String, onBack: () -> Unit, onPhoto: (String) -> Unit, onUploads: () -> Unit, onPeople: () -> Unit, onEdit: () -> Unit, onExpired: () -> Unit) {
	val albums by Repo.albums.collectAsState()
	val feeds by Repo.feeds.collectAsState()
	val covers by Repo.covers.collectAsState()
	val jobs by Uploads.jobs.collectAsState()
	val arrivals by Uploads.arrivals.collectAsState()
	val album = albums?.firstOrNull { it.id == albumId }
	val feed = feeds[albumId]
	var error by remember { mutableStateOf<String?>(null) }
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	// The owner's cover: the options sheet, and "tap the cover photo" mode on the grid.
	var coverSheet by remember { mutableStateOf(false) }
	var choosingCover by remember { mutableStateOf(false) }
	var coverBusy by remember { mutableStateOf(false) }
	// Choosing items to save to the gallery, all at once.
	var selecting by rememberSaveable { mutableStateOf(false) }
	var chosen by remember { mutableStateOf(emptySet<String>()) }
	// The picked items, while asking how they show in the gallery.
	var saving by remember { mutableStateOf<List<com.nelsul.albums.core.Media>?>(null) }
	androidx.activity.compose.BackHandler(enabled = selecting) { selecting = false; chosen = emptySet() }
	fun changeCover(call: suspend () -> com.nelsul.albums.core.Album) {
		coverBusy = true; error = null
		scope.launch {
			try { Repo.put(call()) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { coverBusy = false }
		}
	}
	val coverPicker = com.nelsul.albums.lite.feature.people.rememberCoverPicker { jpeg -> changeCover { com.nelsul.albums.core.Api.setCoverPhoto(albumId, jpeg) } }

	LaunchedEffect(albumId) {
		try { Repo.loadAlbum(albumId) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	// The whole album when it opens; when this phone's files arrive, only a light look.
	LaunchedEffect(albumId) {
		try { Repo.openFeed(albumId) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else if (feed == null) error = e.message }
	}
	// This phone's finished uploads that the album now shows ready: their rows can go.
	fun forgetArrived() = Repo.feeds.value[albumId]?.let { f -> Uploads.forgetArrived(f.filter { !it.isPending }.mapTo(HashSet()) { it.id }) }
	// Files that arrive while the album is open (the ones before are in the feed it loads when it opens).
	val arrivedBefore = remember(albumId) { arrivals }
	LaunchedEffect(albumId, arrivals) {
		if (arrivals > arrivedBefore) runCatching { Repo.refreshFeed(albumId, Uploads.jobs.value.filter { it.albumId == albumId }.mapNotNull { it.mediaId }) }
		forgetArrived()
	}

	val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(50)) { uris ->
		if (uris.isEmpty()) return@rememberLauncherForActivityResult
		scope.launch {
			val picked = withContext(Dispatchers.IO) { uris.map { MediaReader.read(ctx, it) } }
			Uploads.add(albumId, picked)
			onUploads()
		}
	}
	// Gallery access lets us send the original with its GPS (the picker's copies drop it); notifications show
	// the progress of long uploads. Either can be refused: the upload still works.
	val askThenPick = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
		pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
	}
	val addPhotos = {
		val perms = if (Build.VERSION.SDK_INT >= 33)
			arrayOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO, Manifest.permission.ACCESS_MEDIA_LOCATION, Manifest.permission.POST_NOTIFICATIONS)
		else arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.ACCESS_MEDIA_LOCATION)
		askThenPick.launch(perms)
	}

	if (album == null) {
		Box(Modifier.fillMaxSize().background(AppColors.bg), contentAlignment = Alignment.Center) {
			Text(error ?: "Carregando…", style = Type.label, color = AppColors.muted)
		}
		return
	}

	val p = paletteOf(album.albumKind)
	val start = Trips.parse(album.startsOn)
	val end = Trips.parse(album.endsOn ?: album.startsOn)
	val days = Trips.days(start, end)
	var selected by rememberSaveable(albumId) { mutableStateOf(Trips.today(start, end)) }
	val sentBytes by Uploads.sent.collectAsState()
	val inDay = { moment: String? -> selected == null || Trips.dayNumber(start, end, moment) == selected }
	val feedById = feed.orEmpty().associateBy { it.id }
	// This phone's own files on their way show from the local picture until the album has them sharp:
	// while uploading, and after, until the server's versions are ready.
	val mine = jobs.filter { j -> j.albumId == albumId && (j.state != UploadJob.State.Done || feedById[j.mediaId]?.isPending != false) }
		// Without a capture date: the day it was picked (it was left out of every day).
		.filter { inDay(it.takenAt ?: java.time.Instant.ofEpochMilli(it.createdAt).takeIf { _ -> it.createdAt > 0 }?.toString()) }
	val localIds = mine.mapNotNull { it.mediaId }.toSet()
	val items = feed.orEmpty().filter { inDay(it.moment) && it.id !in localIds }
	val sending = jobs.count { it.albumId == albumId && it.active }
	val failed = jobs.count { it.albumId == albumId && it.state == UploadJob.State.Failed }
	// Files on their way or being processed sharpen by themselves: look again every few seconds, lightly
	// (the first page and this phone's own files). Older items still processing (a big import) sharpen
	// the next time the album opens, not with a request every 4 s over mobile data.
	val ownPending = mine.mapNotNull { it.mediaId }
	val waiting = feed.orEmpty().take(100).any { it.isPending && it.processing != "failed" } || sending > 0 || ownPending.isNotEmpty()
	val own = ownPending.isNotEmpty() || sending > 0
	LaunchedEffect(albumId, waiting, own) {
		while (waiting) {
			// This phone's files every few seconds; other people's still processing a little less often.
			kotlinx.coroutines.delay(if (own) 4000 else 15000)
			runCatching { Repo.refreshFeed(albumId, Uploads.jobs.value.filter { it.albumId == albumId }.mapNotNull { it.mediaId }.filter { it in ownPending }, force = true) }
			forgetArrived()
		}
	}

	Box(Modifier.fillMaxSize().background(p.bg)) {
		LazyVerticalGrid(
			GridCells.Fixed(3),
			Modifier.fillMaxSize(),
			// Room for the bottom button, the upload pill and the navigation bar (3-button phones too).
			contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 150.dp),
			horizontalArrangement = Arrangement.spacedBy(6.dp),
			verticalArrangement = Arrangement.spacedBy(6.dp),
		) {
			item(span = { GridItemSpan(maxLineSpan) }) { Hero(album, com.nelsul.albums.core.coverOf(album, covers), p, onBack, onInvite = { share(ctx, album) }, onPeople = onPeople,
				onCover = if (album.isOwner) ({ coverSheet = true }) else null, onEdit = if (album.isOwner) onEdit else null, coverBusy = coverBusy) }
			if (days.size > 1) item(span = { GridItemSpan(maxLineSpan) }) {
				// A trip's printed paper behind its days.
				Box { if (p.dotted) PageDots(Modifier.matchParentSize().fullBleed(16.dp)); DayTickets(days.size, selected, p) { selected = it } }
			}
			item(span = { GridItemSpan(maxLineSpan) }) {
				Row(Modifier.padding(top = 8.dp, bottom = 2.dp), verticalAlignment = Alignment.CenterVertically) {
					val n = items.size + mine.size
					if (selecting) {
						Text(if (chosen.isEmpty()) "Escolha o que baixar" else "${chosen.size} ${if (chosen.size == 1) "escolhido" else "escolhidos"}",
							style = Type.heading.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.weight(1f))
						val all = items.filter { it.canSave }.map { it.id }.toSet()
						HeaderAction(if (all.isNotEmpty() && chosen.containsAll(all)) "Nenhuma" else "Todas", p) {
							chosen = if (chosen.containsAll(all)) chosen - all else chosen + all
						}
						HeaderAction("Cancelar", p) { selecting = false; chosen = emptySet() }
					} else {
						Text(selected?.let { "Dia $it" } ?: "Todas as fotos", style = Type.heading.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.weight(1f))
						Text(if (feed == null) "" else "$n ${if (n == 1) "item" else "itens"}", style = Type.small, color = p.muted)
						if (items.any { it.canSave }) HeaderAction("Selecionar", p) { selecting = true }
					}
				}
			}
			if (!selecting) {
				item { AddTile(p, addPhotos) }
				items(mine, key = { "local-" + it.id }) { j -> LocalTile(j, sentBytes[j.id], p, onClick = onUploads) }
			}
			items(items, key = { it.id }) { m ->
				Tile(m, p, chosen = choosingCover && m.id == album.coverMediaId, picked = if (selecting) m.id in chosen else null, onClick = {
					when {
						selecting -> if (m.canSave) chosen = if (m.id in chosen) chosen - m.id else chosen + m.id
						choosingCover -> { choosingCover = false; changeCover { com.nelsul.albums.core.Api.setCover(albumId, m.id) } }
						else -> onPhoto(m.id)
					}
				})
			}
			if (feed != null && items.isEmpty() && mine.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }) {
				Text(if (selected != null) "Nenhuma foto deste dia ainda." else "Nenhuma foto ainda. Toque em Foto para enviar as suas.",
					style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.padding(8.dp))
			}
		}

		// Behind the status bar, a soft shade: what scrolls under it never mixes with the clock.
		Box(Modifier.fillMaxWidth().windowInsetsTopHeight(WindowInsets.statusBars).background(Brush.verticalGradient(listOf(p.bg.copy(alpha = 0.85f), p.bg.copy(alpha = 0.4f)))))

		if (choosingCover) Glass(Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(12.dp).fillMaxWidth(), RoundedCornerShape(22.dp), color = Color(0xF00E141E)) {
			Row(Modifier.padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Text("Toque na foto que vai ser a capa", style = Type.label, color = p.text, modifier = Modifier.weight(1f))
				Text("Cancelar", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.link,
					modifier = Modifier.clip(CircleShape).clickable(role = Role.Button) { choosingCover = false }.padding(horizontal = 14.dp, vertical = 13.dp))
			}
		}

		if (!choosingCover) Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
			error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.padding(bottom = 8.dp)) }
			if (!selecting && (sending > 0 || failed > 0)) {
				Glass(Modifier.padding(bottom = 10.dp).heightIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onUploads), CircleShape, color = p.glass) {
					Text(
						if (failed > 0) "$failed com erro · ver envios" else "Enviando $sending ${if (sending == 1) "arquivo" else "arquivos"}…",
						style = Type.label, color = if (failed > 0) Color(0xFFFFB38A) else p.text,
						modifier = Modifier.align(Alignment.Center).padding(horizontal = 14.dp),
					)
				}
			}
			if (selecting) TactileButton(
				if (chosen.isEmpty()) "Toque nas fotos" else "Baixar ${chosen.size} ${if (chosen.size == 1) "item" else "itens"}",
				{
					if (chosen.isNotEmpty()) saving = items.filter { it.id in chosen }
				},
				Modifier.fillMaxWidth(), fill = p.pick, edge = p.pickEdge, ink = p.pickInk, icon = Icons.download, enabled = chosen.isNotEmpty(),
			)
			// Room for the round add button, so a pill above never sits under it.
			else Spacer(Modifier.height(56.dp))
		}

		// Adding photos: a round key in the corner, out of the way of the grid.
		if (!choosingCover && !selecting) TactileCircle(
			Icons.plus, selected?.let { "Adicionar fotos ao dia $it" } ?: "Adicionar fotos", addPhotos,
			Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(16.dp), fill = p.accent, edge = p.accentEdge, ink = p.accentInk,
		)

		if (coverSheet) CoverSheet(album, p, onClose = { coverSheet = false },
			fromAlbum = { coverSheet = false; choosingCover = true },
			ownPhoto = { coverSheet = false; coverPicker.pick() },
			automatic = { coverSheet = false; changeCover { com.nelsul.albums.core.Api.clearCover(albumId) } })
		com.nelsul.albums.lite.feature.people.AvatarCropHost(coverPicker)
	}
	saving?.let { picked -> SaveChoice(picked, onDismiss = { saving = null }) { selecting = false; chosen = emptySet() } }
}

/** A small word-button in the grid's header, 44 dp tall to tap. */
@Composable
private fun HeaderAction(text: String, p: AlbumPalette, onClick: () -> Unit) {
	Text(text, style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.link,
		modifier = Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 10.dp, vertical = 13.dp))
}

/** The owner's cover choices, in the album's colors. */
@Composable
private fun CoverSheet(a: Album, p: AlbumPalette, onClose: () -> Unit, fromAlbum: () -> Unit, ownPhoto: () -> Unit, automatic: () -> Unit) {
	androidx.activity.compose.BackHandler(onBack = onClose)
	Box(Modifier.fillMaxSize().background(Color(0x990B0B0F)).clickable(onClick = onClose)) {
		Column(
			Modifier.align(Alignment.BottomCenter).fillMaxWidth().clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)).background(p.surface)
				.clickable(enabled = false) {}.navigationBarsPadding().padding(16.dp),
			verticalArrangement = Arrangement.spacedBy(10.dp),
		) {
			Text("Capa do álbum", style = Type.heading.copy(fontWeight = FontWeight.ExtraBold), color = p.text)
			Text("Todo mundo do álbum vê a capa.", style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted)
			SheetRow(Icons.image, "Escolher uma foto do álbum", p, fromAlbum)
			SheetRow(Icons.camera, "Enviar outra foto", p, ownPhoto)
			if (a.coverUrl.isNotEmpty()) SheetRow(Icons.retry, "Automática (a foto mais nova)", p, automatic)
		}
	}
}

@Composable
private fun SheetRow(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String, p: AlbumPalette, onClick: () -> Unit) {
	Row(
		Modifier.fillMaxWidth().height(52.dp).clip(RoundedCornerShape(16.dp)).background(p.bg).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 16.dp),
		verticalAlignment = Alignment.CenterVertically,
	) {
		Icon(icon, null, Modifier.size(20.dp), tint = p.link)
		Text(text, style = Type.label.copy(fontWeight = FontWeight.ExtraBold, fontSize = 14.sp), color = p.text, modifier = Modifier.padding(start = 12.dp))
	}
}

@Composable
private fun Hero(a: Album, cover: String?, p: AlbumPalette, onBack: () -> Unit, onInvite: () -> Unit, onPeople: () -> Unit, onCover: (() -> Unit)?, onEdit: (() -> Unit)?, coverBusy: Boolean) {
	val start = Trips.parse(a.startsOn)
	val end = Trips.parse(a.endsOn)
	Box(Modifier.fillMaxWidth()) {
		Box(Modifier.fullBleed(16.dp).height(250.dp).clipToBounds()) {
			Cover(a.albumKind, cover, Modifier.fillMaxSize())
			CoverDecor(a.albumKind, Modifier.fillMaxSize())
			// Into the page's color, or (under a silhouette) only darker, so the silhouette shows.
			Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.3f to Color.Transparent, 0.75f to (if (p.fades) p.bg.copy(alpha = 0.8f) else Color.Black.copy(alpha = 0.35f)),
				1f to (if (p.fades) p.bg else Color.Black.copy(alpha = 0.55f)))))
			CoverEdge(a.albumKind, p, Modifier.align(Alignment.BottomCenter))
		}
		Row(Modifier.fillMaxWidth().statusBarsPadding().padding(top = 6.dp)) {
			Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Voltar", onClick = onBack), CircleShape, color = p.glass) {
				Icon(Icons.back, "Voltar", Modifier.align(Alignment.Center).size(22.dp), tint = p.text)
			}
			Spacer(Modifier.weight(1f))
			// The owner edits the name, kind, dates and place.
			if (onEdit != null) {
				Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Editar álbum", onClick = onEdit), CircleShape, color = p.glass) {
					Icon(Icons.edit, "Editar álbum", Modifier.align(Alignment.Center).size(19.dp), tint = p.text)
				}
				Spacer(Modifier.size(8.dp))
			}
			// The owner changes the cover.
			if (onCover != null) {
				Glass(Modifier.size(44.dp).clip(CircleShape).clickable(enabled = !coverBusy, role = Role.Button, onClickLabel = "Mudar a capa", onClick = onCover), CircleShape, color = p.glass) {
					if (coverBusy) CircularProgressIndicator(Modifier.align(Alignment.Center).size(18.dp), color = p.text, strokeWidth = 2.dp)
					else Icon(Icons.image, "Mudar a capa", Modifier.align(Alignment.Center).size(20.dp), tint = p.text)
				}
				Spacer(Modifier.size(8.dp))
			}
			Glass(Modifier.height(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Convidar pessoas", onClick = onInvite), CircleShape, color = p.glass) {
				Row(Modifier.align(Alignment.Center).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
					Icon(Icons.invite, null, Modifier.size(18.dp), tint = p.text)
					Text("Convidar", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.padding(start = 6.dp))
				}
			}
		}
		// Right above the cover's themed edge (the sun over the hills only reaches its low part).
		Column(Modifier.padding(top = (140 - (minOf(p.edge, 44) - 6).coerceAtLeast(0)).dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
			Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
				Trips.range(start, end).takeIf { it.isNotEmpty() }?.let { KindTag(it, a.albumKind, p) }
				// Who's in: a tap opens the list (44 dp tall to tap, the tag stays small).
				Box(Modifier.heightIn(min = 44.dp).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClickLabel = "Ver pessoas", onClick = onPeople), contentAlignment = Alignment.Center) {
					KindTag("${a.memberCount} ${if (a.memberCount == 1) "pessoa" else "pessoas"} ›", a.albumKind, p, people = true)
				}
			}
			val glow = p.glow
			val fill = p.titleFill
			Text(a.title, style = p.display(34).let { s ->
				when {
					glow != null -> s.copy(shadow = androidx.compose.ui.graphics.Shadow(glow, Offset.Zero, 30f))
					// Over a photo that isn't faded into the page, the words need their own shade.
					!p.fades -> s.copy(shadow = androidx.compose.ui.graphics.Shadow(Color.Black.copy(alpha = 0.45f), Offset(0f, 4f), 12f))
					else -> s
				}.let { if (fill != null) it.copy(brush = Brush.verticalGradient(fill)) else it }
			}, color = p.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
			if (a.place.isNotEmpty()) Text(a.place, style = Type.label.copy(fontWeight = FontWeight.Normal), color = p.soft)
		}
	}
}

/** The days of the trip as boarding passes: "Tudo", then DIA 1, DIA 2… */
@Composable
private fun DayTickets(count: Int, selected: Int?, p: AlbumPalette, onPick: (Int?) -> Unit) {
	// The chosen day (today, when the trip is on) is in sight, with the one before it showing.
	val state = rememberLazyListState()
	LaunchedEffect(selected) { state.animateScrollToItem(((selected ?: 0) - 1).coerceAtLeast(0)) }
	// Edge to edge, like the home filters: the row runs under the grid's side padding.
	LazyRow(Modifier.fullBleed(16.dp).padding(top = 14.dp), state, horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 4.dp)) {
		item { Ticket("TUDO", "", selected == null, p) { onPick(null) } }
		items((1..count).toList()) { n -> Ticket("DIA", "$n", selected == n, p) { onPick(n) } }
	}
}

@Composable
private fun Ticket(top: String, big: String, on: Boolean, p: AlbumPalette, onClick: () -> Unit) {
	// A trip's cards are cream paper with brown ink; the picked one leans, like a note pinned on a board.
	val card = p.card
	val fill = if (on) p.pick else card?.fill ?: p.surface
	val edge = if (on) p.pickEdge else card?.edge ?: p.ticketEdge
	val ink = if (on) p.pickInk else card?.ink ?: p.text
	val shape = RoundedCornerShape(16.dp)
	Box(Modifier.width(if (big.isEmpty()) 64.dp else 58.dp).height(62.dp).graphicsLayer { rotationZ = if (on && card != null) -3f else 0f }) {
		Box(Modifier.fillMaxWidth().height(58.dp).offset(y = 4.dp).clip(shape).background(edge))
		Box(
			Modifier.fillMaxWidth().height(58.dp).clip(shape).background(fill)
				// the notches of a boarding pass
				.drawBehind {
					drawCircle(p.bg, 5.dp.toPx(), Offset(0f, size.height / 2))
					drawCircle(p.bg, 5.dp.toPx(), Offset(size.width, size.height / 2))
				}
				.clickable(role = Role.Tab, onClick = onClick),
			contentAlignment = Alignment.Center,
		) {
			Column(horizontalAlignment = Alignment.CenterHorizontally) {
				Text(top, style = p.label(10f).copy(letterSpacing = 0.8.sp), color = ink.copy(alpha = 0.75f))
				if (big.isNotEmpty()) Text(big, style = (if (p.rounded) p.display(20) else Type.title).copy(fontSize = 20.sp, lineHeight = 22.sp), color = ink)
			}
		}
	}
}

/** Cotinha's dashed "Foto" square: the first tile of the grid. */
@Composable
private fun AddTile(p: AlbumPalette, onClick: () -> Unit) {
	Box(
		Modifier.aspectRatio(1f).clip(RoundedCornerShape(16.dp))
			.drawBehind {
				drawRoundRect(p.dashed, style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8.dp.toPx(), 6.dp.toPx()))),
					cornerRadius = androidx.compose.ui.geometry.CornerRadius(16.dp.toPx()))
			}
			.clickable(role = Role.Button, onClickLabel = "Adicionar fotos", onClick = onClick),
		contentAlignment = Alignment.Center,
	) {
		Column(horizontalAlignment = Alignment.CenterHorizontally) {
			Icon(Icons.camera, null, Modifier.size(22.dp), tint = p.link)
			Text("Foto", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.link)
		}
	}
}

@Composable
private fun Tile(m: Media, p: AlbumPalette, chosen: Boolean = false, picked: Boolean? = null, onClick: () -> Unit) {
	Box(Modifier.aspectRatio(1f).clip(RoundedCornerShape(16.dp)).background(p.tile)
		.then(if (chosen || picked == true) Modifier.border(3.dp, p.pick, RoundedCornerShape(16.dp)) else Modifier)
		.graphicsLayer { alpha = if (picked != null && !m.canSave) 0.4f else 1f }
		.clickable(role = if (picked != null) Role.Checkbox else Role.Image, onClickLabel = if (picked != null) (if (picked) "Desmarcar" else "Escolher") else "Abrir", onClick = onClick)) {
		if (m.isVideo) Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(Color(0xFF26445C), Color(0xFF14202C)))))
		ProgressiveImage(m, full = false, Modifier.fillMaxSize())
		if (m.isVideo) Row(
			Modifier.align(Alignment.BottomEnd).padding(5.dp).clip(RoundedCornerShape(8.dp)).background(Color(0x8C000000)).padding(horizontal = 5.dp, vertical = 2.dp),
			verticalAlignment = Alignment.CenterVertically,
		) {
			Icon(Icons.play, "Vídeo", Modifier.size(10.dp), tint = Color.White)
			m.durationS?.let { Text(duration(it), style = Type.small.copy(fontSize = 11.sp), color = Color.White, modifier = Modifier.padding(start = 3.dp)) }
		}
		// Likes and comments, small, so the photo stays the star.
		if (m.likeCount > 0 || m.commentCount > 0) Row(
			Modifier.align(Alignment.BottomStart).padding(5.dp).clip(RoundedCornerShape(8.dp)).background(Color(0x8C000000)).padding(horizontal = 5.dp, vertical = 2.dp),
			verticalAlignment = Alignment.CenterVertically,
		) {
			if (m.likeCount > 0) {
				Icon(if (m.liked) Icons.heartFilled else Icons.heart, "Curtidas", Modifier.size(11.dp), tint = if (m.liked) Color(0xFFFF5C7A) else Color.White)
				Text("${m.likeCount}", style = Type.small.copy(fontSize = 11.sp), color = Color.White, modifier = Modifier.padding(start = 2.dp))
			}
			if (m.commentCount > 0) {
				Icon(Icons.comment, "Comentários", Modifier.padding(start = if (m.likeCount > 0) 5.dp else 0.dp).size(11.dp), tint = Color.White)
				Text("${m.commentCount}", style = Type.small.copy(fontSize = 11.sp), color = Color.White, modifier = Modifier.padding(start = 2.dp))
			}
		}
		// Choosing: a ring that fills with a check.
		if (picked != null && m.canSave) Box(
			Modifier.align(Alignment.TopEnd).padding(6.dp).size(24.dp).clip(CircleShape)
				.background(if (picked) p.pick else Color(0x59000000)).border(2.dp, Color.White, CircleShape),
			contentAlignment = Alignment.Center,
		) { if (picked) Icon(Icons.check, null, Modifier.size(15.dp), tint = p.pickInk) }
	}
}

/** A file still on this phone, on its way: the local picture, dimmed, with the progress around it. */
@Composable
private fun LocalTile(job: UploadJob, sent: Long?, p: AlbumPalette, onClick: () -> Unit) {
	val failed = job.state == UploadJob.State.Failed
	val progress = when (job.state) {
		UploadJob.State.Done, UploadJob.State.Finishing -> 1f
		else -> ((sent ?: (job.etags.size * job.partSize)).toFloat() / job.size.coerceAtLeast(1)).coerceIn(0f, 1f)
	}
	Box(Modifier.aspectRatio(1f).clip(RoundedCornerShape(16.dp)).background(p.tile).clickable(role = Role.Button, onClickLabel = "Ver envio", onClick = onClick)) {
		val ctx = LocalContext.current
		val thumb by androidx.compose.runtime.produceState<androidx.compose.ui.graphics.ImageBitmap?>(null, job.sourceUri) {
			value = withContext(Dispatchers.IO) { LocalThumbs.load(ctx, android.net.Uri.parse(job.sourceUri), job.isVideo, 240) }?.asImageBitmap()
		}
		thumb?.let { androidx.compose.foundation.Image(it, null, Modifier.fillMaxSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop) }
		// A video this phone can't decode a frame of (some HDR HEVC): a stand-in until the server's poster.
		if (thumb == null && job.isVideo) {
			Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(Color(0xFF26445C), Color(0xFF14202C)))))
			Icon(Icons.play, "Vídeo", Modifier.align(Alignment.TopEnd).padding(8.dp).size(14.dp), tint = Color.White)
		}
		Box(Modifier.fillMaxSize().background(Color(0x66000000)))
		if (failed) Icon(Icons.retry, "Falhou", Modifier.align(Alignment.Center).size(26.dp), tint = Color(0xFFFFB38A))
		else CircularProgressIndicator(
			progress = { progress }, modifier = Modifier.align(Alignment.Center).size(30.dp),
			color = Color.White, trackColor = Color(0x40FFFFFF), strokeWidth = 3.dp,
		)
	}
}

private fun duration(seconds: Double): String {
	val s = seconds.toInt()
	return "%d:%02d".format(s / 60, s % 60)
}

/** Lets the cover run under the grid's side padding, edge to edge. */
private fun Modifier.fullBleed(side: androidx.compose.ui.unit.Dp) = layout { measurable, constraints ->
	val extra = (side * 2).roundToPx()
	val w = constraints.maxWidth + extra
	val placeable = measurable.measure(constraints.copy(minWidth = w, maxWidth = w))
	layout(constraints.maxWidth, placeable.height) { placeable.place(-extra / 2, 0) }
}

private fun share(ctx: android.content.Context, a: Album) {
	val text = "Entra no álbum “${a.title}” no Albums! Abra o app, toque em Entrar com código e use: ${a.inviteCode}"
	ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Convidar para ${a.title}"))
}

