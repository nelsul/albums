package com.nelsul.albums.full.feature.album

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Comment
import com.nelsul.albums.core.Person
import com.nelsul.albums.full.feature.people.PersonRef
import com.nelsul.albums.core.formatAgo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.AlbumPalette
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.full.ui.TripPalette
import kotlinx.coroutines.launch

fun Person.ref() = PersonRef(name, handle, avatarUrl, id)

/** A sheet from the bottom, in the album's colors, over a dimmed screen. Back or a tap outside closes it. */
@Composable
private fun AlbumSheet(title: String, p: AlbumPalette, onClose: () -> Unit, tall: Boolean, content: @Composable ColumnScope.() -> Unit) {
	BackHandler(onBack = onClose)
	Box(Modifier.fillMaxSize().background(Color(0x990B0B0F)).clickable(onClick = onClose).imePadding()) {
		Column(
			Modifier.align(Alignment.BottomCenter).fillMaxWidth().then(if (tall) Modifier.fillMaxHeight(0.75f) else Modifier.heightIn(max = 460.dp))
				.clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp)).background(p.surface).clickable(enabled = false) {}
				.navigationBarsPadding(),
		) {
			Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
				Text(title, style = Type.heading.copy(fontWeight = FontWeight.ExtraBold), color = p.text, modifier = Modifier.weight(1f))
				Icon(Icons.close, "Fechar", Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onClose).padding(12.dp), tint = p.muted)
			}
			content()
		}
	}
}

/**
 * A photo's comments, oldest first, with a field to write one. Its author, whoever sent the photo and
 * the album's owner can delete a comment. [onCount] tells the screen the new count.
 */
@Composable
fun CommentsSheet(
	mediaId: String, myId: String?, canModerate: Boolean, p: AlbumPalette,
	onClose: () -> Unit, onPerson: (PersonRef) -> Unit, onCount: (Int) -> Unit,
) {
	var comments by remember { mutableStateOf<List<Comment>?>(null) }
	var text by remember { mutableStateOf("") }
	var sending by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	var deleting by remember { mutableStateOf<Comment?>(null) }
	val list = rememberLazyListState()
	val scope = rememberCoroutineScope()

	LaunchedEffect(mediaId) {
		try { comments = Api.comments(mediaId).also { onCount(it.size) } } catch (e: ApiError) { error = e.message }
	}
	LaunchedEffect(comments?.size) { comments?.let { if (it.isNotEmpty()) list.scrollToItem(it.size - 1) } }

	fun send() {
		val body = text.trim()
		if (body.isEmpty() || sending) return
		sending = true; error = null
		scope.launch {
			try {
				val c = Api.comment(mediaId, body)
				comments = comments.orEmpty() + c
				onCount(comments!!.size)
				text = ""
			} catch (e: ApiError) { error = e.message } finally { sending = false }
		}
	}

	AlbumSheet("Comentários", p, onClose, tall = true) {
		val shown = comments
		LazyColumn(Modifier.weight(1f).fillMaxWidth(), state = list, contentPadding = PaddingValues(vertical = 6.dp)) {
			when {
				shown == null -> item { Hint(if (error == null) "Carregando…" else "", p) }
				shown.isEmpty() -> item { Hint("Nenhum comentário ainda. Diga o que achou!", p) }
				else -> items(shown, key = { it.id }) { c ->
					Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp)) {
						Avatar(c.author.name, c.author.id, c.author.avatarUrl, 36.dp, Modifier.clip(CircleShape).clickable(role = Role.Button) { onPerson(c.author.ref()) })
						Column(Modifier.weight(1f).padding(start = 10.dp, end = 4.dp)) {
							Row(verticalAlignment = Alignment.CenterVertically) {
								Text(c.author.name.ifEmpty { "Alguém" }, style = Type.label.copy(fontWeight = FontWeight.ExtraBold), color = p.text, maxLines = 1, overflow = TextOverflow.Ellipsis,
									modifier = Modifier.weight(1f, fill = false).clickable { onPerson(c.author.ref()) })
								Text(" · ${formatAgo(c.createdAt)}", style = Type.small, color = p.muted)
							}
							Text(c.body, style = Type.body, color = p.text)
						}
						if (c.author.id == myId || canModerate) {
							Icon(Icons.trash, "Apagar comentário", Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Button) { deleting = c }.padding(13.dp), tint = p.muted)
						}
					}
				}
			}
		}
		error?.let { Text(it, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) }
		Row(Modifier.fillMaxWidth().padding(start = 12.dp, end = 8.dp, top = 6.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
			Box(Modifier.weight(1f).heightIn(min = 46.dp).clip(RoundedCornerShape(23.dp)).background(p.bg).padding(horizontal = 16.dp, vertical = 12.dp), contentAlignment = Alignment.CenterStart) {
				if (text.isEmpty()) Text("Escreva um comentário", style = Type.body, color = p.muted)
				BasicTextField(
					text, { text = it.take(1000) }, Modifier.fillMaxWidth(),
					textStyle = Type.body.copy(color = p.text), maxLines = 4, cursorBrush = SolidColor(p.text),
					// Enter sends, as in a chat.
					keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Send),
					keyboardActions = KeyboardActions(onSend = { send() }),
				)
			}
			val ready = text.isNotBlank() && !sending
			Box(
				Modifier.padding(start = 8.dp).size(46.dp).clip(CircleShape).background(if (ready) p.accent else p.bg)
					.clickable(enabled = ready, role = Role.Button, onClickLabel = "Enviar", onClick = ::send),
				contentAlignment = Alignment.Center,
			) {
				if (sending) CircularProgressIndicator(Modifier.size(20.dp), color = p.accentInk, strokeWidth = 2.dp)
				else Icon(Icons.send, "Enviar", Modifier.size(20.dp), tint = if (ready) p.accentInk else p.muted)
			}
		}
	}

	deleting?.let { c ->
		AlertDialog(
			onDismissRequest = { deleting = null },
			title = { Text("Apagar comentário?") },
			text = { Text("Ele some para todo mundo.") },
			confirmButton = {
				TextButton(onClick = {
					deleting = null
					scope.launch {
						try {
							Api.deleteComment(c.id)
							comments = comments.orEmpty().filterNot { it.id == c.id }
							onCount(comments!!.size)
						} catch (e: ApiError) { error = e.message }
					}
				}) { Text("Apagar", color = AppColors.error) }
			},
			dismissButton = { TextButton(onClick = { deleting = null }) { Text("Cancelar") } },
		)
	}
}

