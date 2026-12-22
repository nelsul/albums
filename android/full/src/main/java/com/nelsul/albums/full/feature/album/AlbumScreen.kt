package com.nelsul.albums.full.feature.album

import android.Manifest
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.coverOf
import com.nelsul.albums.core.upload.MediaReader
import com.nelsul.albums.core.upload.UploadJob
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.full.feature.map.PhotoMap
import com.nelsul.albums.full.feature.roteiro.RoteiroTab
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.TactileButton
import com.nelsul.albums.full.ui.TactileCircle
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.paletteOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.min

/** What a trip album shows: its photos, its Roteiro, or its photos on the map. */
enum class AlbumTab(val label: String) { Photos("Fotos"), Roteiro("Roteiro"), Map("Mapa") }

/**
 * An album in its kind's look: the cover with parallax, its dates and people as stickers, a trip's days as
 * tickets (today in the pick color), and the photos at the pinch level (1, 3, 5, 7 or 9 per row). A photo opens by
 * growing out of its tile. Trips also have the Roteiro and the map, in a glass bar at the bottom.
 */
@Composable
fun AlbumScreen(
	albumId: String,
	onBack: () -> Unit,
	onPhoto: (String, LocalDate?) -> Unit,
	onUploads: () -> Unit,
	onPeople: () -> Unit,
	onEdit: () -> Unit,
	onExpired: () -> Unit,
	pickNow: Boolean = false,
) {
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
	var choosingCover by remember { mutableStateOf(false) }
	var mapFocus by rememberSaveable { mutableStateOf<String?>(null) }
	var refreshing by remember { mutableStateOf(false) }
	var menu by remember { mutableStateOf(false) }
	var selection by remember { mutableStateOf<Set<String>?>(null) }
	/** Where a sideways drag began, and what was picked before it (it adds to that, or takes from it). */
	var dragBase by remember { mutableStateOf<Pair<Set<String>, Boolean>?>(null) }
	var tab by rememberSaveable { mutableStateOf(AlbumTab.Photos) }
	var erasing by remember { mutableStateOf(false) }
	// Maps turned off (Perfil › Desempenho): no Mapa tab, no "Ver no mapa", and the Roteiro is the day's list.
	val maps = com.nelsul.albums.full.Tuning.maps
	var levelShown by remember { mutableStateOf(GalleryLevel.saved(ctx)) }
	val zoom = rememberZoomState { levelShown = it }
	var deleting by remember { mutableStateOf<com.nelsul.albums.core.Media?>(null) }
	// The items to save, while asking how they show in the gallery (as new, or on their own day).
	var saving by remember { mutableStateOf<List<com.nelsul.albums.core.Media>?>(null) }
	val me by Repo.me.collectAsState()
	BackHandler(enabled = selection != null || choosingCover || tab == AlbumTab.Map) {
		when {
			selection != null || choosingCover -> { selection = null; choosingCover = false }
			else -> tab = AlbumTab.Photos
		}
	}

	fun changeCover(call: suspend () -> Album) {
		error = null
		scope.launch { try { Repo.put(call()) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } }
	}
	val coverPicker = com.nelsul.albums.full.feature.people.rememberCoverPicker { jpeg -> changeCover { Api.setCoverPhoto(albumId, jpeg) } }

	/** Loads, and with nothing to show for lack of a connection, tries again until it's back. */
	suspend fun load(quiet: Boolean, shows: () -> Boolean, call: suspend () -> Unit) {
		while (true) {
			try {
				call()
				return
			} catch (e: ApiError) {
				if (e.isUnauthorized) return onExpired()
				if (!shows() || !quiet) error = e.message
				if (shows() || e.status in 1..499) return
			}
			kotlinx.coroutines.delay(5000)
			// (What failed is on its way again; if it fails once more, it says so again.)
			error = null
		}
	}
	LaunchedEffect(albumId) { load(quiet = false, { Repo.albums.value?.any { it.id == albumId } == true }) { Repo.loadAlbum(albumId) } }
	// (With the list kept on this phone on screen, a lost connection needs no words in its place.)
	LaunchedEffect(albumId) { load(quiet = true, { Repo.feeds.value[albumId] != null }) { Repo.openFeed(albumId) } }
	// This phone's finished uploads that the album now shows ready: their rows can go.
	fun forgetArrived() = Repo.feeds.value[albumId]?.let { f -> Uploads.forgetArrived(f.filter { !it.isPending }.mapTo(HashSet()) { it.id }) }
	// Files that arrive while the album is open (the ones before are in the feed it loads when it opens).
	val arrivedBefore = remember(albumId) { arrivals }
	LaunchedEffect(albumId, arrivals) {
		if (arrivals > arrivedBefore) runCatching { Repo.refreshFeed(albumId, Uploads.jobs.value.filter { it.albumId == albumId }.mapNotNull { it.mediaId }) }
		forgetArrived()
	}

	val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(100)) { uris ->
		if (uris.isEmpty()) return@rememberLauncherForActivityResult
		scope.launch {
			val picked = withContext(Dispatchers.IO) { uris.map { MediaReader.read(ctx, it) } }
			Uploads.add(albumId, picked)
		}
	}
	// Gallery access sends the original with its GPS; notifications show the upload's progress. Either can be refused.
	val askThenPick = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
		pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
	}
	val addPhotos = {
		// Notifications are asked on the home screen, with what they're for; not here, without a word.
		askThenPick.launch(
			if (android.os.Build.VERSION.SDK_INT >= 33) arrayOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO, Manifest.permission.ACCESS_MEDIA_LOCATION)
			// Before Android 13 the gallery is one permission.
			else arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE, Manifest.permission.ACCESS_MEDIA_LOCATION))
	}
	// "Enviar fotos" (a shortcut, or the widget) opens the picker right away.
	LaunchedEffect(pickNow) { if (pickNow) addPhotos() }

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
	val isTrip = album.albumKind == AlbumKind.Trip && days.isNotEmpty()
	var day by rememberSaveable(albumId) { mutableStateOf(start?.let { s -> Trips.today(s, end)?.let { n -> s.plusDays(n - 1L) } }) }
	// Only a trip is seen one day at a time: the other kinds have no tickets to leave a day by.
	LaunchedEffect(isTrip) { if (!isTrip) day = null }
	/** The day was picked for the person (today), not by them: an empty today gives way to every day. */
	var dayAuto by rememberSaveable(albumId) { mutableStateOf(true) }
	val all = feed.orEmpty()
	val grouped = remember(all, start, end) { byDay(all, start, end) }
	LaunchedEffect(feed != null, grouped) {
		if (dayAuto && feed != null && day != null && grouped[day].isNullOrEmpty()) day = null
	}
	val shown = if (day == null) all else grouped[day].orEmpty()
	val feedById = remember(all) { all.associateBy { it.id } }
	// This phone's own files on their way show from the local picture until the album has them sharp.
	val allMine = jobs.filter { j -> j.albumId == albumId && (j.state != UploadJob.State.Done || feedById[j.mediaId]?.isPending != false) }
	// "Tudo" counts what the grid shows: the album's photos and this phone's on their way, each once.
	val total = allMine.size + allMine.mapNotNullTo(HashSet()) { it.mediaId }.let { ids -> all.count { it.id !in ids } }
	val mine = allMine
		// Without a capture date: the day it was picked (it was left out of every day).
		.filter { day == null || localDay(it.takenAt ?: java.time.Instant.ofEpochMilli(it.createdAt).takeIf { _ -> it.createdAt > 0 }?.toString()) == day }
	val localIds = mine.mapNotNull { it.mediaId }.toSet()
	val items = shown.filter { it.id !in localIds }
	val sending = jobs.count { it.albumId == albumId && it.active }
	val failed = jobs.count { it.albumId == albumId && it.state == UploadJob.State.Failed }
	val waiting = all.take(100).any { it.isPending && it.processing != "failed" } || sending > 0 || localIds.isNotEmpty()
	// Photos still on their way or being optimized sharpen by themselves: this phone's every few seconds,
	// other people's a little less often.
	val own = localIds.isNotEmpty() || sending > 0
	LaunchedEffect(albumId, waiting, own) {
		while (waiting) {
			kotlinx.coroutines.delay(if (own) 4000 else 15000)
			runCatching { Repo.refreshFeed(albumId, localIds, force = true) }
			forgetArrived()
		}
	}

	val screenPx = LocalWindowInfo.current.containerSize.width
	val standInPx = tilePixels(3, screenPx)
	val bottomPad = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 120.dp
	val emptyHere = feed != null && items.isEmpty() && mine.isEmpty()
	// A shorter cover on a short phone, so the photos (and the size button) start above the bottom bar.
	val heroHeight = if (androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp < 700) 340.dp else 400.dp
	val batch = remember(jobs) { Uploads.batch(albumId, jobs) }
	val latestMenu by rememberUpdatedState<(com.nelsul.albums.core.Media) -> List<TileAction>>({ m -> buildList {
		if (m.canSave) add(TileAction("Salvar na galeria", Icons.download) { saving = listOf(m) })
		if (maps && m.lat != null && m.lng != null) add(TileAction("Ver no mapa", Icons.map) { mapFocus = m.id; tab = AlbumTab.Map })
		add(TileAction("Selecionar", Icons.check) { tab = AlbumTab.Photos; selection = if (m.canSave) setOf(m.id) else emptySet() })
		if (album.isOwner || m.uploader.id == me?.id) add(TileAction("Apagar", Icons.trash, destructive = true) { deleting = m })
	} })
	val tileMenu = remember { TileMenu { m -> latestMenu(m) } }
	zoom.hasPhotos = items.isNotEmpty() || mine.isNotEmpty()
	WarmFullWidth(zoom) { key -> feedById[key] }
	// Another day: only what it shows stays picked ("Salvar 250" with nothing ticked otherwise).
	LaunchedEffect(day, items.size) {
		val sel = selection ?: return@LaunchedEffect
		val shownIds = items.mapTo(HashSet()) { it.id }
		if (sel.any { it !in shownIds }) { selection = sel.filterTo(HashSet()) { it in shownIds }; dragBase = null }
	}

	Box(Modifier.fillMaxSize().background(p.bg)) {
		when (tab) {
			AlbumTab.Photos -> androidx.compose.material3.pulltorefresh.PullToRefreshBox(
				refreshing, { refreshing = true; scope.launch { runCatching { Repo.loadAlbum(albumId); Repo.refreshFeed(albumId, force = true) }; refreshing = false } },
				Modifier.fillMaxSize(),
			) {
				ZoomGrid(
					zoom, Modifier.fillMaxSize(),
					contentPadding = PaddingValues(bottom = bottomPad),
					selecting = selection != null,
					onDragEnd = { dragBase = null },
				background = p.bg,
					// The same three pieces as the grid's first items, for the copy that stands still while
					// the photos change level.
					header = { slot ->
						// (With the grid's own gap between its items, so each piece is where the grid has it.)
						Column(verticalArrangement = Arrangement.spacedBy(gapOf(slot.columns))) {
							Box { Hero(album, coverOf(album, covers), p, slot.grid, onPeople, height = if (emptyHere) 260.dp else heroHeight, live = slot.live) }
							if (isTrip) Box { if (p.dotted) com.nelsul.albums.full.ui.PageDots(Modifier.matchParentSize()); DayTickets(days, day, total, grouped, p) { dayAuto = false; day = it } }
							Box { if (p.dotted) com.nelsul.albums.full.ui.PageDots(Modifier.matchParentSize()); SectionHeader(day, items.size + mine.size, feed != null, selection, p, levelShown) { zoom.move(it) } }
						}
					},
					onDragSelect = { a, b ->
						val i = items.indexOfFirst { it.id == a }
						val j = items.indexOfFirst { it.id == b }
						if (i >= 0 && j >= 0) {
							val base = dragBase ?: ((selection ?: emptySet()) to (items[i].id !in (selection ?: emptySet()))).also { dragBase = it }
							val range = items.subList(min(i, j), max(i, j) + 1).filter { it.canSave }.mapTo(HashSet()) { it.id }
							// Starting on a picked tile unpicks; on an empty one, picks.
							selection = if (base.second) base.first + range else base.first - range
						}
					},
				) { slot ->
					item(span = { GridItemSpan(maxLineSpan) }, key = "hero", contentType = "hero") {
						// The cover, the days and the title stand still while the photos change level (`still`).
						Box(slot.still()) { Hero(album, coverOf(album, covers), p, slot.grid, onPeople, height = if (emptyHere) 260.dp else heroHeight, live = slot.live) }
					}
					if (isTrip) item(span = { GridItemSpan(maxLineSpan) }, key = "days", contentType = "days") {
						// A trip's printed paper behind its days and title.
						Box(slot.still()) { if (p.dotted) com.nelsul.albums.full.ui.PageDots(Modifier.matchParentSize()); DayTickets(days, day, total, grouped, p) { dayAuto = false; day = it } }
					}
					item(span = { GridItemSpan(maxLineSpan) }, key = "head", contentType = "head") {
						Box(slot.still()) { if (p.dotted) com.nelsul.albums.full.ui.PageDots(Modifier.matchParentSize()); SectionHeader(day, items.size + mine.size, feed != null, selection, p, levelShown) { zoom.move(it) } }
					}
					error?.let { e -> item(span = { GridItemSpan(maxLineSpan) }, key = "error") { Text(e, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) } }
					if (selection == null) items(mine, key = { "local-" + it.id }, contentType = { "local" }) { j -> LocalTile(j, p, onClick = onUploads) }
					items(items, key = { it.id }, contentType = { "tile" }) { m ->
						Tile(m, p, slot.columns, slot.tilePx, chosen = choosingCover && m.id == album.coverMediaId, picked = selection?.let { m.id in it },
							live = slot.live, standIn = m.gridUrl.takeIf { it.isNotEmpty() }?.let { com.nelsul.albums.core.mediaKey(it) + "@" + standInPx },
							tileMenu = if (selection == null && !choosingCover) tileMenu else null, onClick = {
							val sel = selection
							when {
								sel != null -> if (m.canSave) selection = if (m.id in sel) sel - m.id else sel + m.id
								choosingCover -> { choosingCover = false; changeCover { Api.setCover(albumId, m.id) } }
								else -> onPhoto(m.id, day)
							}
						})
					}
					if (emptyHere) item(span = { GridItemSpan(maxLineSpan) }, key = "empty") {
						Text(if (day != null) "Nenhuma foto neste dia." else "Nenhuma foto ainda. Toque em + para enviar as suas.",
							style = Type.body, color = p.muted, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(horizontal = 40.dp, vertical = 24.dp))
					}
				}
			}
			AlbumTab.Roteiro -> RoteiroTab(album, p, day, onDay = { day = it }, onPhoto = { onPhoto(it, null) }, onExpired = onExpired)
			AlbumTab.Map -> PhotoMap(feed, p, onPhoto = { onPhoto(it, null) }, focus = mapFocus)
		}

		// Behind the status bar, a soft shade: what scrolls under it never mixes with the clock.
		Box(Modifier.fillMaxWidth().windowInsetsTopHeight(WindowInsets.statusBars).background(Brush.verticalGradient(listOf(p.bg.copy(alpha = 0.7f), Color.Transparent))))

		// Back and the album's menu, glass over the cover (not while selecting: the selection has its own way out).
		if (selection == null) Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 16.dp, vertical = 6.dp)) {
			Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Voltar", onClick = onBack), CircleShape, color = p.glass) {
				Icon(Icons.back, "Voltar", Modifier.align(Alignment.Center).size(22.dp), tint = p.text)
			}
			Box(Modifier.weight(1f))
			Box {
				Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Mais opções") { menu = true }, CircleShape, color = p.glass) {
					Icon(Icons.more, "Mais opções", Modifier.align(Alignment.Center).size(22.dp), tint = p.text)
				}
				AlbumMenu(menu, album, p, onClose = { menu = false },
					select = { tab = AlbumTab.Photos; selection = emptySet() },
					map = { mapFocus = null; tab = AlbumTab.Map },
					uploads = onUploads, people = onPeople, invite = { share(ctx, album) }, edit = onEdit,
					coverFromAlbum = { tab = AlbumTab.Photos; choosingCover = true },
					coverPhoto = { coverPicker.pick() },
					coverAuto = { changeCover { Api.clearCover(albumId) } },
					erase = { erasing = true })
			}
		}

		if (choosingCover) Glass(Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(top = 60.dp, start = 16.dp, end = 16.dp).fillMaxWidth(), RoundedCornerShape(22.dp), color = p.surface) {
			Row(Modifier.padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Text("Toque na foto que vai ser a capa", style = Type.label, color = p.text, modifier = Modifier.weight(1f))
				Text("Cancelar", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.link,
					modifier = Modifier.clip(CircleShape).clickable(role = Role.Button) { choosingCover = false }.padding(horizontal = 14.dp, vertical = 13.dp))
			}
		}

		Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(16.dp).fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
			val b = batch
			if (selection == null && b != null) {
				Glass(Modifier.padding(bottom = 10.dp).heightIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Ver envios", onClick = onUploads), CircleShape, color = p.glass) {
					Row(Modifier.align(Alignment.Center).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
						if (b.sending) androidx.compose.material3.CircularProgressIndicator(Modifier.padding(end = 8.dp).size(14.dp), color = p.text, strokeWidth = 2.dp)
						Text(when {
							b.sending -> "Enviando ${b.done} de ${b.total}"
							b.failed == 1 -> "1 envio com erro"
							else -> "${b.failed} envios com erro"
						}, style = Type.label, color = if (!b.sending) Color(0xFFFFB38A) else p.text)
					}
				}
			}
			val sel = selection
			if (sel != null) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
				Glass(Modifier.height(52.dp).clip(CircleShape).clickable(role = Role.Button) { selection = null; dragBase = null }, CircleShape, color = p.glass) {
					Text("Cancelar", style = Type.button, color = p.text, modifier = Modifier.align(Alignment.Center).padding(horizontal = 18.dp))
				}
				val saveable = items.filter { it.canSave }
				val allPicked = saveable.isNotEmpty() && saveable.all { it.id in sel }
				Glass(Modifier.height(52.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = if (allPicked) "Desmarcar todas" else "Selecionar todas") { selection = if (allPicked) emptySet() else saveable.mapTo(HashSet()) { it.id } }, CircleShape, color = p.glass) {
					Text(if (allPicked) "Nenhuma" else "Todas", style = Type.button, color = p.text, modifier = Modifier.align(Alignment.Center).padding(horizontal = 18.dp))
				}
				if (sel.isEmpty()) Glass(Modifier.weight(1f).height(52.dp), CircleShape, color = p.glass) {
					Text("Escolha fotos", style = Type.button, color = p.muted, modifier = Modifier.align(Alignment.Center))
				} else TactileButton("Salvar ${sel.size}", {
					saving = items.filter { it.id in sel }
				}, Modifier.weight(1f), fill = p.pick, edge = p.pickEdge, ink = p.pickInk, icon = Icons.download)
			} else if ((isTrip || tab == AlbumTab.Map) && !choosingCover) Box(Modifier.fillMaxWidth().padding(end = if (tab == AlbumTab.Photos) 64.dp else 0.dp), contentAlignment = Alignment.Center) {
				TabBar(tab, (if (isTrip) AlbumTab.entries else listOf(AlbumTab.Photos, AlbumTab.Map)).filter { maps || it != AlbumTab.Map }, p) { tab = it }
			}
		}

		// Adding photos: a round key in the corner, out of the way of the grid.
		if (!choosingCover && selection == null && tab == AlbumTab.Photos) TactileCircle(
			Icons.plus, "Adicionar fotos", addPhotos,
			// On the same line as a trip's bar (above it, it covered the grid's size button on a small phone).
			Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(16.dp),
			fill = p.accent, edge = p.accentEdge, ink = p.accentInk,
		)
		com.nelsul.albums.full.feature.people.AvatarCropHost(coverPicker)
	}

	if (erasing) com.nelsul.albums.full.ui.EraseAlbumDialog(album, onDismiss = { erasing = false }, onDone = onBack,
		onFailed = { e -> if (e.isUnauthorized) onExpired() else error = e.message })
	saving?.let { picked ->
		SaveChoice(picked, onDismiss = { saving = null }) { selection = null; dragBase = null }
	}
	deleting?.let { m ->
		androidx.compose.material3.AlertDialog(
			onDismissRequest = { deleting = null },
			title = { Text(if (m.isVideo) "Apagar este vídeo?" else "Apagar esta foto?") },
			text = { Text("Some do álbum para todo mundo. Não dá para desfazer.") },
			confirmButton = {
				androidx.compose.material3.TextButton({
					deleting = null
					scope.launch {
						try { Api.deleteMedia(m.id); Repo.forget(m.id, albumId) }
						catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
					}
				}) { Text("Apagar", color = Color(0xFFE5484D)) }
			},
			dismissButton = { androidx.compose.material3.TextButton({ deleting = null }) { Text("Cancelar") } },
		)
	}
}

