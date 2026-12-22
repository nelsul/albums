package com.nelsul.albums.full.feature.create

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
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
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.feature.album.Confetti
import com.nelsul.albums.full.feature.album.Snow
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.TactileButton
import com.nelsul.albums.full.ui.TripColors
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.updateAlbum
import com.nelsul.albums.core.newInviteCode
import androidx.compose.foundation.layout.heightIn
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset

/**
 * A new album of any kind, or the owner editing one: kind, name, dates and where, in the kind's own look.
 * Changing the kind keeps everything (a trip's Roteiro stays on the server and is back when it's a trip
 * again). Editing also makes a new invite code (the old links stop working) and deletes the album.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AlbumFormScreen(editing: Album? = null, onBack: () -> Unit, onDone: (String) -> Unit, onExpired: () -> Unit, onDeleted: () -> Unit = {}) {
	var kind by rememberSaveable { mutableStateOf(editing?.albumKind ?: AlbumKind.Trip) }
	var title by rememberSaveable { mutableStateOf(editing?.title ?: "") }
	var place by rememberSaveable { mutableStateOf(editing?.place ?: "") }
	var start by rememberSaveable { mutableStateOf(editing?.startsOn) }
	var end by rememberSaveable { mutableStateOf(editing?.endsOn) }
	var picking by remember { mutableStateOf(false) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	var note by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val focus = LocalFocusManager.current
	val p = paletteOf(kind)
	val datesNeeded = kind == AlbumKind.Trip

	fun save() {
		if (busy) return
		busy = true; error = null
		scope.launch {
			try {
				if (editing != null) {
					// The kind only when it changed. Nothing else goes with it: the dates, the place and (on the
					// server) the Roteiro stay, so a trip turned into something else is a trip again later.
					val a = Api.updateAlbum(editing.id, title.trim(), place.trim(), start, end ?: start, kind = kind.id.takeIf { kind != editing.albumKind })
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
				Text(if (editing != null) "Editar álbum" else "Novo álbum", style = Type.title, color = p.text, modifier = Modifier.padding(start = 12.dp))
			}
			run {
				// The kind sets the album's look, so it's picked first and the screen takes its colors.
				// Cards in each kind's own colors: the look the album will have inside.
				androidx.compose.foundation.lazy.LazyRow(Modifier.padding(top = 18.dp).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
					items(AlbumKind.entries.size) { i ->
						val k = AlbumKind.entries[i]
						val on = k == kind
						val kp = paletteOf(k)
						Box(
							Modifier.size(112.dp, 84.dp).clip(RoundedCornerShape(18.dp)).background(com.nelsul.albums.full.ui.kindBrush(k))
								.border(if (on) 3.dp else 1.dp, if (on) kp.pick else p.line, RoundedCornerShape(18.dp))
								.selectable(on, role = Role.RadioButton) { kind = k },
						) {
							// The cover's decoration too, as inside the album, above the name so it stays easy to read.
							val above = Modifier.fillMaxWidth().fillMaxHeight(0.62f)
							if (kp.confetti) Confetti(above)
							if (kp.snow) Snow(above)
							Text(k.label, style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = androidx.compose.ui.graphics.Color.White, maxLines = 2,
								modifier = Modifier.align(Alignment.BottomStart).padding(10.dp))
							if (on) Icon(Icons.check, null, Modifier.align(Alignment.TopEnd).padding(10.dp).size(18.dp), tint = androidx.compose.ui.graphics.Color.White)
						}
					}
				}
			}
			if (editing != null && kind != editing.albumKind) Text(
				if (editing.albumKind == AlbumKind.Trip) "O roteiro, os lugares e as datas da viagem ficam guardados: voltam se o álbum voltar a ser Viagem."
				else "Muda só o visual do álbum. As fotos, as pessoas e tudo o mais continuam.",
				style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.padding(top = 10.dp, start = 4.dp))
			Spacer(Modifier.height(20.dp))

			Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(p.surface).border(1.dp, p.line, RoundedCornerShape(22.dp))) {
				Field(if (kind == AlbumKind.Trip) "Nome da viagem" else "Nome do álbum", title, { title = it.take(80) }, hint(kind), p, big = true)
				Box(Modifier.fillMaxWidth().height(1.dp).background(p.line))
				Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Escolher as datas") { focus.clearFocus(); picking = true }) {
					DateCell(if (kind == AlbumKind.Trip) "Ida" else "Começa", start, p, Modifier.weight(1f))
					Box(Modifier.width1().height(64.dp).background(p.line))
					DateCell(if (kind == AlbumKind.Trip) "Volta" else "Termina", end, p, Modifier.weight(1f))
				}
				Box(Modifier.fillMaxWidth().height(1.dp).background(p.line))
				Field("Onde? (opcional)", place, { place = it.take(120) }, "Ex.: Calafate, Chaltén e Ushuaia", p)
			}
			Row(Modifier.padding(top = 10.dp, start = 4.dp), verticalAlignment = Alignment.CenterVertically) {
				Text(
					if (kind == AlbumKind.Trip) "Com as datas, cada dia da viagem vira um cartão e as fotos se organizam sozinhas." else "As datas são opcionais.",
					style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.weight(1f),
				)
				if (start != null && !datesNeeded) Text("Sem datas", style = Type.label, color = p.link,
					modifier = Modifier.clip(CircleShape).clickable(role = Role.Button) { start = null; end = null }.padding(12.dp))
			}
			if (editing != null) {
				Spacer(Modifier.height(18.dp))
				var asking by remember { mutableStateOf(false) }
				Text("Gerar novo código de convite", style = Type.label, color = p.text,
					modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(RoundedCornerShape(18.dp)).background(p.surface)
						.clickable(role = Role.Button) { asking = true }.padding(horizontal = 16.dp, vertical = 16.dp))
				if (asking) com.nelsul.albums.full.ui.Confirm("Gerar um novo código?", "O código atual e os convites já mandados param de funcionar. Quem já está no álbum continua.", "Gerar",
					onConfirm = {
						scope.launch {
							try {
								val code = Api.newInviteCode(editing.id)
								Repo.put((Repo.albums.value?.firstOrNull { it.id == editing.id } ?: editing).copy(inviteCode = code))
								note = "Novo código: $code"
							} catch (e: ApiError) { error = e.message }
						}
					},
					onDismiss = { asking = false })
				Text(note ?: "O código e os links compartilhados antes param de funcionar. Quem já está no álbum continua.",
					style = Type.small.copy(fontWeight = FontWeight.Normal), color = if (note != null) p.text else p.muted, modifier = Modifier.padding(top = 8.dp, start = 4.dp))
			}
			error?.let { Text(it, style = Type.label, color = androidx.compose.ui.graphics.Color(0xFFFF9C9C), modifier = Modifier.padding(top = 12.dp, start = 4.dp)) }
			if (editing != null) {
				var erasing by remember { mutableStateOf(false) }
				Spacer(Modifier.height(18.dp))
				Text("Apagar álbum", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = androidx.compose.ui.graphics.Color(0xFFFF9C9C),
					modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(RoundedCornerShape(18.dp)).background(p.surface)
						.clickable(role = Role.Button) { erasing = true }.padding(horizontal = 16.dp, vertical = 16.dp))
				Text("Apaga o álbum para todo mundo, com as fotos, os vídeos e o roteiro.",
					style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.padding(top = 8.dp, start = 4.dp))
				if (erasing) com.nelsul.albums.full.ui.EraseAlbumDialog(editing, onDismiss = { erasing = false }, onDone = onDeleted,
					onFailed = { e -> if (e.isUnauthorized) onExpired() else error = e.message })
			}
			Spacer(Modifier.height(24.dp))
		}
		// Below the fields, not over them: with the keyboard open, the fields scroll above the button.
		TactileButton(if (editing != null) "Salvar" else "Criar álbum", ::save, Modifier.padding(16.dp).fillMaxWidth(),
			fill = p.accent, edge = p.accentEdge, ink = p.accentInk, enabled = title.isNotBlank() && (!datesNeeded || start != null || editing != null), loading = busy)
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
					// Again in here: a dialog is a window of its own and starts from the phone's language ("Today, segunda-feira").
					androidx.compose.runtime.CompositionLocalProvider(
						androidx.compose.ui.platform.LocalConfiguration provides conf,
						androidx.compose.ui.platform.LocalContext provides ptCtx,
						androidx.compose.ui.platform.LocalResources provides ptCtx.resources,
					) { DateRangePicker(
						state, Modifier.height(480.dp),
						colors = DatePickerDefaults.colors(todayContentColor = p.accentText, todayDateBorderColor = p.accentText),
						title = { Text("Datas", Modifier.padding(start = 24.dp, top = 16.dp)) },
						headline = {
							fun fmt(ms: Long?) = ms?.let { Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().format(java.time.format.DateTimeFormatter.ofPattern("d 'de' MMM", java.util.Locale.forLanguageTag("pt-BR"))) }
							Text("${fmt(state.selectedStartDateMillis) ?: "Início"} – ${fmt(state.selectedEndDateMillis) ?: "Fim"}",
								Modifier.padding(start = 24.dp, end = 12.dp, bottom = 12.dp), style = MaterialTheme.typography.headlineSmall, maxLines = 1)
						},
						showModeToggle = false,
					) }
				}
			}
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

private fun Modifier.width1() = this.then(Modifier.size(width = 1.dp, height = 64.dp))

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
			color = if (value == null) p.link else p.text,
		)
	}
}
