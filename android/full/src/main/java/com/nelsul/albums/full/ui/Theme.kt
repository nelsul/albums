package com.nelsul.albums.full.ui

import androidx.compose.material3.darkColorScheme
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import com.nelsul.albums.full.R
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.nelsul.albums.core.AlbumKind

/**
 * The full app outside albums follows Apple Invites: near-black, photos first, glass over live-blurred covers,
 * white pills. Inside an album, the album kind's palette ([paletteOf]). Fonts: Inter and Bricolage Grotesque
 * (SIL OFL, res/font), the same as the iOS app.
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

/** Cotinha's blue: the app's own pieces that still use it (the tactile buttons' defaults). Trips themselves are an island ([TripPalette]). */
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

/** Variable fonts: each weight is an instance of the same file. */
private fun variable(res: Int) = FontFamily(
	listOf(FontWeight.Normal, FontWeight.Medium, FontWeight.SemiBold, FontWeight.Bold, FontWeight.ExtraBold, FontWeight.Black).map { w ->
		Font(res, w, variationSettings = FontVariation.Settings(FontVariation.weight(w.weight)))
	},
)

object Type {
	val sans = variable(R.font.inter)
	val grotesque = variable(R.font.bricolage)
	private val display0 = grotesque
	val display = TextStyle(fontFamily = display0, fontWeight = FontWeight.ExtraBold, fontSize = 38.sp, letterSpacing = (-1).sp, lineHeight = 40.sp)
	val title = TextStyle(fontFamily = display0, fontWeight = FontWeight.ExtraBold, fontSize = 30.sp, letterSpacing = (-0.5).sp, lineHeight = 34.sp)
	val heading = TextStyle(fontFamily = display0, fontWeight = FontWeight.Bold, fontSize = 20.sp, lineHeight = 24.sp)
	val body = TextStyle(fontFamily = sans, fontWeight = FontWeight.Normal, fontSize = 15.sp, lineHeight = 21.sp)
	val label = TextStyle(fontFamily = sans, fontWeight = FontWeight.SemiBold, fontSize = 13.sp, lineHeight = 18.sp)
	val small = TextStyle(fontFamily = sans, fontWeight = FontWeight.Medium, fontSize = 12.sp, lineHeight = 16.sp)
	val button = TextStyle(fontFamily = sans, fontWeight = FontWeight.Bold, fontSize = 16.sp)
}

/** Stand-in covers until an album has photos: one mood per kind (the same as the iOS app). */
fun kindBrush(kind: AlbumKind): Brush = when (kind) {
	AlbumKind.Trip -> Brush.verticalGradient(listOf(Color(0xFF8EC5E8), Color(0xFF3C7A8A), Color(0xFF183C47)))
	AlbumKind.Wedding -> Brush.verticalGradient(listOf(Color(0xFFF2E6D8), Color(0xFFE4CFA8), Color(0xFFB79560)))
	AlbumKind.Birthday -> Brush.verticalGradient(listOf(Color(0xFF3A1C5C), Color(0xFFB8337A), Color(0xFFFF8A5B)))
	AlbumKind.DayOut -> Brush.verticalGradient(listOf(Color(0xFFB7D3E9), Color(0xFF7FA36B), Color(0xFF2F5D3A)))
	AlbumKind.NightOut -> Brush.verticalGradient(listOf(Color(0xFF1B2A4A), Color(0xFF3B4F7A), Color(0xFF7A3E8A)))
	AlbumKind.Christmas -> ChristmasBrush
	AlbumKind.Other -> Brush.verticalGradient(listOf(Color(0xFF2B3B5C), Color(0xFF5B4A55), Color(0xFF1B1B22)))
}

/**
 * Pine, a short turn into Christmas red (a long one goes brown), a thin gold ribbon across the red, then the
 * night. The same in all four apps.
 */
private val ChristmasBrush = Brush.verticalGradient(
	0f to Color(0xFF1F5A3A), 0.36f to Color(0xFF14402A), 0.54f to Color(0xFF8E1B2B),
	0.6f to Color(0xFFC8963A), 0.66f to Color(0xFF8E1B2B), 1f to Color(0xFF07140D),
)

