package com.nelsul.albums.full.feature.people

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.full.Tuning
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.GhostButton
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.Type

/**
 * Perfil › Desempenho: how heavy the app lets itself be on this phone ([Tuning]), the same screen as on
 * iOS. Three choices at the top set everything; each piece below can be changed by itself. A phone with
 * little memory starts on "Leve".
 */
@Composable
fun PerformanceScreen(onBack: () -> Unit) {
	Column(Modifier.fillMaxSize().background(AppColors.bg).statusBarsPadding()) {
		Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
			Box(Modifier.width(88.dp)) { GlassIconButton(Icons.back, "Voltar", onBack) }
			Text("Desempenho", style = Type.heading, color = AppColors.text, textAlign = TextAlign.Center, modifier = Modifier.weight(1f).semantics { heading() })
			Box(Modifier.width(88.dp))
		}
		Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
			Header("Modo")
			Glass(Modifier.fillMaxWidth(), RoundedCornerShape(22.dp)) {
				Column {
					Preset(Tuning.Preset.Light, "Leve", "Para aparelhos mais antigos: fotos menores, sem efeitos.")
					Preset(Tuning.Preset.Balanced, "Equilibrado", "Fotos nítidas, com efeitos, usando menos memória.")
					Preset(Tuning.Preset.Full, "Completo", "Tudo no máximo, para aparelhos recentes.")
				}
			}
			Note(if (Tuning.modest) "Este aparelho tem pouca memória: o app começa no Leve. Se ele travar ou fechar sozinho, volte para o Leve."
				else "Se o app travar ou fechar sozinho, escolha o Leve.")

			Header("Ajustes")
			Glass(Modifier.fillMaxWidth(), RoundedCornerShape(22.dp)) {
				Column {
					Levels("Qualidade das fotos", listOf("Baixa", "Média", "Alta"), Tuning.quality) { Tuning.quality = it }
					Levels("Fotos na memória", listOf("Poucas", "Normal", "Muitas"), Tuning.memory) { Tuning.memory = it }
					Toggle("Efeitos visuais", Tuning.effects) { Tuning.effects = it }
				}
			}
			Note("Qualidade: a nitidez da foto em tela cheia e no Início; a original salva na galeria não muda. Memória: com poucas, o app pesa menos e baixa menos fotos de uma vez, e voltar a uma foto já vista pode demorar um instante. Efeitos: os fundos desfocados e a capa que se move ao rolar.")

			Glass(Modifier.fillMaxWidth().padding(top = 8.dp), RoundedCornerShape(22.dp)) { Toggle("Vídeos começam sozinhos", Tuning.autoplay) { Tuning.autoplay = it } }
			Note("Desligado, o vídeo só é baixado e tocado quando você toca nele: menos dados e bateria.")

			Glass(Modifier.fillMaxWidth().padding(top = 8.dp), RoundedCornerShape(22.dp)) { Toggle("Mapas", Tuning.maps) { Tuning.maps = it } }
			Note("O mapa das fotos, o do roteiro e \"Ver no mapa\". Desligado, o roteiro mostra só a lista do dia.")

			GhostButton("Voltar ao padrão deste aparelho", { Tuning.reset() }, Modifier.fillMaxWidth().padding(top = 12.dp))
		}
	}
}

@Composable
private fun Header(text: String) {
	Text(text, style = Type.label.copy(fontSize = 14.sp), color = AppColors.muted, modifier = Modifier.padding(start = 6.dp, top = 12.dp).semantics { heading() })
}

@Composable
private fun Note(text: String) {
	Text(text, style = Type.small.copy(fontWeight = FontWeight.Normal), color = AppColors.faint, modifier = Modifier.padding(horizontal = 6.dp))
}

@Composable
private fun Preset(p: Tuning.Preset, name: String, detail: String) {
	val on = Tuning.preset == p
	Row(Modifier.fillMaxWidth().selectable(on, role = Role.RadioButton) { Tuning.use(p) }.heightIn(min = 56.dp).padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
		Column(Modifier.weight(1f)) {
			Text(name, style = Type.body.copy(fontWeight = FontWeight.Bold, fontSize = 16.sp), color = AppColors.text)
			Text(detail, style = Type.small, color = AppColors.muted)
		}
		if (on) Icon(Icons.check, null, Modifier.padding(start = 10.dp).size(20.dp), tint = AppColors.live)
	}
}

/** One of three steps, as three chips: the picked one is the white pill. */
@Composable
private fun Levels(title: String, names: List<String>, value: Tuning.Level, onPick: (Tuning.Level) -> Unit) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp)) {
		Text(title, style = Type.body.copy(fontSize = 16.sp), color = AppColors.text)
		Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
			Tuning.Level.entries.forEachIndexed { i, level ->
				val on = level == value
				Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(CircleShape).background(if (on) AppColors.pill else AppColors.field).selectable(on, role = Role.RadioButton) { onPick(level) },
					contentAlignment = Alignment.Center) {
					Text(names[i], style = Type.label, color = if (on) AppColors.pillInk else AppColors.text)
				}
			}
		}
	}
}

@Composable
private fun Toggle(title: String, value: Boolean, onChange: (Boolean) -> Unit) {
	Row(Modifier.fillMaxWidth().toggleable(value, role = Role.Switch, onValueChange = onChange).heightIn(min = 56.dp).padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
		Text(title, style = Type.body.copy(fontSize = 16.sp), color = AppColors.text, modifier = Modifier.weight(1f))
		Switch(value, null, colors = SwitchDefaults.colors(checkedTrackColor = AppColors.live, checkedThumbColor = AppColors.bg, uncheckedTrackColor = AppColors.field, uncheckedThumbColor = AppColors.muted, uncheckedBorderColor = AppColors.glassLine))
	}
}
