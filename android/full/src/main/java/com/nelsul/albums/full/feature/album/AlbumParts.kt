package com.nelsul.albums.full.feature.album

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.short
import com.nelsul.albums.core.upload.LocalThumbs
import com.nelsul.albums.core.upload.UploadJob
import com.nelsul.albums.core.weekdayShort
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.Cover
import com.nelsul.albums.full.ui.CoverDecor
import com.nelsul.albums.full.ui.CoverEdge
import com.nelsul.albums.full.ui.KindTag
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.MediaImage
import com.nelsul.albums.full.ui.Placeholder
import com.nelsul.albums.full.ui.Sticker
import com.nelsul.albums.full.ui.StickerColor
import com.nelsul.albums.full.ui.Stickers
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.sharedMedia
import com.nelsul.albums.full.ui.sharedCover
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.LocalDate
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** The cover moves at half speed while the grid scrolls (parallax); confetti for birthdays, snow for Christmas, a glow for nights out. */
@Composable
internal fun Hero(a: Album, cover: String?, p: AlbumPalette, grid: LazyGridState, onPeople: () -> Unit, height: androidx.compose.ui.unit.Dp = 400.dp, live: Boolean = true) {
	val start = Trips.parse(a.startsOn)
	val end = Trips.parse(a.endsOn)
	Box(Modifier.fillMaxWidth().height(height).clipToBounds()) {
		Box(Modifier.fillMaxSize().then(if (live) Modifier.sharedCover(a.id) else Modifier).graphicsLayer {
			// Only while the hero is the first item: half the scroll, so the photo drifts behind the title.
			val off = if (grid.firstVisibleItemIndex == 0) grid.firstVisibleItemScrollOffset.toFloat() else 0f
			// (Still, with the visual effects off: Perfil › Desempenho.)
			translationY = if (com.nelsul.albums.full.Tuning.effects) off * 0.5f else 0f
		}) {
			Cover(a.albumKind, cover, Modifier.fillMaxSize(), sizePx = 1200)
			CoverDecor(a.albumKind, Modifier.fillMaxSize())
		}
		// Into the page's color, or (under a silhouette) only darker, so the silhouette shows.
		Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.35f), 0.3f to Color.Transparent, 0.62f to Color.Transparent,
			1f to if (p.fades) p.bg else Color.Black.copy(alpha = 0.5f))))
		CoverEdge(a.albumKind, p, Modifier.align(Alignment.BottomCenter))
		// Below the back and menu buttons, however short the cover; right above the themed edge.
		Column(Modifier.align(Alignment.BottomStart).statusBarsPadding().padding(top = 56.dp).padding(horizontal = 20.dp).padding(bottom = minOf(p.edge, 56).dp),
			verticalArrangement = Arrangement.spacedBy(10.dp)) {
			Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
				Trips.dated(start, end).takeIf { it.isNotEmpty() }?.let { KindTag(it, a.albumKind, p) }
				Box(Modifier.heightIn(min = 44.dp).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClickLabel = "Ver pessoas", onClick = onPeople), contentAlignment = Alignment.Center) {
					KindTag("${a.memberCount} ${if (a.memberCount == 1) "pessoa" else "pessoas"} ›", a.albumKind, p, people = true)
				}
			}
			val glow = p.glow
			val fill = p.titleFill
			// A short cover (an empty day) has room for two lines of a smaller title, below the buttons.
			val short = height < 300.dp
			Text(a.title, style = p.display(if (short) 30 else if (a.title.length > 26) 36 else 46).let { s ->
				when {
					glow != null -> s.copy(shadow = Shadow(glow, Offset.Zero, 36f))
					// Over a photo that isn't faded into the page, the words need their own shade.
					!p.fades -> s.copy(shadow = Shadow(Color.Black.copy(alpha = 0.45f), Offset(0f, 4f), 14f))
					else -> s
				}.let { if (fill != null) it.copy(brush = Brush.verticalGradient(fill)) else it }
			}, color = p.text, maxLines = if (short) 2 else 3, overflow = TextOverflow.Ellipsis)
			if (a.place.isNotEmpty()) Text(a.place, style = Type.label.copy(fontWeight = FontWeight.Medium), color = p.soft)
		}
	}
}

