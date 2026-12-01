package com.nelsul.albums.full.feature.album

import android.Manifest
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import com.nelsul.albums.core.Saver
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

/** What a trip album shows: its photos, its Roteiro, or its photos on the map. */
enum class AlbumTab(val label: String) { Photos("Fotos"), Roteiro("Roteiro"), Map("Mapa") }

/**
 * An album in its kind's look: the cover with parallax, its dates and people as stickers, a trip's days as
 * tickets (today in the pick color), and the photos at the pinch level (1 to 15 per row). A photo opens by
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
	val sentBytes by Uploads.sent.collectAsState()
	val album = albums?.firstOrNull { it.id == albumId }
	val feed = feeds[albumId]
	var error by remember { mutableStateOf<String?>(null) }
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	var choosingCover by remember { mutableStateOf(false) }
	var menu by remember { mutableStateOf(false) }
	var selection by remember { mutableStateOf<Set<String>?>(null) }
	var tab by rememberSaveable { mutableStateOf(AlbumTab.Photos) }
	val level = remember { mutableStateOf(GalleryLevel.saved(ctx)) }
	val pinch = remember { Pinch() }
	val grid = rememberLazyGridState()
	BackHandler(enabled = selection != null || choosingCover) { selection = null; choosingCover = false }

	fun changeCover(call: suspend () -> Album) {
		error = null
		scope.launch { try { Repo.put(call()) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } }
	}
	val coverPicker = com.nelsul.albums.full.feature.people.rememberCoverPicker { jpeg -> changeCover { Api.setCoverPhoto(albumId, jpeg) } }

	LaunchedEffect(albumId) {
		try { Repo.loadAlbum(albumId) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	LaunchedEffect(albumId) {
		try { Repo.loadFeed(albumId) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else if (feed == null) error = e.message }
	}
	LaunchedEffect(albumId, arrivals) {
		if (arrivals > 0) runCatching { Repo.refreshFeed(albumId, Uploads.jobs.value.filter { it.albumId == albumId }.mapNotNull { it.mediaId }) }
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
		askThenPick.launch(arrayOf(Manifest.permission.READ_MEDIA_IMAGES, Manifest.permission.READ_MEDIA_VIDEO, Manifest.permission.ACCESS_MEDIA_LOCATION, Manifest.permission.POST_NOTIFICATIONS))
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
	val all = feed.orEmpty()
	val grouped = remember(all, start, end) { byDay(all, start, end) }
	val shown = if (day == null) all else grouped[day].orEmpty()
	val feedById = remember(all) { all.associateBy { it.id } }
	// This phone's own files on their way show from the local picture until the album has them sharp.
	val mine = jobs.filter { j -> j.albumId == albumId && (j.state != UploadJob.State.Done || feedById[j.mediaId]?.isPending != false) }
		.filter { day == null || localDay(it.takenAt) == day }
	val localIds = mine.mapNotNull { it.mediaId }.toSet()
	val items = shown.filter { it.id !in localIds }
	val sending = jobs.count { it.albumId == albumId && it.active }
	val failed = jobs.count { it.albumId == albumId && it.state == UploadJob.State.Failed }
	val waiting = all.take(100).any { it.isPending && it.processing != "failed" } || sending > 0 || localIds.isNotEmpty()
	LaunchedEffect(albumId, waiting) {
		while (waiting) {
			kotlinx.coroutines.delay(4000)
			runCatching { Repo.refreshFeed(albumId, localIds) }
		}
	}

	val columns = level.value.columns
	val gap = if (columns >= 5) 1.dp else 2.dp
	val screenPx = LocalWindowInfo.current.containerSize.width
	val tilePx = (screenPx / columns).coerceAtLeast(48)
	val bottomPad = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 120.dp

	Box(Modifier.fillMaxSize().background(p.bg)) {
		when (tab) {
			AlbumTab.Photos -> LazyVerticalGrid(
				GridCells.Fixed(columns),
				Modifier.fillMaxSize().pinchLevels(level, pinch, grid) { next, under ->
					level.value = next
					GalleryLevel.save(ctx, next)
					if (under != null) scope.launch { grid.scrollToItem(under) }
				},
				grid,
				contentPadding = PaddingValues(bottom = bottomPad),
				horizontalArrangement = Arrangement.spacedBy(gap),
				verticalArrangement = Arrangement.spacedBy(gap),
			) {
				item(span = { GridItemSpan(maxLineSpan) }, key = "hero", contentType = "hero") {
					Hero(album, coverOf(album, covers), p, grid, onPeople)
				}
				if (isTrip) item(span = { GridItemSpan(maxLineSpan) }, key = "days", contentType = "days") {
					DayTickets(days, day, all.size, grouped, p) { day = it }
				}
				item(span = { GridItemSpan(maxLineSpan) }, key = "head", contentType = "head") {
					SectionHeader(day, items.size + mine.size, feed != null, selection, p, level.value) { level.value = it; GalleryLevel.save(ctx, it) }
				}
				error?.let { e -> item(span = { GridItemSpan(maxLineSpan) }, key = "error") { Text(e, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) } }
				if (selection == null) items(mine, key = { "local-" + it.id }) { j -> LocalTile(j, sentBytes[j.id], p, onClick = onUploads) }
				items(items, key = { it.id }, contentType = { "tile" }) { m ->
					Tile(m, p, columns, tilePx, chosen = choosingCover && m.id == album.coverMediaId, picked = selection?.let { m.id in it }, onClick = {
						val sel = selection
						when {
							sel != null -> if (m.canSave) selection = if (m.id in sel) sel - m.id else sel + m.id
							choosingCover -> { choosingCover = false; changeCover { Api.setCover(albumId, m.id) } }
							else -> onPhoto(m.id, day)
						}
					})
				}
				if (feed != null && items.isEmpty() && mine.isEmpty()) item(span = { GridItemSpan(maxLineSpan) }, key = "empty") {
					Text(if (day != null) "Nenhuma foto neste dia." else "Nenhuma foto ainda. Toque em + para enviar as suas.",
						style = Type.body, color = p.muted, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(horizontal = 40.dp, vertical = 24.dp))
				}
			}
			AlbumTab.Roteiro -> RoteiroTab(album, p, day, onDay = { day = it }, onPhoto = { onPhoto(it, null) }, onExpired = onExpired)
			AlbumTab.Map -> PhotoMap(all, p, onPhoto = { onPhoto(it, null) })
		}

		// Behind the status bar, a soft shade: what scrolls under it never mixes with the clock.
		Box(Modifier.fillMaxWidth().windowInsetsTopHeight(WindowInsets.statusBars).background(Brush.verticalGradient(listOf(p.bg.copy(alpha = 0.7f), Color.Transparent))))

		// Back and the album's menu, glass over the cover.
		Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 16.dp, vertical = 6.dp)) {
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
					uploads = onUploads, people = onPeople, invite = { share(ctx, album) }, edit = onEdit,
					coverFromAlbum = { tab = AlbumTab.Photos; choosingCover = true },
					coverPhoto = { coverPicker.pick() },
					coverAuto = { changeCover { Api.clearCover(albumId) } })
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
			if (selection == null && (sending > 0 || failed > 0)) {
				Glass(Modifier.padding(bottom = 10.dp).heightIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onUploads), CircleShape, color = p.glass) {
					Text(if (failed > 0) "$failed com erro · ver envios" else "Enviando $sending ${if (sending == 1) "arquivo" else "arquivos"}…",
						style = Type.label, color = if (failed > 0) Color(0xFFFFB38A) else p.text, modifier = Modifier.align(Alignment.Center).padding(horizontal = 16.dp))
				}
			}
			val sel = selection
			if (sel != null) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
				Glass(Modifier.height(52.dp).clip(CircleShape).clickable(role = Role.Button) { selection = null }, CircleShape, color = p.glass) {
					Text("Cancelar", style = Type.button, color = p.text, modifier = Modifier.align(Alignment.Center).padding(horizontal = 22.dp))
				}
				TactileButton(if (sel.isEmpty()) "Toque nas fotos" else "Salvar ${sel.size}", {
					val picked = items.filter { it.id in sel }
					android.widget.Toast.makeText(ctx, Saver.message(Saver.save(ctx, picked), picked.size), android.widget.Toast.LENGTH_LONG).show()
					selection = null
				}, Modifier.weight(1f), fill = p.pick, edge = p.pickEdge, ink = p.pickInk, icon = Icons.download, enabled = sel.isNotEmpty())
			} else if (isTrip && !choosingCover) TabBar(tab, p) { tab = it }
		}

		// Adding photos: a round key in the corner, out of the way of the grid.
		if (!choosingCover && selection == null && tab == AlbumTab.Photos) TactileCircle(
			Icons.plus, "Adicionar fotos", addPhotos,
			Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(16.dp).padding(bottom = if (isTrip) 64.dp else 0.dp),
			fill = p.accent, edge = p.accentEdge, ink = p.accentInk,
		)
		com.nelsul.albums.full.feature.people.AvatarCropHost(coverPicker)
	}
}

/** The local day a job's photo was taken. */
private fun localDay(takenAt: String?): LocalDate? =
	takenAt?.let { runCatching { java.time.Instant.parse(it).atZone(java.time.ZoneId.systemDefault()).toLocalDate() }.getOrNull() }