/** The colors of an album's screens: each kind has its own look inside the album (iOS: Palette in Theme.swift). */
data class AlbumPalette(
	val bg: Color, val surface: Color, val text: Color, val muted: Color, val dashed: Color,
	val accent: Color, val accentInk: Color, val accentEdge: Color, val ticketEdge: Color,
	/** Floating controls over the photos. */
	val glass: Color,
	/** Secondary text over photos (the place, the moment). */
	val soft: Color,
	/** Photo tiles and cards. */
	val tile: Color,
	val line: Color,
	/** What's chosen: today's ticket, the photos picked to save. */
	val pick: Color, val pickEdge: Color, val pickInk: Color,
	/** Word buttons (Selecionar, Cancelar). */
	val link: Color,
	/** Saying yes to someone (Aprovar). */
	val ok: Color, val okInk: Color,
	/** The title in a serif (weddings). */
	val serif: Boolean = false,
	/** A glow behind the title (night out). */
	val glow: Color? = null,
	/** Confetti over the cover (birthdays). */
	val confetti: Boolean = false,
	/** Snow falling over the cover (Christmas). */
	val snow: Boolean = false,
	/** The accent as small text on the album's surfaces (the date dialog): the accent, unless it's too dark to read there (Christmas red). */
	val accentText: Color = accent,
	// Each kind's dress (the same as the iOS apps' Palette and AlbumPalette).
	/** The people tag on the cover; the dates tag is [pick]. */
	val second: StickerColor = Stickers.peach,
	/** Solid cards for the day tickets (a trip's cream paper); the surface otherwise. */
	val card: StickerColor? = null,
	/** Round, heavy letters for the title and labels (a trip). */
	val rounded: Boolean = false,
	/** The title's colors, top to bottom (gold leaf at a wedding); the text color without them. */
	val titleFill: List<Color>? = null,
	/** How tall the cover's themed edge is ([CoverEdge]), in dp: 0 for none. */
	val edge: Int = 0,
	/** The cover fades into the page at the bottom; under a silhouette it only darkens. */
	val fades: Boolean = true,
	/** Pale dots behind the days and the section's title (a trip's printed paper). */
	val dotted: Boolean = false,
	/** How round the photos' corners are in the grid at 3 per row, in dp. */
	val tileRadius: Int = 0,
) {
	/** The album's title type: the brand's grotesque, a serif for weddings, the grotesque at its heaviest for trips. */
	fun display(size: Int): TextStyle = when {
		serif -> TextStyle(fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, fontSize = size.sp, lineHeight = (size * 1.08).sp)
		rounded -> TextStyle(fontFamily = Type.grotesque, fontWeight = FontWeight.Black, fontSize = size.sp, letterSpacing = (-0.5).sp, lineHeight = (size * 1.05).sp)
		else -> TextStyle(fontFamily = Type.grotesque, fontWeight = FontWeight.ExtraBold, fontSize = size.sp, letterSpacing = (-1).sp, lineHeight = (size * 1.05).sp)
	}

	/** Small words in a shape (a tag, a ticket). */
	fun label(size: Float, weight: FontWeight = FontWeight.ExtraBold): TextStyle =
		TextStyle(fontFamily = if (rounded) Type.grotesque else Type.sans, fontWeight = weight, fontSize = size.sp, lineHeight = (size * 1.25f).sp)
}

private fun palette(
	bg: Long, accent: Long, accentEdge: Long, accentInk: Long, text: Long = 0xFFF5F5F7, muted: Long = 0xFFA9B4C6,
	pick: StickerColor = Stickers.butter, serif: Boolean = false, glow: Color? = null, confetti: Boolean = false, snow: Boolean = false,
): AlbumPalette {
	val b = Color(bg)
	val t = Color(text)
	// Surfaces are the background lifted toward the text color.
	fun lift(f: Float) = androidx.compose.ui.graphics.lerp(b, t, f)
	return AlbumPalette(
		bg = b, surface = lift(0.10f), text = t, muted = Color(muted), dashed = lift(0.25f),
		accent = Color(accent), accentInk = Color(accentInk), accentEdge = Color(accentEdge), ticketEdge = lift(0.03f),
		glass = b.copy(alpha = 0.6f), soft = lift(0.8f), tile = lift(0.06f), line = lift(0.16f),
		pick = pick.fill, pickEdge = pick.edge, pickInk = pick.ink, link = Color(accent),
		ok = Stickers.mint.fill, okInk = Stickers.mint.ink, serif = serif, glow = glow, confetti = confetti, snow = snow,
	)
}

/**
 * An island getaway, in the spirit of Animal Crossing: New Horizons: sea-green pages, cream paper cards with brown
 * ink, sunny yellow for what's picked, leaf green, heavy round letters, waves under the cover.
 */
