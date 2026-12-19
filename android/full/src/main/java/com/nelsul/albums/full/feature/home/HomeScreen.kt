package com.nelsul.albums.full.feature.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.Album
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.InvitePreview
import com.nelsul.albums.core.Trips
import com.nelsul.albums.core.upload.Uploads
import com.nelsul.albums.core.Repo
import com.nelsul.albums.core.coverOf
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.Backdrop
import com.nelsul.albums.full.ui.Cover
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.PillButton
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.paletteOf
import com.nelsul.albums.full.ui.kindFrameBehind
import com.nelsul.albums.full.ui.kindFrame
import com.nelsul.albums.full.ui.sharedCover
import kotlinx.coroutines.launch

private val filters = listOf(null to "Tudo", AlbumKind.Trip to "Viagens", AlbumKind.Wedding to "Casamentos", AlbumKind.Birthday to "Aniversários", AlbumKind.DayOut to "Rolês de dia", AlbumKind.NightOut to "Rolês de noite", AlbumKind.Christmas to "Natal")

/** The albums I'm in, as in Apple Invites: the featured one big, the others in a grid. */
@Composable
fun HomeScreen(onOpen: (String) -> Unit, onNewTrip: () -> Unit, onProfile: () -> Unit, onExpired: () -> Unit) {
	val albums by Repo.albums.collectAsState()
	val covers by Repo.covers.collectAsState()
	val me by Repo.me.collectAsState()
	val arrivals by Uploads.arrivals.collectAsState()
	var filter by rememberSaveable { mutableStateOf<String?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	var joining by rememberSaveable { mutableStateOf(false) }
	val requests by Repo.requests.collectAsState()
	val unread by Repo.unread.collectAsState()
	val waiting by Repo.waiting.collectAsState()
	val scope = rememberCoroutineScope()
	var busyId by remember { mutableStateOf<String?>(null) }
	var allWaiting by rememberSaveable { mutableStateOf(false) }
	// Two invites fill a 4.7" screen: one there, the rest a tap away.
	val waitingCap = if (androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp < 700) 1 else 2
	var tries by remember { mutableIntStateOf(0) }
	// Answering an invite or dropping a request, then the lists again.
	fun answer(id: String, action: suspend () -> Unit, then: () -> Unit = {}) {
		busyId = id
		scope.launch {
			try { action(); runCatching { Repo.loadWaiting() }; error = null; then() }
			catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
			finally { busyId = null }
		}
	}

	LaunchedEffect(arrivals, tries) {
		try { Repo.loadHome(); error = null } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	}
	// Friend requests waiting show as a dot on my avatar. The account service being slow mustn't hold the albums.
	LaunchedEffect(Unit) { runCatching { Repo.loadPeople() } }

	val shown = albums.orEmpty().filter { a -> filter == null || a.kind == filter }
	// The featured album: one happening now, else the newest event.
	val featured = shown.firstOrNull(Repo::happeningNow) ?: shown.firstOrNull()
	val others = shown.filter { it.id != featured?.id }
	// Two by two on a phone, more on a tablet or an unfolded phone.
	val perRow = (androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp / 200).coerceIn(2, 5)

	Box(Modifier.fillMaxSize()) {
		Backdrop(featured?.albumKind ?: AlbumKind.Trip, featured?.let { coverOf(it, covers) })
		LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(bottom = 140.dp)) {
			item {
				Row(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
					Text("Álbuns", style = Type.title.copy(fontSize = 34.sp), color = AppColors.text, modifier = Modifier.weight(1f))
					Box {
						var plus by remember { mutableStateOf(false) }
						GlassIconButton(Icons.plus, "Novo álbum ou entrar com código", { plus = true })
						androidx.compose.material3.DropdownMenu(plus, { plus = false }, containerColor = AppColors.sheet, shape = RoundedCornerShape(20.dp)) {
							androidx.compose.material3.DropdownMenuItem({ Text("Novo álbum", color = AppColors.text) }, { plus = false; onNewTrip() }, leadingIcon = { Icon(Icons.plus, null, tint = AppColors.text) })
							androidx.compose.material3.DropdownMenuItem({ Text("Entrar com código", color = AppColors.text) }, { plus = false; joining = true }, leadingIcon = { Icon(Icons.code, null, tint = AppColors.text) })
						}
					}
					Spacer(Modifier.size(8.dp))
					Box {
						Box(Modifier.size(44.dp).clip(CircleShape).border(2.dp, Color(0x8CFFFFFF), CircleShape).clickable(role = Role.Button, onClickLabel = "Perfil e amigos", onClick = onProfile), contentAlignment = Alignment.Center) {
							Avatar(me?.name ?: "", me?.id ?: "", me?.avatarUrl ?: "", 40.dp)
						}
						if (requests.incoming.isNotEmpty()) Box(Modifier.align(Alignment.TopEnd).size(14.dp).clip(CircleShape).background(AppColors.bg).padding(2.dp).clip(CircleShape).background(AppColors.error))
					}
				}
			}
			item {
				LazyRow(Modifier.padding(top = 8.dp), contentPadding = PaddingValues(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
					items(filters) { (kind, label) ->
						val on = filter == kind?.id
						// A 36 dp chip in a 44 dp touch area.
						Box(Modifier.heightIn(min = 44.dp).selectable(on, role = Role.Tab) { filter = kind?.id }, contentAlignment = Alignment.Center) {
							Box(
								Modifier.heightIn(min = 36.dp).clip(CircleShape).background(if (on) AppColors.pill else AppColors.glassStrong).border(1.dp, if (on) Color.Transparent else AppColors.glassLine, CircleShape)
									.padding(horizontal = 14.dp, vertical = 6.dp),
								contentAlignment = Alignment.Center,
							) { Text(label, style = Type.label, color = if (on) AppColors.pillInk else AppColors.text) }
						}
					}
				}
			}
			if (waiting.isNotEmpty()) {
				item {
					Text("Convites e pedidos", style = Type.heading, color = AppColors.text, modifier = Modifier.padding(start = 16.dp, top = 18.dp, bottom = 6.dp))
				}
				// Two at most, so the albums still show on the first screen; the rest a tap away.
				items(if (allWaiting) waiting else waiting.take(waitingCap), key = { "w" + it.albumId }) { w ->
					WaitingCard(w, busy = busyId == w.albumId,
						onAccept = { answer(w.albumId, { Api.acceptInvite(w.albumId); Repo.loadHome() }) { onOpen(w.albumId) } },
						onDecline = { answer(w.albumId, { if (w.isInvited) Api.declineInvite(w.albumId) else Api.withdrawRequest(w.albumId) }) },
					)
				}
				if (waiting.size > waitingCap && !allWaiting) item {
					Text("Ver todos (${waiting.size})", style = Type.label.copy(fontWeight = FontWeight.Bold), color = AppColors.text,
						modifier = Modifier.padding(horizontal = 16.dp).heightIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button) { allWaiting = true }.padding(horizontal = 4.dp, vertical = 12.dp))
				}
			}
			if (error != null && albums != null) item { Text(error!!, style = Type.label, color = AppColors.error, modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) }
			when {
				albums == null && error == null -> item { Text("Carregando…", style = Type.label, color = AppColors.muted, modifier = Modifier.padding(24.dp)) }
				error != null && albums == null -> item {
					Column(Modifier.fillMaxWidth().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
						Text(error!!, style = Type.body, color = AppColors.text)
						PillButton("Tentar de novo", { error = null; tries++ }, Modifier.padding(top = 16.dp))
					}
				}
				featured == null -> item { Empty(filter == null, onNewTrip) { joining = true } }
				else -> {
					item { Featured(featured, coverOf(featured, covers)) { onOpen(featured.id) } }
					if (others.isNotEmpty()) item {
						Text("Outros álbuns", style = Type.heading, color = AppColors.text, modifier = Modifier.padding(start = 16.dp, top = 20.dp, bottom = 10.dp))
					}
					items(others.chunked(perRow)) { pair ->
						Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
							pair.forEach { a -> Small(a, coverOf(a, covers), Modifier.weight(1f)) { onOpen(a.id) } }
							repeat(perRow - pair.size) { Spacer(Modifier.weight(1f)) }
						}
					}
				}
			}
		}

		NotificationOffer(albums.orEmpty().isNotEmpty())

		if (joining) JoinSheet(
			onClose = { joining = false; scope.launch { runCatching { Repo.loadWaiting() } } },
			onJoined = { id -> joining = false; scope.launch { runCatching { Repo.loadHome() } }; onOpen(id) },
			onExpired = onExpired,
		)
	}
}

