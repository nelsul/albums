package com.nelsul.albums.full.feature.roteiro

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.Roteiro
import com.nelsul.albums.core.StopInput
import com.nelsul.albums.core.TripPlace
import com.nelsul.albums.core.TripStay
import com.nelsul.albums.core.TripStop
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.putDay
import com.nelsul.albums.core.roteiro
import com.nelsul.albums.core.setVisited
import com.nelsul.albums.core.short
import com.nelsul.albums.core.weekdayShort
import com.nelsul.albums.full.feature.map.Pin
import com.nelsul.albums.full.feature.map.PinMap
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.MediaImage
import com.nelsul.albums.full.ui.Stickers
import com.nelsul.albums.full.ui.TactileCircle
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

private val mint = Stickers.mint

/**
 * A trip's itinerary, one day at a time: the day's map on top (where we sleep, the numbered stops, the way
 * between them dotted) and the day's list below. Only the owner changes it and marks "Fomos!"; the others see
 * it. Everything is free: OpenStreetMap places and map, and links that open Google Maps.
 */
@Composable
fun RoteiroTab(album: Album, p: AlbumPalette, day: LocalDate?, onDay: (LocalDate?) -> Unit, onPhoto: (String) -> Unit, onExpired: () -> Unit) {
	val albumId = album.id
	val me by Repo.me.collectAsState()
	val feeds by Repo.feeds.collectAsState()
	var roteiro by remember { mutableStateOf<Roteiro?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	var adding by remember { mutableStateOf(false) }
	var stays by remember { mutableStateOf(false) }
	var openPlace by remember { mutableStateOf<String?>(null) }
	/** The day's stop the place was opened from: "Fomos!" right there. */
	var openStop by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val isOwner = album.isOwner
	val start = Trips.parse(album.startsOn)
	val end = Trips.parse(album.endsOn ?: album.startsOn)
	val days = Trips.days(start, end)
	// The Roteiro always shows one day: today on the trip, else the first.
	val d = day ?: days.firstOrNull()
	val feed = feeds[albumId].orEmpty()

	suspend fun load() {
		try { roteiro = Api.roteiro(albumId); error = null } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	LaunchedEffect(albumId) { load() }

	val r = roteiro
	val stops = if (r != null && d != null) r.stops(d) else emptyList()
	val (morning, night) = if (r != null && d != null) r.stays(me?.id, d) else (null to null)
	// The stops with a place, numbered in the day's order.
	val numbered = stops.mapNotNull { s -> r?.place(s.placeId)?.let { s to it } }.mapIndexed { i, (s, pl) -> Triple(i + 1, s, pl) }
	fun thumb(pl: TripPlace): String = pl.images.firstOrNull()?.url ?: pl.photos.firstNotNullOfOrNull { id -> feed.firstOrNull { it.id == id }?.gridUrl?.takeIf { it.isNotEmpty() } } ?: ""
	val points = buildList {
		morning?.let { add(it.lat to it.lng) }
		numbered.forEach { add(it.third.lat to it.third.lng) }
		night?.let { add(it.lat to it.lng) }
	}
	val pins = buildList {
		listOfNotNull(morning, night).distinctBy { it.id }.forEach { s -> add(Pin("stay-${s.id}", s.lat, s.lng, color = mint.fill.toArgb(), label = s.name)) }
		numbered.forEach { (n, _, pl) -> add(Pin(pl.id, pl.lat, pl.lng, thumb(pl), number = n)) }
	}

	fun save(new: List<TripStop>) {
		val day0 = d ?: return
		roteiro = r?.copy(stops = r.stops.filter { it.day != day0.toString() } + new)
		scope.launch {
			try { roteiro = Api.putDay(albumId, day0, new.map(::StopInput)) } catch (e: ApiError) { error = e.message; load() }
		}
	}
	fun visit(s: TripStop) = scope.launch {
		try { Api.setVisited(albumId, s.id, s.visitedAt == null); load() } catch (e: ApiError) { error = e.message }
	}

	Box(Modifier.fillMaxSize().background(p.bg)) {
		LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 140.dp)) {
			item(key = "map") {
				// About a third of the screen: the day's list still shows under it on a small phone.
				val mapHeight = (androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp * 0.36f).coerceIn(200f, 360f).dp
				Box(Modifier.fillMaxWidth().height(mapHeight)) {
					if (pins.isNotEmpty()) PinMap(pins, Modifier.fillMaxSize(), route = points, accent = p.accent.toArgb(), padding = 70) { id ->
						if (!id.startsWith("stay-")) { openPlace = id; openStop = stops.firstOrNull { it.placeId == id }?.id } else stays = true
					}
					else Box(Modifier.fillMaxSize().background(p.surface), contentAlignment = Alignment.Center) {
						Text(if (r == null) "Carregando…" else "Os lugares do dia aparecem aqui.", style = Type.body, color = p.muted)
					}
					Text("Mapa e lugares © OpenStreetMap", style = Type.small.copy(fontSize = 10.sp), color = Color(0xFF333333),
						modifier = Modifier.align(Alignment.BottomEnd).padding(6.dp).clip(RoundedCornerShape(6.dp)).background(Color(0xCCFFFFFF)).padding(horizontal = 6.dp, vertical = 2.dp))
				}
			}
			item(key = "days") { DayRow(days, d, p, onDay) }
			item(key = "head") {
				Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, top = 8.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
					Column(Modifier.weight(1f)) {
						val title = d?.let { r?.title(it) }.orEmpty()
						Text(title.ifEmpty { d?.let(::dayTitle) ?: "" }, style = Type.heading.copy(fontSize = 22.sp), color = p.text)
						if (title.isNotEmpty() && d != null) Text(dayTitle(d), style = Type.small, color = p.muted)
					}
					var menu by remember { mutableStateOf(false) }
					Box {
						Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Mais opções") { menu = true }, contentAlignment = Alignment.Center) {
							Icon(Icons.more, "Mais opções", Modifier.size(22.dp), tint = p.text)
						}
						DropdownMenu(menu, { menu = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
							googleRoute(points)?.let { url ->
								DropdownMenuItem({ Text("Rota do dia no Google Maps", color = p.text) }, { menu = false; open(ctx, url) }, leadingIcon = { Icon(Icons.map, null, tint = p.text) })
							}
							DropdownMenuItem({ Text("Onde vamos dormir", color = p.text) }, { menu = false; stays = true }, leadingIcon = { Icon(Icons.home, null, tint = p.text) })
						}
					}
				}
			}
			error?.let { e -> item(key = "error") { Text(e, style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) } }
			morning?.let { s -> item(key = "morning") { StayRow(s, "Saída", p) { stays = true } } }
			items(stops, key = { it.id }) { s ->
				val place = r?.place(s.placeId)
				val n = numbered.firstOrNull { it.second.id == s.id }?.first
				val i = stops.indexOf(s)
				StopRow(s, place, n, place?.let(::thumb).orEmpty(), p, isOwner,
					onOpen = { place?.let { openPlace = it.id; openStop = s.id } },
					onVisit = { visit(s) },
					onUp = if (i > 0) ({ save(stops.toMutableList().apply { add(i - 1, removeAt(i)) }) }) else null,
					onDown = if (i < stops.size - 1) ({ save(stops.toMutableList().apply { add(i + 1, removeAt(i)) }) }) else null,
					onRemove = { save(stops - s) })
			}
			if (r != null && stops.isEmpty()) item(key = "empty") {
				Text(if (isOwner) "Nada neste dia ainda. Toque em + para adicionar uma parada." else "Nada neste dia ainda.",
					style = Type.body, color = p.muted, modifier = Modifier.padding(horizontal = 20.dp, vertical = 14.dp))
			}
			night?.let { s -> item(key = "night") { StayRow(s, if (s.id == morning?.id) "Volta" else "Dormir", p) { stays = true } } }
		}

		if (isOwner && d != null && r != null) TactileCircle(Icons.plus, "Adicionar parada", { adding = true },
			Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(16.dp).padding(bottom = 64.dp), fill = p.accent, edge = p.accentEdge, ink = p.accentInk)
	}

	if (adding && r != null && d != null) AddStopSheet(albumId, d, days.indexOf(d) + 1, r, p, onClose = { adding = false }) { roteiro = it }
	if (stays && r != null) StaysSheet(album, r, p, onClose = { stays = false }) { roteiro = it }
	openPlace?.let { id -> r?.place(id)?.let { pl ->
		val stop = openStop?.let { sid -> r.stops.firstOrNull { it.id == sid } }
		PlaceSheet(album, pl, p, feed, onClose = { openPlace = null }, onPhoto = { openPlace = null; onPhoto(it) },
			visited = stop?.let { it.visitedAt != null }, onVisit = stop?.let { s -> { visit(s) } },
			onChanged = { changed -> roteiro = r.copy(places = r.places.map { if (it.id == changed.id) changed else it }) },
			onDeleted = { openPlace = null; scope.launch { load() } })
	} }
}

