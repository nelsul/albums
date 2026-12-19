import AlbumsKit
import SwiftUI

// The same dress as the full app's (Albums/UI/KindDecor.swift), with Lite's palette and letters. Every
// piece is a fixed pattern drawn once on a Canvas: nothing animates, so it costs an iPhone 8 nothing
// while scrolling.

private enum Ink {
	static let butter = Stickers.butter.fill, sky = Stickers.sky.fill, mint = Stickers.mint.fill, peach = Stickers.peach.fill
}

/// What a kind of album scatters over its cover photo: confetti and a few balloons at a birthday, snow
/// at Christmas, petals at a wedding. Small and sparse, and nothing big in the middle: the cover is a
/// photo of people. Fixed patterns drawn once on a Canvas (`steady`), never animated: they cost nothing
/// while scrolling.
struct CoverDecor: View {
	let kind: AlbumKind

	var body: some View {
		Group {
			switch kind {
			case .birthday: Confetti().overlay { Balloons() }
			case .christmas: Snow()
			case .wedding: Petals()
			default: EmptyView()
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}
}

/// The cover's bottom edge in the kind's theme, where the photo meets the page: waves on a trip, hills
/// with the sun behind them on a day out, a skyline on a night out, bunting at a birthday, a string of
/// lights at Christmas, a gold rule at a wedding. As tall as `Palette.edge`; the album's title sits right
/// above it.
struct CoverEdge: View {
	let kind: AlbumKind
	let p: AlbumPalette

	var body: some View {
		Canvas { ctx, size in
			switch kind {
			case .trip: Self.waves(&ctx, size, page: p.bg)
			case .dayOut: Self.hills(&ctx, size, page: p.bg)
			case .nightOut: Self.skyline(&ctx, size, page: p.bg)
			case .birthday: Self.bunting(&ctx, size)
			case .christmas: Self.lights(&ctx, size)
			case .wedding: Self.goldRule(&ctx, size, gold: p.accent)
			default: break
			}
		}
		.frame(height: p.edge)
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}

	// MARK: Silhouettes (the page's color rising over the photo)

	/// Two rows of round waves, the far one in a lighter sea green, the near one the page itself.
	private static func waves(_ ctx: inout GraphicsContext, _ size: CGSize, page: Color) {
		func crest(_ width: CGFloat, top: CGFloat, base: CGFloat, shift: CGFloat) -> Path {
			var path = Path()
			var x = shift - width
			path.move(to: CGPoint(x: x, y: base))
			while x < size.width + width {
				// A parabola from base to base, peaking at `top`.
				path.addQuadCurve(to: CGPoint(x: x + width, y: base), control: CGPoint(x: x + width / 2, y: 2 * top - base))
				x += width
			}
			return path
		}
		func filled(_ line: Path) -> Path {
			var path = line
			path.addLine(to: CGPoint(x: size.width + 200, y: size.height + 2))
			path.addLine(to: CGPoint(x: -200, y: size.height + 2))
			path.closeSubpath()
			return path
		}
		let far = crest(92, top: 4, base: 22, shift: -34)
		ctx.fill(filled(far), with: .color(Color(hex: 0x1FAE9F)))
		ctx.stroke(far, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
		let near = crest(68, top: 18, base: 34, shift: 0)
		ctx.fill(filled(near), with: .color(page))
		ctx.stroke(near, with: .color(Color(hex: 0x6FD9CB).opacity(0.7)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
	}

	/// Two rolling hills with a few round trees on the far one.
	private static func hills(_ ctx: inout GraphicsContext, _ size: CGSize, page: Color) {
		func hill(_ mid: CGFloat, _ swing: CGFloat, turns: Double, phase: Double) -> Path {
			var path = Path()
			path.move(to: CGPoint(x: 0, y: size.height + 2))
			var x: CGFloat = 0
			while x <= size.width + 6 {
				path.addLine(to: CGPoint(x: x, y: mid + swing * sin(Double(x / size.width) * 2 * .pi * turns + phase)))
				x += 6
			}
			path.addLine(to: CGPoint(x: size.width, y: size.height + 2))
			path.closeSubpath()
			return path
		}
		let top = size.height - 52
		func ground(_ at: Double) -> CGFloat { top + 20 + 10 * sin(at * 2 * .pi * 1.2 + 0.6) }
		// The sun coming up behind the far hill, with its rays.
		let sun = CGPoint(x: size.width * 0.74, y: ground(0.74) + 2)
		ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 40, y: sun.y - 40, width: 80, height: 80)), with: .color(Ink.butter.opacity(0.25)))
		for k in 0..<9 {
			let a = .pi + Double(k) * .pi / 8
			var ray = Path()
			ray.move(to: CGPoint(x: sun.x + cos(a) * 29, y: sun.y + sin(a) * 29))
			ray.addLine(to: CGPoint(x: sun.x + cos(a) * 37, y: sun.y + sin(a) * 37))
			ctx.stroke(ray, with: .color(Ink.butter), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
		}
		ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 22, y: sun.y - 22, width: 44, height: 44)), with: .color(Ink.butter))
		ctx.fill(hill(top + 20, 10, turns: 1.2, phase: 0.6), with: .color(Color(hex: 0x2F7A52)))
		// A few round trees standing on it.
		for (i, at) in [0.14, 0.4, 0.93].enumerated() {
			let x = size.width * at, foot = ground(at) + 3
			let r: CGFloat = i == 1 ? 9 : 7
			ctx.fill(Path(CGRect(x: x - 1.5, y: foot - r * 1.6, width: 3, height: r * 1.6)), with: .color(Color(hex: 0x1D4A33)))
			ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: foot - r * 3.1, width: r * 2, height: r * 2)), with: .color(Color(hex: 0x57B37D)))
		}
		ctx.fill(hill(top + 36, 8, turns: 1.7, phase: 2.2), with: .color(page))
	}

	/// A far row of towers with lit windows, and a near row in the page's own dark.
	private static func skyline(_ ctx: inout GraphicsContext, _ size: CGSize, page: Color) {
		let lit: [Color] = [Ink.butter, Color(hex: 0xFF2E93), Color(hex: 0x3BF0FF)]
		var x: CGFloat = -6
		var i = 0
		while x < size.width {
			let w = 18 + 26 * steady(i, 1), h = 22 + (size.height - 26) * steady(i, 2)
			let tower = CGRect(x: x, y: size.height - h, width: w, height: h + 2)
			ctx.fill(Path(tower), with: .color(Color(hex: 0x1D1338)))
			// An antenna on some.
			if steady(i, 3) > 0.7 { ctx.fill(Path(CGRect(x: tower.midX - 0.75, y: tower.minY - 9, width: 1.5, height: 9)), with: .color(Color(hex: 0x1D1338))) }
			var wy = tower.minY + 6, row = 0
			while wy < size.height - 16 {
				var wx = tower.minX + 4, col = 0
				while wx < tower.maxX - 5 {
					let n = i * 97 + row * 13 + col
					if steady(n, 4) < 0.38 { ctx.fill(Path(CGRect(x: wx, y: wy, width: 2.5, height: 3.5)), with: .color(lit[n % lit.count].opacity(0.55 + 0.4 * steady(n, 5)))) }
					wx += 7; col += 1
				}
				wy += 8; row += 1
			}
			x += w + 2
			i += 1
		}
		x = -10
		i = 0
		while x < size.width {
			let w = 22 + 30 * steady(i, 6), h = 10 + 26 * steady(i, 7)
			ctx.fill(Path(CGRect(x: x, y: size.height - h, width: w, height: h + 2)), with: .color(page))
			x += w
			i += 1
		}
	}

	// MARK: Garlands (hanging over the page's color, where the cover has faded)

	/// Party flags on a sagging string.
	private static func bunting(_ ctx: inout GraphicsContext, _ size: CGSize) {
		let colors: [Color] = [Ink.butter, Color(hex: 0xFF5FA2), Ink.mint, Ink.sky, Ink.peach]
		func y(_ x: CGFloat) -> CGFloat { let t = x / size.width; return 5 + 44 * t * (1 - t) * 0.9 }
		let step: CGFloat = 30
		let count = Int((size.width / step).rounded(.up))
		let start = (size.width - CGFloat(count) * step) / 2 + 3
		for i in 0..<count {
			let x = start + CGFloat(i) * step
			var flag = Path()
			flag.move(to: CGPoint(x: x, y: y(x)))
			flag.addLine(to: CGPoint(x: x + 24, y: y(x + 24)))
			flag.addLine(to: CGPoint(x: x + 12, y: y(x + 12) + 21))
			flag.closeSubpath()
			ctx.fill(flag, with: .color(colors[i % colors.count]))
		}
		var string = Path()
		string.move(to: CGPoint(x: 0, y: y(0)))
		var x: CGFloat = 0
		while x <= size.width { string.addLine(to: CGPoint(x: x, y: y(x))); x += 8 }
		string.addLine(to: CGPoint(x: size.width, y: y(size.width)))
		ctx.stroke(string, with: .color(Color(hex: 0xFFF4FB).opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
	}

	/// A string of colored lights, swagged from peg to peg, each bulb with its glow.
	private static func lights(_ ctx: inout GraphicsContext, _ size: CGSize) {
		let colors: [Color] = [Color(hex: 0xFF4D5E), Color(hex: 0xF2C14E), Color(hex: 0x58C98B), Color(hex: 0x6EC6FF), Color(hex: 0xFFF8EC)]
		let spans = max(2, Int((size.width / 130).rounded()))
		let span = size.width / CGFloat(spans)
		func y(_ x: CGFloat) -> CGFloat { let t = x.truncatingRemainder(dividingBy: span) / span; return 5 + 56 * t * (1 - t) * 0.9 }
		var wire = Path()
		wire.move(to: CGPoint(x: 0, y: y(0)))
		var x: CGFloat = 0
		while x <= size.width { wire.addLine(to: CGPoint(x: x, y: y(x))); x += 4 }
		ctx.stroke(wire, with: .color(Color(hex: 0x4A6B58)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
		let step: CGFloat = 26
		let count = Int(size.width / step)
		let start = (size.width - CGFloat(count - 1) * step) / 2
		for i in 0..<count {
			let x = start + CGFloat(i) * step, top = y(x)
			let color = colors[i % colors.count]
			ctx.fill(Path(ellipseIn: CGRect(x: x - 10, y: top - 2, width: 20, height: 22)), with: .color(color.opacity(0.22)))
			ctx.fill(Path(CGRect(x: x - 2, y: top, width: 4, height: 3.5)), with: .color(Color(hex: 0x4A6B58)))
			ctx.fill(Path(ellipseIn: CGRect(x: x - 4, y: top + 3, width: 8, height: 11)), with: .color(color))
			ctx.fill(Path(ellipseIn: CGRect(x: x - 2.4, y: top + 4.5, width: 2.4, height: 4)), with: .color(.white.opacity(0.55)))
		}
	}

	/// A hairline of gold with a small diamond in the middle, fading at both ends.
	private static func goldRule(_ ctx: inout GraphicsContext, _ size: CGSize, gold: Color) {
		let y = size.height / 2 + 2, mid = size.width / 2
		let fade = Gradient(colors: [gold.opacity(0), gold.opacity(0.9)])
		for side: CGFloat in [-1, 1] {
			var line = Path()
			line.move(to: CGPoint(x: mid + side * (size.width / 2 - 28), y: y))
			line.addLine(to: CGPoint(x: mid + side * 22, y: y))
			ctx.stroke(line, with: .linearGradient(fade, startPoint: CGPoint(x: mid + side * (size.width / 2 - 28), y: y), endPoint: CGPoint(x: mid + side * 60, y: y)), lineWidth: 1)
			ctx.fill(Path(ellipseIn: CGRect(x: mid + side * 14 - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(gold))
		}
		var diamond = Path()
		diamond.move(to: CGPoint(x: mid, y: y - 6))
		diamond.addLine(to: CGPoint(x: mid + 6, y: y))
		diamond.addLine(to: CGPoint(x: mid, y: y + 6))
		diamond.addLine(to: CGPoint(x: mid - 6, y: y))
		diamond.closeSubpath()
		ctx.fill(diamond, with: .color(gold))
	}
}

/// Three balloons tied in the cover's bottom corner.
private struct Balloons: View {
	var body: some View {
		Canvas { ctx, size in
			// A bunch in the bottom corner, away from the faces, their strings meeting at the bunting.
			let tie = CGPoint(x: size.width - 58, y: size.height - 30)
			let all: [(x: CGFloat, y: CGFloat, r: CGFloat, color: Color)] = [
				(size.width - 36, size.height - 128, 15, Color(hex: 0xFF5FA2)),
				(size.width - 74, size.height - 150, 17, Ink.butter),
				(size.width - 108, size.height - 118, 14, Ink.sky),
			]
			for b in all {
				var string = Path()
				string.move(to: CGPoint(x: b.x, y: b.y + b.r * 1.2))
				string.addQuadCurve(to: tie, control: CGPoint(x: b.x, y: tie.y - 20))
				ctx.stroke(string, with: .color(.white.opacity(0.6)), lineWidth: 1.2)
				var knot = Path()
				knot.move(to: CGPoint(x: b.x, y: b.y + b.r * 1.12))
				knot.addLine(to: CGPoint(x: b.x - 4, y: b.y + b.r * 1.12 + 6))
				knot.addLine(to: CGPoint(x: b.x + 4, y: b.y + b.r * 1.12 + 6))
				knot.closeSubpath()
				ctx.fill(knot, with: .color(b.color))
				ctx.fill(Path(ellipseIn: CGRect(x: b.x - b.r, y: b.y - b.r * 1.2, width: b.r * 2, height: b.r * 2.4)), with: .color(b.color.opacity(0.94)))
				ctx.fill(Path(ellipseIn: CGRect(x: b.x - b.r * 0.55, y: b.y - b.r * 0.85, width: b.r * 0.5, height: b.r * 0.8)), with: .color(.white.opacity(0.4)))
			}
		}
	}
}

/// Petals drifting down, cream and blush.
private struct Petals: View {
	var body: some View {
		Canvas { ctx, size in
			let colors: [Color] = [Color(hex: 0xFBEFE6), Color(hex: 0xF6D5CC), Color(hex: 0xF3E3C3)]
			for i in 0..<34 {
				let w = 5 + 5 * steady(i, 1), h = w * 0.6
				// Thicker toward the top, thinning out before the faces.
				let fall = pow(steady(i, 4), 1.8)
				let petal = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
					.applying(CGAffineTransform(rotationAngle: steady(i, 2) * .pi))
					.applying(CGAffineTransform(translationX: steady(i, 3) * size.width, y: 50 + fall * size.height * 0.6))
				ctx.fill(petal, with: .color(colors[i % colors.count].opacity(0.35 + 0.4 * steady(i, 5))))
			}
		}
	}
}

/// Pale dots in rows, like printed paper, behind a trip's tickets and title.
struct PageDots: View {
	var body: some View {
		Canvas { ctx, size in
			let step: CGFloat = 22
			var row = 0
			var y: CGFloat = 10
			while y < size.height {
				var x: CGFloat = row % 2 == 0 ? 11 : 22
				while x < size.width {
					ctx.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)), with: .color(.white.opacity(0.07)))
					x += step
				}
				y += step * 0.86
				row += 1
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}
}

// MARK: Tags

/// A label on an album's cover (its dates, who's in), shaped by the kind: a stitched Nook-style pill
/// on a trip, a gold-ruled invitation label at a wedding, a raffle ticket at a birthday, a trail sign on
/// a day out, a neon sign on a night out, a gift tag at Christmas. Every kind's is different, so the
/// covers don't all wear the same stickers.
struct KindTag: View {
	enum Role { case dates, people }
	let text: String
	let kind: AlbumKind
	let p: AlbumPalette
	var role = Role.dates

	private var fill: Color { role == .dates ? p.pick : p.second.fill }
	private var edge: Color { role == .dates ? p.pickEdge : p.second.edge }
	private var ink: Color { role == .dates ? p.pickInk : p.second.ink }

	var body: some View {
		switch kind {
		case .trip:
			// A NookPhone-ish pill: an icon, round letters, a stitched line just inside, on its edge.
			HStack(spacing: 5) {
				Image(systemName: role == .dates ? "airplane" : "person.2.fill").font(.system(size: 11, weight: .heavy))
				Text(text)
			}
			.font(p.label(12)).foregroundStyle(ink)
			.padding(.horizontal, 13).padding(.vertical, 7)
			.overlay(Capsule().inset(by: 3).strokeBorder(ink.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])))
			.background(fill, in: Capsule())
			.background(edge, in: Capsule().offset(y: 3))
			.rotationEffect(.degrees(role == .dates ? -3 : 2))
		case .wedding:
			// An invitation's label: dark, ruled twice in gold, small capitals.
			Text(text.uppercased()).font(.system(size: 12, weight: .semibold, design: .serif)).tracking(1.6)
				.foregroundStyle(role == .dates ? p.pick : p.accent)
				.padding(.horizontal, 14).padding(.vertical, 7)
				.background(.black.opacity(0.45), in: Rectangle())
				.overlay(Rectangle().strokeBorder(p.accent.opacity(0.9), lineWidth: 1))
				.overlay(Rectangle().inset(by: 3).strokeBorder(p.accent.opacity(0.45), lineWidth: 0.6))
		case .birthday:
			// A raffle ticket: zigzag ends, a dashed tear line, tilted.
			HStack(spacing: 7) {
				Image(systemName: role == .dates ? "gift.fill" : "party.popper.fill").font(.system(size: 11, weight: .bold))
				Rectangle().fill(ink.opacity(0.35)).frame(width: 1, height: 16)
				Text(text)
			}
			.font(p.label(12)).foregroundStyle(ink)
			.padding(.horizontal, 15).padding(.vertical, 7)
			.background(ZigzagTicket().fill(edge).offset(y: 3))
			.background(ZigzagTicket().fill(fill))
			.rotationEffect(.degrees(role == .dates ? -5 : 4))
		case .dayOut:
			// A trail sign pointing on.
			HStack(spacing: 5) {
				Image(systemName: role == .dates ? "sun.max.fill" : "figure.walk").font(.system(size: 11, weight: .bold))
				Text(text)
			}
			.font(p.label(12)).foregroundStyle(ink)
			.padding(.leading, 11).padding(.trailing, 20).padding(.vertical, 7)
			.background(Signpost().fill(edge).offset(y: 3))
			.background(Signpost().fill(fill))
		case .nightOut:
			// A neon sign: a glowing tube around glowing letters.
			let tube = role == .dates ? p.pick : p.accent
			Text(text).font(p.label(12)).foregroundStyle(.white)
				.shadow(color: tube, radius: 4).shadow(color: tube, radius: 1)
				.padding(.horizontal, 13).padding(.vertical, 7)
				.background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
				.overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tube, lineWidth: 2).shadow(color: tube, radius: 6))
		case .christmas:
			// A gift tag on its string.
			HStack(spacing: 5) {
				Image(systemName: role == .dates ? "star.fill" : "gift.fill").font(.system(size: 10, weight: .bold))
				Text(text)
			}
			.font(p.label(12)).foregroundStyle(role == .dates ? Color(hex: 0xA01B2D) : Color(hex: 0xFFF8EC))
			.padding(.leading, 24).padding(.trailing, 12).padding(.vertical, 7)
			.background(GiftTag().fill(role == .dates ? Color(hex: 0xFFF8EC) : Color(hex: 0xC41E34), style: FillStyle(eoFill: true)))
			.overlay(alignment: .leading) {
				// The string through the hole.
				Path { s in s.move(to: CGPoint(x: 9, y: 14)); s.addQuadCurve(to: CGPoint(x: -10, y: 2), control: CGPoint(x: -2, y: 18)) }
					.stroke(Color(hex: 0xF2C14E), lineWidth: 1.4)
			}
			.rotationEffect(.degrees(role == .dates ? -4 : 3))
		default:
			Sticker(text: text, color: StickerColor(fill: fill, edge: edge, ink: ink), rotation: role == .dates ? -3 : 2)
		}
	}
}