/** Falling confetti over a birthday's cover: a fixed pattern drawn once, not animated (cheap). */
@Composable
internal fun Confetti(modifier: Modifier) {
	val colors = listOf(Color(0xFFFFD36E), Color(0xFFFF5FA2), Color(0xFF7EE0B0), Color(0xFF9CCBFF), Color(0xFFFFB08A))
	Canvas(modifier) {
		for (i in 0 until 70) {
			val x = ((i * 73) % 1000) / 1000f * size.width
			val y = ((i * 151) % 1000) / 1000f * size.height * 0.8f
			val w = if (i % 3 == 0) 10.dp.toPx() else 6.dp.toPx()
			rotate((i * 37 % 360).toFloat(), Offset(x, y)) {
				drawRoundRect(colors[i % colors.size].copy(alpha = 0.9f), Offset(x - w / 2, y - 3.dp.toPx()), Size(w, 6.dp.toPx()), CornerRadius(1.5f.dp.toPx()))
			}
		}
	}
}

/**
 * Snow over a Christmas cover: soft dots of a few sizes, some six-armed flakes and a few gold glints. Like the
 * confetti, a fixed pattern drawn once, not animated (cheap). How much snow follows the size, so the kind's small
 * card in the new-album form reads as snow too. The same pattern as the iOS app's `Snow` (Theme.swift).
 */
@Composable
internal fun Snow(modifier: Modifier) {
	val snow = Color(0xFFFFF8EC)
	val gold = Color(0xFFF2C14E)
	Canvas(modifier) {
		val unit = 1.dp.toPx()
		val w = size.width / unit
		val h = size.height / unit
		val area = w * h
		// Clear of the bottom, where the title sits.
		val deep = h * 0.82f
		// Far away: dots, most small and soft, a few bigger and brighter.
		for (i in 0 until (area / 1500).toInt().coerceIn(24, 140)) {
			val r = 0.8f + 1.8f * snowRandom(i, 2).let { it * it }
			drawCircle(snow.copy(alpha = 0.45f + 0.5f * snowRandom(i, 3)), r * unit, Offset(snowRandom(i, 0) * w * unit, snowRandom(i, 1) * deep * unit))
		}
		// Close by: flakes, six arms with a little V on each, one per column so they never pile up.
		val arm = (w / 40).coerceIn(3.5f, 7f)
		val flakes = (area / 16000).toInt().coerceIn(2, 10)
		val stroke = maxOf(1f, arm / 6) * unit
		for (i in 0 until flakes) {
			val c = Offset((i + 0.15f + 0.7f * snowRandom(i, 4)) / flakes * w * unit, (0.06f + 0.9f * snowRandom(i, 5)) * deep * unit)
			val turn = snowRandom(i, 6) * PI.toFloat() / 3
			for (k in 0 until 6) {
				val a = turn + k * PI.toFloat() / 3
				fun along(from: Offset, angle: Float, length: Float) = Offset(from.x + cos(angle) * length * unit, from.y + sin(angle) * length * unit)
				drawLine(snow.copy(alpha = 0.9f), c, along(c, a, arm), stroke, StrokeCap.Round)
				val mid = along(c, a, arm * 0.55f)
				for (side in listOf(-1f, 1f)) drawLine(snow.copy(alpha = 0.9f), mid, along(mid, a + side * PI.toFloat() / 4, arm * 0.35f), stroke, StrokeCap.Round)
			}
		}
		// A little gold: four-pointed glints, also one per column.
		val glints = (area / 26000).toInt().coerceIn(1, 6)
		for (i in 0 until glints) {
			val cx = (i + 0.2f + 0.6f * snowRandom(i, 7)) / glints * w * unit
			val cy = (0.05f + 0.9f * snowRandom(i, 8)) * deep * unit
			val g = arm * 0.9f * unit
			val glint = Path().apply {
				moveTo(cx, cy - g)
				quadraticTo(cx, cy, cx + g, cy)
				quadraticTo(cx, cy, cx, cy + g)
				quadraticTo(cx, cy, cx - g, cy)
				quadraticTo(cx, cy, cx, cy - g)
				close()
			}
			drawPath(glint, gold.copy(alpha = 0.95f))
		}
	}
}

/** 0..<1, the same for the same index and channel every time (a SplitMix64 step, as on iOS): looks random, never changes. */
private fun snowRandom(i: Int, channel: Int): Float {
	var x = i.toULong() * 0x9E3779B97F4A7C15uL + channel.toULong() * 0xBF58476D1CE4E5B9uL
	x = (x xor (x shr 30)) * 0xBF58476D1CE4E5B9uL
	x = (x xor (x shr 27)) * 0x94D049BB133111EBuL
	x = x xor (x shr 31)
	return ((x shr 11).toDouble() / (1uL shl 53).toDouble()).toFloat()
}

