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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
import com.nelsul.albums.core.Trips
import com.nelsul.albums.lite.Repo
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.TactileButton
import com.nelsul.albums.lite.ui.TripColors
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

/** A new trip: name, dates and where. Already in the trip's look (Cotinha in blue). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NewTripScreen(onBack: () -> Unit, onCreated: (String) -> Unit, onExpired: () -> Unit) {
	var title by rememberSaveable { mutableStateOf("") }
	var place by rememberSaveable { mutableStateOf("") }
	var start by rememberSaveable { mutableStateOf<String?>(null) }
	var end by rememberSaveable { mutableStateOf<String?>(null) }
	var picking by remember { mutableStateOf(false) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val focus = LocalFocusManager.current

	fun create() {
		if (busy) return
		busy = true; error = null
		scope.launch {
			try {
				val a = Api.createAlbum(NewAlbum(AlbumKind.Trip.id, title.trim(), place.trim(), start, end))
				Repo.albums.value = listOf(a) + Repo.albums.value.orEmpty()
				onCreated(a.id)
			} catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { busy = false }
		}
	}

	Column(Modifier.fillMaxSize().background(TripColors.bg).statusBarsPadding().navigationBarsPadding().imePadding()) {
		Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
			Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Box(Modifier.size(44.dp).clip(CircleShape).background(TripColors.surface).clickable(role = Role.Button, onClickLabel = "Cancelar", onClick = onBack), contentAlignment = Alignment.Center) {
					Icon(Icons.close, "Cancelar", Modifier.size(20.dp), tint = TripColors.text)
				}
				Text("Nova viagem", style = Type.title, color = TripColors.text, modifier = Modifier.padding(start = 12.dp))
			}
			Spacer(Modifier.height(20.dp))

			Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(TripColors.surface).border(1.dp, TripColors.line, RoundedCornerShape(22.dp))) {
				Field("Nome da viagem", title, { title = it.take(80) }, "Ex.: Patagônia", big = true)
				Box(Modifier.fillMaxWidth().height(1.dp).background(TripColors.line))
				Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Escolher as datas") { focus.clearFocus(); picking = true }) {
					DateCell("Ida", start, Modifier.weight(1f))
					Box(Modifier.width1().height(64.dp).background(TripColors.line))
					DateCell("Volta", end, Modifier.weight(1f))
				}
				Box(Modifier.fillMaxWidth().height(1.dp).background(TripColors.line))
				Field("Para onde? (opcional)", place, { place = it.take(120) }, "Ex.: Calafate, Chaltén e Ushuaia")
			}
			Text(
				"Com as datas, cada dia da viagem vira um cartão e as fotos se organizam sozinhas.",
				style = Type.small.copy(fontWeight = FontWeight.Normal), color = TripColors.muted, modifier = Modifier.padding(top = 10.dp, start = 4.dp),
			)
			error?.let { Text(it, style = Type.label, color = androidx.compose.ui.graphics.Color(0xFFFF9C9C), modifier = Modifier.padding(top = 12.dp, start = 4.dp)) }
			Spacer(Modifier.height(24.dp))
		}
		// Below the fields, not over them: with the keyboard open, the fields scroll above the button.
		TactileButton("Criar viagem", ::create, Modifier.padding(16.dp).fillMaxWidth(), enabled = title.isNotBlank(), loading = busy)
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
			MaterialTheme(darkColorScheme(primary = TripColors.accent, onPrimary = TripColors.accentInk, surface = TripColors.surface, onSurface = TripColors.text, surfaceContainerHigh = TripColors.surface)) {
				DatePickerDialog(
					onDismissRequest = { picking = false },
					confirmButton = {
						TextButton(onClick = {
							fun day(ms: Long?) = ms?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString() }
							start = day(state.selectedStartDateMillis)
							end = day(state.selectedEndDateMillis) ?: start
							picking = false
						}) { Text("Pronto") }
					},
					dismissButton = { TextButton(onClick = { picking = false }) { Text("Cancelar") } },
				) {
					DateRangePicker(
						state, Modifier.height(480.dp),
						title = { Text("Ida e volta", Modifier.padding(start = 24.dp, top = 16.dp)) },
						// Material's own headline and typing mode come in the phone's language: ours is in Portuguese.
						headline = {
							fun fmt(ms: Long?) = ms?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().format(java.time.format.DateTimeFormatter.ofPattern("d 'de' MMM", java.util.Locale.forLanguageTag("pt-BR"))) }
							Text("${fmt(state.selectedStartDateMillis) ?: "Ida"} – ${fmt(state.selectedEndDateMillis) ?: "Volta"}",
								Modifier.padding(start = 24.dp, end = 12.dp, bottom = 12.dp), style = MaterialTheme.typography.headlineSmall, maxLines = 1)
						},
						showModeToggle = false,
					)
				}
			}
		}
	}
}

private fun Modifier.width1() = this.then(Modifier.size(width = 1.dp, height = 64.dp))

@Composable
private fun Field(label: String, value: String, onChange: (String) -> Unit, hint: String, big: Boolean = false) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
		Text(label, style = Type.small, color = TripColors.muted)
		Box(Modifier.padding(top = 4.dp)) {
			if (value.isEmpty()) Text(hint, style = (if (big) Type.heading else Type.body), color = TripColors.muted.copy(alpha = 0.6f))
			BasicTextField(
				value, onChange, Modifier.fillMaxWidth(),
				textStyle = (if (big) Type.heading.copy(fontWeight = FontWeight.ExtraBold) else Type.body).copy(color = TripColors.text),
				singleLine = true, cursorBrush = SolidColor(TripColors.accent),
				keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Next),
			)
		}
	}
}

@Composable
private fun DateCell(label: String, value: String?, modifier: Modifier) {
	Column(modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
		Text(label, style = Type.small, color = TripColors.muted)
		Text(
			value?.let { Trips.range(LocalDate.parse(it), null) + " " + LocalDate.parse(it).year } ?: "Escolher",
			style = Type.body.copy(fontSize = 15.sp, fontWeight = FontWeight.SemiBold),
			color = if (value == null) TripColors.accent else TripColors.text,
		)
	}
}
