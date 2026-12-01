package com.nelsul.albums.full.feature.people

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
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
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.HandleCheck
import com.nelsul.albums.core.Handles
import com.nelsul.albums.core.People
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Avatar
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.PillButton
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.kindBrush
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The first screen of a brand-new account (the account service creates it with just the email): a photo,
 * a name and an @, before anything else. They're the same in every nelsul.com app. The same as iOS.
 */
@Composable
fun NewProfileScreen(onDone: () -> Unit, onSignOut: () -> Unit, onExpired: () -> Unit) {
	val account by Repo.account.collectAsState()
	val a = account
	var name by rememberSaveable { mutableStateOf(a?.name.orEmpty()) }
	// What the person typed in the @ field; null while it just follows the name (the suggestion).
	var typedHandle by rememberSaveable { mutableStateOf<String?>(null) }
	var photo by remember { mutableStateOf<ByteArray?>(null) }
	var check by remember { mutableStateOf<HandleCheck?>(null) }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()
	val focus = LocalFocusManager.current
	val picker = rememberAvatarPicker { photo = it }

	val handle = typedHandle ?: a?.handle?.takeIf { it.isNotEmpty() } ?: Handles.suggestion(name, a?.email.orEmpty())
	// Is the @ free? Asked a moment after typing stops (the effect restarts on every change).
	LaunchedEffect(handle) {
		check = null
		if (handle == a?.handle || !Handles.isValid(handle)) return@LaunchedEffect
		delay(400)
		check = runCatching { People.checkHandle(handle) }.getOrNull()
	}
	val hint = when {
		handle == a?.handle -> null
		!Handles.isValid(handle) -> "De 3 a 20 letras minúsculas, números, ponto ou _." to AppColors.muted
		check?.handle != handle -> "Conferindo…" to AppColors.muted
		check?.available == true -> "@$handle está livre" to AppColors.live
		else -> "Esse @ já está em uso." to AppColors.error
	}
	val ready = name.isNotBlank() && (handle == a?.handle || (Handles.isValid(handle) && check?.handle == handle && check?.available == true))

	fun save() {
		val acc = a ?: return
		if (busy) return
		busy = true; error = null
		focus.clearFocus()
		scope.launch {
			try {
				var now = acc
				if (name.trim() != acc.name) now = People.setName(name.trim())
				if (handle != acc.handle) now = People.setHandle(handle)
				photo?.let { now = People.setAvatar(it) }
				Repo.account.value = now
				runCatching { Repo.refreshMe() }
				onDone()
			} catch (e: ApiError) { if (e.isUnauthorized) onExpired() else error = e.message } finally { busy = false }
		}
	}

	Box(Modifier.fillMaxSize().background(AppColors.bg)) {
		Box(Modifier.fillMaxSize().background(kindBrush(AlbumKind.Trip)).background(Color(0xBF0B0B0F)))
		Column(
			Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
			horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp),
		) {
			Column(Modifier.padding(top = 28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
				Text("Crie seu perfil", style = Type.title, color = AppColors.text)
				Text("É assim que você aparece nos álbuns. Vale também para a Cotinha e o Games Night.",
					style = Type.body.copy(fontSize = 14.sp), color = AppColors.muted, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 6.dp))
			}
			Box(Modifier.padding(vertical = 6.dp)) {
				Box(
					Modifier.size(108.dp).clip(CircleShape).border(2.dp, Color(0x8CFFFFFF), CircleShape)
						.clickable(role = Role.Button, onClickLabel = "Escolher foto") { focus.clearFocus(); picker.pick() },
					contentAlignment = Alignment.Center,
				) {
					val bmp = remember(photo) { photo?.let { BitmapFactory.decodeByteArray(it, 0, it.size)?.asImageBitmap() } }
					if (bmp != null) Image(bmp, null, Modifier.size(104.dp).clip(CircleShape), contentScale = ContentScale.Crop)
					else Avatar(name, a?.id.orEmpty(), a?.avatarUrl.orEmpty(), 104.dp)
				}
				Box(Modifier.align(Alignment.BottomEnd).size(34.dp).clip(CircleShape).background(AppColors.pill), contentAlignment = Alignment.Center) {
					Icon(Icons.camera, null, Modifier.size(18.dp), tint = AppColors.pillInk)
				}
			}
			picker.failed?.let { Text(it, style = Type.label, color = AppColors.error) }
			Glass(Modifier.fillMaxWidth(), RoundedCornerShape(22.dp)) {
				Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
					SetupField("Seu nome", name, { name = it.take(40) }, KeyboardCapitalization.Words)
					SetupField("Seu @", handle, { typedHandle = Handles.clean(it) }, KeyboardCapitalization.None, prefix = "@")
					hint?.let { (text, color) -> Text(text, style = Type.small, color = color, modifier = Modifier.padding(start = 4.dp)) }
				}
			}
			error?.let { Text(it, style = Type.label, color = AppColors.error, textAlign = TextAlign.Center) }
			PillButton("Continuar", ::save, Modifier.fillMaxWidth(), enabled = ready, loading = busy)
			Text("Sair", style = Type.label, color = AppColors.muted,
				modifier = Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onSignOut).padding(horizontal = 16.dp, vertical = 12.dp))
		}
		AvatarCropHost(picker)
	}
}

@Composable
private fun SetupField(label: String, value: String, onChange: (String) -> Unit, caps: KeyboardCapitalization, prefix: String? = null) {
	Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(AppColors.field).padding(horizontal = 14.dp, vertical = 8.dp)) {
		Text(label, style = Type.small, color = AppColors.muted)
		Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.height(30.dp)) {
			if (prefix != null) Text(prefix, style = Type.heading, color = AppColors.muted)
			BasicTextField(
				value, onChange, Modifier.fillMaxWidth(),
				textStyle = Type.heading.copy(color = AppColors.text), singleLine = true, cursorBrush = SolidColor(AppColors.text),
				keyboardOptions = KeyboardOptions(capitalization = caps, imeAction = ImeAction.Done, autoCorrectEnabled = prefix == null),
			)
		}
	}
}
