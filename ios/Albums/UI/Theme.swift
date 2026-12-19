import AlbumsKit
import SwiftUI

/// The full app's colors. Outside albums it follows Apple Invites (dark, glass over the cover); inside
/// an album, the album kind's palette (`Palette.of`) and what dresses its cover (`KindDecor.swift`). The
/// design canvas: docs/research/albums-full.md.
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

	/// The people sticker on the cover.
	var second = Ink.peach
	var secondEdge = Ink.peachEdge
	var secondInk = Ink.peachInk
	/// Solid cards with their own ink for the day tickets, the bar and the round buttons (a trip's
	/// cream paper). Without them those are translucent, or glass.
	var card: Color?
	var cardEdge: Color?
	var cardInk: Color?

	/// How the album's words are set: the brand's grotesque, a serif for weddings, round letters for trips.
	enum Face { case grotesque, serif, rounded }
	var face = Face.grotesque
	/// The title's colors, top to bottom (gold leaf at a wedding); the text color without them.
	var titleFill: [Color]?
	/// A glow behind the title (night out).
	var glow: Color?
	/// Stickers sit straight instead of tilted (weddings).
	var straight = false
	/// How round the photos' corners are in the grid at 3 per row (less in denser grids, none past 5).
	var tileRadius: CGFloat = 0
	/// Pale dots behind the tickets and the section's title, like printed paper.
	var dotted = false
	/// A symbol before the section's title.
	var symbol: String?
	/// How tall the cover's themed edge is (`CoverEdge`): waves, hills, a skyline, a garland. 0 for none.
	var edge: CGFloat = 0
	/// The cover fades into the page at the bottom. Under a silhouette it only darkens, so the
	/// silhouette shows against the photo.
	var fades = true
	/// Confetti over the cover (birthday).
	var confetti = false
	/// Snow over the cover (Christmas).
	var snow = false

	func display(_ size: CGFloat) -> Font {
		switch face {
		case .serif: .system(size: size, weight: .semibold, design: .serif)
		case .rounded: Type.rounded(size, .black)
		case .grotesque: Type.display(size)
		}
	}

	/// Small words in a shape (a sticker, a ticket, the bar).
	func label(_ size: CGFloat, _ weight: Font.Weight = .heavy, maxScale: CGFloat = 1.6) -> Font {
		face == .rounded ? Type.rounded(size, weight, maxScale: maxScale) : Type.text(size, weight, maxScale: maxScale)
	}

	/// Each kind's look inside the album. Outside albums the app stays Apple Invites.
	static func of(_ kind: AlbumKind) -> Palette {
		switch kind {
		case .trip:
			// An island getaway, in the spirit of Animal Crossing: New Horizons: sea-green pages, cream
			// paper cards with brown ink, sunny yellow for what's picked, leaf green, round letters, and
			// waves under the cover.
			Palette(bg: Color(hex: 0x0B6A63), text: Color(hex: 0xFFFBEA), muted: Color(hex: 0xC8EFE6),
				accent: Color(hex: 0xFFD23F), accentEdge: Color(hex: 0xC9980F), accentInk: Color(hex: 0x5B4420),
				pick: Color(hex: 0xFFD23F), pickEdge: Color(hex: 0xC9980F), pickInk: Color(hex: 0x5B4420),
				second: Color(hex: 0x9BDB6E), secondEdge: Color(hex: 0x5FA33B), secondInk: Color(hex: 0x21430F),
				card: Color(hex: 0xFBF4DA), cardEdge: Color(hex: 0xC9B98C), cardInk: Color(hex: 0x6B5333),
				face: .rounded, tileRadius: 12, dotted: true, symbol: "leaf.fill", edge: 46, fades: false)
		case .wedding:
			// An invitation: warm darks, champagne and gold leaf, a serif title, petals, straight labels.
			Palette(bg: Color(hex: 0x15110C), text: Color(hex: 0xF6EEDF), muted: Color(hex: 0xC9B99B),
				accent: Color(hex: 0xD9B45A), accentEdge: Color(hex: 0xA2802F), accentInk: Color(hex: 0x241A05),
				pick: Color(hex: 0xF3E3C3), pickEdge: Color(hex: 0xC9B38A), pickInk: Color(hex: 0x2A2010),
				second: Color(hex: 0xD9B45A), secondEdge: Color(hex: 0xA2802F), secondInk: Color(hex: 0x241A05),
				face: .serif, titleFill: [Color(hex: 0xFFF3D6), Color(hex: 0xE9C877), Color(hex: 0xC79A3E)],
				straight: true, symbol: "heart.fill", edge: 26)
		case .birthday:
			// Party: deep purple, hot pink, butter, confetti and balloons on the cover, bunting under it.
			Palette(bg: Color(hex: 0x170D22), text: Color(hex: 0xFFF4FB), muted: Color(hex: 0xCDB3DA),
				accent: Color(hex: 0xFF5FA2), accentEdge: Color(hex: 0xC2306F), accentInk: Color(hex: 0x3A0A1E),
				second: Ink.sky, secondEdge: Color(hex: 0x5F95D0), secondInk: Ink.skyInk,
				symbol: "party.popper.fill", edge: 38, confetti: true)
		case .dayOut:
			// A day at the park: deep green, mint, sky-blue picks, the sun and clouds over the cover, hills
			// under it.
			Palette(bg: Color(hex: 0x0B1712), text: Color(hex: 0xF1FBF5), muted: Color(hex: 0xA6C7B6),
				accent: Ink.mint, accentEdge: Ink.mintEdge, accentInk: Ink.mintInk,
				pick: Ink.sky, pickEdge: Color(hex: 0x5F95D0), pickInk: Ink.skyInk,
				second: Ink.butter, secondEdge: Ink.butterEdge, secondInk: Ink.butterInk,
				symbol: "sun.max.fill", edge: 96, fades: false)
		case .nightOut:
			// Neon: near black, pink and cyan, a glowing title, city lights and a skyline under the cover.
			Palette(bg: Color(hex: 0x07050E), text: Color(hex: 0xFFF2FA), muted: Color(hex: 0xB9A7C9),
				accent: Color(hex: 0xFF2E93), accentEdge: Color(hex: 0xB0105F), accentInk: Color(hex: 0x2B0016),
				pick: Color(hex: 0x3BF0FF), pickEdge: Color(hex: 0x0FA8B8), pickInk: Color(hex: 0x00262B),
				second: Color(hex: 0xFF2E93), secondEdge: Color(hex: 0xB0105F), secondInk: Color(hex: 0xFFF2FA),
				glow: Color(hex: 0xFF2E93), symbol: "moon.stars.fill", edge: 64, fades: false)
		case .christmas:
			// A winter night: pine green, Christmas red, gold picks, cream text, snow on the cover and a
			// string of lights under it. The colors are Android's too (AlbumKind.Christmas).
			Palette(bg: Color(hex: 0x0B1A12), text: Color(hex: 0xFFF8EC), muted: Color(hex: 0xB9C9B4),
				accent: Color(hex: 0xD7263D), accentEdge: Color(hex: 0xA01B2D), accentInk: Color(hex: 0xFFF8EC),
				pick: Color(hex: 0xF2C14E), pickEdge: Color(hex: 0xB8891F), pickInk: Color(hex: 0x2A1C00),
				second: Color(hex: 0xD7263D), secondEdge: Color(hex: 0xA01B2D), secondInk: Color(hex: 0xFFF8EC),
				symbol: "snowflake", edge: 40, snow: true)
		default:
			Palette(bg: Ink.bg, accent: Ink.text, accentEdge: Color(hex: 0x9A9AA2), accentInk: Ink.bg)
		}
	}
}