/// A ticket's outline with zigzag ends.
nonisolated struct ZigzagTicket: Shape {
	func path(in r: CGRect) -> Path {
		var path = Path()
		let teeth = max(3, Int(r.height / 6)), step = r.height / CGFloat(teeth), depth: CGFloat = 5
		path.move(to: CGPoint(x: r.minX, y: r.minY))
		path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
		for i in 0..<teeth {
			path.addLine(to: CGPoint(x: r.maxX - depth, y: r.minY + step * (CGFloat(i) + 0.5)))
			path.addLine(to: CGPoint(x: r.maxX, y: r.minY + step * CGFloat(i + 1)))
		}
		path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
		for i in (0..<teeth).reversed() {
			path.addLine(to: CGPoint(x: r.minX + depth, y: r.minY + step * (CGFloat(i) + 0.5)))
			path.addLine(to: CGPoint(x: r.minX, y: r.minY + step * CGFloat(i)))
		}
		path.closeSubpath()
		return path
	}
}

/// A sign with its right end pointed.
nonisolated struct Signpost: Shape {
	func path(in r: CGRect) -> Path {
		let point = min(12, r.height / 2), radius: CGFloat = 6
		var path = Path()
		path.move(to: CGPoint(x: r.minX + radius, y: r.minY))
		path.addLine(to: CGPoint(x: r.maxX - point, y: r.minY))
		path.addLine(to: CGPoint(x: r.maxX, y: r.midY))
		path.addLine(to: CGPoint(x: r.maxX - point, y: r.maxY))
		path.addLine(to: CGPoint(x: r.minX + radius, y: r.maxY))
		path.addArc(center: CGPoint(x: r.minX + radius, y: r.maxY - radius), radius: radius, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
		path.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
		path.addArc(center: CGPoint(x: r.minX + radius, y: r.minY + radius), radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
		path.closeSubpath()
		return path
	}
}

/// A gift tag: the left end cut to a point, with a hole for its string (fill it even-odd).
nonisolated struct GiftTag: Shape {
	func path(in r: CGRect) -> Path {
		let cut = min(12, r.height / 2), radius: CGFloat = 5
		var path = Path()
		path.move(to: CGPoint(x: r.minX + cut, y: r.minY))
		path.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
		path.addArc(center: CGPoint(x: r.maxX - radius, y: r.minY + radius), radius: radius, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
		path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - radius))
		path.addArc(center: CGPoint(x: r.maxX - radius, y: r.maxY - radius), radius: radius, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
		path.addLine(to: CGPoint(x: r.minX + cut, y: r.maxY))
		path.addLine(to: CGPoint(x: r.minX, y: r.midY))
		path.closeSubpath()
		path.addEllipse(in: CGRect(x: r.minX + cut - 3, y: r.midY - 3, width: 6, height: 6))
		return path
	}
}

// MARK: Frames

/// A frame around an album's card in the list, in its kind's theme, so each album is told apart before
/// it's opened: cream paper stitched round a trip, a double gold rule round a wedding, party colors and
/// bunting round a birthday, a postcard's white border and stamp round a day out, a neon tube round a
/// night out, a candy cane round Christmas. On top of the card's own clip, inside its corners.
struct KindFrame: ViewModifier {
	let kind: AlbumKind
	let radius: CGFloat
	/// Thinner on the small cards.
	var small = false

	func body(content: Content) -> some View {
		let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
		let w: CGFloat = small ? 5 : 8
		switch kind {
		case .trip:
			content
				.overlay(shape.strokeBorder(Color(hex: 0xFBF4DA), lineWidth: w))
				.overlay(shape.inset(by: w - 3).strokeBorder(Color(hex: 0x6B5333).opacity(0.45), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])))
				.overlay(alignment: .topTrailing) { badge("leaf.fill", fill: Color(hex: 0x9BDB6E), ink: Color(hex: 0x21430F)) }
				.background(shape.fill(Color(hex: 0xC9B98C)).offset(y: small ? 4 : 6))
		case .wedding:
			content
				.overlay(shape.inset(by: small ? 6 : 9).strokeBorder(Color(hex: 0xE9C877), lineWidth: 1.2))
				.overlay(shape.inset(by: small ? 9 : 13).strokeBorder(Color(hex: 0xE9C877).opacity(0.55), lineWidth: 0.6))
				.overlay(shape.strokeBorder(Color(hex: 0xC79A3E), lineWidth: 1))
		case .birthday:
			content
				.overlay(alignment: .top) { Bunting(flags: small ? 6 : 12).frame(height: small ? 16 : 26).padding(.horizontal, radius * 0.5) }
				.overlay(shape.strokeBorder(AngularGradient(colors: [Color(hex: 0xFF5FA2), Ink.butter, Ink.mint, Ink.sky, Color(hex: 0xFF5FA2)], center: .center), lineWidth: w * 0.8))
		case .dayOut:
			content
				.overlay(shape.strokeBorder(.white, lineWidth: w))
				.overlay(alignment: .topTrailing) { Stamp(small: small).padding(small ? 9 : 14) }
		case .nightOut:
			content
				.overlay(shape.inset(by: 2).strokeBorder(Color(hex: 0x3BF0FF).opacity(0.7), lineWidth: 1))
				.overlay(shape.strokeBorder(Color(hex: 0xFF2E93), lineWidth: small ? 2.5 : 3))
				.background(shape.fill(Color(hex: 0xFF2E93)).blur(radius: small ? 8 : 14).opacity(0.55))
		case .christmas:
			content
				.overlay(shape.strokeBorder(Color(hex: 0xFFF8EC), lineWidth: w))
				.overlay(shape.inset(by: w / 2).stroke(Color(hex: 0xD7263D), style: StrokeStyle(lineWidth: w, dash: [w * 1.4, w * 1.4])))
				.overlay(alignment: .top) { Image(systemName: "star.fill").font(.system(size: small ? 13 : 18, weight: .bold)).foregroundStyle(Color(hex: 0xF2C14E)).shadow(color: .black.opacity(0.4), radius: 2).offset(y: small ? -2 : -4).accessibilityHidden(true) }
		default:
			content
		}
	}

	private func badge(_ symbol: String, fill: Color, ink: Color) -> some View {
		Image(systemName: symbol).font(.system(size: small ? 12 : 16, weight: .heavy)).foregroundStyle(ink)
			.frame(width: small ? 26 : 36, height: small ? 26 : 36)
			.background(Circle().fill(Color(hex: 0x5FA33B)).offset(y: 2))
			.background(Circle().fill(fill))
			.padding(small ? 8 : 12)
			.accessibilityHidden(true)
	}
}

