package com.nelsul.albums.full.feature.welcome

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.lerp
import com.nelsul.albums.core.Accounts
import com.nelsul.albums.core.AlbumKind
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.ApiError
import com.nelsul.albums.core.Repo
import com.nelsul.albums.full.ui.AppColors
import com.nelsul.albums.full.ui.Glass
import com.nelsul.albums.full.ui.GlassIconButton
import com.nelsul.albums.full.ui.Icons
import com.nelsul.albums.full.ui.PillButton
import com.nelsul.albums.full.ui.Type
import com.nelsul.albums.full.ui.kindBrush
import kotlinx.coroutines.launch
import kotlin.math.absoluteValue

private data class Example(val kind: AlbumKind, val title: String, val whenText: String, val where: String, val dot: Color)

private val examples = listOf(
	Example(AlbumKind.Trip, "Patagônia", "3–10 fev", "Calafate · Chaltén · Ushuaia", Color(0xFF5AB0FF)),
	Example(AlbumKind.Wedding, "Ana & Léo", "Sáb, 14 nov", "Fazenda Vila Rica", Color(0xFFFFE3B0)),
	Example(AlbumKind.Birthday, "30 da Bia", "Sáb, 2 out", "Casa da Bia", Color(0xFFFFD66B)),
	Example(AlbumKind.NightOut, "Sexta no Baixo", "Sex, 21 nov", "Centro", Color(0xFFFF2E93)),
)

private enum class Step { Welcome, Email, Code }

/** First screen: a carousel of example albums, as in Apple Invites, then email and code in a glass sheet. */
@Composable
fun WelcomeScreen(onSignedIn: (needsProfile: Boolean) -> Unit) {
	val pager = rememberPagerState(initialPage = examples.size * 1000) { Int.MAX_VALUE }
	val current = examples[pager.currentPage % examples.size]
	var step by rememberSaveable { mutableStateOf(Step.Welcome) }
	var email by rememberSaveable { mutableStateOf("") }
	var code by rememberSaveable { mutableStateOf("") }
	var busy by remember { mutableStateOf(false) }
	var error by remember { mutableStateOf<String?>(null) }
	val scope = rememberCoroutineScope()

	fun sendCode() {
		if (busy) return
		busy = true; error = null
		scope.launch {
			try {
				Accounts.requestCode(email)
				code = ""
				step = Step.Code
			} catch (e: ApiError) { error = e.message } finally { busy = false }
		}
	}

	fun verify() {
		if (busy || code.length != 6) return
		busy = true; error = null
		scope.launch {
			try {
				Accounts.verify(email, code)
				// A new account (the account service creates it with just the email) sets up its profile first.
				val needsProfile = runCatching { Repo.loadAccount() }.getOrDefault(false)
				Repo.me.value = runCatching { Api.syncMe() }.getOrNull()
				onSignedIn(needsProfile)
			} catch (e: ApiError) { error = e.message; code = "" } finally { busy = false }
		}
	}

	Box(Modifier.fillMaxSize().background(AppColors.bg)) {
		Box(Modifier.fillMaxSize().graphicsLayer { alpha = 0.55f }.background(kindBrush(current.kind)))
		Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color(0x400B0B0F), Color(0x8C1E120E), Color(0xEB0B0B0F)))))

		Column(Modifier.fillMaxSize().statusBarsPadding()) {
			Spacer(Modifier.height(24.dp))
			HorizontalPager(
				state = pager,
				pageSize = PageSize.Fixed(196.dp),
				contentPadding = PaddingValues(horizontal = 82.dp),
				pageSpacing = 0.dp,
				modifier = Modifier.fillMaxWidth().height(300.dp),
			) { page ->
				val offset = (pager.currentPage - page) + pager.currentPageOffsetFraction
				ExampleCard(
					examples[page % examples.size],
					Modifier.graphicsLayer {
						val o = offset.coerceIn(-1f, 1f)
						rotationZ = -o * 6f
						val s = lerp(1f, 0.86f, o.absoluteValue)
						scaleX = s; scaleY = s
						translationY = o.absoluteValue * 24f
					},
				)
			}
		}

		if (step == Step.Welcome) {
			Column(Modifier.fillMaxWidth().align(Alignment.BottomCenter).navigationBarsPadding().padding(start = 24.dp, end = 24.dp, bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
				Text("Boas-vindas ao", style = Type.label, color = AppColors.faint)
				Text("Albums", style = Type.display.copy(fontSize = 42.sp, lineHeight = 46.sp), color = AppColors.text)
				Spacer(Modifier.height(8.dp))
				Text(
					"Um álbum para cada viagem, casamento, aniversário ou rolê. Todo mundo envia as fotos, em qualidade original.",
					style = Type.body.copy(fontSize = 14.sp), color = AppColors.muted, textAlign = TextAlign.Center,
				)
				Spacer(Modifier.height(28.dp))
				PillButton("Entrar com e-mail", { error = null; step = Step.Email }, Modifier.width(236.dp))
				Spacer(Modifier.height(6.dp))
				Text("Já usa a Cotinha ou o Games Night? É o mesmo login.", style = Type.small, color = AppColors.muted, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
				Spacer(Modifier.height(8.dp))
			}
		} else {
			Glass(
				Modifier.align(Alignment.BottomCenter).navigationBarsPadding().imePadding().padding(12.dp).fillMaxWidth(),
				RoundedCornerShape(30.dp),
				color = AppColors.sheet,
			) {
				Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
					Row(verticalAlignment = Alignment.CenterVertically) {
						Column(Modifier.weight(1f)) {
							Text(if (step == Step.Email) "Entrar" else "Confira seu e-mail", style = Type.title.copy(fontSize = 22.sp), color = AppColors.text)
							if (step == Step.Code) Text("Mandamos 6 números para $email", style = Type.label.copy(fontWeight = FontWeight.Normal), color = AppColors.muted)
						}
						GlassIconButton(Icons.close, "Fechar", { step = Step.Welcome; error = null })
					}
					if (step == Step.Email) EmailField(email, { email = it }, onDone = ::sendCode)
					else CodeField(code, { v -> code = v.filter(Char::isDigit).take(6); if (code.length == 6) verify() })
					error?.let { Text(it, style = Type.label, color = AppColors.error) }
					if (step == Step.Email) PillButton("Receber código", ::sendCode, Modifier.fillMaxWidth(), enabled = email.contains('@'), loading = busy)
					else {
						PillButton("Entrar", ::verify, Modifier.fillMaxWidth(), enabled = code.length == 6, loading = busy)
						Text(
							"Trocar e-mail", style = Type.label, color = AppColors.muted,
							modifier = Modifier.align(Alignment.CenterHorizontally).clip(CircleShape).clickable { step = Step.Email; error = null }.padding(horizontal = 16.dp, vertical = 12.dp),
						)
					}
				}
			}
		}
	}
}

