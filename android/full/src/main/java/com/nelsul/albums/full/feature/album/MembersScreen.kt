package com.nelsul.albums.full.feature.album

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
import com.nelsul.albums.core.AlbumWaiting
import com.nelsul.albums.core.Member
import com.nelsul.albums.core.Waiting
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.feature.people.PersonRef
import com.nelsul.albums.full.feature.people.PersonSheet
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.Sticker
import com.nelsul.albums.full.ui.Stickers
import com.nelsul.albums.full.ui.TactileButton
import com.nelsul.albums.full.ui.TripColors
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.full.ui.TripPalette
import com.nelsul.albums.core.upload.Uploads
import kotlinx.coroutines.launch

/**
 * Who's in the album, in the album's own look. The owner approves who asks to join (with the code),
 * invites friends, removes people and can delete the album; anyone else can leave. Anyone can share the code.
 */
@Composable
fun MembersScreen(albumId: String, onBack: () -> Unit, onLeft: () -> Unit, onProfile: () -> Unit, onExpired: () -> Unit) {
	val albums by Repo.albums.collectAsState()
	val me by Repo.me.collectAsState()
	val album = albums?.firstOrNull { it.id == albumId }
	var members by remember { mutableStateOf<List<Member>?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	var removing by remember { mutableStateOf<Member?>(null) }
	var leaving by remember { mutableStateOf(false) }
	var deleting by remember { mutableStateOf(false) }
	var open by remember { mutableStateOf<PersonRef?>(null) }
	var waiting by remember { mutableStateOf(AlbumWaiting()) }
	var inviting by remember { mutableStateOf(false) }
	var answering by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current
	val p = paletteOf(album?.albumKind ?: com.nelsul.albums.core.AlbumKind.Trip)

	fun failed(e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	suspend fun load() {
		members = Api.members(albumId)
		val a = runCatching { Repo.loadAlbum(albumId) }.getOrNull()
		if (a?.isOwner == true) waiting = Api.albumWaiting(albumId)
	}
	// Approving, declining or taking an invite back; then everything again.
	fun act(id: String, action: suspend () -> Unit) {
		answering = id; error = null
		scope.launch {
			try { action(); load() } catch (e: ApiError) { failed(e) } finally { answering = null }
		}
	}
	LaunchedEffect(albumId) {
		if (Repo.me.value == null) runCatching { Repo.me.value = Api.me() }
		try { load() } catch (e: ApiError) { failed(e) }
	}

	Box(Modifier.fillMaxSize().background(p.bg)) {
		Column(Modifier.fillMaxSize().statusBarsPadding()) {
			Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Glass(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Voltar", onClick = onBack), CircleShape, color = p.glass) {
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
				if (waiting.requests.isNotEmpty()) {
					item { Section("Pedidos para entrar", p) }
					items(waiting.requests, key = { "r" + it.id }) { w ->
						WaitingRow(w, p, "Pediu pelo código", { open = PersonRef(w.name, w.handle, w.avatarUrl, w.id) }) {
							SmallAction("Recusar", p.surface, p.text, answering == null) { act(w.id) { Api.decline(albumId, w.id) } }
							SmallAction("Aprovar", p.ok, p.okInk, answering == null) { act(w.id) { Api.approve(albumId, w.id) } }
						}
					}
				}
				if (waiting.requests.isNotEmpty() || waiting.invited.isNotEmpty()) item { Section("No álbum", p) }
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
				if (waiting.invited.isNotEmpty()) {
					item { Section("Convidados", p) }
					items(waiting.invited, key = { "i" + it.id }) { w ->
						WaitingRow(w, p, "Ainda não respondeu", { open = PersonRef(w.name, w.handle, w.avatarUrl, w.id) }) {
							SmallAction("Cancelar", p.surface, p.text, answering == null) { act(w.id) { Api.cancelInvite(albumId, w.id) } }
						}
					}
				}
			}
			Column(Modifier.navigationBarsPadding().padding(16.dp)) {
				album?.let { a ->
					val share = {
						val text = "Entra no álbum “${a.title}” no Albums! Abra o app, toque em Entrar com código e use: ${a.inviteCode}"
						ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Convidar para ${a.title}"))
					}
					if (a.isOwner) {
						TactileButton("Convidar amigos", { inviting = true }, Modifier.fillMaxWidth(), fill = p.accent, edge = p.accentEdge, ink = p.accentInk, icon = Icons.invite)
						Text(
							"Compartilhar código · ${a.inviteCode}", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text,
							modifier = Modifier.align(Alignment.CenterHorizontally).clip(CircleShape).clickable(role = Role.Button, onClick = share).padding(horizontal = 16.dp, vertical = 13.dp),
						)
					} else TactileButton("Compartilhar código", share, Modifier.fillMaxWidth(), fill = p.accent, edge = p.accentEdge, ink = p.accentInk, icon = Icons.invite)
					if (!a.isOwner) Text(
						"Quem entrar com o código espera ${members?.firstOrNull { it.role == "owner" }?.name?.ifEmpty { null } ?: "o dono"} aprovar.",
						style = Type.small, color = p.muted, modifier = Modifier.align(Alignment.CenterHorizontally).padding(top = 6.dp),
					)
					if (a.isOwner) Text(
						"Excluir álbum", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = AppColors.error,
						modifier = Modifier.align(Alignment.CenterHorizontally).clip(CircleShape).clickable(role = Role.Button) { deleting = true }.padding(horizontal = 16.dp, vertical = 13.dp),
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
		if (inviting) InviteFriendsSheet(
			albumId, p,
			inAlbum = members.orEmpty().map { it.handle }.toSet(),
			invited = waiting.invited.map { it.handle }.toSet(),
			onInvited = { scope.launch { runCatching { load() } } },
			onClose = { inviting = false },
			onExpired = onExpired,
		)
		open?.let { PersonSheet(it, onClose = { open = null }, onProfile = { open = null; onProfile() }) }
	}

	removing?.let { m ->
		AlertDialog(
			onDismissRequest = { removing = null },
			title = { Text("Remover ${m.name.ifEmpty { "essa pessoa" }}?") },
			text = { Text("Sai do álbum e deixa de ver as fotos. As fotos que enviou continuam. Para voltar, precisa de um convite seu ou da sua aprovação.") },
			confirmButton = {
				TextButton(onClick = {
					removing = null
					scope.launch { try { Api.removeMember(albumId, m.id); load() } catch (e: ApiError) { failed(e) } }
				}) { Text("Remover", color = AppColors.error) }
			},
			dismissButton = { TextButton(onClick = { removing = null }) { Text("Cancelar") } },
		)
	}
	if (leaving) AlertDialog(
		onDismissRequest = { leaving = false },
		title = { Text("Sair de ${album?.title ?: "este álbum"}?") },
		text = { Text("Você deixa de ver as fotos. As que enviou continuam no álbum. Para voltar, quem criou o álbum precisa aprovar.") },
		confirmButton = {
			TextButton(onClick = {
				leaving = false
				val myId = me?.id ?: return@TextButton
				scope.launch {
					try { Api.removeMember(albumId, myId); Repo.dropAlbum(albumId); onLeft() } catch (e: ApiError) { failed(e) }
				}
			}) { Text("Sair", color = AppColors.error) }
		},
		dismissButton = { TextButton(onClick = { leaving = false }) { Text("Cancelar") } },
	)
	if (deleting) AlertDialog(
		onDismissRequest = { deleting = false },
		title = { Text("Excluir ${album?.title ?: "este álbum"}?") },
		text = { Text("Todas as fotos e vídeos, curtidas e comentários são apagados para todo mundo que está no álbum. Não dá para desfazer.") },
		confirmButton = {
			TextButton(onClick = {
				deleting = false
				scope.launch {
					try { Api.deleteAlbum(albumId); Uploads.dropAlbum(albumId); Repo.dropAlbum(albumId); onLeft() } catch (e: ApiError) { failed(e) }
				}
			}) { Text("Excluir", color = AppColors.error) }
		},
		dismissButton = { TextButton(onClick = { deleting = false }) { Text("Cancelar") } },
	)
}

@Composable
private fun Section(text: String, p: AlbumPalette) {
	Text(text, style = Type.heading.copy(fontSize = 15.sp), color = p.muted, modifier = Modifier.padding(start = 16.dp, top = 14.dp, bottom = 4.dp))
}

/** Someone asking to join, or invited and not answering yet, with the owner's buttons. */
@Composable
private fun WaitingRow(w: Waiting, p: AlbumPalette, note: String, onOpen: () -> Unit, actions: @Composable () -> Unit) {
	Row(Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Ver ${w.name}", onClick = onOpen).padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
		Avatar(w.name, w.id, w.avatarUrl, 46.dp)
		Column(Modifier.weight(1f).padding(start = 12.dp, end = 8.dp)) {
			Text(w.name.ifEmpty { "Alguém" }, style = Type.heading.copy(fontSize = 16.sp, fontWeight = FontWeight.ExtraBold), color = p.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
			if (w.handle.isNotEmpty()) Text("@${w.handle}", style = Type.small, color = p.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
			// On its own line, so the buttons beside it never cut it.
			Text(note, style = Type.small.copy(fontWeight = FontWeight.Normal), color = p.muted, maxLines = 2, overflow = TextOverflow.Ellipsis)
		}
		Row(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(6.dp)) { actions() }
	}
}

@Composable
private fun SmallAction(text: String, fill: androidx.compose.ui.graphics.Color, ink: androidx.compose.ui.graphics.Color, enabled: Boolean, onClick: () -> Unit) {
	Box(
		Modifier.height(44.dp).clip(CircleShape).background(fill).clickable(enabled = enabled, role = Role.Button, onClick = onClick).padding(horizontal = 12.dp),
		contentAlignment = Alignment.Center,
	) { Text(text, style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = ink, maxLines = 1, softWrap = false) }
}
