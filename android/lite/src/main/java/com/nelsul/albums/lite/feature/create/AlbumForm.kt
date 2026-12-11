package com.nelsul.albums.lite.feature.create

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DateRangePicker
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.rememberDateRangePickerState
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.NewAlbum
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.updateAlbum
import com.nelsul.albums.lite.feature.album.AlbumPalette
import com.nelsul.albums.lite.feature.album.paletteOf
import com.nelsul.albums.lite.ui.AppColors
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.TactileButton
import com.nelsul.albums.lite.ui.Type
import com.nelsul.albums.lite.ui.kindBrush
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

private val kinds = AlbumKind.entries

/**
 * A new album of any kind, or the owner editing one (`albumId`): the kind, name, dates and where, in the look
 * the album will have inside (trips in blue, Christmas in pine green and red, the other kinds in the app's colors).
 * Dates are optional.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AlbumFormScreen(albumId: String? = null, onBack: () -> Unit, onDone: (String) -> Unit, onExpired: () -> Unit) {
	val albums by Repo.albums.collectAsState()
	val editing = albumId?.let { id -> albums?.firstOrNull { it.id == id } }
	var kind by rememberSaveable { mutableStateOf(editing?.albumKind ?: AlbumKind.Trip) }
	var title by rememberSaveable { mutableStateOf(editing?.title ?: "") }
	var place by rememberSaveable { mutableStateOf(editing?.place ?: "") }
	var start by rememberSaveable { mutableStateOf(editing?.startsOn) }
	var end by rememberSaveable { mutableStateOf(editing?.endsOn ?: editing?.startsOn) }
	var picking by remember { mutableStateOf(false) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val focus = LocalFocusManager.current
	val p = paletteOf(kind)
	val trip = kind == AlbumKind.Trip

	fun save() {
		if (busy) return
		busy = true; error = null
		scope.launch {
			try {
				if (albumId != null) {
					val a = Api.updateAlbum(albumId, title.trim(), place.trim(), start, end ?: start, editing?.kindChange(kind))
					Repo.put(a)
					onDone(a.id)
				} else {
					val a = Api.createAlbum(NewAlbum(kind.id, title.trim(), place.trim(), start, end ?: start))
					Repo.albums.value = listOf(a) + Repo.albums.value.orEmpty()
					onDone(a.id)
				}
			} catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { busy = false }
		}
	}

	Column(Modifier.fillMaxSize().background(p.bg).statusBarsPadding().navigationBarsPadding().imePadding()) {
		Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
			Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Box(Modifier.size(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button, onClickLabel = "Cancelar", onClick = onBack), contentAlignment = Alignment.Center) {
					Icon(Icons.close, "Cancelar", Modifier.size(20.dp), tint = p.text)
				}
				Text(if (albumId != null) "Editar álbum" else "Novo álbum", style = Type.title, color = p.text, modifier = Modifier.padding(start = 12.dp))
			}

			// The kind sets the album's look, so it comes first: all of them in sight, in rows of three.
			Text("Tipo", style = Type.small, color = p.muted, modifier = Modifier.padding(top = 18.dp, bottom = 8.dp, start = 4.dp))
			kinds.chunked(3).forEach { row ->
				Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
					row.forEach { k -> KindCard(k, k == kind, p, Modifier.weight(1f)) { kind = k } }
					// A short last row keeps the cards' width, as in a grid.
					repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
				}
			}
			Spacer(Modifier.height(12.dp))

			Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(p.surface).border(1.dp, p.line, RoundedCornerShape(22.dp))) {
				Field(if (trip) "Nome da viagem" else "Nome do álbum", title, { title = it.take(80) }, hint(kind), p, big = true)
				Box(Modifier.fillMaxWidth().height(1.dp).background(p.line))
				Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Escolher as datas") { focus.clearFocus(); picking = true }) {
					DateCell(if (trip) "Ida" else "Começa", start, p, Modifier.weight(1f))
					Box(Modifier.size(width = 1.dp, height = 64.dp).background(p.line))
					DateCell(if (trip) "Volta" else "Termina", end, p, Modifier.weight(1f))
				}
				Box(Modifier.fillMaxWidth().height(1.dp).background(p.line))
				Field(if (trip) "Para onde? (opcional)" else "Onde? (opcional)", place, { place = it.take(120) }, placeHint(kind), p)
			}
			Row(Modifier.padding(top = 10.dp, start = 4.dp), verticalAlignment = Alignment.CenterVertically) {
				Text(
					if (trip) "Com as datas, cada dia da viagem vira um cartão e as fotos se organizam sozinhas." else "As datas são opcionais.",
					style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.weight(1f),
				)
				if (start != null) Text("Sem datas", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.link,
					modifier = Modifier.clip(CircleShape).clickable(role = Role.Button) { start = null; end = null }.padding(horizontal = 12.dp, vertical = 13.dp))
			}
			error?.let { Text(it, style = Type.label, color = AppColors.error, modifier = Modifier.padding(top = 12.dp, start = 4.dp)) }
			Spacer(Modifier.height(24.dp))
		}
		// Below the fields, not over them: with the keyboard open, the fields scroll above the button.
		TactileButton(
			if (albumId != null) "Salvar" else if (trip) "Criar viagem" else "Criar álbum", ::save, Modifier.padding(16.dp).fillMaxWidth(),
			fill = p.accent, edge = p.accentEdge, ink = p.accentInk, enabled = title.isNotBlank() && (albumId == null || editing != null), loading = busy,
		)
	}

	if (picking) {
		// The calendar in Portuguese whatever the phone's language: months, weekdays and its own labels.
		val conf = android.content.res.Configuration(androidx.compose.ui.platform.LocalConfiguration.current).apply { setLocale(java.util.Locale.forLanguageTag("pt-BR")) }
		val ctx = androidx.compose.ui.platform.LocalContext.current
		val ptCtx = remember(conf) { ctx.createConfigurationContext(conf) }
		androidx.compose.runtime.CompositionLocalProvider(
			androidx.compose.ui.platform.LocalConfiguration provides conf,
			androidx.compose.ui.platform.LocalContext provides ptCtx,
			androidx.compose.ui.platform.LocalResources provides ptCtx.resources,
		) {
			val state = rememberDateRangePickerState(
				initialSelectedStartDateMillis = start?.let { LocalDate.parse(it).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() },
				initialSelectedEndDateMillis = end?.let { LocalDate.parse(it).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() },
			)
			MaterialTheme(darkColorScheme(primary = p.accent, onPrimary = p.accentInk, surface = p.surface, onSurface = p.text, surfaceContainerHigh = p.surface)) {
				// The accent fills the picked days; words and today's outline take p.accentText, which reads as small text
				// on the surface (Christmas red doesn't).
				val words = ButtonDefaults.textButtonColors(contentColor = p.accentText)
				DatePickerDialog(
					onDismissRequest = { picking = false },
					confirmButton = {
						TextButton(colors = words, onClick = {
							fun day(ms: Long?) = ms?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString() }
							start = day(state.selectedStartDateMillis)
							end = day(state.selectedEndDateMillis) ?: start
							picking = false
						}) { Text("Pronto") }
					},
					dismissButton = { TextButton(colors = words, onClick = { picking = false }) { Text("Cancelar") } },
				) {
					DateRangePicker(
						state, Modifier.height(480.dp),
						colors = DatePickerDefaults.colors(todayContentColor = p.accentText, todayDateBorderColor = p.accentText),
						title = { Text(if (trip) "Ida e volta" else "Datas", Modifier.padding(start = 24.dp, top = 16.dp)) },
						// Material's own headline and typing mode come in the phone's language: ours is in Portuguese.
						headline = {
							fun fmt(ms: Long?) = ms?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().format(java.time.format.DateTimeFormatter.ofPattern("d 'de' MMM", java.util.Locale.forLanguageTag("pt-BR"))) }
							Text("${fmt(state.selectedStartDateMillis) ?: (if (trip) "Ida" else "Início")} – ${fmt(state.selectedEndDateMillis) ?: (if (trip) "Volta" else "Fim")}",
								Modifier.padding(start = 24.dp, end = 12.dp, bottom = 12.dp), style = MaterialTheme.typography.headlineSmall, maxLines = 1)
						},
						showModeToggle = false,
					)
				}
			}
		}
	}
}

/** One kind, in the gradient its albums show before they have photos. */
@Composable
private fun KindCard(k: AlbumKind, on: Boolean, p: AlbumPalette, modifier: Modifier, onPick: () -> Unit) {
	val shape = RoundedCornerShape(16.dp)
	Box(
		modifier.height(64.dp).clip(shape).background(kindBrush(k))
			.border(if (on) 3.dp else 1.dp, if (on) p.pick else p.line, shape)
			.selectable(on, role = Role.RadioButton, onClick = onPick).padding(horizontal = 10.dp, vertical = 8.dp),
		contentAlignment = Alignment.BottomStart,
	) {
		// A dark wash behind the name, so it reads on the light gradients too.
		Text(k.label, style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = Color.White, maxLines = 2,
			modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(Color(0x66000000)).padding(horizontal = 5.dp, vertical = 1.dp))
		if (on) Box(Modifier.align(Alignment.TopEnd).size(20.dp).clip(CircleShape).background(p.pick), contentAlignment = Alignment.Center) {
			Icon(Icons.check, null, Modifier.size(13.dp), tint = p.pickInk)
		}
	}
}