/** Fotos, Roteiro, Mapa: a glass bar at the bottom of a trip. */
@Composable
private fun TabBar(tab: AlbumTab, p: AlbumPalette, onTab: (AlbumTab) -> Unit) {
	Glass(Modifier.height(52.dp), CircleShape, color = p.glass) {
		Row(Modifier.padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
			AlbumTab.entries.forEach { t ->
				val on = t == tab
				Box(Modifier.height(44.dp).clip(CircleShape).background(if (on) p.text.copy(alpha = 0.16f) else Color.Transparent)
					.clickable(role = Role.Tab) { onTab(t) }.padding(horizontal = 18.dp), contentAlignment = Alignment.Center) {
					Text(t.label, style = Type.label.copy(fontWeight = if (on) FontWeight.ExtraBold else FontWeight.SemiBold), color = if (on) p.text else p.muted)
				}
			}
		}
	}
}

@Composable
private fun AlbumMenu(
	open: Boolean, a: Album, p: AlbumPalette, onClose: () -> Unit,
	select: () -> Unit, uploads: () -> Unit, people: () -> Unit, invite: () -> Unit, edit: () -> Unit,
	coverFromAlbum: () -> Unit, coverPhoto: () -> Unit, coverAuto: () -> Unit,
) {
	@Composable fun row(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector, run: () -> Unit) =
		DropdownMenuItem({ Text(text, style = Type.body, color = p.text) }, { onClose(); run() },
			leadingIcon = { Icon(icon, null, Modifier.size(20.dp), tint = p.text) }, modifier = Modifier.heightIn(min = 48.dp))
	DropdownMenu(open, onClose, containerColor = p.surface, shape = RoundedCornerShape(22.dp)) {
		row("Selecionar para salvar", Icons.check, select)
		row("Envios", Icons.share, uploads)
		row("Pessoas", Icons.people, people)
		row("Convidar", Icons.invite, invite)
		if (a.isOwner) {
			HorizontalDivider(color = p.line)
			row("Editar álbum", Icons.edit, edit)
			row("Capa: uma foto do álbum", Icons.image, coverFromAlbum)
			row("Capa: enviar outra foto", Icons.camera, coverPhoto)
			if (a.coverUrl.isNotEmpty()) row("Capa automática", Icons.retry, coverAuto)
		}
	}
}

private fun share(ctx: android.content.Context, a: Album) {
	val text = "Entra no álbum “${a.title}” no Albums! Abra o app, toque em Entrar com código e use: ${a.inviteCode}"
	ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Convidar para ${a.title}"))
}
