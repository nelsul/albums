import AlbumsKit
import SwiftUI

/// The album's photos at one of four zoom levels, like Apple Photos: one whole photo per row, 3 or 5
/// columns, or a ~20-column mosaic of the whole album. A pinch moves between them: the grid scales
/// under the fingers, then snaps to the nearest level, and the photo under the fingers stays in view
/// (`anchor`). The mosaic draws the ~24 px placeholders on one Canvas per day: nothing is downloaded.
enum GalleryLevel: Int, CaseIterable {
	case one = 1, three = 3, five = 5, mosaic = 20

	var label: String { self == .mosaic ? "Tudo" : "\(rawValue)" }
	var closer: GalleryLevel { Self(rawValue: [1, 1, 3, 5][Self.allCases.firstIndex(of: self)!])! }
	var farther: GalleryLevel { Self(rawValue: [3, 5, 20, 20][Self.allCases.firstIndex(of: self)!])! }
}

/// The ids on screen, kept in a box: updating it while scrolling must not redraw the grid.
final class VisibleIDs {
	var ids: [String] = []
}

/// The pinch around the grid. Only this view's state changes while the fingers move: the grid itself
/// (`GalleryContent`, equatable) isn't evaluated again until the level changes, so the pinch is just
/// a scale of what's already drawn.
struct Gallery: View {
	let items: [Media]
	@Binding var level: GalleryLevel
	let zoom: Namespace.ID
	let palette: Palette
	/// The trip day of an item, for the mosaic's labels (nil for other kinds).
	let dayOf: (Media) -> Int?
	let open: (Media) -> Void
	/// Asks the scroll view to bring this item back into view after a level change.
	let anchor: (String) -> Void

	@State private var pinch: CGFloat = 1
	@State private var pinchAnchor: UnitPoint = .center
	@State private var visible = VisibleIDs()
	@State private var size: CGSize = .zero

	var body: some View {
		GalleryContent(items: items, level: $level, zoom: zoom, palette: palette, dayOf: dayOf, open: open, anchor: anchor, visible: visible)
			.equatable()
			// A new level swaps the grid with a quick fade instead of moving every tile.
			.id(level)
			.transition(.opacity)
			.scaleEffect(pinch, anchor: pinchAnchor)
			.onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
			// UIKit's pinch, recognized together with the scroll view's pan (a SwiftUI MagnifyGesture
			// inside a ScrollView never starts).
			.gesture(PinchRecognizer(
				began: { p in
					if size.width > 0, size.height > 0 { pinchAnchor = UnitPoint(x: p.x / size.width, y: p.y / size.height) }
				},
				changed: { pinch = min(max($0, 0.5), 2) },
				ended: { scale in
					let next = scale > 1.15 ? level.closer : scale < 0.87 ? level.farther : level
					let keep = visible.ids.first
					withAnimation(.easeOut(duration: 0.2)) { pinch = 1; level = next }
					if let keep { DispatchQueue.main.async { anchor(keep) } }
				}))
	}
}

struct GalleryContent: View, Equatable {
	let items: [Media]
	@Binding var level: GalleryLevel
	let zoom: Namespace.ID
	let palette: Palette
	let dayOf: (Media) -> Int?
	let open: (Media) -> Void
	let anchor: (String) -> Void
	let visible: VisibleIDs

	nonisolated static func == (a: GalleryContent, b: GalleryContent) -> Bool {
		MainActor.assumeIsolated { a.level == b.level && a.items == b.items }
	}

	var body: some View { content }

	@ViewBuilder private var content: some View {
		switch level {
		case .one: rows
		case .three, .five: grid(level.rawValue)
		case .mosaic: mosaic
		}
	}

	private func grid(_ n: Int) -> some View {
		LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: n), spacing: 2) {
			ForEach(items) { m in
				tile(m, small: n > 3)
					.contentShape(Rectangle())
					// A tap, not a Button: a Button takes the first finger and a pinch never starts.
					.onTapGesture { open(m) }
					.accessibilityAddTraits(.isButton)
					.matchedTransitionSource(id: m.id, in: zoom)
					.id(m.id)
					.accessibilityLabel(m.isVideo ? "Vídeo de \(m.uploader.name)" : "Foto de \(m.uploader.name)")
			}
		}
		.scrollTargetLayout()
		.onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { visible.ids = $0 }
		.padding(.horizontal, 2)
	}

	private func tile(_ m: Media, small: Bool) -> some View {
		ProgressiveImage(media: m, full: false)
			.aspectRatio(1, contentMode: .fit)
			.overlay(alignment: .bottomTrailing) {
				if m.isVideo, let d = m.durationS, !small {
					Text(String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)).font(Type.text(11, .bold)).foregroundStyle(.white).shadow(radius: 3).padding(6)
				}
			}
			.overlay(alignment: .bottomLeading) {
				// Likes and comments, at 3 per row (5 and the mosaic are too small to read them).
				if !small, m.likeCount > 0 || m.commentCount > 0 { ReactionCounts(media: m, compact: true).padding(5) }
			}
			.overlay { if m.isPending { Color.black.opacity(0.35); ProgressView().tint(.white) } }
	}

	/// One whole photo per row, not cropped, with who sent it and when.
	private var rows: some View {
		LazyVStack(spacing: 18) {
			ForEach(items) { m in
				VStack(alignment: .leading, spacing: 8) {
					ProgressiveImage(media: m, full: true, contentMode: .fit, fullPixels: 1200)
						.aspectRatio(m.aspect ?? 1, contentMode: .fit)
						.frame(maxWidth: .infinity)
						.contentShape(Rectangle())
						.onTapGesture { open(m) }
						.accessibilityAddTraits(.isButton)
						.matchedTransitionSource(id: m.id, in: zoom)
					HStack(spacing: 8) {
						Avatar(person: m.uploader, size: 26)
						Text(m.uploader.name).font(Type.text(14, .bold))
						Text(Labels.moment(m.moment)).font(Type.small).foregroundStyle(palette.muted)
						Spacer()
						ReactionCounts(media: m, compact: false)
					}
					.foregroundStyle(palette.text)
					.padding(.horizontal, 16)
				}
				.id(m.id)
			}
		}
		.scrollTargetLayout()
		.onScrollTargetVisibilityChange(idType: String.self, threshold: 0.3) { visible.ids = $0 }
	}

	/// The whole album in one screen: a Canvas of placeholders per day (or one for other kinds). A tap
	/// zooms back to 3 columns at that photo.
	private var mosaic: some View {
		let groups = Dictionary(grouping: items.indices, by: { dayOf(items[$0]) ?? 0 })
		let keys = groups.keys.sorted(by: >)
		return LazyVStack(alignment: .leading, spacing: 12) {
			ForEach(keys, id: \.self) { key in
				let idx = groups[key]!
				VStack(alignment: .leading, spacing: 6) {
					if key > 0 { Text("Dia \(key)").font(Type.display(17)).foregroundStyle(palette.text).padding(.horizontal, 12) }
					MosaicCanvas(items: idx.map { items[$0] }) { m in
						withAnimation(.easeOut(duration: 0.2)) { level = .three }
						DispatchQueue.main.async { anchor(m.id) }
					}
				}
			}
		}
	}
}