@Composable
private fun DayRow(days: List<LocalDate>, selected: LocalDate?, p: AlbumPalette, onDay: (LocalDate?) -> Unit) {
	val state = rememberLazyListState()
	val today = LocalDate.now()
	LaunchedEffect(selected) { selected?.let { s -> state.animateScrollToItem((days.indexOf(s) - 1).coerceAtLeast(0)) } }
	LazyRow(Modifier.fillMaxWidth().padding(vertical = 12.dp), state, horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(horizontal = 16.dp)) {
		items(days) { d ->
			val on = d == selected
			Column(
				Modifier.width(62.dp).height(54.dp).clip(RoundedCornerShape(14.dp)).background(if (on) p.pick else p.text.copy(alpha = 0.08f))
					.selectable(on, role = Role.Tab) { onDay(d) },
				horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
			) {
				Text(if (d == today) "HOJE" else d.weekdayShort, style = Type.small.copy(fontSize = com.nelsul.albums.full.ui.cappedSp(10f, 1.3f), fontWeight = FontWeight.ExtraBold, letterSpacing = 1.sp), color = if (on) p.pickInk else p.text, maxLines = 1)
				Text(d.short, style = Type.label.copy(fontSize = com.nelsul.albums.full.ui.cappedSp(15f, 1.2f), fontWeight = FontWeight.ExtraBold), color = if (on) p.pickInk else p.text, maxLines = 1)
			}
		}
	}
}