@Composable
private fun ExampleCard(e: Example, modifier: Modifier = Modifier) {
	Box(modifier.fillMaxSize().clip(RoundedCornerShape(26.dp)).background(kindBrush(e.kind)).border(1.dp, Color(0x38FFFFFF), RoundedCornerShape(26.dp))) {
		Glass(Modifier.padding(10.dp).height(26.dp), CircleShape) {
			Row(Modifier.padding(horizontal = 9.dp).align(Alignment.Center), verticalAlignment = Alignment.CenterVertically) {
				Box(Modifier.size(8.dp).clip(CircleShape).background(e.dot))
				Text(e.kind.label, style = Type.small.copy(fontSize = 11.sp), color = AppColors.text, modifier = Modifier.padding(start = 5.dp))
			}
		}
		Box(Modifier.fillMaxWidth().height(170.dp).align(Alignment.BottomCenter).background(Brush.verticalGradient(listOf(Color.Transparent, Color(0x99000000)))))
		Column(Modifier.align(Alignment.BottomCenter).padding(bottom = 14.dp, start = 10.dp, end = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
			Row(Modifier.padding(bottom = 6.dp)) {
				listOf(Color(0xFFFFD66B), Color(0xFF8EC9FF), Color(0xFFF28DB2), Color(0xFF9BE3B5)).forEachIndexed { i, c ->
					Box(Modifier.offset(x = (-6 * i).dp).size(20.dp).clip(CircleShape).background(Color.White).padding(2.dp).clip(CircleShape).background(c))
				}
			}
			Text(e.title, style = Type.title.copy(fontSize = 23.sp), color = Color.White, textAlign = TextAlign.Center)
			Text(e.whenText, style = Type.small.copy(fontSize = 11.sp), color = Color(0xE0FFFFFF))
			Text(e.where, style = Type.small.copy(fontSize = 11.sp, fontWeight = FontWeight.Normal), color = Color(0xBFFFFFFF), textAlign = TextAlign.Center)
		}
	}
}

@Composable
private fun EmailField(value: String, onChange: (String) -> Unit, onDone: () -> Unit) {
	val focus = remember { FocusRequester() }
	LaunchedEffect(Unit) { focus.requestFocus() }
	Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(AppColors.field).padding(horizontal = 14.dp, vertical = 10.dp)) {
		Text("Seu e-mail", style = Type.small, color = AppColors.muted)
		BasicTextField(
			value, onChange,
			Modifier.fillMaxWidth().padding(top = 4.dp).focusRequester(focus),
			textStyle = Type.body.copy(fontSize = 16.sp, color = AppColors.text),
			singleLine = true,
			cursorBrush = SolidColor(AppColors.text),
			keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Send, autoCorrectEnabled = false),
			keyboardActions = KeyboardActions(onSend = { onDone() }),
		)
	}
}

/** Six boxes over one hidden field, so the phone's "paste code" and autofill work. */
@Composable
private fun CodeField(value: String, onChange: (String) -> Unit) {
	val focus = remember { FocusRequester() }
	LaunchedEffect(Unit) { focus.requestFocus() }
	BasicTextField(
		value, onChange,
		Modifier.fillMaxWidth().focusRequester(focus),
		singleLine = true,
		keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword, imeAction = ImeAction.Done),
		decorationBox = {
			Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
				repeat(6) { i ->
					val active = i == value.length
					Box(
						Modifier.weight(1f).height(50.dp).clip(RoundedCornerShape(14.dp)).background(AppColors.field)
							.border(1.5.dp, if (active) AppColors.text.copy(alpha = 0.9f) else Color(0x2EFFFFFF), RoundedCornerShape(14.dp)),
						contentAlignment = Alignment.Center,
					) { Text(value.getOrNull(i)?.toString() ?: "", style = Type.title.copy(fontSize = 22.sp), color = AppColors.text) }
				}
			}
		},
	)
}
