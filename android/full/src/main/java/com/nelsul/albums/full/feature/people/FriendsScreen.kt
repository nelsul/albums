package com.nelsul.albums.full.feature.people

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.People
import com.nelsul.albums.core.PublicUser
import com.nelsul.albums.core.Relation
import com.nelsul.albums.core.UserWithRelation
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.SmallPill
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Friends: requests waiting for me first, then a search by @ to add someone, my friends, and the
 * requests I sent. Tapping anyone opens their card.
 */
@Composable
fun FriendsScreen(onBack: (() -> Unit)?, onProfile: () -> Unit, onExpired: () -> Unit) {
	val friends by Repo.friends.collectAsState()
	val requests by Repo.requests.collectAsState()
	val me by Repo.me.collectAsState()
	var query by rememberSaveable { mutableStateOf("") }
	var results by remember { mutableStateOf<List<UserWithRelation>?>(null) }
	var searchAgain by remember { mutableIntStateOf(0) }
	var error by remember { mutableStateOf<String?>(null) }
	var open by remember { mutableStateOf<PersonRef?>(null) }
	val scope = rememberCoroutineScope()
	val ctx = LocalContext.current

	fun failed(e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	fun act(block: suspend () -> Unit) {
		error = null
		scope.launch { try { block(); searchAgain++ } catch (e: ApiError) { failed(e) } }
	}

	LaunchedEffect(Unit) { try { Repo.loadPeople() } catch (e: ApiError) { failed(e) } }
	val q = cleanHandle(query)
	LaunchedEffect(q, searchAgain) {
		if (q.length < 2) { results = null; return@LaunchedEffect }
		delay(300)
		results = try { People.search(q) } catch (e: ApiError) { failed(e); null }
	}
	// The card changes friendships: refresh the search when it closes.
	val close: () -> Unit = { open = null; searchAgain++ }

	Box(Modifier.fillMaxSize().background(AppColors.bg)) {
		Column(Modifier.fillMaxSize().statusBarsPadding()) {
			Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				if (onBack != null) GlassIconButton(Icons.back, "Voltar", onBack)
				Text("Amigos", style = Type.title.copy(fontSize = 34.sp), color = AppColors.text, modifier = Modifier.weight(1f).padding(vertical = 4.dp))
				val handle = me?.handle.orEmpty()
				GlassIconButton(Icons.share, "Compartilhar meu @", {
					val text = if (handle.isNotEmpty()) "Me adiciona no Albums: @$handle" else "Me adiciona no Albums!"
					ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Compartilhar meu @"))
				})
			}
			Row(
				Modifier.padding(horizontal = 16.dp, vertical = 8.dp).fillMaxWidth().height(48.dp).clip(CircleShape).background(AppColors.field).padding(horizontal = 14.dp),
				verticalAlignment = Alignment.CenterVertically,
			) {
				Icon(Icons.search, null, Modifier.size(18.dp), tint = AppColors.muted)
				Box(Modifier.weight(1f).padding(start = 10.dp)) {
					if (query.isEmpty()) Text("Buscar pelo @", style = Type.body, color = AppColors.faint)
					BasicTextField(
						query, { query = it.take(21) }, Modifier.fillMaxWidth(),
						textStyle = Type.body.copy(color = AppColors.text), singleLine = true, cursorBrush = SolidColor(AppColors.text),
						keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false),
					)
				}
				if (query.isNotEmpty()) Icon(Icons.close, "Limpar", Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button) { query = "" }.padding(13.dp), tint = AppColors.muted)
			}
			error?.let { Text(it, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp)) }

			LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 40.dp)) {
				if (q.length >= 2) {
					val found = results
					when {
						found == null -> item { Hint("Buscando…") }
						found.isEmpty() -> item { Hint("Ninguém com um @ começando por “$q”.") }
						else -> items(found, key = { "s-" + it.id }) { u ->
							PersonRow(u.user, { open = u.user.ref() }) {
								when (u.rel) {
									Relation.None -> SmallPill("Adicionar", { act { Repo.befriend(u.handle) } })
									Relation.RequestReceived -> SmallPill("Aceitar", {
										requests.incoming.firstOrNull { it.user.id == u.id }?.let { r -> act { Repo.accept(r.id) } } ?: run { open = u.user.ref() }
									})
									Relation.RequestSent -> Tag("Pedido enviado")
									Relation.Friend -> Tag("Amigos")
									Relation.Self -> Tag("Você")
								}
							}
						}
					}
				} else {
					if (requests.incoming.isNotEmpty()) {
						item { Section("Pedidos de amizade") }
						items(requests.incoming, key = { "in-" + it.id }) { r ->
							PersonRow(r.user, { open = r.user.ref() }) {
								SmallPill("Aceitar", { act { Repo.accept(r.id) } })
								SmallPill("Recusar", { act { Repo.decline(r.id) } }, Modifier.padding(start = 6.dp), light = false)
							}
						}
					}
					item { Section(friends?.let { if (it.isEmpty()) "Amigos" else "Amigos · ${it.size}" } ?: "Amigos") }
					val list = friends
					when {
						list == null -> item { Hint("Carregando…") }
						list.isEmpty() -> item { Hint("Nenhum amigo ainda. Busque alguém pelo @, ou toque numa pessoa num álbum.") }
						else -> items(list, key = { "f-" + it.id }) { f -> PersonRow(f, { open = f.ref() }) {} }
					}
					if (requests.outgoing.isNotEmpty()) {
						item { Section("Pedidos enviados") }
						items(requests.outgoing, key = { "out-" + it.id }) { r ->
							PersonRow(r.user, { open = r.user.ref() }) { SmallPill("Cancelar", { act { Repo.cancel(r.id) } }, light = false) }
						}
					}
				}
			}
		}
		open?.let { PersonSheet(it, onClose = close, onProfile = { open = null; onProfile() }) }
	}
}

fun PublicUser.ref() = PersonRef(name, handle, avatarUrl, id)

@Composable
private fun PersonRow(u: PublicUser, onClick: () -> Unit, trailing: @Composable RowScope.() -> Unit) {
	Row(
		Modifier.fillMaxWidth().clickable(role = Role.Button, onClickLabel = "Ver ${u.name}", onClick = onClick).padding(horizontal = 16.dp, vertical = 8.dp),
		verticalAlignment = Alignment.CenterVertically,
	) {
		Avatar(u.name, u.id, u.avatarUrl, 44.dp)
		Column(Modifier.weight(1f).padding(start = 12.dp, end = 8.dp)) {
			Text(u.name.ifEmpty { "Alguém" }, style = Type.heading.copy(fontSize = 16.sp), color = AppColors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
			if (u.handle.isNotEmpty()) Text("@${u.handle}", style = Type.small, color = AppColors.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
		}
		trailing()
	}
}

@Composable
private fun Section(text: String) {
	Text(text, style = Type.label, color = AppColors.muted, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 18.dp, bottom = 4.dp))
}

@Composable
private fun Hint(text: String) {
	Text(text, style = Type.small.copy(fontSize = 13.sp), color = AppColors.muted, modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp))
}

@Composable
private fun Tag(text: String) {
	Box(Modifier.clip(RoundedCornerShape(12.dp)).background(AppColors.field).padding(horizontal = 10.dp, vertical = 6.dp)) {
		Text(text, style = Type.small, color = AppColors.muted)
	}
}
