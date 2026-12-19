import AlbumsKit
import SwiftUI

// The app outside albums follows Apple Invites: near-black, photos first, glass panels, white pills.
// Inside an album, its kind's look (`AlbumPalette`, `KindDecor.swift`): a trip is an island in the
// spirit of Animal Crossing: New Horizons. Same tokens as Android (android/lite/.../ui/Theme.kt).

extension Color {
	init(hex: UInt32, alpha: Double = 1) {
		self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
	}

	/// 0xAARRGGBB, as Android writes them.
	init(argb: UInt32) {
		self.init(hex: argb & 0xFFFFFF, alpha: Double(argb >> 24) / 255)
	}
}

enum AppColors {
	static let bg = Color(hex: 0x0B0B0F)
	static let text = Color(hex: 0xF5F5F7)
	static let muted = Color(argb: 0xB8F5F5F7)
	static let faint = Color(argb: 0x80F5F5F7)
	static let glass = Color(argb: 0x9916161C)
	static let glassLine = Color(argb: 0x29FFFFFF)
	static let field = Color(argb: 0x1AFFFFFF)
	static let pill = Color(hex: 0xF5F5F7)
	static let pillInk = Color(hex: 0x111114)
	/// A white pill that can't be tapped yet: dimmed, but opaque, so nothing shows through it.
	static let pillOff = Color(hex: 0x7A7A80)
	static let live = Color(hex: 0x7CF0A0)
	static let error = Color(hex: 0xFF8F8F)
	static let heart = Color(hex: 0xFF5C7A)
}

enum TripColors {
	static let bg = Color(hex: 0x0A0E14)
	static let surface = Color(hex: 0x141A22)
	static let surface2 = Color(hex: 0x1C2430)
	static let line = Color(hex: 0x25303D)
	static let dashed = Color(hex: 0x3A4858)
	static let text = Color(hex: 0xF2F5F9)
	static let muted = Color(hex: 0x95A3B4)
	static let soft = Color(hex: 0xC8D3E0)
	static let accent = Color(hex: 0x5AB0FF)
	static let accentInk = Color(hex: 0x0A0E14)
	static let accentShadow = Color(hex: 0x2F7BC8)
	static let pressedShadow = Color(hex: 0x0E131A)
	static let glass = Color(argb: 0x990E141E)
}

/// Pastel stickers: fill, the darker "pressed" edge, and the ink.
struct StickerColor {
	let fill: Color, edge: Color, ink: Color
}

enum Stickers {
	static let butter = StickerColor(fill: Color(hex: 0xFFD66B), edge: Color(hex: 0xC9A23E), ink: Color(hex: 0x2A1E00))
	static let peach = StickerColor(fill: Color(hex: 0xFFB38A), edge: Color(hex: 0xC97F57), ink: Color(hex: 0x3A1600))
	static let mint = StickerColor(fill: Color(hex: 0x8EE3B5), edge: Color(hex: 0x5BAF84), ink: Color(hex: 0x06301A))
	static let lilac = StickerColor(fill: Color(hex: 0xC9B6FF), edge: Color(hex: 0x9580D0), ink: Color(hex: 0x1D1240))
	static let sky = StickerColor(fill: Color(hex: 0x8EC9FF), edge: Color(hex: 0x5A93C7), ink: Color(hex: 0x06213A))
}

/// The type scale. System font (SF), like Android uses the system sans, at sizes that follow the text
/// size chosen in Settings (Dynamic Type), as Android's sp do.
@MainActor
enum Type {
	static var display: Font { .app(size: 34, weight: .heavy) }
	static var title: Font { .app(size: 26, weight: .heavy) }
	static var heading: Font { .app(size: 17, weight: .bold) }
	static var body: Font { .app(size: 15) }
	static var label: Font { .app(size: 13, weight: .semibold) }
	static var small: Font { .app(size: 12, weight: .medium) }
	static var button: Font { .app(size: 16, weight: .bold) }
}

extension Font {
	/// The system font at the app's own size for the default text size, scaled with the person's choice
	/// in Settings up to the largest standard size (the accessibility sizes would break the controls'
	/// fixed shapes). RootView redraws every screen when the setting changes.
	@MainActor
	static func app(size: CGFloat, weight: Font.Weight = .regular) -> Font {
		.system(size: scaledSize(size), weight: weight)
	}
}