/// The app's type: Bricolage Grotesque for display titles, Inter for text (both SIL OFL, in
/// Resources/Fonts). Sizes follow the person's text size (Dynamic Type).
enum Type {
	/// `maxScale` caps how much the text grows with the person's text size, for text in a fixed shape
	/// (a ticket, a bar): 1.6 times by default.
	static func display(_ size: CGFloat, _ weight: Font.Weight = .heavy, maxScale: CGFloat = 1.6) -> Font { make("Bricolage Grotesque", size, weight, maxScale) }
	static func text(_ size: CGFloat, _ weight: Font.Weight = .regular, maxScale: CGFloat = 1.6) -> Font { make("Inter", size, weight, maxScale) }
	/// The system's round letters (a trip's look), sized with the person's text size like the rest.
	static func rounded(_ size: CGFloat, _ weight: Font.Weight = .heavy, maxScale: CGFloat = 1.6) -> Font { make(roundedFamily, size, weight, maxScale) }
	private static let roundedFamily = "system-rounded"
	static var title: Font { display(38) }
	static var heading: Font { display(22, .bold) }
	static var body: Font { text(16) }
	static var label: Font { text(14, .semibold) }
	static var small: Font { text(13, .medium) }

	private struct Key: Hashable {
		let family: String, size: CGFloat, weight: CGFloat, maxScale: CGFloat
		let category: UIContentSizeCategory
	}
	/// Made once per family, size, weight and text size: building a UIFont and scaling it on every
	/// `body` showed up in traces (a playing video redraws its page 10 times a second).
	private static var made: [Key: Font] = [:]

