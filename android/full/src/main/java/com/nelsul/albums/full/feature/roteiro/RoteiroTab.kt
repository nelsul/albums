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
import androidx.compose.foundation.layout.statusBars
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.saveable.rememberSaveable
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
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
import com.nelsul.albums.core.deletePlace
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
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

private val mint = Stickers.mint

/**
 * A trip's itinerary, one day at a time: the day's map on top (where we sleep, the numbered stops, the way
 * between them dotted) and the day's list below. Before the days, "Lugares": every place of the trip, those on no
 * day yet first, each put on days or taken off them from there. Only the owner changes it and marks "Fomos!"; the
 * others see it. Everything is free: OpenStreetMap places and map, and links that open Google Maps.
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
	/** A stop going to another day (its menu's "Mudar de dia" asks which). */
	var moving by remember { mutableStateOf<TripStop?>(null) }
	var deletingPlace by remember { mutableStateOf<TripPlace?>(null) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val isOwner = album.isOwner
	val start = Trips.parse(album.startsOn)
	val end = Trips.parse(album.endsOn ?: album.startsOn)
	val days = Trips.days(start, end)
	/** The trip's places (the "Lugares" ticket) instead of a day; a trip without dates only has its places. */
	var showingPlaces by rememberSaveable(albumId) { mutableStateOf(days.isEmpty()) }
	// The Roteiro always shows one day: today on the trip, else the first.
	val d = day ?: days.firstOrNull()
	val feed = feeds[albumId].orEmpty()

	suspend fun load() {
		try { roteiro = Api.roteiro(albumId); error = null } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	val lifecycle = androidx.lifecycle.compose.LocalLifecycleOwner.current.lifecycle
	// Opened without the network: it loads by itself once the network is back (while the screen is in front).
	LaunchedEffect(albumId) {
		load()
		while (roteiro == null) {
			kotlinx.coroutines.delay(5000)
			lifecycle.currentStateFlow.first { it.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED) }
			load()
		}
	}

	val r = roteiro
	val stops = if (r != null && d != null && !showingPlaces) r.stops(d) else emptyList()
	val (morning, night) = if (r != null && d != null && !showingPlaces) r.stays(me?.id, d) else (null to null)
	// The stops with a place, numbered in the day's order.
	val numbered = stops.mapNotNull { s -> r?.place(s.placeId)?.let { s to it } }.mapIndexed { i, (s, pl) -> Triple(i + 1, s, pl) }
	fun thumb(pl: TripPlace): String = pl.images.firstOrNull()?.url ?: pl.photos.firstNotNullOfOrNull { id -> feed.firstOrNull { it.id == id }?.gridUrl?.takeIf { it.isNotEmpty() } } ?: ""
	val points = buildList {
		morning?.let { add(it.lat to it.lng) }
		numbered.forEach { add(it.third.lat to it.third.lng) }
		night?.let { add(it.lat to it.lng) }
	}
	val pins = buildList {
		if (showingPlaces) {
			r?.stays.orEmpty().forEach { s -> add(Pin("stay-${s.id}", s.lat, s.lng, color = mint.fill.toArgb(), label = s.name)) }
			r?.places.orEmpty().forEach { pl -> add(Pin(pl.id, pl.lat, pl.lng, thumb(pl), label = pl.name)) }
		} else {
			listOfNotNull(morning, night).distinctBy { it.id }.forEach { s -> add(Pin("stay-${s.id}", s.lat, s.lng, color = mint.fill.toArgb(), label = s.name)) }
			numbered.forEach { (n, _, pl) -> add(Pin(pl.id, pl.lat, pl.lng, thumb(pl), number = n)) }
		}
	}
	// Every place: those on no day first (still to plan), then by their first day and their order in it.
	val tripPlaces = r?.let { rt ->
		val first = HashMap<String, Int>()
		rt.stops.forEachIndexed { i, s -> s.placeId?.let { first.putIfAbsent(it, i) } }
		rt.places.filter { it.id !in first } + rt.places.filter { it.id in first }.sortedBy { first[it.id] }
	}.orEmpty()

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
	/** The stop goes to another day, by its time, with its "Fomos!"; it leaves this day at once. */
	fun move(s: TripStop, to: LocalDate) {
		val rt = roteiro ?: return
		val new = rt.moving(s, to)
		roteiro = rt.copy(stops = rt.stops - s)
		scope.launch { try { roteiro = Api.putDay(albumId, to, new) } catch (e: ApiError) { error = e.message; load() } }
	}
	/** A place put on a day (at its end) or taken off it. */
	fun setPlace(pl: TripPlace, on: LocalDate, add: Boolean) {
		val rt = roteiro ?: return
		val new = if (add) rt.adding(pl.id, on) else rt.removing(pl.id, on)
		scope.launch { try { roteiro = Api.putDay(albumId, on, new) } catch (e: ApiError) { error = e.message; load() } }
	}

	Box(Modifier.fillMaxSize().background(p.bg)) {
		LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 140.dp)) {
			item(key = "map") {
				// About a third of the screen: the day's list still shows under it on a small phone.
				val mapHeight = (androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp * 0.36f).coerceIn(200f, 360f).dp
				// No map with maps turned off (Perfil › Desempenho): the day's list takes the screen.
				if (com.nelsul.albums.full.Tuning.maps) Box(Modifier.fillMaxWidth().height(mapHeight)) {
					if (pins.isNotEmpty()) PinMap(pins, Modifier.fillMaxSize(), route = points, accent = p.accent.toArgb(), padding = 70) { id ->
						if (!id.startsWith("stay-")) { openPlace = id; openStop = stops.firstOrNull { it.placeId == id }?.id } else stays = true
					}
					else Box(Modifier.fillMaxSize().background(p.surface), contentAlignment = Alignment.Center) {
						Text(if (r == null) (if (error == null) "Carregando…" else "O mapa aparece quando a conexão voltar.") else if (showingPlaces) "Os lugares da viagem aparecem aqui." else "Os lugares do dia aparecem aqui.", style = Type.body, color = p.muted)
					}
					Text("Mapa e lugares © OpenStreetMap", style = Type.small.copy(fontSize = 10.sp), color = Color(0xFF333333),
						modifier = Modifier.align(Alignment.BottomEnd).padding(6.dp).clip(RoundedCornerShape(6.dp)).background(Color(0xCCFFFFFF)).padding(horizontal = 6.dp, vertical = 2.dp))
				}
				// Without the map, room for the status bar and the back button's row above the days.
				else androidx.compose.foundation.layout.Spacer(Modifier.fillMaxWidth().height(WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 60.dp))
			}
			item(key = "days") {
				DayRow(days, if (showingPlaces) null else d, r?.places?.size, showingPlaces, p,
					onPlaces = { showingPlaces = true }, onDay = { showingPlaces = false; onDay(it) })
			}
			item(key = "head") {
				Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, top = 8.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
					Column(Modifier.weight(1f)) {
						if (showingPlaces) {
							Text("Lugares da viagem", style = Type.heading.copy(fontSize = 22.sp), color = p.text)
							val waiting = tripPlaces.count { r?.daysOf(it.id).isNullOrEmpty() }
							if (tripPlaces.isNotEmpty()) Text(listOfNotNull(if (tripPlaces.size == 1) "1 lugar" else "${tripPlaces.size} lugares",
								waiting.takeIf { it > 0 }?.let { "$it sem dia" }).joinToString(" · "), style = Type.small, color = p.muted)
						} else {
							val title = d?.let { r?.title(it) }.orEmpty()
							Text(title.ifEmpty { d?.let(::dayTitle) ?: "" }, style = Type.heading.copy(fontSize = 22.sp), color = p.text)
							if (title.isNotEmpty() && d != null) Text(dayTitle(d), style = Type.small, color = p.muted)
						}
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
			if (showingPlaces) {
				items(tripPlaces, key = { "place-${it.id}" }) { pl ->
					val on = r?.daysOf(pl.id).orEmpty()
					PlaceRow(pl, on, r?.stops?.any { it.placeId == pl.id && it.visitedAt != null } == true, thumb(pl), days, p, isOwner,
						onOpen = { openPlace = pl.id; openStop = null },
						onDay = { dd, add -> setPlace(pl, dd, add) },
						onDelete = { deletingPlace = pl })
				}
				if (r != null && tripPlaces.isEmpty()) item(key = "no-places") {
					Text(if (isOwner) "Nenhum lugar ainda. Toque em + para guardar lugares e depois colocá-los nos dias." else "Nenhum lugar ainda.",
						style = Type.body, color = p.muted, modifier = Modifier.padding(horizontal = 20.dp, vertical = 14.dp))
				}
			} else {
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
						onMove = if (days.size > 1) ({ moving = s }) else null,
						onRemove = { save(stops - s) })
				}
				if (r != null && stops.isEmpty()) item(key = "empty") {
					Text(if (isOwner) "Nada neste dia ainda. Toque em + para adicionar uma parada." else "Nada neste dia ainda.",
						style = Type.body, color = p.muted, modifier = Modifier.padding(horizontal = 20.dp, vertical = 14.dp))
				}
				night?.let { s -> item(key = "night") { StayRow(s, if (s.id == morning?.id) "Volta" else "Dormir", p) { stays = true } } }
			}
		}

		if (isOwner && r != null && (showingPlaces || d != null)) TactileCircle(Icons.plus, if (showingPlaces) "Adicionar lugar" else "Adicionar parada", { adding = true },
			Modifier.align(Alignment.BottomEnd).navigationBarsPadding().padding(16.dp).padding(bottom = 64.dp), fill = p.accent, edge = p.accentEdge, ink = p.accentInk)
	}

	if (adding && r != null) AddStopSheet(albumId, if (showingPlaces) null else d, days, r, p, onClose = { adding = false }) { roteiro = it }
	if (stays && r != null) StaysSheet(album, r, p, onClose = { stays = false }) { roteiro = it }
	moving?.let { s ->
		DayChoice("Mudar para qual dia?", days, except = s.day, p, onDismiss = { moving = null }) { to -> moving = null; move(s, to) }
	}
	deletingPlace?.let { pl ->
		com.nelsul.albums.full.ui.Confirm("Apagar este lugar?", "Sai do Roteiro de todo mundo, com as imagens e os dias em que estava.", "Apagar",
			onConfirm = {
				deletingPlace = null
				roteiro = r?.copy(places = r.places - pl)
				scope.launch { try { Api.deletePlace(albumId, pl.id) } catch (e: ApiError) { error = e.message }; load() }
			},
			onDismiss = { deletingPlace = null })
	}
	openPlace?.let { id -> r?.place(id)?.let { pl ->
		val stop = openStop?.let { sid -> r.stops.firstOrNull { it.id == sid } } ?: r.stops.firstOrNull { it.placeId == id }
		PlaceSheet(album, pl, p, feed, onClose = { openPlace = null }, onPhoto = { openPlace = null; onPhoto(it) },
			visited = stop?.let { it.visitedAt != null }, onVisit = stop?.let { s -> { visit(s) } },
			days = days, on = r.daysOf(pl.id), onDay = { dd, add -> setPlace(pl, dd, add) },
			onChanged = { changed -> roteiro = r.copy(places = r.places.map { if (it.id == changed.id) changed else it }) },
			onDeleted = { openPlace = null; scope.launch { load() } })
	} }
}

