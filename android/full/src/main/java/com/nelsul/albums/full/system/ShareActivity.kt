package com.nelsul.albums.full.system

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.lifecycle.lifecycleScope
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.PlaceInput
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.TokenStore
import com.nelsul.albums.core.addPlace
import com.nelsul.albums.core.coverOf
import com.nelsul.albums.core.placeFromLink
import com.nelsul.albums.core.upload.MediaReader
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.full.MainActivity
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Cover
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.appColorScheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

/**
 * "Compartilhar" from the gallery, Google Photos, Chrome or Google Maps. Photos and videos go to the album
 * picked here; a Google Maps link becomes a place in a trip's Roteiro (trips I own). Shared files are only
 * lent to us for a moment, so they're copied into the app first and sent from there.
 */
class ShareActivity : ComponentActivity() {
	override fun onCreate(savedInstanceState: Bundle?) {
		enableEdgeToEdge()
		super.onCreate(savedInstanceState)
		val media: List<Uri> = when (intent.action) {
			// (Through IntentCompat: the typed getters are Android 13's.)
			Intent.ACTION_SEND -> listOfNotNull(androidx.core.content.IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
			Intent.ACTION_SEND_MULTIPLE -> androidx.core.content.IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
			else -> emptyList()
		}
		val text = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
		val isLink = media.isEmpty() && (text.contains("maps.app.goo.gl") || text.contains("google.") && text.contains("/maps") || text.contains("goo.gl/maps"))
		// Copied right away, while we may still read them.
		val copies = mutableListOf<Uri>()
		lifecycleScope.launch(Dispatchers.IO) { copies += media.mapNotNull { copy(it) } }

		setContent {
			MaterialTheme(appColorScheme) {
				SharePicker(isLink, media.size, onPick = { albumId ->
					if (isLink) {
						Api.addPlace(albumId, Api.placeFromLink(text).let { PlaceInput(name = it.name, address = it.detail, lat = it.lat, lng = it.lng, link = it.link, category = "passeio") })
						Toast.makeText(this, "Lugar adicionado ao Roteiro.", Toast.LENGTH_SHORT).show()
					} else {
						val picked = withContext(Dispatchers.IO) { copies.map { MediaReader.read(this@ShareActivity, it) } }
						Uploads.add(albumId, picked)
						Toast.makeText(this, "Enviando ${picked.size} ${if (picked.size == 1) "item" else "itens"}…", Toast.LENGTH_SHORT).show()
					}
					startActivity(Intent(this, MainActivity::class.java).putExtra("album", albumId).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
					finish()
				}, onClose = { finish() })
			}
		}
	}

	private fun copy(uri: Uri): Uri? = runCatching {
		val dir = File(filesDir, "inbox").apply { mkdirs() }
		val type = contentResolver.getType(uri).orEmpty()
		val ext = android.webkit.MimeTypeMap.getSingleton().getExtensionFromMimeType(type) ?: if (type.startsWith("video")) "mp4" else "jpg"
		val f = File(dir, "${UUID.randomUUID()}.$ext")
		contentResolver.openInputStream(uri)!!.use { input -> f.outputStream().use { input.copyTo(it) } }
		FileProvider.getUriForFile(this, "$packageName.files", f)
	}.getOrNull()
}

@Composable
private fun SharePicker(isLink: Boolean, count: Int, onPick: suspend (String) -> Unit, onClose: () -> Unit) {
	val albums by Repo.albums.collectAsState()
	val covers by Repo.covers.collectAsState()
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	LaunchedEffect(Unit) { if (TokenStore.token != null) runCatching { Repo.loadHome() } }
	val shown = albums.orEmpty().filter { !isLink || (it.albumKind == AlbumKind.Trip && it.isOwner) }
	Box(Modifier.fillMaxSize().background(Color(0x99000000)).clickable(onClick = onClose)) {
		Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)).background(AppColors.sheet)
			.clickable(enabled = false) {}.navigationBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
			Text(if (isLink) "Adicionar ao Roteiro de…" else "Enviar $count ${if (count == 1) "item" else "itens"} para…", style = Type.heading, color = AppColors.text)
			when {
				TokenStore.token == null -> Text("Entre no Albums primeiro.", style = Type.body, color = AppColors.muted)
				albums == null -> CircularProgressIndicator(Modifier.size(24.dp), color = AppColors.text)
				shown.isEmpty() -> Text(if (isLink) "Só quem criou a viagem muda o Roteiro." else "Nenhum álbum ainda.", style = Type.body, color = AppColors.muted)
			}
			error?.let { Text(it, style = Type.label, color = AppColors.error) }
			LazyColumn(Modifier.heightIn(max = 460.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
				items(shown, key = { it.id }) { a ->
					Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).clip(RoundedCornerShape(18.dp)).background(AppColors.field)
						.clickable(enabled = !busy, role = Role.Button) {
							busy = true
							scope.launch { try { onPick(a.id) } catch (e: ApiError) { error = e.message; busy = false } }
						}.padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
						Cover(a.albumKind, coverOf(a, covers), Modifier.size(48.dp).clip(RoundedCornerShape(12.dp)), sizePx = 150)
						Column(Modifier.padding(start = 12.dp)) {
							Text(a.title, style = Type.label, color = AppColors.text)
							Text(a.albumKind.label, style = Type.small, color = AppColors.muted)
						}
					}
				}
			}
		}
	}
}
