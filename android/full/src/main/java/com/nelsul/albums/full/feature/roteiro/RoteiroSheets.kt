package com.nelsul.albums.full.feature.roteiro

import android.content.ClipboardManager
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.AvatarImage
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Member
import com.nelsul.albums.core.PlaceInput
import com.nelsul.albums.core.PlaceResult
import com.nelsul.albums.core.Roteiro
import com.nelsul.albums.core.StayInput
import com.nelsul.albums.core.StopInput
import com.nelsul.albums.core.TripPlace
import com.nelsul.albums.core.TripStay
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.addPlace
import com.nelsul.albums.core.addPlaceImage
import com.nelsul.albums.core.addPlacePhoto
import com.nelsul.albums.core.addStay
import com.nelsul.albums.core.deletePlace
import com.nelsul.albums.core.deletePlaceImage
import com.nelsul.albums.core.deleteStay
import com.nelsul.albums.core.placeFromLink
import com.nelsul.albums.core.putDay
import com.nelsul.albums.core.roteiro
import com.nelsul.albums.core.searchPlaces
import com.nelsul.albums.core.short
import com.nelsul.albums.core.weekdayShort
import com.nelsul.albums.core.updatePlace
import com.nelsul.albums.core.updateStay
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.MediaImage
import com.nelsul.albums.full.ui.TactileButton
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.time.LocalDate

/** A sheet in the album's colors. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun Sheet(p: AlbumPalette, onClose: () -> Unit, content: @Composable () -> Unit) {
	ModalBottomSheet(onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = p.surface, contentColor = p.text) {
		Box(Modifier.imePadding()) { content() }
	}
}

@Composable
private fun Field(value: String, onChange: (String) -> Unit, hint: String, p: AlbumPalette, modifier: Modifier = Modifier) {
	Box(modifier.fillMaxWidth().heightIn(min = 50.dp).clip(RoundedCornerShape(14.dp)).background(p.bg).padding(horizontal = 14.dp), contentAlignment = Alignment.CenterStart) {
		if (value.isEmpty()) Text(hint, style = Type.body, color = p.muted)
		BasicTextField(value, onChange, Modifier.fillMaxWidth().padding(vertical = 14.dp), textStyle = Type.body.copy(color = p.text), cursorBrush = SolidColor(p.accent))
	}
}

@Composable
private fun Chips(options: List<Pair<String, String>>, selected: String, p: AlbumPalette, onPick: (String) -> Unit) {
	FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
		options.forEach { (id, label) ->
			val on = id == selected
			Text(label, style = Type.label, color = if (on) p.accentInk else p.text,
				modifier = Modifier.heightIn(min = 44.dp).clip(CircleShape).background(if (on) p.accent else p.bg).selectable(on, role = Role.RadioButton) { onPick(id) }
					.padding(horizontal = 16.dp, vertical = 12.dp))
		}
	}
}

/**
 * Finding a place: one of the trip's places (right under the search, matched by name as you type), OpenStreetMap
 * search near the trip (through the API, free), or a Google Maps link from the clipboard.
 */
@Composable
private fun PlaceFinder(
	near: Pair<Double, Double>, existing: List<TripPlace>, p: AlbumPalette, onFound: (PlaceResult) -> Unit, onExisting: (TripPlace) -> Unit,
	/** The line under a trip's place (its days); the address when null. */
	detail: ((TripPlace) -> String)? = null,
) {
	var q by remember { mutableStateOf("") }
	var results by remember { mutableStateOf(emptyList<PlaceResult>()) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	LaunchedEffect(q) {
		if (q.trim().length < 2) { results = emptyList(); return@LaunchedEffect }
		delay(350)
		busy = true
		try { results = Api.searchPlaces(q.trim(), near.first, near.second); error = null } catch (e: ApiError) { error = e.message } finally { busy = false }
	}
	Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
		Field(q, { q = it.take(100) }, "Buscar lugar", p)
		if (busy) CircularProgressIndicator(Modifier.size(20.dp), color = p.text, strokeWidth = 2.dp)
		error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C)) }
		val mine = existing.filter { q.isBlank() || it.name.contains(q.trim(), ignoreCase = true) || fold(it.name).contains(fold(q.trim())) }
		if (mine.isNotEmpty()) {
			Text("Lugares da viagem", style = Type.label, color = p.muted, modifier = Modifier.padding(top = 4.dp))
			mine.forEach { pl -> Row2(pl.name, detail?.invoke(pl) ?: pl.address.ifEmpty { pl.categoryLabel }, p) { onExisting(pl) } }
		}
		results.forEach { r -> Row2(r.name, r.detail, p) { onFound(r) } }
		if (results.isNotEmpty()) Text("Resultados do OpenStreetMap", style = Type.small, color = p.muted)
		Row2("Colar link do Google Maps", "No Google Maps: Compartilhar › Copiar", p, icon = Icons.link) {
			val text = ctx.getSystemService(ClipboardManager::class.java)?.primaryClip?.getItemAt(0)?.coerceToText(ctx)?.toString().orEmpty()
			if (text.isBlank()) { error = "Copie o link no Google Maps primeiro."; return@Row2 }
			scope.launch {
				busy = true
				try { onFound(Api.placeFromLink(text)) } catch (e: ApiError) { error = e.message } finally { busy = false }
			}
		}
	}
}