/** The days of the trip as boarding passes: "TUDO" with the count, then QUA 11/11, HOJE 12/11… */
@Composable
internal fun DayTickets(days: List<LocalDate>, selected: LocalDate?, total: Int, grouped: Map<LocalDate, List<Media>>, p: AlbumPalette, onPick: (LocalDate?) -> Unit) {
	val today = LocalDate.now()
	val target = ((selected?.let { days.indexOf(it) + 1 } ?: 0) - 1).coerceAtLeast(0)
	// Already on the day when it appears (the grid shows the strip again after a zoom level change: it used to
	// slide in from the first day); scrolled there when the day changes.
	val state = rememberLazyListState(initialFirstVisibleItemIndex = target)
	var placed by remember { mutableStateOf(false) }
	LaunchedEffect(selected) {
		if (placed) state.animateScrollToItem(target) else placed = true
	}
	LazyRow(Modifier.fillMaxWidth().padding(top = 18.dp), state, horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 4.dp)) {
		item { Ticket("TUDO", "$total", selected == null, p, spoken = "Todos os dias, ${if (total == 1) "1 foto" else "$total fotos"}") { onPick(null) } }
		items(days) { d ->
			val n = grouped[d]?.size ?: 0
			val long = d.format(java.time.format.DateTimeFormatter.ofPattern("EEEE, d 'de' MMMM", java.util.Locale.forLanguageTag("pt-BR")))
			Ticket(if (d == today) "HOJE" else d.weekdayShort, d.short, selected == d, p, faded = n == 0,
				spoken = "${if (d == today) "Hoje, dia" else "Dia"} ${days.indexOf(d) + 1}, $long, ${if (n == 1) "1 foto" else "$n fotos"}") { onPick(d) }
		}
	}
}

@Composable
private fun Ticket(top: String, big: String, on: Boolean, p: AlbumPalette, faded: Boolean = false, spoken: String? = null, onClick: () -> Unit) {
	// A trip's cards are cream paper with brown ink; the picked one leans, like a note pinned on a board.
	val card = p.card
	val fill = if (on) p.pick else card?.fill ?: p.surface
	val edge = if (on) p.pickEdge else card?.edge ?: p.ticketEdge
	val ink = if (on) p.pickInk else card?.ink ?: p.text
	val shape = RoundedCornerShape(16.dp)
	Box(Modifier.width(76.dp).height(66.dp).graphicsLayer { alpha = if (faded && !on) 0.6f else 1f; rotationZ = if (on && card != null) -3f else 0f }) {
		Box(Modifier.fillMaxWidth().height(62.dp).offset(y = 4.dp).clip(shape).background(edge))
		Box(
			Modifier.fillMaxWidth().height(62.dp).clip(shape).background(fill)
				.drawBehind {
					drawCircle(p.bg, 5.dp.toPx(), Offset(0f, size.height / 2))
					drawCircle(p.bg, 5.dp.toPx(), Offset(size.width, size.height / 2))
				}
				.clickable(role = Role.Tab, onClick = onClick)
				// Read once, as a sentence (not the sentence and then "HOJE, 01/12" again).
				.then(if (spoken != null) Modifier.clearAndSetSemantics { contentDescription = spoken; selected = on; role = Role.Tab; onClick { onClick(); true } } else Modifier),
			contentAlignment = Alignment.Center,
		) {
			Column(horizontalAlignment = Alignment.CenterHorizontally) {
				Text(top, style = p.label(11f).copy(fontSize = com.nelsul.albums.full.ui.cappedSp(11f, 1.3f), letterSpacing = 0.8.sp), color = ink.copy(alpha = 0.75f), maxLines = 1)
				Text(big, style = (if (p.rounded) p.display(21) else Type.title).copy(fontSize = com.nelsul.albums.full.ui.cappedSp(21f, 1.2f), lineHeight = com.nelsul.albums.full.ui.cappedSp(24f, 1.2f)), color = ink, maxLines = 1)
			}
		}
	}
}