/** The local day a job's photo was taken. */
private fun localDay(takenAt: String?): LocalDate? =
	takenAt?.let { runCatching { java.time.Instant.parse(it).atZone(java.time.ZoneId.systemDefault()).toLocalDate() }.getOrNull() }

/** Fotos, Roteiro, Mapa: a glass bar at the bottom of a trip (Fotos and Mapa for other albums, while on the map). */
@Composable
private fun TabBar(tab: AlbumTab, tabs: List<AlbumTab>, p: AlbumPalette, onTab: (AlbumTab) -> Unit) {
	Glass(Modifier.height(52.dp), CircleShape, color = p.glass) {
		Row(Modifier.padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
			tabs.forEach { t ->
				val on = t == tab
				Box(Modifier.height(44.dp).clip(CircleShape).background(if (on) p.text.copy(alpha = 0.16f) else Color.Transparent)
					.selectable(on, role = Role.Tab) { onTab(t) }.padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
					Text(t.label, style = Type.label.copy(fontSize = com.nelsul.albums.full.ui.cappedSp(Type.label.fontSize.value, 1.3f), fontWeight = if (on) FontWeight.ExtraBold else FontWeight.SemiBold), color = if (on) p.text else p.muted, maxLines = 1)
				}
			}
		}
	}
}