/** "Lugares" stays put on the left (the days scroll to today and would hide it), then the trip's days. */
@Composable
private fun DayRow(days: List<LocalDate>, selected: LocalDate?, places: Int?, showingPlaces: Boolean, p: AlbumPalette, onPlaces: () -> Unit, onDay: (LocalDate?) -> Unit) {
	val state = rememberLazyListState()
	val today = LocalDate.now()
	LaunchedEffect(selected) { selected?.let { s -> state.animateScrollToItem((days.indexOf(s) - 1).coerceAtLeast(0)) } }
	Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
		DayTicket("LUGARES", places?.toString() ?: "–", showingPlaces, p, Modifier.width(80.dp)
			.semantics { contentDescription = if (places == 1) "Lugares da viagem, 1 lugar" else "Lugares da viagem, ${places ?: 0} lugares" }) { onPlaces() }
		if (days.isNotEmpty()) {
			Box(Modifier.padding(start = 8.dp).width(2.dp).height(32.dp).clip(CircleShape).background(p.text.copy(alpha = 0.18f)))
			LazyRow(Modifier.weight(1f), state, horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(start = 8.dp, end = 16.dp)) {
				items(days) { d -> DayTicket(if (d == today) "HOJE" else d.weekdayShort, d.short, d == selected, p) { onDay(d) } }
			}
		}
	}
}