@Composable
private fun StayRow(s: TripStay, prefix: String, p: AlbumPalette, onClick: () -> Unit) {
	Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
		Box(Modifier.size(34.dp).clip(CircleShape).background(mint.fill), contentAlignment = Alignment.Center) { Icon(Icons.home, null, Modifier.size(17.dp), tint = mint.ink) }
		Text("$prefix · ${s.name}", style = Type.label, color = p.text.copy(alpha = 0.85f), modifier = Modifier.padding(start = 12.dp))
	}
}

@Composable
private fun StopRow(
	s: TripStop, place: TripPlace?, n: Int?, thumb: String, p: AlbumPalette, isOwner: Boolean,
	onOpen: () -> Unit, onVisit: () -> Unit, onUp: (() -> Unit)?, onDown: (() -> Unit)?, onRemove: () -> Unit,
) {
	var menu by remember { mutableStateOf(false) }
	Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onOpen).padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
		PlaceThumb(thumb, n, s.visitedAt != null, p, 56)
		Column(Modifier.weight(1f).padding(start = 12.dp)) {
			Text(place?.name ?: s.label, style = Type.label.copy(fontSize = 15.sp, fontWeight = FontWeight.Bold), color = p.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
			val parts = buildList {
				if (s.visitedAt != null) add("Fomos!")
				place?.let { add(it.categoryLabel) }
				if (s.transport.isNotEmpty()) add(transportLabel(s.transport))
				place?.photos?.size?.takeIf { it > 0 }?.let { add(if (it == 1) "1 foto" else "$it fotos") }
			}
			Text(parts.joinToString(" · "), style = Type.small, color = if (s.visitedAt != null) mint.fill else p.muted, maxLines = 1)
			if (s.note.isNotEmpty()) Text(s.note, style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, maxLines = 2)
		}
		if (s.time.isNotEmpty()) Text(s.time, style = Type.label.copy(fontWeight = FontWeight.Bold), color = p.text, modifier = Modifier.padding(start = 8.dp))
		if (isOwner) Box {
			Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Opções da parada") { menu = true }, contentAlignment = Alignment.Center) {
				Icon(Icons.more, "Opções da parada", Modifier.size(20.dp), tint = p.muted)
			}
			DropdownMenu(menu, { menu = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
				DropdownMenuItem({ Text(if (s.visitedAt == null) "Fomos!" else "Desmarcar “Fomos!”", color = p.text) }, { menu = false; onVisit() }, leadingIcon = { Icon(Icons.check, null, tint = mint.fill) })
				onUp?.let { DropdownMenuItem({ Text("Subir", color = p.text) }, { menu = false; it() }, leadingIcon = { Icon(Icons.up, null, tint = p.text) }) }
				onDown?.let { DropdownMenuItem({ Text("Descer", color = p.text) }, { menu = false; it() }, leadingIcon = { Icon(Icons.down, null, tint = p.text) }) }
				DropdownMenuItem({ Text("Tirar do dia", color = Color(0xFFFF9C9C)) }, { menu = false; onRemove() }, leadingIcon = { Icon(Icons.trash, null, tint = Color(0xFFFF9C9C)) })
			}
		}
	}
}

