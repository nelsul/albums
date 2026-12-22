package com.nelsul.albums.full.feature.album

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import com.nelsul.albums.core.upload.UploadJob
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.StickerColor
import com.nelsul.albums.full.ui.Stickers
import com.nelsul.albums.full.ui.TactileButton
import com.nelsul.albums.full.ui.TripColors
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.full.ui.TripPalette

/** What's on its way to this album: Cotinha's "Recebido" card, then one row per file. */
@Composable
fun UploadScreen(albumId: String, onBack: () -> Unit) {
	val jobs by Uploads.jobs.collectAsState()
	val sent by Uploads.sent.collectAsState()
	val wifiOnly by Uploads.wifiOnly.collectAsState()
	val albums by Repo.albums.collectAsState()
	val album = albums?.firstOrNull { it.id == albumId }
	val mine = jobs.filter { it.albumId == albumId }.reversed()
	val total = mine.sumOf { it.size }.coerceAtLeast(1)
	fun bytesDone(j: UploadJob) = when (j.state) {
		UploadJob.State.Done, UploadJob.State.Finishing -> j.size
		else -> sent[j.id] ?: (j.etags.size * j.partSize).coerceAtMost(j.size)
	}
	val done = mine.sumOf(::bytesDone)
	val active = mine.count { it.active }
	val failed = mine.count { it.state == UploadJob.State.Failed }
	var cancelling by remember { mutableStateOf<UploadJob?>(null) }
	val p = paletteOf(album?.albumKind ?: com.nelsul.albums.core.AlbumKind.Trip)

	Box(Modifier.fillMaxSize().background(p.bg)) {
		LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 120.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
			item {
				Row(Modifier.padding(top = 6.dp, bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
					Box(Modifier.size(44.dp).clip(CircleShape).background(p.tile).clickable(role = Role.Button, onClickLabel = "Voltar", onClick = onBack), contentAlignment = Alignment.Center) {
						Icon(Icons.back, "Voltar", Modifier.size(22.dp), tint = p.text)
					}
					Column(Modifier.padding(start = 10.dp)) {
						Text(album?.title ?: "", style = Type.small, color = p.muted)
						Text(
							when {
								active > 0 -> "Enviando $active ${if (active == 1) "arquivo" else "arquivos"}"
								mine.isEmpty() -> "Nada sendo enviado"
								failed == 1 -> "1 envio com erro"
								failed > 1 -> "$failed envios com erro"
								else -> "Tudo enviado"
							},
							style = Type.title.copy(fontSize = 22.sp), color = p.text,
						)
					}
				}
			}
			if (mine.isNotEmpty()) item {
				Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(p.tile).border(1.dp, p.line, RoundedCornerShape(24.dp)).padding(16.dp)) {
					Row { Text("Enviado", style = Type.label.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.weight(1f)); Text("qualidade original", style = Type.label.copy(fontWeight = FontWeight.Normal), color = p.muted) }
					Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.Bottom) {
						Text(mb(done), style = Type.display.copy(fontSize = 30.sp), color = p.accent)
						Text(" de ${mb(total)}", style = Type.heading, color = p.muted, modifier = Modifier.padding(bottom = 4.dp))
					}
					ProgressBar(done.toFloat() / total, p.accent, p.accentEdge, p.surface, Modifier.padding(top = 10.dp))
					Text("Continua mesmo se você fechar o app.", style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, modifier = Modifier.padding(top = 10.dp))
				}
			}
			items(mine, key = { it.id }) { j -> JobRow(j, bytesDone(j), p) { cancelling = j } }
			item {
				Row(
					Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(p.tile).toggleable(wifiOnly, role = Role.Switch) { Uploads.setWifiOnly(it) }.padding(start = 16.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
					verticalAlignment = Alignment.CenterVertically,
				) {
					Column(Modifier.weight(1f)) {
						Text("Só no Wi-Fi", style = Type.label.copy(fontWeight = FontWeight.ExtraBold, fontSize = 14.sp), color = p.text)
						Text("Os próximos envios esperam o Wi-Fi", style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted)
					}
					Switch(wifiOnly, p.accent, p.line)
				}
			}
		}
		Column(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(16.dp)) {
			TactileButton("Voltar para o álbum", { Uploads.clearFinished(); onBack() }, Modifier.fillMaxWidth(), fill = p.accent, edge = p.accentEdge, ink = p.accentInk)
		}
	}
	// (Sent while the question was open: nothing left to cancel.)
	cancelling?.takeIf { c -> mine.any { it.id == c.id && it.state != UploadJob.State.Done } }?.let { j ->
		AlertDialog(
			onDismissRequest = { cancelling = null },
			title = { Text("Cancelar este envio?") },
			text = { Text("${if (j.isVideo) "O vídeo" else "A foto"} não vai para o álbum. O arquivo continua no seu celular.") },
			confirmButton = { TextButton({ Uploads.cancel(j.id); cancelling = null }) { Text("Cancelar envio", color = AppColors.error) } },
			dismissButton = { TextButton({ cancelling = null }) { Text("Voltar") } },
		)
	}
}