	private static func make(_ family: String, _ size: CGFloat, _ weight: Font.Weight, _ maxScale: CGFloat) -> Font {
		let w = uiWeight(weight)
		let key = Key(family: family, size: size, weight: w.rawValue, maxScale: maxScale, category: UIApplication.shared.preferredContentSizeCategory)
		if let hit = made[key] { return hit }
		let f: UIFont
		if family == roundedFamily {
			let base = UIFont.systemFont(ofSize: size, weight: w)
			f = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
		} else {
			f = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: w]]), size: size)
		}
		let font = Font(UIFontMetrics.default.scaledFont(for: f, maximumPointSize: size * maxScale))
		made[key] = font
		return font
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
	// Pine, a short turn into Christmas red (a long one goes brown), a thin gold ribbon across the red, then
	// the night. The same in all four apps.
	if kind == .christmas {
		let stops: [(UInt32, Double)] = [(0x1F5A3A, 0), (0x14402A, 0.36), (0x8E1B2B, 0.54), (0xC8963A, 0.6), (0x8E1B2B, 0.66), (0x07140D, 1)]
		return LinearGradient(stops: stops.map { .init(color: Color(hex: $0.0), location: $0.1) }, startPoint: .top, endPoint: .bottom)
	}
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
	var font = Type.text(13, .heavy)

	var body: some View {
		Text(text).font(font).foregroundStyle(ink)
			.padding(.horizontal, 11).padding(.vertical, 6)
			.tactile(fill, edge: edge, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
			.rotationEffect(.degrees(tilt))
	}
}