@Composable
private fun AlbumMenu(
	open: Boolean, a: Album, p: AlbumPalette, onClose: () -> Unit,
	select: () -> Unit, map: () -> Unit, uploads: () -> Unit, people: () -> Unit, invite: () -> Unit, edit: () -> Unit,
	coverFromAlbum: () -> Unit, coverPhoto: () -> Unit, coverAuto: () -> Unit, erase: () -> Unit,
) {
	@Composable fun row(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector, run: () -> Unit) =
		DropdownMenuItem({ Text(text, style = Type.body, color = p.text) }, { onClose(); run() },
			leadingIcon = { Icon(icon, null, Modifier.size(20.dp), tint = p.text) }, modifier = Modifier.heightIn(min = 48.dp))
	DropdownMenu(open, onClose, containerColor = p.surface, shape = RoundedCornerShape(22.dp)) {
		row("Selecionar para salvar", Icons.check, select)
		if (com.nelsul.albums.full.Tuning.maps) row("Mapa das fotos", Icons.map, map)
		row("Envios", Icons.share, uploads)
		row("Pessoas", Icons.people, people)
		row("Convidar", Icons.invite, invite)
		if (a.isOwner) {
			HorizontalDivider(color = p.line)
			row("Editar álbum", Icons.edit, edit)
			row("Capa: uma foto do álbum", Icons.image, coverFromAlbum)
			row("Capa: enviar outra foto", Icons.camera, coverPhoto)
			if (a.coverUrl.isNotEmpty()) row("Capa automática", Icons.retry, coverAuto)
			HorizontalDivider(color = p.line)
			DropdownMenuItem({ Text("Apagar álbum", style = Type.body, color = AppColors.error) }, { onClose(); erase() },
				leadingIcon = { Icon(Icons.trash, null, Modifier.size(20.dp), tint = AppColors.error) }, modifier = Modifier.heightIn(min = 48.dp))
		}
	}
}

private fun share(ctx: android.content.Context, a: Album) {
	val text = "Entra no álbum “${a.title}” no Albums! Abra o app, toque em Entrar com código e use: ${a.inviteCode}"
	ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Convidar para ${a.title}"))
}