/** Who liked a photo, most recent first. */
@Composable
fun LikesSheet(mediaId: String, p: AlbumPalette, onClose: () -> Unit, onPerson: (PersonRef) -> Unit) {
	var people by remember { mutableStateOf<List<Person>?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	LaunchedEffect(mediaId) { try { people = Api.likes(mediaId) } catch (e: ApiError) { error = e.message } }
	AlbumSheet("Curtidas", p, onClose, tall = false) {
		val shown = people
		LazyColumn(Modifier.fillMaxWidth(), contentPadding = PaddingValues(bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
			when {
				shown == null -> item { Hint(error ?: "Carregando…", p) }
				shown.isEmpty() -> item { Hint("Ninguém curtiu ainda.", p) }
				else -> items(shown, key = { it.id }) { u ->
					Row(
						Modifier.fillMaxWidth().clickable(role = Role.Button) { onPerson(u.ref()) }.padding(horizontal = 16.dp, vertical = 8.dp),
						verticalAlignment = Alignment.CenterVertically,
					) {
						Avatar(u.name, u.id, u.avatarUrl, 40.dp)
						Column(Modifier.padding(start = 12.dp)) {
							Text(u.name.ifEmpty { "Alguém" }, style = Type.heading.copy(fontSize = 16.sp), color = p.text)
							if (u.handle.isNotEmpty()) Text("@${u.handle}", style = Type.small, color = p.muted)
						}
					}
				}
			}
		}
	}
}

@Composable
private fun Hint(text: String, p: AlbumPalette) {
	Text(text, style = Type.small.copy(fontSize = 13.sp), color = p.muted, modifier = Modifier.padding(horizontal = 20.dp, vertical = 14.dp))
}