/** Lowercase without accents: "Ópera" matches "opera". */
private fun fold(s: String) = java.text.Normalizer.normalize(s.lowercase(), java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")

@Composable
private fun Row2(title: String, detail: String, p: AlbumPalette, icon: androidx.compose.ui.graphics.vector.ImageVector = Icons.pin, onClick: () -> Unit) {
	Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(RoundedCornerShape(14.dp)).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 6.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
		Icon(icon, null, Modifier.size(20.dp), tint = p.link)
		Column(Modifier.padding(start = 12.dp)) {
			Text(title, style = Type.label.copy(fontSize = 15.sp), color = p.text)
			if (detail.isNotEmpty()) Text(detail, style = Type.small, color = p.muted, maxLines = 2)
		}
	}
}

private fun center(r: Roteiro): Pair<Double, Double> {
	val all = r.places.map { it.lat to it.lng } + r.stays.map { it.lat to it.lng }
	if (all.isEmpty()) return -15.78 to -47.93
	return all.sumOf { it.first } / all.size to all.sumOf { it.second } / all.size
}

/**
 * A stop on a day: a place (one of the trip's, found, or from a link), when, what kind, how we get there. Without a day
 * (from "Lugares"), a new place of the trip, put on a day now or later.
 */
@Composable
internal fun AddStopSheet(albumId: String, day: LocalDate?, days: List<LocalDate>, r: Roteiro, p: AlbumPalette, onClose: () -> Unit, onSaved: (Roteiro) -> Unit) {
	var found by remember { mutableStateOf<PlaceResult?>(null) }
	var existing by remember { mutableStateOf<TripPlace?>(null) }
	/** For a new place: the day to put it on, or none yet. */
	var chosenDay by remember { mutableStateOf<LocalDate?>(null) }
	val target = day ?: chosenDay
	var time by remember { mutableStateOf("") }
	var category by remember { mutableStateOf("passeio") }
	var transport by remember { mutableStateOf("") }
	var note by remember { mutableStateOf("") }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	Sheet(p, onClose) {
		Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
			Text(if (day != null) "Parada no dia ${days.indexOf(day) + 1}" else "Novo lugar", style = Type.heading, color = p.text)
			val name = existing?.name ?: found?.name
			// For a day: the trip's places, those on no day first.
			val tripPlaces = if (day == null) emptyList() else r.places.filter { r.daysOf(it.id).isEmpty() } + r.places.filter { r.daysOf(it.id).isNotEmpty() }
			if (name == null) PlaceFinder(center(r), tripPlaces, p, onFound = { found = it }, onExisting = { existing = it },
				detail = { pl -> r.daysOf(pl.id).let { on -> listOf(pl.categoryLabel, if (on.isEmpty()) "Sem dia" else RoteiroDays.list(on)).joinToString(" · ") } })
			else {
				Row(verticalAlignment = Alignment.CenterVertically) {
					Column(Modifier.weight(1f)) {
						Text(name, style = Type.label.copy(fontSize = 16.sp), color = p.text)
						(existing?.address ?: found?.detail)?.takeIf { it.isNotEmpty() }?.let { Text(it, style = Type.small, color = p.muted) }
					}
					Text("Trocar", style = Type.label, color = p.link, modifier = Modifier.clip(CircleShape).clickable { found = null; existing = null }.padding(12.dp))
				}
				if (day == null && days.isNotEmpty()) {
					Text("Dia", style = Type.label, color = p.muted)
					Chips(listOf("" to "Sem dia") + days.map { it.toString() to "${it.weekdayShort.lowercase().replaceFirstChar { c -> c.uppercase() }} ${it.short}" },
						chosenDay?.toString().orEmpty(), p) { chosenDay = Trips.parse(it) }
					Text("Dá para colocar o lugar nos dias depois, em Lugares.", style = Type.small, color = p.muted)
				}
				// An hour from a picker (written "9h", "14h30"), or none.
				val ctx = androidx.compose.ui.platform.LocalContext.current
				if (target != null) Row(verticalAlignment = Alignment.CenterVertically) {
					Text(if (time.isEmpty()) "Escolher horário (opcional)" else "Horário: $time", style = Type.label, color = if (time.isEmpty()) p.muted else p.text,
						modifier = Modifier.weight(1f).heightIn(min = 48.dp).clip(RoundedCornerShape(14.dp)).background(p.bg).clickable(role = androidx.compose.ui.semantics.Role.Button) {
							val now = com.nelsul.albums.core.Stops.minutes(time) ?: (10 * 60)
							android.app.TimePickerDialog(ctx, { _, h, m -> time = com.nelsul.albums.core.Stops.label(h * 60 + m) }, now / 60, now % 60, true).show()
						}.padding(horizontal = 14.dp, vertical = 14.dp))
					if (time.isNotEmpty()) Text("Tirar", style = Type.label, color = p.link,
						modifier = Modifier.clip(CircleShape).clickable(role = androidx.compose.ui.semantics.Role.Button, onClickLabel = "Tirar o horário") { time = "" }.padding(12.dp))
				}
				if (existing == null) Chips(listOf("passeio" to "Passeio", "comer" to "Comer", "outro" to "Outro"), category, p) { category = it }
				if (target != null) {
					Chips(listOf("" to "—", "a pé" to "A pé", "carro" to "Carro", "uber" to "Uber", "ônibus" to "Ônibus"), transport, p) { transport = it }
					Field(note, { note = it.take(300) }, "Anotação", p)
				}
				error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C)) }
				TactileButton(if (day == null) "Salvar" else "Adicionar", {
					if (busy) return@TactileButton
					busy = true
					scope.launch {
						try {
							val place = existing ?: found!!.let { f -> Api.addPlace(albumId, PlaceInput(name = f.name, category = category, address = f.detail, lat = f.lat, lng = f.lng, hours = f.hours, link = f.link)) }
							val on = target
							if (on == null) onSaved(Api.roteiro(albumId))
							else {
								// In time order among the day's stops (without a time, at the end).
								val day0 = r.stops(on)
								val at = com.nelsul.albums.core.Stops.insertionIndex(time, day0)
								val new = StopInput(time = time.trim(), placeId = place.id, transport = transport, note = note.trim())
								val stops = day0.map(::StopInput).toMutableList().apply { add(at, new) }
								onSaved(Api.putDay(albumId, on, stops))
							}
							onClose()
						} catch (e: ApiError) { error = e.message } finally { busy = false }
					}
				}, Modifier.fillMaxWidth(), fill = p.accent, edge = p.accentEdge, ink = p.accentInk, loading = busy)
			}
		}
	}
}