/**
 * An album I'm not in yet: invited (accept or decline) or asked to join (waiting for the owner). Only
 * its cover, name and owner show until then.
 */
@Composable
private fun WaitingCard(w: InvitePreview, busy: Boolean, onAccept: () -> Unit, onDecline: () -> Unit) {
	val kind = AlbumKind.of(w.kind)
	Glass(Modifier.padding(horizontal = 16.dp, vertical = 5.dp).fillMaxWidth(), RoundedCornerShape(22.dp)) {
		Column(Modifier.padding(10.dp)) {
			Row(verticalAlignment = Alignment.CenterVertically) {
				Cover(kind, w.coverUrl, Modifier.size(64.dp).clip(RoundedCornerShape(14.dp)), sizePx = 192)
				Column(Modifier.weight(1f).padding(start = 12.dp)) {
					Text(w.title, style = Type.heading.copy(fontSize = 16.sp), color = AppColors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
					Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
						val who = if (w.isInvited) w.invitedBy ?: w.owner else w.owner
						Avatar(who.name, who.id, who.avatarUrl, 20.dp)
						Text(
							if (w.isInvited) "${who.name.ifEmpty { "Alguém" }} te convidou" else "Esperando ${w.owner.name.ifEmpty { "o dono" }} aprovar",
							style = Type.small, color = AppColors.muted, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 6.dp),
						)
					}
				}
			}
			Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
				if (w.isInvited) {
					SecondaryPill("Recusar", onDecline, Modifier.weight(1f), enabled = !busy)
					PillButton("Aceitar", onAccept, Modifier.weight(1f), loading = busy)
				} else SecondaryPill("Cancelar pedido", onDecline, Modifier.fillMaxWidth(), enabled = !busy)
			}
		}
	}
}

