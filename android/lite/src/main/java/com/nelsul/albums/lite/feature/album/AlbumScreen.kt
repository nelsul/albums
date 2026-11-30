package com.nelsul.albums.lite.feature.album

import android.Manifest
import android.content.Intent
import android.os.Build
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
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.layout.layout
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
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
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.lite.Repo
import com.nelsul.albums.lite.ui.AppColors
import com.nelsul.albums.lite.ui.Cover
import com.nelsul.albums.lite.ui.Glass
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.MediaImage
import com.nelsul.albums.lite.ui.Sticker
import com.nelsul.albums.lite.ui.Stickers
import com.nelsul.albums.lite.ui.TactileButton
import com.nelsul.albums.lite.ui.TripColors
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The colors an album screen uses. Trips have their own; the other kinds will get theirs. */
data class AlbumPalette(
	val bg: Color, val surface: Color, val text: Color, val muted: Color, val dashed: Color,
	val accent: Color, val accentInk: Color, val accentEdge: Color, val ticketEdge: Color,
)

val TripPalette = AlbumPalette(TripColors.bg, TripColors.surface2, TripColors.text, TripColors.muted, TripColors.dashed, TripColors.accent, TripColors.accentInk, TripColors.accentShadow, TripColors.pressedShadow)
val PlainPalette = AlbumPalette(AppColors.bg, Color(0xFF1C1C22), AppColors.text, AppColors.muted, Color(0xFF3A3A44), AppColors.pill, AppColors.pillInk, Color(0xFF9A9AA4), Color(0xFF0E0E12))

fun paletteOf(kind: AlbumKind) = if (kind == AlbumKind.Trip) TripPalette else PlainPalette

@Composable
fun AlbumScreen(albumId: String, onBack: () -> Unit, onPhoto: (String) -> Unit, onUploads: () -> Unit, onExpired: () -> Unit) {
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

	LaunchedEffect(albumId) {
		try { Repo.loadAlbum(albumId) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	LaunchedEffect(albumId, arrivals) {
		try { Repo.loadFeed(albumId) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else if (feed == null) error = e.message }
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
		Box(Modifier.fillMaxSize().background(TripColors.bg), contentAlignment = Alignment.Center) {
			Text(error ?: "Carregando…", style = Type.label, color = TripColors.muted)
		}
		return
	}

	val p = paletteOf(album.albumKind)
	val start = Trips.parse(album.startsOn)
	val end = Trips.parse(album.endsOn ?: album.startsOn)
	val days = Trips.days(start, end)
	var selected by rememberSaveable(albumId) { mutableStateOf(Trips.today(start, end)) }
	val items = feed.orEmpty().filter { selected == null || Trips.dayNumber(start, end, it.moment) == selected }
	val sending = jobs.count { it.albumId == albumId && it.active }
	val failed = jobs.count { it.albumId == albumId && it.state == com.nelsul.albums.core.upload.UploadJob.State.Failed }

	Box(Modifier.fillMaxSize().background(p.bg)) {
		LazyVerticalGrid(
			GridCells.Fixed(3),
			Modifier.fillMaxSize(),
			contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 120.dp),
			horizontalArrangement = Arrangement.spacedBy(6.dp),
			verticalArrangement = Arrangement.spacedBy(6.dp),
		) {
			item(span = { GridItemSpan(maxLineSpan) }) { Hero(album, covers[albumId], p, onBack, onInvite = { share(ctx, album) }) }
			if (days.size > 1) item(span = { GridItemSpan(maxLineSpan) }) { DayTickets(days.size, selected, p) { selected = it } }
			item(span = { GridItemSpan(maxLineSpan) }) {
				Row(Modifier.padding(top = 14.dp, bottom = 6.dp), verticalAlignment = Alignment.Bottom) {
					Text(selected?.let { "Dia $it" } ?: "Todas as fotos", style = Type.heading.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.weight(1f))
					Text(if (feed == null) "" else "${items.size} ${if (items.size == 1) "item" else "itens"}", style = Type.small, color = p.muted)
				}
			}
			item { AddTile(p, addPhotos) }
			items(items, key = { it.id }) { m -> Tile(m, onClick = { onPhoto(m.id) }) }
			if (feed != null && items.isEmpty()) item(span = { GridItemSpan(2) }) {
				Text(if (selected != null) "Nenhuma foto deste dia ainda." else "Nenhuma foto ainda. Toque em Foto para enviar as suas.",
					style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.padding(8.dp))
			}
		}

		Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
			if (sending > 0 || failed > 0) {
				Glass(Modifier.padding(bottom = 10.dp).height(36.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onUploads), CircleShape, color = TripColors.glass) {
					Text(
						if (failed > 0) "$failed com erro · ver envios" else "Enviando $sending ${if (sending == 1) "arquivo" else "arquivos"}…",
						style = Type.label, color = if (failed > 0) Color(0xFFFFB38A) else p.text,
						modifier = Modifier.align(Alignment.Center).padding(horizontal = 14.dp),
					)
				}
			}
			TactileButton(
				selected?.let { "Adicionar ao dia $it" } ?: "Adicionar fotos", addPhotos, Modifier.fillMaxWidth(),
				fill = p.accent, edge = p.accentEdge, ink = p.accentInk, icon = Icons.plus,
			)
		}
	}
}