@Composable
private fun DayTicket(top: String, big: String, on: Boolean, p: AlbumPalette, modifier: Modifier = Modifier.width(62.dp), onClick: () -> Unit) {
	Column(
		modifier.height(54.dp).clip(RoundedCornerShape(14.dp)).background(if (on) p.pick else p.text.copy(alpha = 0.08f))
			.selectable(on, role = Role.Tab, onClick = onClick),
		horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
	) {
		Text(top, style = Type.small.copy(fontSize = com.nelsul.albums.full.ui.cappedSp(10f, 1.3f), fontWeight = FontWeight.ExtraBold, letterSpacing = 1.sp), color = if (on) p.pickInk else p.text, maxLines = 1)
		Text(big, style = Type.label.copy(fontSize = com.nelsul.albums.full.ui.cappedSp(15f, 1.2f), fontWeight = FontWeight.ExtraBold), color = if (on) p.pickInk else p.text, maxLines = 1)
	}
}

/** A place of the trip: its days (or "Sem dia"), and for the owner the days to put it on and delete. */
@Composable
private fun PlaceRow(
	pl: TripPlace, on: List<LocalDate>, went: Boolean, thumb: String, days: List<LocalDate>, p: AlbumPalette, isOwner: Boolean,
	onOpen: () -> Unit, onDay: (LocalDate, Boolean) -> Unit, onDelete: () -> Unit,
) {
	var menu by remember { mutableStateOf(false) }
	Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onOpen).padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
		PlaceThumb(thumb, null, false, p, 56)
		Column(Modifier.weight(1f).padding(start = 12.dp)) {
			Text(pl.name, style = Type.label.copy(fontSize = 15.sp, fontWeight = FontWeight.Bold), color = p.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
			Text(listOfNotNull("Fomos!".takeIf { went }, pl.categoryLabel, if (on.isEmpty()) "Sem dia" else RoteiroDays.list(on)).joinToString(" · "),
				style = Type.small, color = if (went) mint.fill else if (on.isEmpty()) Stickers.peach.fill else p.muted, maxLines = 1)
		}
		if (isOwner) Box {
			Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Dias de ${pl.name}") { menu = true }, contentAlignment = Alignment.Center) {
				Icon(Icons.calendar, "Dias de ${pl.name}", Modifier.size(22.dp), tint = p.accent)
			}
			DropdownMenu(menu, { menu = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
				if (days.isNotEmpty()) Text("Em quais dias", style = Type.small, color = p.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
				days.forEachIndexed { i, d ->
					val isOn = d in on
					DropdownMenuItem({ Text(RoteiroDays.name(d, i), color = p.text) }, { menu = false; onDay(d, !isOn) },
						trailingIcon = { if (isOn) Icon(Icons.check, "No roteiro", tint = p.accent) })
				}
				DropdownMenuItem({ Text("Apagar lugar", color = Color(0xFFFF9C9C)) }, { menu = false; onDelete() }, leadingIcon = { Icon(Icons.trash, null, tint = Color(0xFFFF9C9C)) })
			}
		}
	}
}

