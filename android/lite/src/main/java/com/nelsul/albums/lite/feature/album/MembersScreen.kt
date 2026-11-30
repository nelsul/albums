package com.nelsul.albums.lite.feature.album

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Member
import com.nelsul.albums.lite.Repo
import com.nelsul.albums.lite.feature.people.PersonRef
import com.nelsul.albums.lite.feature.people.PersonSheet
import com.nelsul.albums.lite.ui.AppColors
import com.nelsul.albums.lite.ui.Avatar
import com.nelsul.albums.lite.ui.Glass
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.Sticker
import com.nelsul.albums.lite.ui.Stickers
import com.nelsul.albums.lite.ui.TactileButton
import com.nelsul.albums.lite.ui.TripColors
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.launch

/** Who's in the album, in the album's own look. The owner can remove people; anyone else can leave. */
@Composable
fun MembersScreen(albumId: String, onBack: () -> Unit, onLeft: () -> Unit, onProfile: () -> Unit, onExpired: () -> Unit) {
	val albums by Repo.albums.collectAsState()
	val me by Repo.me.collectAsState()
	val album = albums?.firstOrNull { it.id == albumId }
	var members by remember { mutableStateOf<List<Member>?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	var removing by remember { mutableStateOf<Member?>(null) }
	var leaving by remember { mutableStateOf(false) }
	var open by remember { mutableStateOf<PersonRef?>(null) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val p = paletteOf(album?.albumKind ?: com.nelsul.albums.core.AlbumKind.Trip)

	fun failed(e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	suspend fun load() {
		members = Api.members(albumId)
		runCatching { Repo.loadAlbum(albumId) }
	}
	LaunchedEffect(albumId) {
		if (Repo.me.value == null) runCatching { Repo.me.value = Api.me() }
		try { load() } catch (e: ApiError) { failed(e) }
	}

	Box(Modifier.fillMaxSize().background(p.bg)) {
		Column(Modifier.fillMaxSize().statusBarsPadding()) {
			Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Voltar", onClick = onBack), CircleShape, color = TripColors.glass) {
					Icon(Icons.back, "Voltar", Modifier.align(Alignment.Center).size(22.dp), tint = p.text)
				}
				Column(Modifier.weight(1f).padding(start = 12.dp)) {
					Text("Pessoas", style = Type.title.copy(fontSize = 24.sp), color = p.text)
					album?.let { Text(it.title, style = Type.small, color = p.muted, maxLines = 1, overflow = TextOverflow.Ellipsis) }
				}
			}
			error?.let { Text(it, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) }
			val list = members
			LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(top = 8.dp, bottom = 16.dp)) {
				if (list == null) item { Text("Carregando…", style = Type.label, color = p.muted, modifier = Modifier.padding(20.dp)) }
				else items(list, key = { it.id }) { m ->
					val isMe = m.id == me?.id
					Row(
						Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Ver ${m.name}") { open = PersonRef(m.name, m.handle, m.avatarUrl, m.id) }
							.padding(horizontal = 16.dp, vertical = 8.dp),
						verticalAlignment = Alignment.CenterVertically,
					) {
						Avatar(m.name, m.id, m.avatarUrl, 46.dp)
						Column(Modifier.weight(1f).padding(start = 12.dp, end = 8.dp)) {
							Text(if (isMe) "${m.name.ifEmpty { "Você" }} (você)" else m.name.ifEmpty { "Alguém" }, style = Type.heading.copy(fontSize = 16.sp, fontWeight = FontWeight.ExtraBold), color = p.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
							if (m.handle.isNotEmpty()) Text("@${m.handle}", style = Type.small, color = p.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
						}
						when {
							m.role == "owner" -> Sticker("Dono", Stickers.butter, rotation = 3f)
							album?.isOwner == true && !isMe -> Box(
								Modifier.height(44.dp).clip(CircleShape).background(p.surface).clickable(role = Role.Button, onClickLabel = "Remover ${m.name}") { removing = m }.padding(horizontal = 14.dp),
								contentAlignment = Alignment.Center,
							) { Text("Remover", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text) }
						}
					}
				}
			}
			Column(Modifier.navigationBarsPadding().padding(16.dp)) {
				album?.let { a ->
					TactileButton(
						"Convidar pessoas", {
							val text = "Entra no álbum “${a.title}” no Albums! Abra o app, toque em Entrar com código e use: ${a.inviteCode}"
							ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Convidar para ${a.title}"))
						}, Modifier.fillMaxWidth(), fill = p.accent, edge = p.accentEdge, ink = p.accentInk, icon = Icons.invite,
					)
					if (!a.isOwner) {
						Spacer(Modifier.height(4.dp))
						Text(
							"Sair do álbum", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = AppColors.error,
							modifier = Modifier.align(Alignment.CenterHorizontally).clip(CircleShape).clickable(role = Role.Button) { leaving = true }.padding(horizontal = 16.dp, vertical = 13.dp),
						)
					}
				}
			}
		}
		open?.let { PersonSheet(it, onClose = { open = null }, onProfile = { open = null; onProfile() }) }
	}

	removing?.let { m ->
		AlertDialog(
			onDismissRequest = { removing = null },
			title = { Text("Remover ${m.name.ifEmpty { "essa pessoa" }}?") },
			text = { Text("Sai do álbum e deixa de ver as fotos. As fotos que enviou continuam. Dá para voltar com o código do convite.") },
			confirmButton = {
				TextButton(onClick = {
					removing = null
					scope.launch { try { Api.removeMember(albumId, m.id); load() } catch (e: ApiError) { failed(e) } }
				}) { Text("Remover") }
			},
			dismissButton = { TextButton(onClick = { removing = null }) { Text("Cancelar") } },
		)
	}
	if (leaving) AlertDialog(
		onDismissRequest = { leaving = false },
		title = { Text("Sair de ${album?.title ?: "este álbum"}?") },
		text = { Text("Você deixa de ver as fotos. As que enviou continuam no álbum. Dá para voltar com o código do convite.") },
		confirmButton = {
			TextButton(onClick = {
				leaving = false
				val myId = me?.id ?: return@TextButton
				scope.launch {
					try { Api.removeMember(albumId, myId); Repo.dropAlbum(albumId); onLeft() } catch (e: ApiError) { failed(e) }
				}
			}) { Text("Sair") }
		},
		dismissButton = { TextButton(onClick = { leaving = false }) { Text("Cancelar") } },
	)
}