/** "Todas as fotos" or the day, the count, and the zoom levels (the same as pinching). */
@Composable
internal fun SectionHeader(day: LocalDate?, n: Int, loaded: Boolean, selection: Set<String>?, p: AlbumPalette, level: GalleryLevel, onLevel: (GalleryLevel) -> Unit) {
	var open by remember { mutableStateOf(false) }
	Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 22.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
		Text(
			when {
				selection != null -> if (selection.isEmpty()) "Escolha o que salvar" else "${selection.size} ${if (selection.size == 1) "selecionada" else "selecionadas"}"
				day != null -> day.weekdayShort.lowercase().replaceFirstChar { it.uppercase() } + ", " + day.short
				else -> "Todas as fotos"
			},
			style = (if (p.serif || p.rounded) p.display(24) else Type.heading.copy(fontSize = 24.sp)), color = p.text, modifier = Modifier.weight(1f),
		)
		if (loaded) Text("$n ${if (n == 1) "item" else "itens"}", style = Type.body, color = p.muted)
		Box {
			Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Tamanho das fotos") { open = true }, contentAlignment = Alignment.Center) {
				Icon(Icons.grid, "Tamanho das fotos", Modifier.size(22.dp), tint = p.text)
			}
			DropdownMenu(open, { open = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
				GalleryLevel.entries.forEach { l ->
					DropdownMenuItem({ Text(if (l.columns == 1) "1 por linha" else "${l.columns} por linha", style = Type.body.copy(fontWeight = if (l == level) FontWeight.Bold else FontWeight.Normal), color = p.text) },
						{ open = false; onLevel(l) }, trailingIcon = { if (l == level) Icon(Icons.check, null, Modifier.size(18.dp), tint = p.text) })
				}
			}
		}
	}
}

/** Something to do with a photo from its tile's menu (holding it). */
internal class TileAction(val label: String, val icon: androidx.compose.ui.graphics.vector.ImageVector, val destructive: Boolean = false, val run: () -> Unit)

/**
 * Builds a tile's menu when it's held. One instance for the screen (it reads the screen's latest state), so
 * passing it to every tile doesn't make them all draw again on each change.
 */
internal class TileMenu(private val build: (Media) -> List<TileAction>) {
	fun of(m: Media) = build(m)
}