/** A place: its pictures, the album's photos taken there, and how to get there. The owner edits it. */
@Composable
internal fun PlaceSheet(
	album: Album, place: TripPlace, p: AlbumPalette, feed: List<Media>,
	onClose: () -> Unit, onPhoto: (String) -> Unit, onChanged: (TripPlace) -> Unit, onDeleted: () -> Unit,
	/** Opened from a stop of the day: whether we went, and the owner's "Fomos!". */
	visited: Boolean? = null, onVisit: (() -> Unit)? = null,
	/** The trip's days, those the place is on, and the owner putting it on a day or taking it off. */
	days: List<LocalDate> = emptyList(), on: List<LocalDate> = emptyList(), onDay: ((LocalDate, Boolean) -> Unit)? = null,
) {
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	var error by remember { mutableStateOf<String?>(null) }
	var busy by remember { mutableStateOf(false) }
	var removing by remember { mutableStateOf<String?>(null) }
	var choosing by remember { mutableStateOf(false) }
	var note by remember(place.id) { mutableStateOf(place.note) }
	val photos = place.photos.mapNotNull { id -> feed.firstOrNull { it.id == id } }
	val pickImages = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(12)) { uris ->
		if (uris.isEmpty()) return@rememberLauncherForActivityResult
		busy = true
		scope.launch {
			var latest = place
			var unread = 0
			error = null
			try {
				for (u in uris) {
					// One this phone can't open (a broken file, a format it doesn't know) is skipped, and said.
					val jpeg = withContext(Dispatchers.IO) {
						runCatching { AvatarImage.decode(ctx, u, 1600).let { b -> ByteArrayOutputStream().also { b.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray() } }.getOrNull()
					}
					if (jpeg == null) unread++ else latest = Api.addPlaceImage(album.id, place.id, jpeg)
				}
				if (unread > 0) error = when {
					uris.size == 1 -> "Não deu para ler essa imagem. Tente outra."
					unread == 1 -> "Não deu para ler uma das imagens. Tente outra."
					else -> "Não deu para ler $unread imagens. Tente outras."
				}
			} catch (e: ApiError) { error = e.message } finally {
				// What did get there shows, even when a later one failed.
				if (latest !== place) onChanged(latest)
				busy = false
			}
		}
	}
	Sheet(p, onClose) {
		Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
			if (place.images.isNotEmpty()) LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				items(place.images, key = { it.id }) { img ->
					Box(Modifier.width(260.dp).height(190.dp).clip(RoundedCornerShape(20.dp)).background(p.bg)
						.combinedClickable(onClick = {}, onLongClick = { if (album.isOwner) removing = img.id }, onLongClickLabel = "Apagar imagem")) {
						MediaImage(img.url, Modifier.fillMaxSize(), sizePx = 900)
					}
				}
			}
			Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
				Text(place.name, style = Type.title.copy(fontSize = 26.sp), color = p.text)
				Text(listOf(place.categoryLabel, place.address).filter { it.isNotEmpty() }.joinToString(" · "), style = Type.small, color = p.muted)
				if (place.hours.isNotEmpty()) Text("Horário: ${com.nelsul.albums.core.Hours.portuguese(place.hours)}", style = Type.small, color = p.muted)
			}
			// Wraps on a small screen or with big text, instead of cutting the second button.
			androidx.compose.foundation.layout.FlowRow(Modifier.padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
				Text("Como chegar", style = Type.button, color = p.accentInk, modifier = Modifier.height(48.dp).clip(CircleShape).background(p.accent)
					.clickable(role = Role.Button) { open(ctx, "https://www.google.com/maps/dir/?api=1&destination=${place.lat},${place.lng}") }.padding(horizontal = 20.dp, vertical = 13.dp))
				Text("Ver no Google Maps", style = Type.button, color = p.text, modifier = Modifier.height(48.dp).clip(CircleShape).background(p.bg)
					.clickable(role = Role.Button) { open(ctx, place.link.ifEmpty { "https://www.google.com/maps/search/?api=1&query=${place.lat},${place.lng}" }) }.padding(horizontal = 20.dp, vertical = 13.dp))
			}
			PlaceDays(days, on, p, if (album.isOwner) onDay else null)
			if (album.isOwner && onVisit != null && visited != null) {
				var went by remember(visited) { mutableStateOf(visited) }
				TactileButton(if (went) "Fomos! · desmarcar" else "Fomos!", { went = !went; onVisit() }, Modifier.padding(horizontal = 20.dp).fillMaxWidth(),
					fill = if (went) p.surface else p.pick, edge = if (went) p.line else p.pickEdge, ink = if (went) p.text else p.pickInk, icon = Icons.check)
			}
			if (album.isOwner) {
				Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
					Row2(if (busy) "Enviando…" else "Adicionar imagens do lugar", "Para ver o lugar antes de ir. Ficam só no roteiro, fora da galeria. Toque e segure uma imagem para apagar.", p, Icons.image) {
						if (!busy) pickImages.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
					}
					Field(note, { note = it.take(300) }, "Anotação (ex.: levar protetor)", p)
					if (note != place.note) Text("Salvar anotação", style = Type.label, color = p.link, modifier = Modifier.clip(CircleShape).clickable {
						scope.launch { try { onChanged(Api.updatePlace(album.id, place.id, PlaceInput(note = note.trim()))) } catch (e: ApiError) { error = e.message } }
					}.padding(12.dp))
				}
			} else if (place.note.isNotEmpty()) Text(place.note, style = Type.body, color = p.text, modifier = Modifier.padding(horizontal = 20.dp))
			Row(Modifier.padding(horizontal = 20.dp).padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Text("Fotos do lugar", style = Type.heading, color = p.text, modifier = Modifier.weight(1f))
				Text("Adicionar", style = Type.label, color = p.link, modifier = Modifier.clip(CircleShape).clickable { choosing = true }.padding(12.dp))
			}
			if (photos.isEmpty()) Text("As fotos do álbum tiradas aqui aparecem sozinhas. Você também pode escolher fotos do álbum.", style = Type.small, color = p.muted, modifier = Modifier.padding(horizontal = 20.dp))
			else FlowRow(Modifier.padding(horizontal = 18.dp), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp), maxItemsInEachRow = 3) {
				photos.forEach { m ->
					Box(Modifier.weight(1f).aspectRatio(1f).clip(RoundedCornerShape(10.dp)).background(p.bg).clickable { onPhoto(m.id) }) {
						MediaImage(m.gridUrl.ifEmpty { m.fullUrl }, Modifier.fillMaxSize(), sizePx = 360)
					}
				}
			}
			error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.padding(horizontal = 20.dp)) }
			var deleting by remember { mutableStateOf(false) }
			if (album.isOwner) Text("Apagar lugar", style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.padding(horizontal = 8.dp).clip(CircleShape).clickable(role = androidx.compose.ui.semantics.Role.Button) {
				deleting = true
			}.padding(12.dp))
			if (deleting) com.nelsul.albums.full.ui.Confirm("Apagar este lugar?", "Sai do Roteiro de todo mundo, com as imagens e os dias em que estava.", "Apagar",
				onConfirm = { scope.launch { try { Api.deletePlace(album.id, place.id); onDeleted() } catch (e: ApiError) { error = e.message } } },
				onDismiss = { deleting = false })
		}
	}
	removing?.let { id ->
		AlertDialog({ removing = null }, title = { Text("Apagar esta imagem?") },
			confirmButton = { TextButton({
				removing = null
				scope.launch { try { Api.deletePlaceImage(album.id, place.id, id); onChanged(place.copy(images = place.images.filterNot { it.id == id })) } catch (e: ApiError) { error = e.message } }
			}) { Text("Apagar", color = Color(0xFFFF9C9C)) } },
			dismissButton = { TextButton({ removing = null }) { Text("Cancelar") } })
	}
	if (choosing) AlbumPhotoChooser(feed, p, onClose = { choosing = false }) { ids ->
		choosing = false
		scope.launch {
			try {
				ids.forEach { Api.addPlacePhoto(album.id, place.id, it) }
				Api.roteiro(album.id).place(place.id)?.let(onChanged)
			} catch (e: ApiError) { error = e.message }
		}
	}
}