@MainActor
func scaledSize(_ size: CGFloat) -> CGFloat {
	let chosen = UIApplication.shared.preferredContentSizeCategory
	let category: UIContentSizeCategory = chosen.isAccessibilityCategory ? .extraExtraExtraLarge : chosen
	return UIFontMetrics.default.scaledValue(for: size, compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
}

/// The colors an album's screens use, and how each kind dresses its album (`KindDecor.swift`). The same
/// as Android's AlbumPalette and the full app's Palette.
struct AlbumPalette {
	let bg, surface, text, muted, dashed, accent, accentInk, accentEdge, ticketEdge: Color
	/// Floating controls over the photos.
	let glass: Color
	/// Secondary text over photos (the place, the moment).
	let soft: Color
	/// Photo tiles and cards.
	let tile: Color
	let line: Color
	/// What's chosen: the day ticket, the photos picked to download. Trips: butter, so blue stays the
	/// main button's.
	let pick, pickEdge, pickInk: Color
	/// Word buttons (Selecionar, Todas, Cancelar) and the "Foto" square.
	let link: Color
	/// Saying yes to someone (Aprovar).
	let ok, okInk: Color
	/// The main color as small text on the album's surfaces (a date still to pick). The accent itself,
	/// unless it's too dark to read there (Christmas red on pine).
	let accentText: Color

	// Each kind's dress (the same as the full app's Palette, Albums/UI/Theme.swift).
	/// The people tag on the cover; the dates tag is `pick`.
	var second = Stickers.peach
	/// Solid cards for the day tickets (a trip's cream paper); the surface otherwise.
	var card: StickerColor?
	enum Face { case system, serif, rounded }
	/// The album's title: the system's letters, a serif (weddings), or round ones (trips).
	var face = Face.system
	/// The title's colors, top to bottom (gold leaf at a wedding); the text color without them.
	var titleFill: [Color]?
	/// A glow behind the title (night out).
	var glow: Color?
	/// How tall the cover's themed edge is (`CoverEdge`): 0 for none.
	var edge: CGFloat = 0
	/// The cover fades into the page at the bottom; under a silhouette it only darkens.
	var fades = true
	/// A symbol before the section's title.
	var symbol: String?
	/// Pale dots behind the page under the cover (a trip's printed paper).
	var dotted = false
	/// How round the photos' corners are in the grid.
	var tileRadius: CGFloat = 0

	/// The album's title, set in the kind's letters.
	@MainActor func display(_ size: CGFloat) -> Font {
		switch face {
		case .serif: .system(size: scaledSize(size), weight: .semibold, design: .serif)
		case .rounded: .system(size: scaledSize(size), weight: .black, design: .rounded)
		case .system: .app(size: size, weight: .heavy)
		}
	}

	/// Small words in a shape (a tag, a ticket).
	@MainActor func label(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
		face == .rounded ? .system(size: scaledSize(size), weight: weight, design: .rounded) : .app(size: size, weight: weight)
	}

	/// An island getaway, in the spirit of Animal Crossing: New Horizons: sea-green pages, cream paper
	/// tickets with brown ink, sunny yellow, leaf green, round letters, waves under the cover.
	static let trip = AlbumPalette(bg: Color(hex: 0x0B6A63), surface: Color(hex: 0x167A72), text: Color(hex: 0xFFFBEA), muted: Color(hex: 0xC8EFE6), dashed: Color(hex: 0x5FB8AE),
		accent: Color(hex: 0xFFD23F), accentInk: Color(hex: 0x5B4420), accentEdge: Color(hex: 0xC9980F), ticketEdge: Color(hex: 0x07504A),
		glass: Color(argb: 0x99074E48), soft: Color(hex: 0xE6F7F2), tile: Color(hex: 0x0E5E58), line: Color(hex: 0x2A8C83),
		pick: Color(hex: 0xFFD23F), pickEdge: Color(hex: 0xC9980F), pickInk: Color(hex: 0x5B4420), link: Color(hex: 0xFFD23F), ok: Stickers.mint.fill, okInk: Stickers.mint.ink, accentText: Color(hex: 0xFFD23F),
		second: StickerColor(fill: Color(hex: 0x9BDB6E), edge: Color(hex: 0x5FA33B), ink: Color(hex: 0x21430F)),
		card: StickerColor(fill: Color(hex: 0xFBF4DA), edge: Color(hex: 0xC9B98C), ink: Color(hex: 0x6B5333)),
		face: .rounded, edge: 40, fades: false, symbol: "leaf.fill", dotted: true, tileRadius: 10)
	static let plain = AlbumPalette(bg: AppColors.bg, surface: Color(hex: 0x1C1C22), text: AppColors.text, muted: AppColors.muted, dashed: Color(hex: 0x3A3A44),
		accent: AppColors.pill, accentInk: AppColors.pillInk, accentEdge: Color(hex: 0x9A9AA4), ticketEdge: Color(hex: 0x0E0E12),
		glass: AppColors.glass, soft: Color(hex: 0xD1D1D6), tile: Color(hex: 0x16161C), line: Color(hex: 0x2A2A32),
		pick: AppColors.pill, pickEdge: Color(hex: 0x9A9AA4), pickInk: AppColors.pillInk, link: AppColors.text, ok: AppColors.pill, okInk: AppColors.pillInk, accentText: AppColors.pill)

	/// A winter night: pine green, Christmas red for the main button, gold for what's chosen, cream text,
	/// snow on the cover and a string of lights under it.
	static let christmas = AlbumPalette(bg: Color(hex: 0x0B1A12), surface: Color(hex: 0x1F2C24), text: Color(hex: 0xFFF8EC), muted: Color(hex: 0xB9C9B4),
		dashed: Color(hex: 0x3F4A40), accent: Color(hex: 0xD7263D), accentInk: Color(hex: 0xFFF8EC), accentEdge: Color(hex: 0xA01B2D), ticketEdge: Color(hex: 0x111F17),
		glass: Color(argb: 0x990B1A12), soft: Color(hex: 0xC8C6BB), tile: Color(hex: 0x17251C), line: Color(hex: 0x2C382F),
		pick: Color(hex: 0xF2C14E), pickEdge: Color(hex: 0xB8891F), pickInk: Color(hex: 0x2A1C00), link: Color(hex: 0xF2C14E),
		ok: Stickers.mint.fill, okInk: Stickers.mint.ink, accentText: Color(hex: 0xF2C14E),
		second: StickerColor(fill: Color(hex: 0xC41E34), edge: Color(hex: 0xA01B2D), ink: Color(hex: 0xFFF8EC)),
		edge: 34, symbol: "snowflake")

	/// An invitation: warm darks, champagne and gold leaf, a serif title.
	static let wedding = made(bg: 0x15110C, text: 0xF6EEDF, muted: 0xC9B99B, accent: 0xD9B45A, accentEdge: 0xA2802F, accentInk: 0x241A05,
		pick: StickerColor(fill: Color(hex: 0xF3E3C3), edge: Color(hex: 0xC9B38A), ink: Color(hex: 0x2A2010)),
		second: StickerColor(fill: Color(hex: 0xD9B45A), edge: Color(hex: 0xA2802F), ink: Color(hex: 0x241A05)),
		face: .serif, titleFill: [Color(hex: 0xFFF3D6), Color(hex: 0xE9C877), Color(hex: 0xC79A3E)], edge: 22, symbol: "heart.fill")
	/// Party: deep purple, hot pink, butter, confetti, balloons and bunting.
	static let birthday = made(bg: 0x170D22, text: 0xFFF4FB, muted: 0xCDB3DA, accent: 0xFF5FA2, accentEdge: 0xC2306F, accentInk: 0x3A0A1E,
		pick: Stickers.butter, second: Stickers.sky, edge: 32, symbol: "party.popper.fill")
	/// A day at the park: deep green, mint, sky-blue picks, hills with the sun behind them.
	static let dayOut = made(bg: 0x0B1712, text: 0xF1FBF5, muted: 0xA6C7B6, accent: 0x7EE0B0, accentEdge: 0x48A87C, accentInk: 0x0A2A1A,
		pick: Stickers.sky, second: Stickers.butter, edge: 84, fades: false, symbol: "sun.max.fill")
	/// Neon: near black, pink and cyan, a glowing title over a skyline.
	static let nightOut = made(bg: 0x07050E, text: 0xFFF2FA, muted: 0xB9A7C9, accent: 0xFF2E93, accentEdge: 0xB0105F, accentInk: 0x2B0016,
		pick: StickerColor(fill: Color(hex: 0x3BF0FF), edge: Color(hex: 0x0FA8B8), ink: Color(hex: 0x00262B)),
		second: StickerColor(fill: Color(hex: 0xFF2E93), edge: Color(hex: 0xB0105F), ink: Color(hex: 0xFFF2FA)),
		glow: Color(hex: 0xFF2E93), edge: 54, fades: false, symbol: "moon.stars.fill")

	/// A kind's palette from its few colors: the surfaces are the background lifted toward the text
	/// (as Android's `palette()`).
	private static func made(bg: UInt32, text: UInt32, muted: UInt32, accent: UInt32, accentEdge: UInt32, accentInk: UInt32,
		pick: StickerColor, second: StickerColor, face: Face = .system, titleFill: [Color]? = nil, glow: Color? = nil,
		edge: CGFloat, fades: Bool = true, symbol: String) -> AlbumPalette {
		func lift(_ t: Double) -> Color { mixed(bg, text, t) }
		return AlbumPalette(bg: Color(hex: bg), surface: lift(0.10), text: Color(hex: text), muted: Color(hex: muted), dashed: lift(0.25),
			accent: Color(hex: accent), accentInk: Color(hex: accentInk), accentEdge: Color(hex: accentEdge), ticketEdge: lift(0.03),
			glass: Color(hex: bg, alpha: 0.6), soft: lift(0.8), tile: lift(0.06), line: lift(0.16),
			pick: pick.fill, pickEdge: pick.edge, pickInk: pick.ink, link: Color(hex: accent), ok: Stickers.mint.fill, okInk: Stickers.mint.ink, accentText: Color(hex: accent),
			second: second, face: face, titleFill: titleFill, glow: glow, edge: edge, fades: fades, symbol: symbol)
	}

	static func of(_ kind: AlbumKind) -> AlbumPalette {
		switch kind {
		case .trip: .trip
		case .christmas: .christmas
		case .wedding: .wedding
		case .birthday: .birthday
		case .dayOut: .dayOut
		case .nightOut: .nightOut
		default: .plain
		}
	}
}

/// Between two colors (0xRRGGBB), `t` of the way from `a` to `b`.
func mixed(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
	func c(_ x: UInt32, _ shift: UInt32) -> Double { Double((x >> shift) & 0xFF) / 255 }
	func m(_ shift: UInt32) -> Double { c(a, shift) + (c(b, shift) - c(a, shift)) * t }
	return Color(.sRGB, red: m(16), green: m(8), blue: m(0), opacity: 1)
}

/// Stand-in covers until an album has photos: one mood per kind.
func kindGradient(_ kind: AlbumKind) -> LinearGradient {
	let colors: [UInt32]
	switch kind {
	case .trip: colors = [0x8FB8D8, 0xD9E6EE, 0x4F6E7A, 0x2E6F73, 0x0F2E33]
	case .wedding: colors = [0xD8C8B4, 0xB89F86, 0x8A735E]
	case .birthday: colors = [0x6A2F57, 0xB23A7A, 0x2B1630]
	case .dayOut: colors = [0x8FD3F4, 0xC9ECFA, 0x7CC26B, 0x2F6B33]
	case .nightOut: return LinearGradient(colors: [Color(hex: 0xFF2E93), Color(hex: 0x7A5CFF), Color(hex: 0x0E0A1A)], startPoint: .topLeading, endPoint: .bottomTrailing)
	case .christmas:
		// Pine, a short turn into Christmas red (a long one goes brown), a thin gold ribbon across the red,
		// then the night: the same as the full app.
		let stops: [(UInt32, Double)] = [(0x1F5A3A, 0), (0x14402A, 0.36), (0x8E1B2B, 0.54), (0xC8963A, 0.6), (0x8E1B2B, 0.66), (0x07140D, 1)]
		return LinearGradient(stops: stops.map { .init(color: Color(hex: $0.0), location: $0.1) }, startPoint: .top, endPoint: .bottom)
	case .other: colors = [0x3A3A46, 0x16161C]
	}
	return LinearGradient(colors: colors.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)
}
