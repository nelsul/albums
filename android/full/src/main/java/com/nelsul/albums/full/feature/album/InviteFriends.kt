package com.nelsul.albums.full.feature.album

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.full.ui.TripPalette
import kotlinx.coroutines.launch

/**
 * The owner's friends, to invite to the album. Each answers yes or no in their own app; friends already
 * in or already invited say so. Friends come from the account service, matched to the album by @.
 */
@Composable
fun InviteFriendsSheet(
	albumId: String,
	p: AlbumPalette,
	inAlbum: Set<String>,
	invited: Set<String>,
	onInvited: () -> Unit,
	onClose: () -> Unit,
	onExpired: () -> Unit,
) {
	val friends by Repo.friends.collectAsState()
	var busy by remember { mutableStateOf<String?>(null) }
	var sent by remember { mutableStateOf(emptySet<String>()) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	// Back closes the invites, not the album's people behind them.
	androidx.activity.compose.BackHandler(onBack = onClose)
	LaunchedEffect(Unit) {
		try { Repo.loadPeople() } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else if (friends == null) error = e.message }
	}

	Box(Modifier.fillMaxSize().background(Color(0x990B0B0F)).clickable(onClick = onClose)) {
		Column(
			Modifier.align(Alignment.BottomCenter).fillMaxWidth().heightIn(max = 560.dp).clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
				.background(p.bg).clickable(enabled = false) {}.navigationBarsPadding(),
		) {
			Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, top = 12.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
				Column(Modifier.weight(1f)) {
					Text("Convidar amigos", style = Type.title.copy(fontSize = 22.sp), color = p.text)
					Text("Cada um aceita o convite no app.", style = Type.small, color = p.muted)
				}
				GlassIconButton(Icons.close, "Fechar", onClose, tint = p.text)
			}
			error?.let { Text(it, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) }
			val list = friends
			LazyColumn(Modifier.fillMaxWidth(), contentPadding = PaddingValues(vertical = 8.dp)) {
				when {
					list == null -> item { Text("Carregando…", style = Type.label, color = p.muted, modifier = Modifier.padding(20.dp)) }
					list.isEmpty() -> item {
						Text("Você ainda não tem amigos no Albums. Adicione pelo @ no seu perfil, ou compartilhe o código do álbum.",
							style = Type.body.copy(fontSize = 14.sp), color = p.muted, modifier = Modifier.padding(20.dp))
					}
					else -> items(list, key = { it.id }) { f ->
						Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
							Avatar(f.name, f.id, f.avatarUrl, 44.dp)
							Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
								Text(f.name.ifEmpty { "Alguém" }, style = Type.heading.copy(fontSize = 16.sp), color = p.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
								if (f.handle.isNotEmpty()) Text("@${f.handle}", style = Type.small, color = p.muted, maxLines = 1)
							}
							when {
								f.handle in inAlbum -> Text("No álbum", style = Type.label, color = p.muted)
								f.handle in invited || f.handle in sent -> Text("Convidado", style = Type.label, color = p.muted)
								else -> Box(
									Modifier.height(44.dp).clip(CircleShape).background(p.accent).clickable(enabled = busy == null, role = Role.Button, onClickLabel = "Convidar ${f.name}") {
										busy = f.id; error = null
										scope.launch {
											try { Api.inviteFriend(albumId, f.id); sent = sent + f.handle; onInvited() }
											catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
											finally { busy = null }
										}
									}.padding(horizontal = 16.dp),
									contentAlignment = Alignment.Center,
								) { Text(if (busy == f.id) "…" else "Convidar", style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.accentInk) }
							}
						}
					}
				}
			}
		}
	}
}
