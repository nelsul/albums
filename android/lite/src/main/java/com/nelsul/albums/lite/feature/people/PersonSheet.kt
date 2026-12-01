package com.nelsul.albums.lite.feature.people

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.People
import com.nelsul.albums.core.Relation
import com.nelsul.albums.core.UserWithRelation
import com.nelsul.albums.core.Repo
import com.nelsul.albums.lite.ui.AppColors
import com.nelsul.albums.lite.ui.Avatar
import com.nelsul.albums.lite.ui.GhostButton
import com.nelsul.albums.lite.ui.Glass
import com.nelsul.albums.lite.ui.GlassIconButton
import com.nelsul.albums.lite.ui.Icons
import com.nelsul.albums.lite.ui.PillButton
import com.nelsul.albums.lite.ui.Type
import kotlinx.coroutines.launch

/** Who to show in a [PersonSheet]: what the screen already knows, so the card opens filled in. */
data class PersonRef(val name: String, val handle: String, val avatarUrl: String, val key: String)

/**
 * A person's card, opened from any avatar or name: their photo, name and @, and the one friendship
 * action that fits (add, accept, cancel, or undo). Friends live in the account service, so a friend
 * made here is a friend in Cotinha and Games Night too.
 */
@Composable
fun PersonSheet(person: PersonRef, onClose: () -> Unit, onProfile: () -> Unit) {
	var info by remember(person.handle) { mutableStateOf<UserWithRelation?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	var busy by remember { mutableStateOf(false) }
	var confirmUnfriend by remember { mutableStateOf(false) }
	val requests by Repo.requests.collectAsState()
	val scope = rememberCoroutineScope()
	val focus = LocalFocusManager.current
	val keyboard = LocalSoftwareKeyboardController.current

	// Back closes the card, not the screen under it.
	BackHandler(onBack = onClose)
	// Opened from a search: put the keyboard away so the card shows.
	LaunchedEffect(Unit) { focus.clearFocus(); keyboard?.hide() }
	LaunchedEffect(person.handle) {
		if (person.handle.isEmpty()) return@LaunchedEffect
		launch { runCatching { Repo.loadPeople() } }
		try { info = People.byHandle(person.handle) } catch (e: ApiError) { error = e.message }
	}

	fun act(block: suspend () -> Unit) {
		if (busy) return
		busy = true; error = null
		scope.launch {
			try {
				block()
				info = People.byHandle(person.handle)
			} catch (e: ApiError) { error = e.message } finally { busy = false; confirmUnfriend = false }
		}
	}

	val u = info
	val name = u?.name?.ifEmpty { null } ?: person.name.ifEmpty { "Alguém" }
	Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0x660B0B0F), Color(0xCC0B0B0F)))).clickable(onClick = onClose)) {
		Glass(
			Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(12.dp).fillMaxWidth().clickable(enabled = false) {},
			RoundedCornerShape(30.dp), color = Color(0xF816161C),
		) {
			GlassIconButton(Icons.close, "Fechar", onClose, Modifier.align(Alignment.TopEnd).padding(10.dp))
			Column(Modifier.fillMaxWidth().padding(16.dp).padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
				Avatar(name, person.key, u?.avatarUrl?.ifEmpty { null } ?: person.avatarUrl, 88.dp)
				Column(horizontalAlignment = Alignment.CenterHorizontally) {
					Text(name, style = Type.title.copy(fontSize = 24.sp), color = AppColors.text, textAlign = TextAlign.Center)
					val handle = u?.handle?.ifEmpty { null } ?: person.handle
					if (handle.isNotEmpty()) Text("@$handle", style = Type.label, color = AppColors.muted)
				}
				error?.let { Text(it, style = Type.label, color = AppColors.error, textAlign = TextAlign.Center) }
				when {
					person.handle.isEmpty() -> Note("Essa pessoa ainda não escolheu um @, então ainda não dá para adicionar.")
					u == null -> if (error == null) Note("Carregando…")
					else -> when (u.rel) {
						Relation.Self -> PillButton("Editar perfil", onProfile, Modifier.fillMaxWidth())
						Relation.None -> PillButton("Adicionar amigo", { act { Repo.befriend(u.handle) } }, Modifier.fillMaxWidth(), loading = busy)
						Relation.RequestReceived -> {
							Note("Quer ser seu amigo.")
							val req = requests.incoming.firstOrNull { it.user.id == u.id }
							PillButton("Aceitar", { req?.let { r -> act { Repo.accept(r.id) } } }, Modifier.fillMaxWidth(), enabled = req != null, loading = busy)
							GhostButton("Recusar", { req?.let { r -> act { Repo.decline(r.id) } } }, Modifier.fillMaxWidth(), enabled = req != null && !busy)
						}
						Relation.RequestSent -> {
							Note("Pedido enviado. Quando aceitar, vocês viram amigos.")
							val req = requests.outgoing.firstOrNull { it.user.id == u.id }
							GhostButton("Cancelar pedido", { req?.let { r -> act { Repo.cancel(r.id) } } }, Modifier.fillMaxWidth(), enabled = req != null, loading = busy)
						}
						Relation.Friend -> {
							Row(verticalAlignment = Alignment.CenterVertically) {
								Icon(Icons.check, null, Modifier.size(18.dp), tint = AppColors.live)
								Text("Vocês são amigos", style = Type.label, color = AppColors.live, modifier = Modifier.padding(start = 6.dp))
							}
							if (!confirmUnfriend) GhostButton("Desfazer amizade", { confirmUnfriend = true }, Modifier.fillMaxWidth())
							else GhostButton("Toque de novo para desfazer", { act { Repo.unfriend(u.id) } }, Modifier.fillMaxWidth(), color = AppColors.error, loading = busy)
						}
					}
				}
			}
		}
	}
}

@Composable
private fun Note(text: String) {
	Text(text, style = Type.small.copy(fontSize = 13.sp), color = AppColors.muted, textAlign = TextAlign.Center)
}