private fun hint(k: AlbumKind) = when (k) {
	AlbumKind.Trip -> "Ex.: Patagônia"
	AlbumKind.Wedding -> "Ex.: Casamento da Ana e do Bruno"
	AlbumKind.Birthday -> "Ex.: 30 da Carla"
	AlbumKind.DayOut -> "Ex.: Piquenique no parque"
	AlbumKind.NightOut -> "Ex.: Show de sexta"
	AlbumKind.Christmas -> "Ex.: Amigo oculto da família"
	AlbumKind.Other -> "Ex.: Formatura"
}

private fun placeHint(k: AlbumKind) = when (k) {
	AlbumKind.Trip -> "Ex.: Calafate, Chaltén e Ushuaia"
	AlbumKind.Wedding -> "Ex.: Fazenda Santa Clara"
	AlbumKind.Birthday -> "Ex.: Casa da Carla"
	AlbumKind.DayOut -> "Ex.: Parque Barigui"
	AlbumKind.NightOut -> "Ex.: Ópera de Arame"
	AlbumKind.Christmas -> "Ex.: Casa da vó"
	AlbumKind.Other -> "Ex.: Teatro Guaíra"
}

@Composable
private fun Field(label: String, value: String, onChange: (String) -> Unit, hint: String, p: AlbumPalette, big: Boolean = false) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
		Text(label, style = Type.small, color = p.muted)
		Box(Modifier.padding(top = 4.dp)) {
			if (value.isEmpty()) Text(hint, style = (if (big) Type.heading else Type.body), color = p.muted.copy(alpha = 0.6f))
			BasicTextField(
				value, onChange, Modifier.fillMaxWidth(),
				textStyle = (if (big) Type.heading.copy(fontWeight = FontWeight.ExtraBold) else Type.body).copy(color = p.text),
				singleLine = true, cursorBrush = SolidColor(p.accent),
				keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Next),
			)
		}
	}
}

@Composable
private fun DateCell(label: String, value: String?, p: AlbumPalette, modifier: Modifier) {
	Column(modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
		Text(label, style = Type.small, color = p.muted)
		Text(
			value?.let { Trips.range(LocalDate.parse(it), null) + " " + LocalDate.parse(it).year } ?: "Escolher",
			style = Type.body.copy(fontSize = 15.sp, fontWeight = FontWeight.SemiBold),
			color = if (value == null) p.accentText else p.text,
		)
	}
}
