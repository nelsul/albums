package com.nelsul.albums.full.feature.people

import android.text.format.Formatter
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
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.SingletonImageLoader
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.KeptPhotos
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.coverOf
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Confirm
import com.nelsul.albums.full.ui.Cover
import com.nelsul.albums.full.ui.GhostButton
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Perfil › Armazenamento, the same screen as iOS: whether the photos seen stay on this phone, album
 * by album, how much room they take, and removing them ([KeptPhotos]). The cache the rest goes to is
 * shown too.
 */
@Composable
fun StorageScreen(onBack: () -> Unit) {
	val ctx = LocalContext.current
	val scope = rememberCoroutineScope()
	val albums by Repo.albums.collectAsState()
	val covers by Repo.covers.collectAsState()
	/** Bytes kept per album; null until counted. */
	var usage by remember { mutableStateOf<Map<String, Long>?>(null) }
	var cache by remember { mutableLongStateOf(0L) }
	var keepAll by remember { mutableStateOf(KeptPhotos.keepByDefault) }
	/** Bumped when a choice changes: the rows read [KeptPhotos] again. */
	var changes by remember { mutableIntStateOf(0) }
	var clearingAll by remember { mutableStateOf(false) }
	var clearing by remember { mutableStateOf<Album?>(null) }
	val total = usage?.values?.sum() ?: 0L
	fun size(bytes: Long) = Formatter.formatShortFileSize(ctx, bytes)

	suspend fun reload() {
		usage = KeptPhotos.usage()
		cache = withContext(Dispatchers.IO) { SingletonImageLoader.get(ctx).diskCache?.size ?: 0L }
	}
	LaunchedEffect(Unit) { reload() }

	Column(Modifier.fillMaxSize().background(AppColors.bg).statusBarsPadding()) {
		Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
			Box(Modifier.width(88.dp)) { GlassIconButton(Icons.back, "Voltar", onBack) }
			Text("Armazenamento", style = Type.heading, color = AppColors.text, textAlign = TextAlign.Center, modifier = Modifier.weight(1f).semantics { heading() })
			Box(Modifier.width(88.dp))
		}
		Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
			Glass(Modifier.fillMaxWidth().padding(top = 8.dp), RoundedCornerShape(22.dp)) {
				Toggle("Guardar as fotos que eu vejo", keepAll) { on ->
					keepAll = on
					scope.launch { KeptPhotos.setKeepByDefault(on); changes++; reload() }
				}
			}
			Note("As fotos que aparecem na tela ficam neste aparelho e abrem na hora da próxima vez, mesmo sem internet. Dos vídeos, só a miniatura. Desligar apaga daqui o que estava guardado; no álbum, nada muda.")

			Header(if (total == 0L) "Álbuns" else "Álbuns · ${size(total)} neste aparelho")
			if (!albums.isNullOrEmpty()) Glass(Modifier.fillMaxWidth(), RoundedCornerShape(22.dp)) {
				Column {
					albums.orEmpty().forEach { a ->
						// Read here, not in the switch: the row is drawn again when `changes` moves.
						val on = remember(changes, a.id) { KeptPhotos.keeps(a.id) }
						val bytes = usage?.get(a.id) ?: 0L
						Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 12.dp, end = 12.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
							val set: (Boolean) -> Unit = { now -> scope.launch { KeptPhotos.setKeeps(a.id, now); changes++; reload() } }
							Row(Modifier.weight(1f).toggleable(on, role = Role.Switch, onValueChange = set), verticalAlignment = Alignment.CenterVertically) {
								Cover(a.albumKind, coverOf(a, covers), Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)), sizePx = 132)
								Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
									Text(a.title, style = Type.body.copy(fontWeight = FontWeight.Bold, fontSize = 16.sp), color = AppColors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
									Text(if (bytes > 0) size(bytes) else "Nada guardado", style = Type.small, color = AppColors.muted)
								}
							}
							// The bin, in sight, in the color of things that delete; before the switch, so the switches line up.
							// Only what's kept of this album goes; its choice stays.
							if (bytes > 0) Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Apagar o que está guardado de ${a.title}") { clearing = a }, contentAlignment = Alignment.Center) {
								Box(Modifier.size(36.dp).clip(CircleShape).background(AppColors.error.copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
									Icon(Icons.trash, "Apagar o que está guardado de ${a.title}", Modifier.size(18.dp), tint = AppColors.error)
								}
							}
							Switch(on, set, Modifier.padding(start = 6.dp), colors = switchColors())
						}
					}
				}
			}
			Note("Escolha álbum por álbum. A lixeira apaga só o que está guardado daquele álbum; o álbum continua guardando o que você vir depois.")

			GhostButton("Apagar tudo o que está guardado", { clearingAll = true }, Modifier.fillMaxWidth().padding(top = 8.dp), color = AppColors.error, enabled = total > 0)

			Header("Cache temporário")
			Glass(Modifier.fillMaxWidth(), RoundedCornerShape(22.dp)) {
				Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
					Text(if (cache == 0L) "Vazio" else size(cache), style = Type.body.copy(fontSize = 16.sp), color = AppColors.text, modifier = Modifier.weight(1f))
					Text("Limpar", style = Type.label.copy(fontWeight = FontWeight.Bold), color = if (cache > 0) AppColors.text else AppColors.faint,
						modifier = Modifier.heightIn(min = 44.dp).clip(CircleShape).clickable(enabled = cache > 0, role = Role.Button, onClickLabel = "Limpar o cache") {
							scope.launch { withContext(Dispatchers.IO) { SingletonImageLoader.get(ctx).diskCache?.clear() }; reload() }
						}.padding(horizontal = 12.dp, vertical = 12.dp))
				}
			}
			Note("O resto do que o app baixa (capas, fotos de álbuns que não guardam) passa um tempo aqui, até 600 MB. O Android esvazia sozinho quando precisa de espaço.")
		}
	}

	if (clearingAll) Confirm("Apagar ${size(total)} deste aparelho?", "As fotos continuam nos álbuns, e são baixadas de novo quando você abrir.", "Apagar",
		onConfirm = { scope.launch { KeptPhotos.remove(); reload() } }, onDismiss = { clearingAll = false })
	clearing?.let { a ->
		Confirm("Apagar o que está guardado de ${a.title}?", "As fotos continuam no álbum, e são baixadas de novo quando você abrir.", "Apagar",
			onConfirm = { scope.launch { KeptPhotos.remove { it == a.id }; reload() } }, onDismiss = { clearing = null })
	}
}

@Composable
private fun switchColors() = SwitchDefaults.colors(checkedTrackColor = AppColors.live, checkedThumbColor = AppColors.bg, uncheckedTrackColor = AppColors.field, uncheckedThumbColor = AppColors.muted, uncheckedBorderColor = AppColors.glassLine)

@Composable
private fun Header(text: String) {
	Text(text, style = Type.label.copy(fontSize = 14.sp), color = AppColors.muted, modifier = Modifier.padding(start = 6.dp, top = 12.dp).semantics { heading() })
}

@Composable
private fun Note(text: String) {
	Text(text, style = Type.small.copy(fontWeight = FontWeight.Normal), color = AppColors.faint, modifier = Modifier.padding(horizontal = 6.dp))
}

@Composable
private fun Toggle(title: String, value: Boolean, onChange: (Boolean) -> Unit) {
	Row(Modifier.fillMaxWidth().toggleable(value, role = Role.Switch, onValueChange = onChange).heightIn(min = 56.dp).padding(horizontal = 14.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
		Text(title, style = Type.body.copy(fontSize = 16.sp), color = AppColors.text, modifier = Modifier.weight(1f))
		Switch(value, null, colors = switchColors())
	}
}
