package com.nelsul.albums.full.feature.people

import androidx.compose.foundation.background
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AccountMe
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.HandleCheck
import com.nelsul.albums.core.People
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.GhostButton
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.SmallPill
import com.nelsul.albums.full.ui.Type
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val handleRule = Regex("^[a-z0-9._]{3,20}$")

/** What people may type in the @ field: lowercase letters, digits, dot and underscore. */
fun cleanHandle(raw: String) = raw.trim().removePrefix("@").lowercase().filter { it in 'a'..'z' || it in '0'..'9' || it == '.' || it == '_' }.take(20)

/**
 * My profile: photo, name and @. They belong to the account service, so they're the same in every
 * nelsul.com app. Also the way to friends and to signing out.
 */
@Composable
fun ProfileScreen(onBack: () -> Unit, onFriends: () -> Unit, onStorage: () -> Unit, onPerformance: () -> Unit, onSignOut: () -> Unit, onExpired: () -> Unit) {
	var me by remember { mutableStateOf<AccountMe?>(null) }
	var name by remember { mutableStateOf("") }
	var handle by remember { mutableStateOf("") }
	var check by remember { mutableStateOf<HandleCheck?>(null) }
	var error by remember { mutableStateOf<String?>(null) }
	var saved by remember { mutableStateOf(false) }
	var saving by remember { mutableStateOf(false) }
	var photoBusy by remember { mutableStateOf(false) }
	val requests by Repo.requests.collectAsState()
	val friends by Repo.friends.collectAsState()
	val scope = rememberCoroutineScope()
	val focus = LocalFocusManager.current
	val fields = remember { BringIntoViewRequester() }

	fun failed(e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message }
	fun take(m: AccountMe) { me = m; name = m.name; handle = m.handle; check = null }

	LaunchedEffect(Unit) {
		launch { runCatching { Repo.loadPeople() } }
		try { take(People.me()) } catch (e: ApiError) { failed(e) }
	}

	val m = me
	val nameChanged = m != null && name.trim() != m.name
	val handleChanged = m != null && handle != m.handle
	val handleOk = !handleChanged || (handleRule.matches(handle) && check?.let { it.handle == handle && it.available } == true)
	// Is the new @ free? Asked a moment after typing stops.
	LaunchedEffect(handle, handleChanged) {
		if (!handleChanged || !handleRule.matches(handle)) return@LaunchedEffect
		delay(400)
		check = runCatching { People.checkHandle(handle) }.getOrNull()
	}

	// A new photo: picked, framed in the circle by the person, then sent as a 512 px JPEG.
	val picker = rememberAvatarPicker { jpeg ->
		photoBusy = true; error = null
		scope.launch {
			try {
				take(People.setAvatar(jpeg))
				runCatching { Repo.refreshMe() }
			} catch (e: ApiError) { failed(e) } finally { photoBusy = false }
		}
	}

	fun save() {
		if (saving || m == null) return
		saving = true; error = null; saved = false
		focus.clearFocus()
		scope.launch {
			try {
				var now: AccountMe = m
				if (nameChanged) now = People.setName(name.trim())
				if (handleChanged) now = People.setHandle(handle)
				take(now)
				saved = true
				runCatching { Repo.refreshMe() }
			} catch (e: ApiError) { failed(e) } finally { saving = false }
		}
	}

	Box(Modifier.fillMaxSize().background(AppColors.bg)) {
		Column(Modifier.fillMaxSize().statusBarsPadding().imePadding()) {
			Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
				Box(Modifier.width(88.dp)) { GlassIconButton(Icons.back, "Voltar", onBack) }
				Text("Perfil", style = Type.heading, color = AppColors.text, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
				// Saving lives up here, where the keyboard never covers it.
				Box(Modifier.width(88.dp), contentAlignment = Alignment.CenterEnd) {
					if (nameChanged || handleChanged) SmallPill(if (saving) "Salvando…" else "Salvar", ::save, enabled = name.isNotBlank() && handleOk && !saving, light = name.isNotBlank() && handleOk)
				}
			}
			Column(
				Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 16.dp),
				horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp),
			) {
				Box(Modifier.padding(top = 8.dp)) {
					Box(Modifier.size(108.dp).clip(CircleShape).border(2.dp, Color(0x8CFFFFFF), CircleShape)
						.clickable(enabled = m != null && !photoBusy, role = Role.Button, onClickLabel = "Trocar foto") {
							focus.clearFocus(); picker.pick()
						}, contentAlignment = Alignment.Center) {
						Avatar(m?.name ?: "", m?.id ?: "", m?.avatarUrl ?: "", 104.dp)
						if (photoBusy) Box(Modifier.size(104.dp).clip(CircleShape).background(Color(0x99000000)), contentAlignment = Alignment.Center) {
							CircularProgressIndicator(Modifier.size(28.dp), color = Color.White, strokeWidth = 2.5.dp)
						}
					}
					Box(Modifier.align(Alignment.BottomEnd).size(34.dp).clip(CircleShape).background(AppColors.pill), contentAlignment = Alignment.Center) {
						Icon(Icons.camera, null, Modifier.size(18.dp), tint = AppColors.pillInk)
					}
				}
				if (m != null && m.avatarUrl.isNotEmpty() && !photoBusy) Text(
					"Remover foto", style = Type.label, color = AppColors.muted,
					modifier = Modifier.clip(CircleShape).clickable(role = Role.Button) {
						photoBusy = true; error = null
						scope.launch {
							try { take(People.removeAvatar()); runCatching { Repo.refreshMe() } } catch (e: ApiError) { failed(e) } finally { photoBusy = false }
						}
					}.padding(horizontal = 12.dp, vertical = 12.dp),
				)

				// Keep the fields and the @ hint above the keyboard while typing.
				LaunchedEffect(handle, name) { if (nameChanged || handleChanged) { delay(150); fields.bringIntoView() } }
				Glass(Modifier.fillMaxWidth().bringIntoViewRequester(fields), RoundedCornerShape(22.dp)) {
					Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
						Field("Nome", name, { name = it.take(40); saved = false }, KeyboardCapitalization.Words, enabled = m != null)
						Field("@", handle, { handle = cleanHandle(it); saved = false; check = null }, KeyboardCapitalization.None, enabled = m != null, prefix = "@")
						val hint = when {
							!handleChanged -> null
							!handleRule.matches(handle) -> "De 3 a 20 letras minúsculas, números, ponto ou _." to AppColors.muted
							check?.handle != handle -> "Conferindo…" to AppColors.muted
							check?.available == true -> "@$handle está livre" to AppColors.live
							else -> "Esse @ já está em uso." to AppColors.error
						}
						hint?.let { (text, color) -> Text(text, style = Type.small, color = color, modifier = Modifier.padding(start = 4.dp)) }
					}
				}
				(error ?: picker.failed)?.let { Text(it, style = Type.label, color = AppColors.error, textAlign = TextAlign.Center) }
				if (saved && !nameChanged && !handleChanged) Text("Salvo.", style = Type.label, color = AppColors.live)

				Glass(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).clickable(role = Role.Button, onClick = onFriends), RoundedCornerShape(22.dp)) {
					Row(Modifier.padding(horizontal = 14.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
						Icon(Icons.people, null, Modifier.size(22.dp), tint = AppColors.text)
						Column(Modifier.weight(1f).padding(start = 12.dp)) {
							Text("Amigos", style = Type.heading, color = AppColors.text)
							Text(friends?.let { "${it.size} ${if (it.size == 1) "amigo" else "amigos"}" } ?: "Pedidos e amizades", style = Type.small, color = AppColors.muted)
						}
						if (requests.incoming.isNotEmpty()) Box(Modifier.padding(end = 8.dp).size(24.dp).clip(CircleShape).background(AppColors.error), contentAlignment = Alignment.Center) {
							Text("${requests.incoming.size}", style = Type.small.copy(fontSize = 12.sp), color = AppColors.pillInk)
						}
						Icon(Icons.chevron, null, Modifier.size(18.dp), tint = AppColors.muted)
					}
				}

				Glass(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).clickable(role = Role.Button, onClick = onStorage), RoundedCornerShape(22.dp)) {
					Row(Modifier.padding(horizontal = 14.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
						Icon(Icons.download, null, Modifier.size(22.dp), tint = AppColors.text)
						Column(Modifier.weight(1f).padding(start = 12.dp)) {
							Text("Armazenamento", style = Type.heading, color = AppColors.text)
							Text("Fotos guardadas neste aparelho", style = Type.small, color = AppColors.muted)
						}
						Icon(Icons.chevron, null, Modifier.size(18.dp), tint = AppColors.muted)
					}
				}

				Glass(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).clickable(role = Role.Button, onClick = onPerformance), RoundedCornerShape(22.dp)) {
					Row(Modifier.padding(horizontal = 14.dp, vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
						Icon(Icons.gauge, null, Modifier.size(22.dp), tint = AppColors.text)
						Column(Modifier.weight(1f).padding(start = 12.dp)) {
							Text("Desempenho", style = Type.heading, color = AppColors.text)
							Text("Deixar o app mais leve neste aparelho", style = Type.small, color = AppColors.muted)
						}
						Icon(Icons.chevron, null, Modifier.size(18.dp), tint = AppColors.muted)
					}
				}

				Text("Seu perfil e seus amigos são os mesmos no Cotinha e no Games Night.", style = Type.small.copy(fontSize = 12.sp), color = AppColors.faint, textAlign = TextAlign.Center)
				var leaving by remember { mutableStateOf(false) }
				GhostButton("Sair", { leaving = true }, Modifier.fillMaxWidth().navigationBarsPadding(), color = AppColors.error)
				if (leaving) com.nelsul.albums.full.ui.Confirm("Sair da conta?", "Para entrar de novo, você recebe um código por e-mail. Envios em andamento param.", "Sair",
					onConfirm = onSignOut, onDismiss = { leaving = false })
			}
		}
		AvatarCropHost(picker)
	}
}

@Composable
private fun Field(label: String, value: String, onChange: (String) -> Unit, caps: KeyboardCapitalization, enabled: Boolean, prefix: String? = null) {
	Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(AppColors.field).padding(horizontal = 14.dp, vertical = 8.dp)) {
		Text(if (prefix != null) "Seu @" else label, style = Type.small, color = AppColors.muted)
		Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.height(30.dp)) {
			if (prefix != null) Text(prefix, style = Type.heading, color = AppColors.muted)
			BasicTextField(
				value, onChange, Modifier.fillMaxWidth(), enabled = enabled,
				textStyle = Type.heading.copy(color = AppColors.text), singleLine = true, cursorBrush = SolidColor(AppColors.text),
				keyboardOptions = KeyboardOptions(capitalization = caps, imeAction = ImeAction.Done, autoCorrectEnabled = prefix == null),
			)
		}
	}
}