@Composable
private fun SecondaryPill(text: String, onClick: () -> Unit, modifier: Modifier, enabled: Boolean = true) {
	Box(
		modifier.height(50.dp).clip(CircleShape).background(AppColors.field).clickable(enabled = enabled, role = Role.Button, onClick = onClick),
		contentAlignment = Alignment.Center,
	) { Text(text, style = Type.label.copy(fontSize = 14.sp), color = AppColors.text) }
}

@Composable
private fun Featured(a: Album, cover: String?, onClick: () -> Unit) {
	val start = Trips.parse(a.startsOn)
	val end = Trips.parse(a.endsOn ?: a.startsOn)
	val day = Trips.today(start, end)
	val look = paletteOf(a.albumKind)
	val framed = a.albumKind != AlbumKind.Other
	Box(
		Modifier.padding(horizontal = 16.dp).padding(top = 14.dp).fillMaxWidth().height(404.dp).sharedCover(a.id)
			.kindFrameBehind(a.albumKind, 32.dp).clip(RoundedCornerShape(32.dp)).kindFrame(a.albumKind, 32.dp)
			.clickable(role = Role.Button, onClickLabel = "Abrir ${a.title}", onClick = onClick),
	) {
		Cover(a.albumKind, cover, Modifier.fillMaxSize(), sizePx = 1200)
		if (day != null) Glass(Modifier.padding(if (framed) 22.dp else 16.dp).height(32.dp), CircleShape) {
			Row(Modifier.align(Alignment.Center).padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
				Box(Modifier.size(8.dp).clip(CircleShape).background(AppColors.live))
				Text(if (end != null && start != null && end != start) "Dia $day de ${Trips.days(start, end).size}" else "Hoje", style = Type.small, color = AppColors.text, modifier = Modifier.padding(start = 6.dp))
			}
		}
		Glass(Modifier.align(Alignment.BottomCenter).padding(if (framed) 18.dp else 12.dp).fillMaxWidth(), RoundedCornerShape(24.dp)) {
			Row(Modifier.padding(start = 14.dp, end = 10.dp, top = 10.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
				Column(Modifier.weight(1f).padding(end = 10.dp)) {
					Text(a.title, style = kindTitle(look, 30), color = AppColors.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
					Text(listOf(a.albumKind.label, Trips.range(start, Trips.parse(a.endsOn)), "${a.memberCount} ${if (a.memberCount == 1) "pessoa" else "pessoas"}").filter { it.isNotEmpty() }.joinToString(" · "),
						style = Type.small, color = AppColors.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
				}
				Box(Modifier.height(48.dp).clip(CircleShape).background(AppColors.pill).padding(horizontal = 20.dp), contentAlignment = Alignment.Center) {
					Text("Abrir", style = Type.button, color = AppColors.pillInk)
				}
			}
		}
	}
}

@Composable
private fun Small(a: Album, cover: String?, modifier: Modifier, onClick: () -> Unit) {
	val look = paletteOf(a.albumKind)
	val framed = a.albumKind != AlbumKind.Other
	Box(modifier.height(190.dp).kindFrameBehind(a.albumKind, 26.dp, small = true).clip(RoundedCornerShape(26.dp)).kindFrame(a.albumKind, 26.dp, small = true)
		.clickable(role = Role.Button, onClickLabel = "Abrir ${a.title}", onClick = onClick)) {
		Cover(a.albumKind, cover, Modifier.fillMaxSize(), sizePx = 600)
		Glass(Modifier.align(Alignment.BottomCenter).padding(if (framed) 9.dp else 6.dp).fillMaxWidth(), RoundedCornerShape(14.dp), color = AppColors.glassStrong) {
			Column(Modifier.padding(horizontal = 10.dp, vertical = 8.dp)) {
				Text(a.title, style = if (framed) kindTitle(look, 15) else Type.heading.copy(fontSize = 15.sp), color = AppColors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
				Text(a.albumKind.label, style = look.label(12f, androidx.compose.ui.text.font.FontWeight.SemiBold), color = if (framed) look.pick else AppColors.muted)
			}
		}
	}
}

@Composable
private fun Empty(all: Boolean, onNewTrip: () -> Unit, onJoin: () -> Unit) {
	Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 48.dp), horizontalAlignment = Alignment.CenterHorizontally) {
		Text(if (all) "Nenhum álbum ainda" else "Nenhum álbum deste tipo", style = Type.title, color = AppColors.text)
		Text("Crie um álbum ou entre num álbum com o código que te mandaram.", style = Type.body, color = AppColors.muted, modifier = Modifier.padding(top = 8.dp, bottom = 20.dp))
		PillButton("Criar álbum", onNewTrip, Modifier.fillMaxWidth())
		Text("Entrar com código", style = Type.button, color = AppColors.text,
			modifier = Modifier.padding(top = 8.dp).fillMaxWidth().heightIn(min = 48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onJoin).padding(vertical = 14.dp),
			textAlign = androidx.compose.ui.text.style.TextAlign.Center)
	}
}

/** Joining an album with its code: type it, see which album it is, then join. */
@Composable
private fun JoinSheet(onClose: () -> Unit, onJoined: (String) -> Unit, onExpired: () -> Unit) {
	var code by rememberSaveable { mutableStateOf("") }
	var preview by remember { mutableStateOf<InvitePreview?>(null) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val focus = remember { FocusRequester() }
	LaunchedEffect(Unit) { focus.requestFocus() }

	fun look() {
		if (busy || code.isBlank()) return
		busy = true; error = null
		scope.launch {
			try { preview = Api.invite(code.uppercase()) } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { busy = false }
		}
	}

	// The code lets me in at once only when I was invited; otherwise it asks the owner.
	fun join() {
		val p = preview ?: return
		busy = true; error = null
		scope.launch {
			try {
				val r = Api.join(code.uppercase())
				if (r.album != null) onJoined(p.albumId) else preview = r.requested ?: p.copy(state = "requested")
			} catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { busy = false }
		}
	}

	fun withdraw() {
		val p = preview ?: return
		busy = true; error = null
		scope.launch {
			try { Api.withdrawRequest(p.albumId); preview = p.copy(state = "") } catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { busy = false }
		}
	}

	// Its own window: above the tab bar, with the keyboard open or not.
	androidx.compose.ui.window.Dialog(onClose, androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
	Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0x660B0B0F), Color(0xCC0B0B0F)))).clickable(onClick = onClose)) {
		Glass(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().imePadding().padding(12.dp).fillMaxWidth().clickable(enabled = false) {}, RoundedCornerShape(30.dp), color = AppColors.sheet) {
			Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
				Row(verticalAlignment = Alignment.CenterVertically) {
					Text("Entrar com código", style = Type.title.copy(fontSize = 22.sp), color = AppColors.text, modifier = Modifier.weight(1f))
					GlassIconButton(Icons.close, "Fechar", onClose)
				}
				val p = preview
				if (p == null) {
					Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(AppColors.field).padding(horizontal = 14.dp, vertical = 10.dp)) {
						Text("Código do convite", style = Type.small, color = AppColors.muted)
						BasicTextField(
							// Upper case only as shown: changing the text on each key made fast typing lose letters.
							code, { code = it.filter { c -> c.isLetterOrDigit() }.take(12) },
							Modifier.fillMaxWidth().padding(top = 4.dp).focusRequester(focus),
							textStyle = Type.title.copy(fontSize = 22.sp, letterSpacing = 3.sp, color = AppColors.text),
							singleLine = true, cursorBrush = SolidColor(AppColors.text),
							keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, imeAction = ImeAction.Go, autoCorrectEnabled = false),
							keyboardActions = KeyboardActions(onGo = { look() }),
							visualTransformation = { t -> androidx.compose.ui.text.input.TransformedText(androidx.compose.ui.text.AnnotatedString(t.text.uppercase()), androidx.compose.ui.text.input.OffsetMapping.Identity) },
						)
					}
					error?.let { Text(it, style = Type.label, color = AppColors.error) }
					// A code copied from the invite message: one tap, read only then (Android shows that it was read).
					val clipboard = androidx.compose.ui.platform.LocalContext.current.getSystemService(android.content.ClipboardManager::class.java)
					if (code.isEmpty() && clipboard?.hasPrimaryClip() == true) Text("Colar código", style = Type.label.copy(fontWeight = FontWeight.Bold), color = AppColors.text,
						modifier = Modifier.heightIn(min = 44.dp).clip(CircleShape).clickable(role = Role.Button) {
							val text = clipboard.primaryClip?.getItemAt(0)?.coerceToText(null)?.toString().orEmpty()
							// The code alone, or the last word of the invite text.
							code = text.trim().split(Regex("\\s+")).lastOrNull { it.length in 6..12 }?.filter { it.isLetterOrDigit() }?.uppercase()?.take(12).orEmpty()
							if (code.length >= 6) look() else error = "Não achei um código no que você copiou."
						}.padding(horizontal = 4.dp, vertical = 12.dp))
					PillButton("Ver álbum", ::look, Modifier.fillMaxWidth(), enabled = code.length >= 6, loading = busy)
				} else {
					// Outside, only the cover, the name and the owner.
					Cover(AlbumKind.of(p.kind), p.coverUrl, Modifier.fillMaxWidth().height(150.dp).clip(RoundedCornerShape(20.dp)), sizePx = 720)
					Row(verticalAlignment = Alignment.CenterVertically) {
						Avatar(p.owner.name, p.owner.id, p.owner.avatarUrl, 44.dp)
						Column(Modifier.padding(start = 12.dp)) {
							Text(p.title, style = Type.heading, color = AppColors.text)
							Text("${AlbumKind.of(p.kind).label} de ${p.owner.name.ifEmpty { "alguém" }} · ${p.memberCount} ${if (p.memberCount == 1) "pessoa" else "pessoas"}", style = Type.small, color = AppColors.muted)
						}
					}
					error?.let { Text(it, style = Type.label, color = AppColors.error) }
					when {
						p.isMember -> PillButton("Abrir álbum", { onJoined(p.albumId) }, Modifier.fillMaxWidth())
						p.isInvited -> PillButton("Aceitar convite", ::join, Modifier.fillMaxWidth(), loading = busy)
						p.isRequested -> {
							Text("Pedido enviado. ${p.owner.name.ifEmpty { "O dono" }} precisa aprovar sua entrada; você recebe uma notificação.", style = Type.body.copy(fontSize = 14.sp), color = AppColors.text)
							PillButton("Ok", onClose, Modifier.fillMaxWidth())
							Text(
								"Cancelar pedido", style = Type.label, color = AppColors.muted,
								modifier = Modifier.align(Alignment.CenterHorizontally).clip(CircleShape).clickable(enabled = !busy, role = Role.Button, onClick = ::withdraw).padding(horizontal = 16.dp, vertical = 12.dp),
							)
						}
						else -> {
							PillButton("Pedir para entrar", ::join, Modifier.fillMaxWidth(), loading = busy)
							Text("${p.owner.name.ifEmpty { "Quem criou o álbum" }} aprova quem entra. Quem entra vê e envia fotos.", style = Type.small.copy(fontWeight = FontWeight.Normal), color = AppColors.faint, modifier = Modifier.align(Alignment.CenterHorizontally))
						}
					}
				}
			}
		}
	}
}
}