@Composable
private fun Hero(a: Album, cover: String?, p: AlbumPalette, onBack: () -> Unit, onInvite: () -> Unit) {
	val start = Trips.parse(a.startsOn)
	val end = Trips.parse(a.endsOn)
	Box(Modifier.fillMaxWidth()) {
		Box(Modifier.fullBleed(16.dp).height(250.dp)) {
			Cover(a.albumKind, cover, Modifier.fillMaxSize())
			Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.3f to Color.Transparent, 0.75f to p.bg.copy(alpha = 0.8f), 1f to p.bg)))
		}
		Row(Modifier.fillMaxWidth().statusBarsPadding().padding(top = 6.dp)) {
			Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Voltar", onClick = onBack), CircleShape, color = TripColors.glass) {
				Icon(Icons.back, "Voltar", Modifier.align(Alignment.Center).size(22.dp), tint = p.text)
			}
			Spacer(Modifier.weight(1f))
			Glass(Modifier.height(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Convidar pessoas", onClick = onInvite), CircleShape, color = TripColors.glass) {
				Row(Modifier.align(Alignment.Center).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
					Icon(Icons.invite, null, Modifier.size(18.dp), tint = p.text)
					Text("Convidar", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.padding(start = 6.dp))
				}
			}
		}
		Column(Modifier.padding(top = 150.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
			Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
				Trips.range(start, end).takeIf { it.isNotEmpty() }?.let { Sticker(it, Stickers.butter, rotation = -3f) }
				Sticker("${a.memberCount} ${if (a.memberCount == 1) "pessoa" else "pessoas"}", Stickers.peach, rotation = 2f)
			}
			Text(a.title, style = Type.display, color = p.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
			if (a.place.isNotEmpty()) Text(a.place, style = Type.label.copy(fontWeight = FontWeight.Normal), color = TripColors.soft)
		}
	}
}

/** The days of the trip as boarding passes: "Tudo", then DIA 1, DIA 2… */
@Composable
private fun DayTickets(count: Int, selected: Int?, p: AlbumPalette, onPick: (Int?) -> Unit) {
	LazyRow(Modifier.padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(bottom = 4.dp)) {
		item { Ticket("TUDO", "", selected == null, p) { onPick(null) } }
		items((1..count).toList()) { n -> Ticket("DIA", "$n", selected == n, p) { onPick(n) } }
	}
}

@Composable
private fun Ticket(top: String, big: String, on: Boolean, p: AlbumPalette, onClick: () -> Unit) {
	val fill = if (on) p.accent else p.surface
	val edge = if (on) p.accentEdge else p.ticketEdge
	val ink = if (on) p.accentInk else p.text
	val shape = RoundedCornerShape(16.dp)
	Box(Modifier.width(if (big.isEmpty()) 64.dp else 58.dp).height(62.dp)) {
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
				Text(top, style = Type.small.copy(fontSize = 10.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 0.8.sp), color = ink.copy(alpha = 0.75f))
				if (big.isNotEmpty()) Text(big, style = Type.title.copy(fontSize = 20.sp, lineHeight = 22.sp), color = ink)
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
			Icon(Icons.camera, null, Modifier.size(22.dp), tint = p.accent)
			Text("Foto", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.accent)
		}
	}
}

@Composable
private fun Tile(m: Media, onClick: () -> Unit) {
	Box(Modifier.aspectRatio(1f).clip(RoundedCornerShape(16.dp)).background(TripColors.surface).clickable(role = Role.Image, onClickLabel = "Abrir", onClick = onClick)) {
		if (m.isVideo) {
			Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(Color(0xFF26445C), Color(0xFF14202C)))))
			Icon(Icons.play, "Vídeo", Modifier.align(Alignment.Center).size(28.dp), tint = Color.White)
		} else MediaImage(m.url, Modifier.fillMaxSize(), sizePx = 240, description = "Foto de ${m.uploader.name}")
	}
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