/** The days a place is on; the owner puts it on days and takes it off them here. */
@Composable
private fun PlaceDays(days: List<LocalDate>, on: List<LocalDate>, p: AlbumPalette, onDay: ((LocalDate, Boolean) -> Unit)?) {
	val label = if (on.isEmpty()) "Sem dia no roteiro" else "No roteiro: ${RoteiroDays.list(on)}"
	if (onDay == null || days.isEmpty()) {
		if (on.isNotEmpty()) Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
			Icon(Icons.calendar, null, Modifier.size(18.dp), tint = p.muted)
			Text(label, style = Type.label, color = p.text, modifier = Modifier.padding(start = 8.dp))
		}
		return
	}
	var menu by remember { mutableStateOf(false) }
	Box(Modifier.padding(horizontal = 20.dp)) {
		Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(CircleShape).background(p.bg).clickable(role = Role.Button, onClickLabel = "Escolher os dias") { menu = true }
			.padding(horizontal = 18.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
			Icon(Icons.calendar, null, Modifier.size(20.dp), tint = p.accent)
			Text(if (on.isEmpty()) "Colocar num dia" else label, style = Type.button, color = p.text, modifier = Modifier.padding(start = 10.dp).weight(1f))
			Icon(Icons.down, null, Modifier.size(18.dp), tint = p.muted)
		}
		androidx.compose.material3.DropdownMenu(menu, { menu = false }, containerColor = p.surface, shape = RoundedCornerShape(18.dp)) {
			Text("Em quais dias", style = Type.small, color = p.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
			days.forEachIndexed { i, d ->
				val isOn = d in on
				androidx.compose.material3.DropdownMenuItem({ Text(RoteiroDays.name(d, i), color = p.text) }, { menu = false; onDay(d, !isOn) },
					trailingIcon = { if (isOn) Icon(Icons.check, "No roteiro", tint = p.accent) })
			}
		}
	}
}