/// Falling confetti over a birthday's cover: drawn once on a Canvas, not animated (cheap).
struct Confetti: View {
	var body: some View {
		Canvas { ctx, size in
			let colors: [Color] = [Ink.butter, Color(hex: 0xFF5FA2), Ink.mint, Ink.sky, Ink.peach]
			for i in 0..<70 {
				// A fixed pattern (the same every time): positions from the index.
				let x = CGFloat((i * 73) % 1000) / 1000 * size.width
				let y = CGFloat((i * 151) % 1000) / 1000 * size.height * 0.8
				let w: CGFloat = i % 3 == 0 ? 10 : 6
				var p = Path(roundedRect: CGRect(x: -w / 2, y: -3, width: w, height: 6), cornerRadius: 1.5)
				p = p.applying(CGAffineTransform(rotationAngle: CGFloat(i * 37 % 360) * .pi / 180)).applying(CGAffineTransform(translationX: x, y: y))
				ctx.fill(p, with: .color(colors[i % colors.count].opacity(0.9)))
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}
}

/// Snow over a Christmas cover: soft dots of a few sizes, some six-armed flakes and a few gold glints.
/// A fixed pattern drawn once on a Canvas, not animated (cheap). How much snow follows the size, so the
/// kind's small card in the new-album form reads as snow too.
struct Snow: View {
	var body: some View {
		Canvas { ctx, size in
			let snow = Color(hex: 0xFFF8EC), gold = Color(hex: 0xF2C14E)
			let area = size.width * size.height
			// Clear of the bottom, where the title sits.
			let deep = size.height * 0.82
			// Far away: dots, most small and soft, a few bigger and brighter.
			for i in 0..<min(140, max(24, Int(area / 1500))) {
				let x = Self.random(i, 0) * size.width, y = Self.random(i, 1) * deep
				let r = 0.8 + 1.8 * pow(Self.random(i, 2), 2)
				ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(snow.opacity(0.45 + 0.5 * Self.random(i, 3))))
			}
			// Close by: flakes, six arms with a little V on each, one per column so they never pile up.
			let arm = min(7, max(3.5, size.width / 40))
			let flakes = min(10, max(2, Int(area / 16000)))
			for i in 0..<flakes {
				let c = CGPoint(x: (Double(i) + 0.15 + 0.7 * Self.random(i, 4)) / Double(flakes) * size.width, y: (0.06 + 0.9 * Self.random(i, 5)) * deep)
				let turn = Self.random(i, 6) * .pi / 3
				var flake = Path()
				for k in 0..<6 {
					let a = turn + Double(k) * .pi / 3
					flake.move(to: c)
					flake.addLine(to: CGPoint(x: c.x + cos(a) * arm, y: c.y + sin(a) * arm))
					let mid = CGPoint(x: c.x + cos(a) * arm * 0.55, y: c.y + sin(a) * arm * 0.55)
					for side in [-1.0, 1.0] {
						let b = a + side * .pi / 4
						flake.move(to: mid)
						flake.addLine(to: CGPoint(x: mid.x + cos(b) * arm * 0.35, y: mid.y + sin(b) * arm * 0.35))
					}
				}
				ctx.stroke(flake, with: .color(snow.opacity(0.9)), style: StrokeStyle(lineWidth: max(1, arm / 6), lineCap: .round))
			}
			// A little gold: four-pointed glints, also one per column.
			let glints = min(6, max(1, Int(area / 26000)))
			for i in 0..<glints {
				let c = CGPoint(x: (Double(i) + 0.2 + 0.6 * Self.random(i, 7)) / Double(glints) * size.width, y: (0.05 + 0.9 * Self.random(i, 8)) * deep)
				let s = arm * 0.9
				var glint = Path()
				glint.move(to: CGPoint(x: c.x, y: c.y - s))
				glint.addQuadCurve(to: CGPoint(x: c.x + s, y: c.y), control: c)
				glint.addQuadCurve(to: CGPoint(x: c.x, y: c.y + s), control: c)
				glint.addQuadCurve(to: CGPoint(x: c.x - s, y: c.y), control: c)
				glint.addQuadCurve(to: CGPoint(x: c.x, y: c.y - s), control: c)
				ctx.fill(glint, with: .color(gold.opacity(0.95)))
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}

	private nonisolated static func random(_ i: Int, _ channel: UInt64) -> Double { steady(i, channel) }
}

/// 0..<1, the same for the same index and channel every time (a SplitMix64 step): a pattern drawn with
/// it looks random but never changes.
nonisolated func steady(_ i: Int, _ channel: UInt64) -> Double {
	var x = UInt64(truncatingIfNeeded: i) &* 0x9E37_79B9_7F4A_7C15 &+ channel &* 0xBF58_476D_1CE4_E5B9
	x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
	x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
	x ^= x >> 31
	return Double(x >> 11) / Double(UInt64(1) << 53)
}