@Composable
private fun JobRow(j: UploadJob, done: Long, p: AlbumPalette, onCancel: () -> Unit) {
	val (label, color) = when (j.state) {
		UploadJob.State.Done -> "Pronto" to Stickers.mint
		UploadJob.State.Failed -> "Erro" to Stickers.peach
		UploadJob.State.Waiting -> (if (j.wifiOnly) "Esperando Wi-Fi" else "Na fila") to StickerColor(p.surface, p.surface, p.soft)
		else -> "${(done * 100 / j.size.coerceAtLeast(1)).toInt()}%" to StickerColor(p.accent, p.accent, p.accentInk)
	}
	Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(p.tile).padding(8.dp)) {
		Row(verticalAlignment = Alignment.CenterVertically) {
			Box(Modifier.size(44.dp).clip(RoundedCornerShape(12.dp)).background(p.surface)) {
				AsyncImage(j.sourceUri, null, Modifier.fillMaxSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
			}
			Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
				Text(j.name, style = Type.label.copy(fontWeight = FontWeight.ExtraBold, fontSize = 14.sp), color = p.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
				Text(j.error ?: mb(j.size), style = Type.small.copy(fontWeight = FontWeight.Normal), color = if (j.error != null) Color(0xFFFFB38A) else p.muted, maxLines = 2)
			}
			if (j.state == UploadJob.State.Failed) {
				Box(Modifier.size(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button, onClickLabel = "Tentar de novo") { Uploads.retry(j.id) }, contentAlignment = Alignment.Center) {
					Icon(Icons.retry, "Tentar de novo", Modifier.size(20.dp), tint = p.text)
				}
			} else Text(label, style = Type.small.copy(fontWeight = FontWeight.ExtraBold), color = color.ink, modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(color.fill).padding(horizontal = 9.dp, vertical = 5.dp))
			if (j.state != UploadJob.State.Done) Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Cancelar envio", onClick = onCancel), contentAlignment = Alignment.Center) {
				Icon(Icons.close, "Cancelar envio", Modifier.size(18.dp), tint = p.muted)
			}
		}
	}
}

/** Cotinha's progress bar: solid for what's done, striped for what's moving. */
@Composable
private fun ProgressBar(fraction: Float, fill: Color, stripe: Color, track: Color, modifier: Modifier = Modifier) {
	Box(modifier.fillMaxWidth().height(12.dp).clip(CircleShape).background(track)) {
		Box(Modifier.fillMaxWidth(fraction.coerceIn(0f, 1f)).height(12.dp).clip(CircleShape).background(fill).drawBehind {
			var x = -size.height
			while (x < size.width) {
				drawLine(stripe, Offset(x, size.height), Offset(x + size.height, 0f), strokeWidth = 4.dp.toPx())
				x += 12.dp.toPx()
			}
		})
	}
}

@Composable
private fun Switch(on: Boolean, accent: Color, off: Color) {
	Box(Modifier.width(52.dp).height(32.dp).clip(CircleShape).background(if (on) accent else off).padding(3.dp), contentAlignment = if (on) Alignment.CenterEnd else Alignment.CenterStart) {
		Box(Modifier.size(26.dp).clip(CircleShape).background(Color(0xFFF2F5F9)))
	}
}

private fun mb(bytes: Long): String = when {
	bytes >= 1024L * 1024 * 1024 -> String.format(java.util.Locale.forLanguageTag("pt-BR"), "%.1f GB", bytes / (1024.0 * 1024 * 1024))
	bytes >= 1024L * 1024 -> "${bytes / (1024 * 1024)} MB"
	else -> "${(bytes / 1024).coerceAtLeast(1)} KB"
}