@Composable
private fun AlbumPhotoChooser(feed: List<Media>, p: AlbumPalette, onClose: () -> Unit, onDone: (List<String>) -> Unit) {
	var picked by remember { mutableStateOf(emptySet<String>()) }
	Sheet(p, onClose) {
		Column(Modifier.fillMaxWidth().padding(bottom = 20.dp)) {
			Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
				Text("Fotos do álbum", style = Type.heading, color = p.text, modifier = Modifier.weight(1f))
				Text(if (picked.isEmpty()) "Escolha" else "Adicionar ${picked.size}", style = Type.label, color = p.link,
					modifier = Modifier.clip(CircleShape).clickable(enabled = picked.isNotEmpty()) { onDone(picked.toList()) }.padding(12.dp))
			}
			androidx.compose.foundation.lazy.grid.LazyVerticalGrid(androidx.compose.foundation.lazy.grid.GridCells.Fixed(4), Modifier.fillMaxWidth().height(460.dp),
				contentPadding = PaddingValues(8.dp), horizontalArrangement = Arrangement.spacedBy(3.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
				items(feed.filter { !it.isVideo }.size) { i ->
					val m = feed.filter { !it.isVideo }[i]
					val on = m.id in picked
					Box(Modifier.aspectRatio(1f).background(p.bg).then(if (on) Modifier.border(3.dp, p.pick) else Modifier)
						.clickable(role = Role.Checkbox) { picked = if (on) picked - m.id else picked + m.id }) {
						MediaImage(m.gridUrl, Modifier.fillMaxSize(), sizePx = 240)
					}
				}
			}
		}
	}
}