/** A place's small picture with its stop number in the corner (mint once "Fomos!"); a pin when it has no picture. */
@Composable
internal fun PlaceThumb(url: String, n: Int?, visited: Boolean, p: AlbumPalette, size: Int) {
	val shape = RoundedCornerShape((size * 0.26f).dp)
	Box(Modifier.size((size + 6).dp)) {
		Box(Modifier.align(Alignment.BottomEnd).size(size.dp).clip(shape).background(Color.White.copy(alpha = 0.1f)).border(2.5.dp, Color.White, shape), contentAlignment = Alignment.Center) {
			if (url.isNotEmpty()) MediaImage(url, Modifier.fillMaxSize(), sizePx = size * 3)
			else Icon(Icons.pin, null, Modifier.size((size * 0.4f).dp), tint = Color.White.copy(alpha = 0.7f))
		}
		if (n != null) Box(Modifier.size(24.dp).clip(CircleShape).background(if (visited) mint.fill else p.accent).border(2.5.dp, p.bg, CircleShape), contentAlignment = Alignment.Center) {
			Text("$n", style = Type.small.copy(fontSize = 11.sp, fontWeight = FontWeight.ExtraBold), color = if (visited) mint.ink else p.accentInk)
		}
	}
}

private val dayFormat = DateTimeFormatter.ofPattern("EEEE, d 'de' MMMM", Locale.forLanguageTag("pt-BR"))
private fun dayTitle(d: LocalDate) = d.format(dayFormat).replaceFirstChar { it.uppercase() }

/** The day in Google Maps: from the morning stay, through the stops, to the night stay. */
private fun googleRoute(points: List<Pair<Double, Double>>): String? {
	if (points.size < 2) return null
	fun s(p: Pair<Double, Double>) = "${p.first},${p.second}"
	val mid = points.drop(1).dropLast(1)
	return "https://www.google.com/maps/dir/?api=1&origin=${s(points.first())}&destination=${s(points.last())}" +
		(if (mid.isNotEmpty()) "&waypoints=" + Uri.encode(mid.joinToString("|") { s(it) }) else "")
}

internal fun open(ctx: android.content.Context, url: String) {
	runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
}


/** How a stop's transport reads: "a pé" → "A pé", "uber" → "Uber". */
internal fun transportLabel(t: String) = when (t) {
	"a pé" -> "A pé"
	"ônibus" -> "Ônibus"
	else -> t.replaceFirstChar { it.uppercase() }
}
