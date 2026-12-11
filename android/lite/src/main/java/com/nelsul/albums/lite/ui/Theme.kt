package com.nelsul.albums.lite.ui

import androidx.compose.material3.darkColorScheme
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AlbumKind

/**
 * The app outside albums follows Apple Invites: near-black, photos first, glass panels, white pills.
 * Fonts: the system sans for now (Inter and Bricolage Grotesque can be bundled later; one place to change).
 */
object AppColors {
	val bg = Color(0xFF0B0B0F)
	val text = Color(0xFFF5F5F7)
	val muted = Color(0xB8F5F5F7)
	val faint = Color(0x80F5F5F7)
	val glass = Color(0x9916161C)
	/** Glass for controls floating over photos: Lite has no blur, so a lighter tint lets the photo show through the text. */
	val glassStrong = Color(0xF016161C)
	/** Sheets over the screen: opaque, so nothing behind shows through their text. */
	val sheet = Color(0xFF16161C)
	/** A white pill that can't be tapped yet: dimmed, but opaque, so nothing shows through it. */
	val pillOff = Color(0xFF7A7A80)
	val glassLine = Color(0x29FFFFFF)
	val field = Color(0x1AFFFFFF)
	val pill = Color(0xFFF5F5F7)
	val pillInk = Color(0xFF111114)
	val live = Color(0xFF7CF0A0)
	val error = Color(0xFFFF8F8F)
}

/** Inside a trip album: Cotinha's warmth with an island feel, in blue. Tokens from the design canvas. */
object TripColors {
	val bg = Color(0xFF0A0E14)
	val surface = Color(0xFF141A22)
	val surface2 = Color(0xFF1C2430)
	val line = Color(0xFF25303D)
	val dashed = Color(0xFF3A4858)
	val text = Color(0xFFF2F5F9)
	val muted = Color(0xFF95A3B4)
	val soft = Color(0xFFC8D3E0)
	val accent = Color(0xFF5AB0FF)
	val accentInk = Color(0xFF0A0E14)
	val accentShadow = Color(0xFF2F7BC8)
	val pressedShadow = Color(0xFF0E131A)
	val glass = Color(0x990E141E)
}

/** Pastel stickers: fill, the darker "pressed" edge, and the ink. */
data class StickerColor(val fill: Color, val edge: Color, val ink: Color)

object Stickers {
	val butter = StickerColor(Color(0xFFFFD66B), Color(0xFFC9A23E), Color(0xFF2A1E00))
	val peach = StickerColor(Color(0xFFFFB38A), Color(0xFFC97F57), Color(0xFF3A1600))
	val mint = StickerColor(Color(0xFF8EE3B5), Color(0xFF5BAF84), Color(0xFF06301A))
	val lilac = StickerColor(Color(0xFFC9B6FF), Color(0xFF9580D0), Color(0xFF1D1240))
}

object Type {
	private val sans = FontFamily.Default
	val display = TextStyle(fontFamily = sans, fontWeight = FontWeight.ExtraBold, fontSize = 34.sp, letterSpacing = (-1).sp, lineHeight = 36.sp)
	val title = TextStyle(fontFamily = sans, fontWeight = FontWeight.ExtraBold, fontSize = 26.sp, letterSpacing = (-0.5).sp, lineHeight = 30.sp)
	val heading = TextStyle(fontFamily = sans, fontWeight = FontWeight.Bold, fontSize = 17.sp, lineHeight = 22.sp)
	val body = TextStyle(fontFamily = sans, fontWeight = FontWeight.Normal, fontSize = 15.sp, lineHeight = 21.sp)
	val label = TextStyle(fontFamily = sans, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, lineHeight = 18.sp)
	val small = TextStyle(fontFamily = sans, fontWeight = FontWeight.Medium, fontSize = 12.sp, lineHeight = 16.sp)
	val button = TextStyle(fontFamily = sans, fontWeight = FontWeight.Bold, fontSize = 16.sp)
}

/** Stand-in covers until an album has photos: one mood per kind (the gradients of the canvas). */
fun kindBrush(kind: AlbumKind): Brush = when (kind) {
	AlbumKind.Trip -> Brush.verticalGradient(listOf(Color(0xFF8FB8D8), Color(0xFFD9E6EE), Color(0xFF4F6E7A), Color(0xFF2E6F73), Color(0xFF0F2E33)))
	AlbumKind.Wedding -> Brush.verticalGradient(listOf(Color(0xFFD8C8B4), Color(0xFFB89F86), Color(0xFF8A735E)))
	AlbumKind.Birthday -> Brush.verticalGradient(listOf(Color(0xFF6A2F57), Color(0xFFB23A7A), Color(0xFF2B1630)))
	AlbumKind.DayOut -> Brush.verticalGradient(listOf(Color(0xFF8FD3F4), Color(0xFFC9ECFA), Color(0xFF7CC26B), Color(0xFF2F6B33)))
	AlbumKind.NightOut -> Brush.linearGradient(listOf(Color(0xFFFF2E93), Color(0xFF7A5CFF), Color(0xFF0E0A1A)))
	// Pine, a short turn into Christmas red (a long one goes brown), a thin gold ribbon across the red, then
	// the night: the same as the full app.
	AlbumKind.Christmas -> Brush.verticalGradient(
		0f to Color(0xFF1F5A3A), 0.36f to Color(0xFF14402A), 0.54f to Color(0xFF8E1B2B),
		0.6f to Color(0xFFC8963A), 0.66f to Color(0xFF8E1B2B), 1f to Color(0xFF07140D),
	)
	AlbumKind.Other -> Brush.verticalGradient(listOf(Color(0xFF3A3A46), Color(0xFF16161C)))
}

/** Material's colors, for the system pieces the app uses as they are (confirmation dialogs). */
val appColorScheme = darkColorScheme(
	primary = AppColors.text, onPrimary = AppColors.pillInk,
	surface = Color(0xFF1C1C22), onSurface = AppColors.text, onSurfaceVariant = AppColors.muted,
	surfaceContainerHigh = Color(0xFF1C1C22), background = AppColors.bg, onBackground = AppColors.text, error = AppColors.error,
)