/** Where we sleep: the stays, their nights and who's in each. The owner adds and edits them. */
@Composable
internal fun StaysSheet(album: Album, r: Roteiro, p: AlbumPalette, onClose: () -> Unit, onChanged: (Roteiro) -> Unit) {
	var editing by remember { mutableStateOf<TripStay?>(null) }
	var creating by remember { mutableStateOf(false) }
	Sheet(p, onClose) {
		Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
			Row(verticalAlignment = Alignment.CenterVertically) {
				Text("Onde vamos dormir", style = Type.heading, color = p.text, modifier = Modifier.weight(1f))
				if (album.isOwner) Text("Adicionar", style = Type.label, color = p.link, modifier = Modifier.clip(CircleShape).clickable { creating = true }.padding(12.dp))
			}
			if (r.stays.isEmpty()) Text("Nenhuma hospedagem ainda.", style = Type.body, color = p.muted)
			r.stays.forEach { s ->
				Row2("${s.kindLabel} · ${s.name}", nights(s), p, Icons.home) { if (album.isOwner) editing = s }
			}
		}
	}
	if (creating || editing != null) StayEditor(album, r, editing, p, onClose = { creating = false; editing = null }, onChanged = onChanged)
}

private fun nights(s: TripStay): String {
	val a = Trips.parse(s.checkIn)
	val b = Trips.parse(s.checkOut)
	if (a == null || b == null) return s.address
	val n = java.time.temporal.ChronoUnit.DAYS.between(a, b)
	return "${Trips.range(a, b)} · $n ${if (n == 1L) "noite" else "noites"}"
}