/// Party flags hanging from the top edge.
private struct Bunting: View {
	let flags: Int
	var body: some View {
		Canvas { ctx, size in
			let colors: [Color] = [Ink.butter, Color(hex: 0xFF5FA2), Ink.mint, Ink.sky, Ink.peach]
			let step = size.width / CGFloat(flags)
			func y(_ x: CGFloat) -> CGFloat { let t = x / size.width; return 2 + size.height * 0.5 * t * (1 - t) }
			var string = Path()
			string.move(to: CGPoint(x: 0, y: y(0)))
			var x: CGFloat = 0
			while x <= size.width { string.addLine(to: CGPoint(x: x, y: y(x))); x += 6 }
			ctx.stroke(string, with: .color(.white.opacity(0.85)), lineWidth: 1)
			for i in 0..<flags {
				let a = CGFloat(i) * step + step * 0.1, b = a + step * 0.8
				var flag = Path()
				flag.move(to: CGPoint(x: a, y: y(a)))
				flag.addLine(to: CGPoint(x: b, y: y(b)))
				flag.addLine(to: CGPoint(x: (a + b) / 2, y: y((a + b) / 2) + size.height * 0.62))
				flag.closeSubpath()
				ctx.fill(flag, with: .color(colors[i % colors.count]))
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}
}

/// A postage stamp: a sun on sky blue, with a perforated white edge.
private struct Stamp: View {
	let small: Bool
	var body: some View {
		let w: CGFloat = small ? 30 : 44, h: CGFloat = small ? 36 : 52
		Canvas { ctx, size in
			ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
			// Perforations: half-circles bitten out of the edge.
			let r: CGFloat = small ? 1.6 : 2.2
			var holes = Path()
			var x = r * 2
			while x < size.width - r { holes.addEllipse(in: CGRect(x: x - r, y: -r, width: r * 2, height: r * 2)); holes.addEllipse(in: CGRect(x: x - r, y: size.height - r, width: r * 2, height: r * 2)); x += r * 3.2 }
			var y = r * 2
			while y < size.height - r { holes.addEllipse(in: CGRect(x: -r, y: y - r, width: r * 2, height: r * 2)); holes.addEllipse(in: CGRect(x: size.width - r, y: y - r, width: r * 2, height: r * 2)); y += r * 3.2 }
			ctx.blendMode = .destinationOut
			ctx.fill(holes, with: .color(.black))
			ctx.blendMode = .normal
			let inner = CGRect(x: 4, y: 4, width: size.width - 8, height: size.height - 8)
			ctx.fill(Path(inner), with: .color(Ink.sky))
			let sun = CGPoint(x: inner.midX, y: inner.midY - inner.height * 0.08)
			let sr = inner.width * 0.22
			ctx.fill(Path(ellipseIn: CGRect(x: sun.x - sr, y: sun.y - sr, width: sr * 2, height: sr * 2)), with: .color(Ink.butter))
			var hill = Path()
			hill.move(to: CGPoint(x: inner.minX, y: inner.maxY))
			hill.addQuadCurve(to: CGPoint(x: inner.maxX, y: inner.maxY), control: CGPoint(x: inner.midX, y: inner.maxY - inner.height * 0.55))
			ctx.fill(hill, with: .color(Color(hex: 0x2F7A52)))
		}
		.frame(width: w, height: h)
		.compositingGroup()
		.rotationEffect(.degrees(6))
		.shadow(color: .black.opacity(0.3), radius: 2, y: 1)
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}
}

extension View {
	/// The kind's frame around a card in the list (`KindFrame`).
	func kindFrame(_ kind: AlbumKind, radius: CGFloat, small: Bool = false) -> some View {
		modifier(KindFrame(kind: kind, radius: radius, small: small))
	}
}

// MARK: Confetti, snow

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