/**
 * Asked with context, once: after the person has an album, what system notifications are for, then the
 * system's question (Android 13+). "Agora não" is remembered; the album asks again only when sending photos.
 */
@Composable
private fun NotificationOffer(hasAlbums: Boolean) {
	val ctx = androidx.compose.ui.platform.LocalContext.current
	val prefs = remember { ctx.getSharedPreferences("notifications", 0) }
	val granted = androidx.core.content.ContextCompat.checkSelfPermission(ctx, android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED
	var open by remember { mutableStateOf(false) }
	LaunchedEffect(hasAlbums, granted) {
		if (hasAlbums && !granted && !prefs.getBoolean("offered", false)) { kotlinx.coroutines.delay(1200); open = true }
	}
	val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) {}
	fun done() { open = false; prefs.edit().putBoolean("offered", true).apply() }
	if (open) androidx.compose.material3.AlertDialog(
		// Closing it without answering asks again another time; only "Agora não" is an answer.
		onDismissRequest = { open = false },
		title = { Text("Quer saber quando alguém curtir ou comentar?") },
		text = { Text("Avisamos de fotos novas, curtidas, comentários e convites nos seus álbuns. Dá para mudar depois nos ajustes do Android.") },
		confirmButton = { androidx.compose.material3.TextButton({ done(); ask.launch(android.Manifest.permission.POST_NOTIFICATIONS) }) { Text("Ativar") } },
		dismissButton = { androidx.compose.material3.TextButton(::done) { Text("Agora não") } },
	)
}

/** An album's title on its card in the list, in its kind's letters: serif and gold leaf, heavy round, glowing. */
private fun kindTitle(look: com.nelsul.albums.full.ui.AlbumPalette, size: Int): androidx.compose.ui.text.TextStyle {
	val glow = look.glow
	val fill = look.titleFill
	// Small titles drop the display letters' tight spacing (it squeezed them on the small cards).
	var s = look.display(size).copy(lineHeight = (size * 1.08).sp).let { if (size < 20) it.copy(letterSpacing = 0.sp) else it }
	if (glow != null) s = s.copy(shadow = androidx.compose.ui.graphics.Shadow(glow, androidx.compose.ui.geometry.Offset.Zero, 18f))
	if (fill != null) s = s.copy(brush = androidx.compose.ui.graphics.Brush.verticalGradient(fill))
	return s
}