@Composable
private fun StayEditor(album: Album, r: Roteiro, stay: TripStay?, p: AlbumPalette, onClose: () -> Unit, onChanged: (Roteiro) -> Unit) {
	var kind by remember { mutableStateOf(stay?.kind ?: "casa") }
	var name by remember { mutableStateOf(stay?.name ?: "") }
	var spot by remember { mutableStateOf(stay?.let { PlaceResult(it.name, it.address, it.lat, it.lng, link = it.link) }) }
	val days = Trips.days(Trips.parse(album.startsOn), Trips.parse(album.endsOn ?: album.startsOn))
	var checkIn by remember { mutableStateOf(stay?.checkIn ?: days.firstOrNull()?.toString().orEmpty()) }
	var checkOut by remember { mutableStateOf(stay?.checkOut ?: days.lastOrNull()?.toString().orEmpty()) }
	var guests by remember { mutableStateOf(stay?.guests?.toSet() ?: emptySet()) }
	var members by remember { mutableStateOf(emptyList<Member>()) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	LaunchedEffect(album.id) { members = runCatching { Api.members(album.id) }.getOrDefault(emptyList()) }
	Sheet(p, onClose) {
		Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
			Text(if (stay == null) "Nova hospedagem" else "Hospedagem", style = Type.heading, color = p.text)
			Chips(listOf("casa" to "Casa", "hotel" to "Hotel", "airbnb" to "Airbnb"), kind, p) { kind = it }
			val s = spot
			if (s == null) PlaceFinder(center(r), emptyList(), p, onFound = { spot = it; if (name.isBlank()) name = it.name }, onExisting = {})
			else Row(verticalAlignment = Alignment.CenterVertically) {
				Column(Modifier.weight(1f)) {
					Text(s.name, style = Type.label, color = p.text)
					if (s.detail.isNotEmpty()) Text(s.detail, style = Type.small, color = p.muted)
				}
				Text("Trocar", style = Type.label, color = p.link, modifier = Modifier.clip(CircleShape).clickable { spot = null }.padding(12.dp))
			}
			Field(name, { name = it.take(80) }, "Nome (ex.: Airbnb da Lagoa)", p)
			if (days.isNotEmpty()) {
				Text("Chega", style = Type.label, color = p.muted)
				Chips(days.map { it.toString() to Trips.range(it, null) }, checkIn, p) { checkIn = it }
				Text("Sai", style = Type.label, color = p.muted)
				Chips((days + days.last().plusDays(1)).map { it.toString() to Trips.range(it, null) }, checkOut, p) { checkOut = it }
			}
			Text("Quem fica aqui", style = Type.label, color = p.muted)
			FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
				members.forEach { m ->
					val on = m.id in guests
					Text(m.name.ifEmpty { "@" + m.handle }, style = Type.label, color = if (on) p.pickInk else p.text,
						modifier = Modifier.heightIn(min = 44.dp).clip(CircleShape).background(if (on) p.pick else p.bg).clickable(role = Role.Checkbox) { guests = if (on) guests - m.id else guests + m.id }
							.padding(horizontal = 14.dp, vertical = 12.dp))
				}
			}
			Text("O roteiro de cada um começa e termina onde ele dorme. Ninguém marcado: vale para todos.", style = Type.small, color = p.muted)
			error?.let { Text(it, style = Type.label, color = Color(0xFFFF9C9C)) }
			TactileButton("Salvar", {
				val sp = spot ?: return@TactileButton
				busy = true
				scope.launch {
					try {
						val input = StayInput(kind, name.trim(), sp.detail, sp.lat, sp.lng, sp.link.orEmpty(), checkIn, checkOut, guests.toList())
						if (stay == null) Api.addStay(album.id, input) else Api.updateStay(album.id, stay.id, input)
						onChanged(Api.roteiro(album.id))
						onClose()
					} catch (e: ApiError) { error = e.message } finally { busy = false }
				}
			}, Modifier.fillMaxWidth(), fill = p.accent, edge = p.accentEdge, ink = p.accentInk, enabled = spot != null && name.isNotBlank(), loading = busy)
			var deleting by remember { mutableStateOf(false) }
			if (stay != null) Text("Apagar hospedagem", style = Type.label, color = Color(0xFFFF9C9C), modifier = Modifier.clip(CircleShape).clickable(role = androidx.compose.ui.semantics.Role.Button) {
				deleting = true
			}.padding(12.dp))
			if (deleting && stay != null) com.nelsul.albums.full.ui.Confirm("Apagar esta hospedagem?", "Sai do Roteiro de todo mundo.", "Apagar",
				onConfirm = { scope.launch { try { Api.deleteStay(album.id, stay.id); onChanged(Api.roteiro(album.id)); onClose() } catch (e: ApiError) { error = e.message } } },
				onDismiss = { deleting = false })
		}
	}
}