/** Pick one of the trip's days (but [except]). */
@Composable
internal fun DayChoice(title: String, days: List<LocalDate>, except: String?, p: AlbumPalette, onDismiss: () -> Unit, onPick: (LocalDate) -> Unit) {
	AlertDialog(onDismiss, confirmButton = {}, dismissButton = { TextButton(onDismiss) { Text("Cancelar", color = p.link) } },
		title = { Text(title, style = Type.heading, color = p.text) }, containerColor = p.surface,
		text = {
			Column(Modifier.verticalScroll(rememberScrollState())) {
				days.forEachIndexed { i, d ->
					if (d.toString() != except) Text(RoteiroDays.name(d, i), style = Type.body, color = p.text,
						modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { onPick(d) }.padding(horizontal = 8.dp, vertical = 14.dp))
				}
			}
		})
}

/** How the Roteiro names a trip's days in menus and lists. */
internal object RoteiroDays {
	/** "Dia 3 · Sex 13/11" ([index] from 0). */
	fun name(d: LocalDate, index: Int) = "Dia ${index + 1} · ${d.weekdayShort.lowercase().replaceFirstChar { it.uppercase() }} ${d.short}"

	/** "16/11", "16/11 e 18/11", "15/11, 16/11 e 18/11". */
	fun list(days: List<LocalDate>): String {
		val s = days.map { it.short }
		return if (s.size <= 1) s.firstOrNull().orEmpty() else s.dropLast(1).joinToString(", ") + " e " + s.last()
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
	onOpen: () -> Unit, onVisit: () -> Unit, onUp: (() -> Unit)?, onDown: (() -> Unit)?, onMove: (() -> Unit)?, onRemove: () -> Unit,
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
				onMove?.let { DropdownMenuItem({ Text("Mudar de dia", color = p.text) }, { menu = false; it() }, leadingIcon = { Icon(Icons.calendar, null, tint = p.text) }) }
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