/// 20 placeholders per row on one Canvas: thousands of photos stay one view.
private struct MosaicCanvas: View {
	let items: [Media]
	let tap: (Media) -> Void
	private let columns = 20

	var body: some View {
		GeometryReader { geo in
			let side = (geo.size.width - 2) / CGFloat(columns)
			Canvas { ctx, _ in
				for (i, m) in items.enumerated() {
					let rect = CGRect(x: 1 + CGFloat(i % columns) * side, y: CGFloat(i / columns) * side, width: side - 1, height: side - 1)
					if let img = PlaceholderCache.image(m.placeholder) {
						ctx.draw(Image(decorative: img, scale: 1), in: rect)
					} else {
						ctx.fill(Path(rect), with: .color(.white.opacity(0.08)))
					}
				}
			}
			.contentShape(Rectangle())
			.onTapGesture { p in
				let i = Int(p.y / side) * columns + Int(p.x / side)
				if items.indices.contains(i) { tap(items[i]) }
			}
		}
		// As tall as its rows of square cells, from the width it's given.
		.aspectRatio(CGFloat(columns) / CGFloat(max((items.count + columns - 1) / columns, 1)), contentMode: .fit)
		.accessibilityLabel("\(items.count) fotos e vídeos")
		.accessibilityAddTraits(.isImage)
	}
}

/// Decoded placeholders, kept while the app runs (they're ~1 KB each).
enum PlaceholderCache {
	nonisolated(unsafe) private static let cache = NSCache<NSString, CGImage>()

	static func image(_ uri: String) -> CGImage? {
		guard !uri.isEmpty else { return nil }
		let key = uri as NSString
		if let hit = cache.object(forKey: key) { return hit }
		guard let img = Placeholder.decode(uri)?.cgImage else { return nil }
		cache.setObject(img, forKey: key)
		return img
	}
}

/// A UIPinchGestureRecognizer that works alongside scrolling.
private struct PinchRecognizer: UIGestureRecognizerRepresentable {
	let began: (CGPoint) -> Void
	let changed: (CGFloat) -> Void
	let ended: (CGFloat) -> Void

	func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
		let g = UIPinchGestureRecognizer()
		g.delegate = context.coordinator
		return g
	}

	func handleUIGestureRecognizerAction(_ r: UIPinchGestureRecognizer, context: Context) {
		switch r.state {
		case .began: began(context.converter.localLocation)
		case .changed: changed(r.scale)
		case .ended, .cancelled, .failed: ended(r.scale)
		default: break
		}
	}

	func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

	final class Coordinator: NSObject, UIGestureRecognizerDelegate {
		func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
	}
}

/// A photo's likes and comments: a small dark pill on a tile, or plain on a row.
struct ReactionCounts: View {
	let media: Media
	let compact: Bool

	var body: some View {
		HStack(spacing: compact ? 6 : 12) {
			if media.likeCount > 0 || !compact {
				Label("\(media.likeCount)", systemImage: media.liked || compact ? "heart.fill" : "heart")
					.foregroundStyle(media.liked || compact ? Color(hex: 0xFF8A9A) : Ink.text.opacity(0.8))
			}
			if media.commentCount > 0 || !compact {
				Label("\(media.commentCount)", systemImage: "bubble.left.fill").foregroundStyle(compact ? .white : Ink.text.opacity(0.8))
			}
		}
		.labelStyle(Tight())
		.font(Type.text(compact ? 11 : 13, .bold)).monospacedDigit()
		.padding(.horizontal, compact ? 6 : 0).frame(height: compact ? 20 : nil)
		.background { if compact { Capsule().fill(.black.opacity(0.5)) } }
		.accessibilityElement(children: .ignore)
		.accessibilityLabel("\(media.likeCount) curtidas, \(media.commentCount) comentários")
	}

	private struct Tight: LabelStyle {
		func makeBody(configuration: Configuration) -> some View {
			HStack(spacing: 3) { configuration.icon; configuration.title }
		}
	}
}
