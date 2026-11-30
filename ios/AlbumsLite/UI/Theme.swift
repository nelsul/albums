import AlbumsKit
import SwiftUI

// The app outside albums follows Apple Invites: near-black, photos first, glass panels, white pills.
// Inside a trip album: Cotinha's warmth with an island feel, in blue. Same tokens as Android
// (android/lite/.../ui/Theme.kt).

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

/// The type scale. System font (SF), like Android uses the system sans.
enum Type {
	static let display = Font.system(size: 34, weight: .heavy)
	static let title = Font.system(size: 26, weight: .heavy)
	static let heading = Font.system(size: 17, weight: .bold)
	static let body = Font.system(size: 15)
	static let label = Font.system(size: 13, weight: .semibold)
	static let small = Font.system(size: 12, weight: .medium)
	static let button = Font.system(size: 16, weight: .bold)
}

/// The colors an album screen uses. Trips have their own; the other kinds will get theirs.
struct AlbumPalette {
	let bg, surface, text, muted, dashed, accent, accentInk, accentEdge, ticketEdge, glass: Color

	static let trip = AlbumPalette(bg: TripColors.bg, surface: TripColors.surface2, text: TripColors.text, muted: TripColors.muted, dashed: TripColors.dashed,
		accent: TripColors.accent, accentInk: TripColors.accentInk, accentEdge: TripColors.accentShadow, ticketEdge: TripColors.pressedShadow, glass: TripColors.glass)
	static let plain = AlbumPalette(bg: AppColors.bg, surface: Color(hex: 0x1C1C22), text: AppColors.text, muted: AppColors.muted, dashed: Color(hex: 0x3A3A44),
		accent: AppColors.pill, accentInk: AppColors.pillInk, accentEdge: Color(hex: 0x9A9AA4), ticketEdge: Color(hex: 0x0E0E12), glass: AppColors.glass)

	static func of(_ kind: AlbumKind) -> AlbumPalette { kind == .trip ? .trip : .plain }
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
	case .other: colors = [0x3A3A46, 0x16161C]
	}
	return LinearGradient(colors: colors.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)
}