/**
 * A photo at the gallery's level. One per row: the whole photo, uncropped, with its likes and comments under it.
 * Three per row or fewer: likes and comments on the tile. Levels share decode sizes ([tilePixels]), so a pinch
 * reuses what's decoded. At one per row, a near-square photo shows its 3-per-row tile ([standIn]) until the
 * full width is ready. Only the grid at rest ([live]) takes part in the zoom into the photo. Holding a tile
 * opens its [menu].
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
internal fun Tile(m: Media, p: AlbumPalette, columns: Int, tilePx: Int, chosen: Boolean = false, picked: Boolean? = null, live: Boolean = true, standIn: String? = null, tileMenu: TileMenu? = null, onClick: () -> Unit) {
	val one = columns == 1
	var menuOpen by remember { mutableStateOf(false) }
	val menu = if (menuOpen && tileMenu != null) tileMenu.of(m) else emptyList()
	Column {
		Box(
			Modifier.fillMaxWidth().aspectRatio(if (one) (m.aspect ?: 1f).coerceIn(0.5f, 2.2f) else 1f)
				// Round corners where the kind has them (a trip's photos are stickers on the page): less in a denser grid, none past 5 per row.
				.then(if (!one && columns <= 5 && p.tileRadius > 0) Modifier.clip(RoundedCornerShape((p.tileRadius * if (columns <= 3) 1f else 0.6f).dp)) else Modifier)
				.background(p.tile)
				.then(if (chosen || picked == true) Modifier.border(3.dp, p.pick) else Modifier)
				.graphicsLayer { alpha = if (picked != null && !m.canSave) 0.4f else 1f }
				.semantics {
					contentDescription = "${if (m.isVideo) "Vídeo" else "Foto"} de ${m.uploader.name.ifEmpty { "alguém" }}, ${m.whenText}"
					if (picked != null) toggleableState = androidx.compose.ui.state.ToggleableState(picked)
				}
				.combinedClickable(
					role = if (picked != null) Role.Checkbox else Role.Image,
					onClickLabel = if (picked != null) (if (picked) "Desmarcar" else "Escolher") else "Abrir",
					onLongClickLabel = if (tileMenu != null) "Mais opções" else null,
					onLongClick = if (tileMenu != null) ({ menuOpen = true }) else null,
					onClick = onClick,
				),
		) {
			Box(Modifier.fillMaxSize().sharedMedia(m.id, enabled = picked == null && live)) {
				if (m.placeholder.isNotEmpty()) Placeholder(m.placeholder, Modifier.fillMaxSize())
				val url = if (one) m.fullUrl else m.gridUrl.ifEmpty { m.fullUrl }
				// Above 480 px (one or few per row on a big screen) the display version is sharper than the thumbnail.
				val best = if (!one && tilePx > 480) m.fullUrl.ifEmpty { url } else url
				// A square crop of a wide photo would jump when the real one arrives: those keep the placeholder.
				val stand = standIn?.takeIf { one && (m.aspect ?: 0f) in 0.85f..1.18f }
				if (best.isNotEmpty()) MediaImage(best, Modifier.fillMaxSize(), sizePx = tilePx, contentScale = ContentScale.Crop, standIn = stand)
			}
			if (menuOpen) DropdownMenu(menuOpen, { menuOpen = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
				menu.forEach { a ->
					val tint = if (a.destructive) Color(0xFFFF6B6B) else p.text
					DropdownMenuItem({ Text(a.label, style = Type.body, color = tint) }, { menuOpen = false; a.run() },
						leadingIcon = { Icon(a.icon, null, Modifier.size(20.dp), tint = tint) }, modifier = Modifier.heightIn(min = 48.dp))
				}
			}
			if (m.isVideo && columns <= 7) Row(
				Modifier.align(Alignment.BottomEnd).padding(5.dp).clip(RoundedCornerShape(8.dp)).background(Color(0x8C000000)).padding(horizontal = 5.dp, vertical = 2.dp),
				verticalAlignment = Alignment.CenterVertically,
			) {
				Icon(Icons.play, "Vídeo", Modifier.size(10.dp), tint = Color.White)
				if (columns <= 5) m.durationS?.let { Text(duration(it), style = Type.small.copy(fontSize = 11.sp), color = Color.White, modifier = Modifier.padding(start = 3.dp)) }
			}
			if (columns == 3 && (m.likeCount > 0 || m.commentCount > 0)) Counts(m, Modifier.align(Alignment.BottomStart).padding(5.dp))
			if (picked != null && m.canSave && columns <= 7) Box(
				Modifier.align(Alignment.TopEnd).padding(6.dp).size(24.dp).clip(CircleShape)
					.background(if (picked) p.pick else Color(0x59000000)).border(2.dp, Color.White, CircleShape),
				contentAlignment = Alignment.Center,
			) { if (picked) Icon(Icons.check, null, Modifier.size(15.dp), tint = p.pickInk) }
		}
		if (one) Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
			Text(m.uploader.name.ifEmpty { "Alguém" }, style = Type.label, color = p.text, modifier = Modifier.weight(1f))
			Icon(if (m.liked) Icons.heartFilled else Icons.heart, "Curtidas", Modifier.size(16.dp), tint = if (m.liked) Color(0xFFFF5C7A) else p.muted)
			Text("${m.likeCount}", style = Type.small, color = p.muted, modifier = Modifier.padding(start = 4.dp, end = 12.dp))
			Icon(Icons.comment, "Comentários", Modifier.size(16.dp), tint = p.muted)
			Text("${m.commentCount}", style = Type.small, color = p.muted, modifier = Modifier.padding(start = 4.dp))
		}
	}
}

@Composable
private fun Counts(m: Media, modifier: Modifier) {
	Row(modifier.clip(RoundedCornerShape(8.dp)).background(Color(0x8C000000)).padding(horizontal = 6.dp, vertical = 3.dp), verticalAlignment = Alignment.CenterVertically) {
		if (m.likeCount > 0) {
			Icon(if (m.liked) Icons.heartFilled else Icons.heart, "Curtidas", Modifier.size(12.dp), tint = if (m.liked) Color(0xFFFF5C7A) else Color.White)
			Text("${m.likeCount}", style = Type.small.copy(fontSize = 11.sp), color = Color.White, modifier = Modifier.padding(start = 3.dp))
		}
		if (m.commentCount > 0) {
			Icon(Icons.comment, "Comentários", Modifier.padding(start = if (m.likeCount > 0) 6.dp else 0.dp).size(12.dp), tint = Color.White)
			Text("${m.commentCount}", style = Type.small.copy(fontSize = 11.sp), color = Color.White, modifier = Modifier.padding(start = 3.dp))
		}
	}
}

/** A file still on this phone, on its way: the local picture, dimmed, with the progress around it. */
@Composable
internal fun LocalTile(job: UploadJob, p: AlbumPalette, onClick: () -> Unit) {
	// Only these tiles follow the bytes in flight (several times a second while sending), not the whole album.
	val sentBytes by com.nelsul.albums.core.upload.Uploads.sent.collectAsState()
	val sent = sentBytes[job.id]
	val failed = job.state == UploadJob.State.Failed
	val progress = when (job.state) {
		UploadJob.State.Done, UploadJob.State.Finishing -> 1f
		else -> ((sent ?: (job.etags.size * job.partSize)).toFloat() / job.size.coerceAtLeast(1)).coerceIn(0f, 1f)
	}
	Box(Modifier.aspectRatio(1f).background(p.tile).clickable(role = Role.Button, onClickLabel = "Ver envio", onClick = onClick)) {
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

