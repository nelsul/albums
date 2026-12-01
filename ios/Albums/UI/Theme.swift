import AlbumsKit
import SwiftUI

/// The full app's colors. Outside albums it follows Apple Invites (dark, glass over the cover); inside
/// an album, the album kind's palette (`Palette.of`). The design canvas: docs/research/albums-full.md.
enum Ink {
	static let bg = Color(hex: 0x0B0B10)
	static let text = Color(hex: 0xF5F5F7)
	static let muted = Color(hex: 0xA9B4C6)
	static let error = Color(hex: 0xFF8A80)

	// Stickers, shared by the kinds that use them.
	static let butter = Color(hex: 0xFFD36E), butterEdge = Color(hex: 0xC99A2E), butterInk = Color(hex: 0x3A2A00)
	static let peach = Color(hex: 0xFFB08A), peachEdge = Color(hex: 0xC77450), peachInk = Color(hex: 0x3A1A0A)
	static let mint = Color(hex: 0x7EE0B0), mintEdge = Color(hex: 0x48A87C), mintInk = Color(hex: 0x0A2A1A)
	static let sky = Color(hex: 0x9CCBFF), skyInk = Color(hex: 0x0B1B33)
}

/// One album kind's look inside the album.
struct Palette {
	var bg: Color
	var text = Ink.text
	var muted = Ink.muted
	/// The main action (the round add button).
	var accent: Color
	var accentEdge: Color
	var accentInk: Color
	/// Today's ticket and picked things.
	var pick = Ink.butter
	var pickEdge = Ink.butterEdge
	var pickInk = Ink.butterInk

	static func of(_ kind: AlbumKind) -> Palette {
		switch kind {
		case .trip: Palette(bg: Color(hex: 0x0A0F1A), accent: Color(hex: 0x5AB0FF), accentEdge: Color(hex: 0x2F7FCC), accentInk: Color(hex: 0x06213D))
		default: Palette(bg: Ink.bg, accent: Ink.text, accentEdge: Color(hex: 0x9A9AA2), accentInk: Ink.bg)
		}
	}
}

/// The app's type: Bricolage Grotesque for display titles, Inter for text (both SIL OFL, in
/// Resources/Fonts). Sizes follow the person's text size (Dynamic Type).
enum Type {
	static func display(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font { make("Bricolage Grotesque", size, weight) }
	static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { make("Inter", size, weight) }
	static var title: Font { display(38) }
	static var heading: Font { display(22, .bold) }
	static var body: Font { text(16) }
	static var label: Font { text(14, .semibold) }
	static var small: Font { text(13, .medium) }

	private static func make(_ family: String, _ size: CGFloat, _ weight: Font.Weight) -> Font {
		let d = UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: uiWeight(weight)]])
		let f = UIFont(descriptor: d, size: size)
		return Font(UIFontMetrics.default.scaledFont(for: f, maximumPointSize: size * 1.6))
	}

	private static func uiWeight(_ w: Font.Weight) -> UIFont.Weight {
		switch w {
		case .ultraLight: .ultraLight
		case .thin: .thin
		case .light: .light
		case .medium: .medium
		case .semibold: .semibold
		case .bold: .bold
		case .heavy: .heavy
		case .black: .black
		default: .regular
		}
	}
}

extension Color {
	init(hex: UInt32, alpha: Double = 1) {
		self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
	}
}

/// The gradient an album shows before (or without) a cover photo.
func kindGradient(_ kind: AlbumKind) -> LinearGradient {
	let c: [UInt32] = switch kind {
	case .trip: [0x8EC5E8, 0x3C7A8A, 0x183C47]
	case .wedding: [0xF2E6D8, 0xE4CFA8, 0xB79560]
	case .birthday: [0x3A1C5C, 0xB8337A, 0xFF8A5B]
	case .dayOut: [0xB7D3E9, 0x7FA36B, 0x2F5D3A]
	case .nightOut: [0x1B2A4A, 0x3B4F7A, 0x7A3E8A]
	default: [0x2B3B5C, 0x5B4A55, 0x1B1B22]
	}
	return LinearGradient(colors: c.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)
}

extension View {
	/// A 44 pt touch area around a smaller visual.
	func touchTarget() -> some View { frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }

	/// A tactile button: a colored face on a darker edge 4 pt below (the trip look).
	func tactile(_ fill: Color, edge: Color, in shape: some Shape = Capsule()) -> some View {
		background(fill, in: shape).background(edge, in: shape.offset(y: 4))
	}
}

/// A sticker: a small tilted label on a darker edge, like the trip dates on the cover.
struct Sticker: View {
	let text: String
	var fill = Ink.butter
	var edge = Ink.butterEdge
	var ink = Ink.butterInk
	var tilt: Double = -3

	var body: some View {
		Text(text).font(Type.text(13, .heavy)).foregroundStyle(ink)
			.padding(.horizontal, 11).padding(.vertical, 6)
			.tactile(fill, edge: edge, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
			.rotationEffect(.degrees(tilt))
	}
}
