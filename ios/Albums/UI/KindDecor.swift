import AlbumsKit
import SwiftUI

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
	let p: Palette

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