val TripPalette = palette(0xFF0B6A63, 0xFFFFD23F, 0xFFC9980F, 0xFF5B4420, text = 0xFFFFFBEA, muted = 0xFFC8EFE6,
	pick = StickerColor(Color(0xFFFFD23F), Color(0xFFC9980F), Color(0xFF5B4420))).copy(
	surface = Color(0xFF167A72), tile = Color(0xFF0E5E58), line = Color(0xFF2A8C83), ticketEdge = Color(0xFF07504A),
	second = StickerColor(Color(0xFF9BDB6E), Color(0xFF5FA33B), Color(0xFF21430F)),
	card = StickerColor(Color(0xFFFBF4DA), Color(0xFFC9B98C), Color(0xFF6B5333)),
	rounded = true, edge = 46, fades = false, dotted = true, tileRadius = 12,
)

/** Each kind's look inside the album. Outside albums the app stays Apple Invites. */
fun paletteOf(kind: AlbumKind): AlbumPalette = when (kind) {
	AlbumKind.Trip -> TripPalette
	// An invitation: warm darks, champagne and gold leaf, a serif title, petals, a gold rule.
	AlbumKind.Wedding -> palette(0xFF15110C, 0xFFD9B45A, 0xFFA2802F, 0xFF241A05, text = 0xFFF6EEDF, muted = 0xFFC9B99B,
		pick = StickerColor(Color(0xFFF3E3C3), Color(0xFFC9B38A), Color(0xFF2A2010)), serif = true).copy(
		second = StickerColor(Color(0xFFD9B45A), Color(0xFFA2802F), Color(0xFF241A05)),
		titleFill = listOf(Color(0xFFFFF3D6), Color(0xFFE9C877), Color(0xFFC79A3E)), edge = 26)
	// Party: deep purple, hot pink, butter, confetti and balloons on the cover, bunting under it.
	AlbumKind.Birthday -> palette(0xFF170D22, 0xFFFF5FA2, 0xFFC2306F, 0xFF3A0A1E, text = 0xFFFFF4FB, muted = 0xFFCDB3DA, confetti = true).copy(
		second = StickerColor(Color(0xFF9CCBFF), Color(0xFF5F95D0), Color(0xFF0B1B33)), edge = 38)
	// A day at the park: deep green, mint, sky-blue picks, hills with the sun rising behind them.
	AlbumKind.DayOut -> palette(0xFF0B1712, 0xFF7EE0B0, 0xFF48A87C, 0xFF0A2A1A, text = 0xFFF1FBF5, muted = 0xFFA6C7B6,
		pick = StickerColor(Color(0xFF9CCBFF), Color(0xFF5F95D0), Color(0xFF0B1B33))).copy(second = Stickers.butter, edge = 96, fades = false)
	// Neon: near black, pink and cyan, a glowing title over a skyline with lit windows.
	AlbumKind.NightOut -> palette(0xFF07050E, 0xFFFF2E93, 0xFFB0105F, 0xFF2B0016, text = 0xFFFFF2FA, muted = 0xFFB9A7C9,
		pick = StickerColor(Color(0xFF3BF0FF), Color(0xFF0FA8B8), Color(0xFF00262B)), glow = Color(0xFFFF2E93)).copy(
		second = StickerColor(Color(0xFFFF2E93), Color(0xFFB0105F), Color(0xFFFFF2FA)), edge = 64, fades = false)
	// Christmas: a pine-green night, Christmas red, gold picks and words (red is too dark to read as small text), snow on
	// the cover and a string of lights under it.
	AlbumKind.Christmas -> palette(0xFF0B1A12, 0xFFD7263D, 0xFFA01B2D, 0xFFFFF8EC, text = 0xFFFFF8EC, muted = 0xFFB9C9B4,
		pick = StickerColor(Color(0xFFF2C14E), Color(0xFFB8891F), Color(0xFF2A1C00)), snow = true).copy(link = Color(0xFFF2C14E), accentText = Color(0xFFF2C14E),
		second = StickerColor(Color(0xFFC41E34), Color(0xFFA01B2D), Color(0xFFFFF8EC)), edge = 40)
	AlbumKind.Other -> palette(0xFF0B0B10, 0xFFF5F5F7, 0xFF9A9AA2, 0xFF0B0B10)
}

/** Material's colors, for the system pieces the app uses as they are (confirmation dialogs). */
val appColorScheme = darkColorScheme(
	primary = AppColors.text, onPrimary = AppColors.pillInk,
	surface = Color(0xFF1C1C22), onSurface = AppColors.text, onSurfaceVariant = AppColors.muted,
	surfaceContainerHigh = Color(0xFF1C1C22), background = AppColors.bg, onBackground = AppColors.text, error = AppColors.error,
)
