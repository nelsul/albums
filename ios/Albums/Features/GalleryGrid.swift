import AlbumsKit
import Nuke
import SwiftUI
import UIKit

/// The album as one UIKit collection view, the way Apple Photos does it: the SwiftUI header (cover,
/// days, title) is the first item, the photos follow. A pinch drives an interactive layout transition
/// between the zoom levels: every tile moves and resizes from one layout to the other at 120 Hz,
/// nothing is rebuilt, and the photo under the fingers stays there when it lands. Tiles are plain
/// image views fed by Nuke at their own pixel size (kept on disk), prefetched ahead of scrolling; the
/// placeholder shows first, so a fast scroll never shows an empty tile.
struct GalleryGrid<Header: View>: UIViewRepresentable {
	let items: [Media]
	@Binding var level: GalleryLevel
	let palette: Palette
	/// Changes whenever what the header shows changes: only then is it hosted again and measured (it
	/// used to be rebuilt on every update, 4 times a second while sending).
	let headerKey: AnyHashable
	@ViewBuilder let header: () -> Header
	/// The tapped item and its tile's frame on screen (for the zoom into the photo).
	let open: (Media, CGRect) -> Void
	let refresh: () async -> Void
	/// The scroll position, for the cover's parallax and the bar over the status bar.
	let scroll: ScrollState
	/// Ids picked while selecting; nil when not selecting.
	var selection: Set<String>? = nil
	var toggle: (Media) -> Void = { _ in }
	/// Dragging sideways across tiles while selecting sets the whole selection at once.
	var select: (Set<String>) -> Void = { _ in }
	/// Holding a tile: its menu (nil for none).
	var menu: (Media) -> UIMenu? = { _ in nil }

	func makeCoordinator() -> GalleryCoordinator { GalleryCoordinator() }

	func makeUIView(context: Context) -> UICollectionView {
		let cv = GridView(frame: .zero, collectionViewLayout: GridLayout(columns: level.rawValue))
		cv.backgroundColor = .clear
		cv.contentInsetAdjustmentBehavior = .never
		cv.alwaysBounceVertical = true
		cv.register(HeaderCell.self, forCellWithReuseIdentifier: "h")
		cv.register(PhotoCell.self, forCellWithReuseIdentifier: "p")
		let c = context.coordinator
		cv.dataSource = c
		cv.delegate = c
		cv.prefetchDataSource = c
		let pinch = UIPinchGestureRecognizer(target: c, action: #selector(GalleryCoordinator.pinch(_:)))
		cv.addGestureRecognizer(pinch)
		// Selecting: a sideways drag marks every tile it passes, like Photos; up and down still scroll.
		let drag = UIPanGestureRecognizer(target: c, action: #selector(GalleryCoordinator.drag(_:)))
		drag.delegate = c
		cv.addGestureRecognizer(drag)
		cv.panGestureRecognizer.require(toFail: drag)
		c.dragGesture = drag
		drag.isEnabled = selection != nil
		let refresh = UIRefreshControl()
		refresh.tintColor = .white
		refresh.addTarget(c, action: #selector(GalleryCoordinator.refresh(_:)), for: .valueChanged)
		cv.refreshControl = refresh
		c.collectionView = cv
		apply(to: c)
		c.headerKey = headerKey
		c.headerView = AnyView(header())
		c.selection = selection
		return cv
	}

	func updateUIView(_ cv: UICollectionView, context: Context) {
		let c = context.coordinator
		let oldItems = c.items, oldSelection = c.selection
		apply(to: c)
		c.selection = selection
		c.dragGesture?.isEnabled = selection != nil
		if c.headerKey != headerKey {
			c.headerKey = headerKey
			c.headerView = AnyView(header())
			c.headerHeight = nil
			if let cell = cv.cellForItem(at: IndexPath(item: 0, section: 0)) as? HeaderCell { cell.show(c.headerView, onHeight: c.measured) }
			cv.collectionViewLayout.invalidateLayout()
		}
		if oldItems != items {
			if oldItems.count == items.count, zip(oldItems, items).allSatisfy({ $0.id == $1.id }) {
				// The same photos in the same order (a like, a caption, a version that arrived): only
				// the tiles that changed are drawn again (on screen or prepared just off it: UIKit skips
				// the rest), and the layout only if a shape changed.
				let changed = items.indices.filter { oldItems[$0] != items[$0] || c.selectionChanged(items[$0].id, from: oldSelection) }
				cv.reconfigureItems(at: changed.map { IndexPath(item: $0, section: 1) })
				if changed.contains(where: { oldItems[$0].aspect != items[$0].aspect }) { cv.collectionViewLayout.invalidateLayout() }
			} else {
				cv.reloadData()
			}
		} else if oldSelection != selection {
			// Into or out of selecting: every tile (its circle); a drag or a tap: only the tiles it changed.
			let paths = (oldSelection == nil || selection == nil) ? Array(items.indices)
				: items.indices.filter { c.selectionChanged(items[$0].id, from: oldSelection) }
			cv.reconfigureItems(at: paths.map { IndexPath(item: $0, section: 1) })
		}
		// The level changed from the menu (a pinch has already moved the layout).
		if c.transition == nil, GalleryCoordinator.columns(of: cv.collectionViewLayout) != level.rawValue {
			c.move(to: level, animated: true)
		}
	}

	private func apply(to c: GalleryCoordinator) {
		c.items = items
		c.palette = palette
		c.open = open
		c.onRefresh = refresh
		c.scroll = scroll
		c.setLevel = { level = $0 }
		c.toggle = toggle
		c.select = select
		c.menu = menu
	}
}

/// The scroll offset, observed only by the cover (the album screen doesn't redraw while scrolling). It
/// stops changing once the cover is off screen.
final class ScrollState: ObservableObject {
	@Published var y: CGFloat = 0
	/// How tall the cover is (shorter over an empty day).
	var cover: CGFloat = 400
	/// The cover has scrolled away: the bar over the status bar shows. Changes only when it flips.
	let edge = ScrollEdge()
}

final class ScrollEdge: ObservableObject {
	@Published var past = false
}

final class GridLayout: UICollectionViewFlowLayout {
	let columns: Int

	init(columns: Int) {
		self.columns = columns
		super.init()
		let gap: CGFloat = columns >= 7 ? 1 : 2
		minimumInteritemSpacing = gap
		minimumLineSpacing = columns == 1 ? 18 : gap
		sectionInset = .zero
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	/// A new width (the iPad turning, a photo seen sideways on the iPhone): tiles are sized again.
	override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
		newBounds.width != collectionView?.bounds.width || super.shouldInvalidateLayout(forBoundsChange: newBounds)
	}

	/// …and the sizes asked of the delegate again: a plain invalidation keeps the old ones.
	override func invalidationContext(forBoundsChange newBounds: CGRect) -> UICollectionViewLayoutInvalidationContext {
		let ctx = super.invalidationContext(forBoundsChange: newBounds)
		if newBounds.width != collectionView?.bounds.width { (ctx as? UICollectionViewFlowLayoutInvalidationContext)?.invalidateFlowLayoutDelegateMetrics = true }
		return ctx
	}
}

/// The grid's collection view. When its width changes, even while it's off screen behind a photo seen
/// sideways, the tiles and the header are sized again for the new width before it lays out.
final class GridView: UICollectionView {
	private var laidOutWidth: CGFloat = 0

	override func layoutSubviews() {
		if bounds.width != laidOutWidth, bounds.width > 0, !(collectionViewLayout is UICollectionViewTransitionLayout) {
			laidOutWidth = bounds.width
			let ctx = UICollectionViewFlowLayoutInvalidationContext()
			ctx.invalidateFlowLayoutDelegateMetrics = true
			collectionViewLayout.invalidateLayout(with: ctx)
		}
		super.layoutSubviews()
	}
}

final class GalleryCoordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDataSourcePrefetching, UIGestureRecognizerDelegate {
	var items: [Media] = []
	var palette = Palette.of(.other)
	var headerKey: AnyHashable = 0
	var headerView = AnyView(EmptyView())
	var headerHeight: CGFloat?
	var open: (Media, CGRect) -> Void = { _, _ in }
	var selection: Set<String>?
	var toggle: (Media) -> Void = { _ in }
	var select: (Set<String>) -> Void = { _ in }
	var menu: (Media) -> UIMenu? = { _ in nil }
	var onRefresh: () async -> Void = {}
	var setLevel: (GalleryLevel) -> Void = { _ in }
	var scroll: ScrollState?
	weak var collectionView: UICollectionView?
	weak var dragGesture: UIPanGestureRecognizer?
	var transition: UICollectionViewTransitionLayout?
	private var target: GalleryLevel?
	private var anchor: (path: IndexPath, screenY: CGFloat)?
	/// Close levels keep their tiles decoded in memory (a scroll back shows them at once); the dense
	/// ones only on disk (hundreds of tiles).
	private let nearPrefetcher = ImagePrefetcher(destination: .memoryCache)
	private let farPrefetcher = ImagePrefetcher(destination: .diskCache)
	private var dragStart: Int?
	private var dragOn = true
	private var dragBase: Set<String> = []
	/// The pinch's layout change is finishing or going back: a second pinch waits (UIKit aborts when
	/// an interactive transition is finished twice).
	private var settling = false
	/// The width the header and tiles were sized for.
	private var sizedWidth: CGFloat = 0

	/// Did this item's picked state change since `old`?
	func selectionChanged(_ id: String, from old: Set<String>?) -> Bool {
		(old?.contains(id) ?? false) != (selection?.contains(id) ?? false) || (old == nil) != (selection == nil)
	}

	/// The columns a layout shows. During a pinch the collection view's layout is the transition between
	/// two levels: tiles that appear then are set up for the level being reached.
	static func columns(of layout: UICollectionViewLayout) -> Int {
		if let t = layout as? UICollectionViewTransitionLayout { return (t.nextLayout as? GridLayout)?.columns ?? (t.currentLayout as? GridLayout)?.columns ?? 3 }
		return (layout as? GridLayout)?.columns ?? 3
	}

	private var level: GalleryLevel {
		GalleryLevel(rawValue: collectionView.map { Self.columns(of: $0.collectionViewLayout) } ?? 3) ?? .three
	}

	// MARK: Data

	func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

	func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
		section == 0 ? 1 : items.count
	}

	func collectionView(_ cv: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
		if path.section == 0 {
			let cell = cv.dequeueReusableCell(withReuseIdentifier: "h", for: path) as! HeaderCell
			cell.show(headerView, onHeight: measured)
			return cell
		}
		let cell = cv.dequeueReusableCell(withReuseIdentifier: "p", for: path) as! PhotoCell
		let columns = Self.columns(of: cv.collectionViewLayout)
		cell.show(items[path.item], columns: columns, size: PhotoCell.pixels(columns: columns, in: cv), palette: palette,
			selected: selection.map { $0.contains(items[path.item].id) })
		return cell
	}

	func collectionView(_ cv: UICollectionView, prefetchItemsAt paths: [IndexPath]) {
		let cols = level.rawValue
		let reqs = paths.filter { $0.section == 1 && $0.item < items.count }
			.compactMap { PhotoCell.request(items[$0.item], columns: cols, size: PhotoCell.pixels(columns: cols, in: cv)) }
		(cols <= 5 ? nearPrefetcher : farPrefetcher).startPrefetching(with: reqs)
	}

	func collectionView(_ cv: UICollectionView, cancelPrefetchingForItemsAt paths: [IndexPath]) {
		let cols = level.rawValue
		let reqs = paths.filter { $0.section == 1 && $0.item < items.count }
			.compactMap { PhotoCell.request(items[$0.item], columns: cols, size: PhotoCell.pixels(columns: cols, in: cv)) }
		(cols <= 5 ? nearPrefetcher : farPrefetcher).stopPrefetching(with: reqs)
	}

	// MARK: Layout

	/// The header's real height, reported once it's drawn: fixes the first guess.
	func measured(_ height: CGFloat) {
		let h = height.rounded(.up)
		guard abs((headerHeight ?? 0) - h) > 0.5, let cv = collectionView, transition == nil else { return }
		headerHeight = h
		DispatchQueue.main.async { cv.collectionViewLayout.invalidateLayout() }
	}

	static func tileWidth(_ cv: UICollectionView, _ columns: Int) -> CGFloat {
		let gap: CGFloat = columns >= 7 ? 1 : 2
		return ((cv.bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
	}

	func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
		let width = cv.bounds.width
		if width != sizedWidth {
			// Turned: the header is measured again at the new width, and the tiles ask for pictures
			// of their new size.
			sizedWidth = width
			headerHeight = nil
			DispatchQueue.main.async { cv.reconfigureItems(at: cv.indexPathsForVisibleItems.filter { $0.section == 1 }) }
		}
		if path.section == 0 {
			if headerHeight == nil {
				// Measured the way the cell lays it out: the hosting configuration in a sizing cell.
				let sizing = HeaderCell(frame: CGRect(x: 0, y: 0, width: width, height: 100))
				sizing.show(headerView)
				headerHeight = sizing.contentView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
					withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height.rounded(.up)
			}
			return CGSize(width: width, height: headerHeight ?? 400)
		}
		let columns = (layout as? GridLayout)?.columns ?? 3
		if columns == 1 {
			let aspect = items[path.item].aspect ?? 1
			return CGSize(width: width, height: (width / max(aspect, 0.2)).rounded() + PhotoCell.infoHeight)
		}
		let side = Self.tileWidth(cv, columns)
		return CGSize(width: side, height: side)
	}

	func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
		section == 1 ? UIEdgeInsets(top: 0, left: 0, bottom: 130, right: 0) : .zero
	}

	func collectionView(_ cv: UICollectionView, transitionLayoutForOldLayout from: UICollectionViewLayout, newLayout to: UICollectionViewLayout) -> UICollectionViewTransitionLayout {
		UICollectionViewTransitionLayout(currentLayout: from, nextLayout: to)
	}

	// MARK: Taps and scrolling

	func collectionView(_ cv: UICollectionView, didSelectItemAt path: IndexPath) {
		guard path.section == 1, path.item < items.count else { return }
		let m = items[path.item]
		if selection != nil { toggle(m); return }
		let frame = cv.layoutAttributesForItem(at: path).map { cv.convert($0.frame, to: nil) } ?? .zero
		open(m, frame)
	}

	func collectionView(_ cv: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
		guard selection == nil, paths.count == 1, let path = paths.first, path.section == 1, path.item < items.count,
			let menu = menu(items[path.item]) else { return nil }
		return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menu }
	}

	func scrollViewDidScroll(_ sv: UIScrollView) {
		guard let scroll else { return }
		let y = sv.contentOffset.y
		// The cover moves only while it's on screen: once it's gone, nothing redraws per frame.
		let cover = scroll.cover
		if y < cover || scroll.y < cover { scroll.y = min(y, cover) }
		let past = y > cover - sv.safeAreaInsets.top - 40
		if scroll.edge.past != past { scroll.edge.past = past }
	}

	@objc func refresh(_ control: UIRefreshControl) {
		Task { @MainActor in
			await onRefresh()
			control.endRefreshing()
		}
	}

	/// Changes the layout (from the menu), keeping the photo in the middle of
	/// the screen (or the anchor) where it was.
	func move(to level: GalleryLevel, animated: Bool) {
		guard let cv = collectionView else { return }
		let keep = anchor ?? middle(cv)
		cv.setCollectionViewLayout(GridLayout(columns: level.rawValue), animated: animated) { [weak self] _ in
			self?.land(keep)
		}
		if !animated { land(keep) }
	}

	private func middle(_ cv: UICollectionView) -> (path: IndexPath, screenY: CGFloat)? {
		let mid = CGPoint(x: cv.bounds.midX, y: cv.contentOffset.y + cv.bounds.height / 2)
		let photos = cv.indexPathsForVisibleItems.filter { $0.section == 1 }
		guard let best = photos.min(by: { distance(cv, $0, mid) < distance(cv, $1, mid) }) else { return nil }
		let center = cv.layoutAttributesForItem(at: best)?.center ?? mid
		return (best, center.y - cv.contentOffset.y)
	}

	private func distance(_ cv: UICollectionView, _ p: IndexPath, _ to: CGPoint) -> CGFloat {
		guard let c = cv.layoutAttributesForItem(at: p)?.center else { return .greatestFiniteMagnitude }
		return hypot(c.x - to.x, c.y - to.y)
	}

	/// Scrolls so the anchored photo is back at the height it was on screen. The header's last row (the
	/// title and the size menu) never lands under the status bar: it shows whole below it, or not at all.
	private func land(_ keep: (path: IndexPath, screenY: CGFloat)?) {
		defer { anchor = nil }
		guard let cv = collectionView, let keep, let attrs = cv.layoutAttributesForItem(at: keep.path) else { return }
		let maxY = max(cv.contentSize.height - cv.bounds.height, 0)
		var y = min(max(attrs.center.y - keep.screenY, 0), maxY)
		if let header = cv.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame {
			let clear = cv.safeAreaInsets.top + 56
			let bottomOnScreen = header.maxY - y
			if bottomOnScreen > 0 && bottomOnScreen < clear {
				let below = max(header.maxY - clear, 0), gone = min(header.maxY, maxY)
				y = abs(below - y) < abs(gone - y) ? below : gone
			}
		}
		cv.setContentOffset(CGPoint(x: 0, y: y), animated: false)
		cv.reconfigureItems(at: cv.indexPathsForVisibleItems.filter { $0.section == 1 })
	}

	// MARK: Pinch

	@objc func pinch(_ g: UIPinchGestureRecognizer) {
		guard let cv = collectionView else { return }
		switch g.state {
		case .began:
			guard !settling else { return }
			let point = g.location(in: cv)
			let path = cv.indexPathForItem(at: point).flatMap { $0.section == 1 ? $0 : nil } ?? middle(cv)?.path
			anchor = path.map { ($0, point.y - cv.contentOffset.y) }
		case .changed:
			guard !settling else { return }
			if transition == nil {
				let from = level
				let next = g.scale > 1 ? from.closer : from.farther
				guard next != from, g.scale != 1 else { return }
				target = next
				transition = cv.startInteractiveTransition(to: GridLayout(columns: next.rawValue)) { [weak self] _, finished in
					guard let self else { return }
					let keep = self.anchor
					self.transition = nil
					self.settling = false
					if finished, let t = self.target { self.setLevel(t) }
					self.target = nil
					self.land(keep)
				}
			}
			// Spreading the fingers to twice their distance, or closing them to half, completes a level.
			let progress = g.scale > 1 ? (g.scale - 1) : (1 - g.scale) * 2
			transition?.transitionProgress = min(max(progress, 0), 1)
		case .ended, .cancelled, .failed:
			guard let t = transition, !settling else { if transition == nil { anchor = nil }; return }
			// A quick flick finishes even a short pinch.
			let flick = abs(g.velocity) > 1.5
			settling = true
			if t.transitionProgress > 0.3 || flick { cv.finishInteractiveTransition() } else { cv.cancelInteractiveTransition() }
		default: break
		}
	}

	// MARK: Drag to select

	func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
		guard g === dragGesture else { return true }
		guard selection != nil, let pan = g as? UIPanGestureRecognizer, let cv = collectionView, transition == nil else { return false }
		let v = pan.velocity(in: cv)
		return abs(v.x) > abs(v.y) * 1.2
	}

	@objc func drag(_ g: UIPanGestureRecognizer) {
		guard let cv = collectionView, selection != nil else { return }
		let path = cv.indexPathForItem(at: g.location(in: cv)).flatMap { $0.section == 1 && $0.item < items.count ? $0 : nil }
		switch g.state {
		case .began:
			guard let path else { return }
			dragStart = path.item
			dragBase = selection ?? []
			// Starting on a picked tile unpicks; on an empty one, picks.
			dragOn = !dragBase.contains(items[path.item].id)
			apply(dragTo: path.item)
		case .changed:
			if let path { apply(dragTo: path.item) }
		default:
			dragStart = nil
		}
	}

	private func apply(dragTo end: Int) {
		guard let start = dragStart else { return }
		let ids = Set(items[min(start, end)...max(start, end)].map(\.id))
		select(dragOn ? dragBase.union(ids) : dragBase.subtracting(ids))
	}
}

/// The header: the SwiftUI cover, days and title, hosted in the first cell.
final class HeaderCell: UICollectionViewCell {
	override init(frame: CGRect) {
		super.init(frame: frame)
		clipsToBounds = false
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	/// Shows the header at its natural height and reports that height, so the grid gives it exactly
	/// that much room (a first guess can't know every SwiftUI size in advance).
	func show(_ view: AnyView, onHeight: @escaping (CGFloat) -> Void = { _ in }) {
		contentConfiguration = UIHostingConfiguration {
			view
				.fixedSize(horizontal: false, vertical: true)
				.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
				.frame(maxHeight: .infinity, alignment: .top)
				// The cell sits under the status bar: without this its content is pushed down by the
				// safe area and spills under the photos.
				.ignoresSafeArea()
		}
		.margins(.all, 0)
	}
}

/// A tile: the placeholder at once, then the version for its size. One photo per row adds who sent it,
/// when, and the likes and comments under it; three per row shows them as a small pill.
final class PhotoCell: UICollectionViewCell {
	/// The strip under a photo at one per row: grows with the text size (worked out once per text size,
	/// not per tile).
	static var infoHeight: CGFloat {
		let category = UIApplication.shared.preferredContentSizeCategory
		if let hit = strip, hit.category == category { return hit.height }
		let h = UIFontMetrics(forTextStyle: .subheadline).scaledValue(for: 40, compatibleWith: UITraitCollection(preferredContentSizeCategory: category)).rounded(.up)
		strip = (category, h)
		return h
	}
	private static var strip: (category: UIContentSizeCategory, height: CGFloat)?
	private let image = UIImageView()
	private let dim = UIView()
	private let spinner = UIActivityIndicatorView(style: .medium)
	private let duration = UILabel()
	private let pill = UILabel()
	private let info = UILabel()
	private let counts = UILabel()
	private let check = UIImageView()
	private var task: Task<Void, Never>?

	override init(frame: CGRect) {
		super.init(frame: frame)
		image.contentMode = .scaleAspectFill
		image.clipsToBounds = true
		image.backgroundColor = UIColor(white: 1, alpha: 0.06)
		dim.backgroundColor = UIColor(white: 0, alpha: 0.35)
		spinner.color = .white
		for l in [duration, pill, info, counts] { l.textColor = .white; l.adjustsFontForContentSizeCategory = true }
		// Text on tiles grows with the person's text size, a little (it sits on the photo).
		let small = UIFontMetrics(forTextStyle: .caption2)
		duration.font = small.scaledFont(for: .systemFont(ofSize: 11, weight: .bold), maximumPointSize: 15)
		duration.layer.shadowOpacity = 0.6
		duration.layer.shadowRadius = 2
		duration.layer.shadowOffset = .zero
		pill.font = small.scaledFont(for: .systemFont(ofSize: 11, weight: .bold), maximumPointSize: 15)
		pill.backgroundColor = UIColor(white: 0, alpha: 0.5)
		pill.textAlignment = .center
		pill.clipsToBounds = true
		let sub = UIFontMetrics(forTextStyle: .subheadline)
		info.font = sub.scaledFont(for: UIFont(name: "Inter", size: 14) ?? .systemFont(ofSize: 14, weight: .semibold), maximumPointSize: 22)
		counts.font = sub.scaledFont(for: .systemFont(ofSize: 13, weight: .bold), maximumPointSize: 20)
		counts.textAlignment = .right
		for v in [image, dim, spinner, duration, pill, info, counts, check] { contentView.addSubview(v) }
		check.layer.shadowOpacity = 0.5
		check.layer.shadowRadius = 2
		check.layer.shadowOffset = .zero
		isAccessibilityElement = true
		accessibilityTraits = .button
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	/// The pixel size a tile's picture is decoded at. Levels share sizes, so a pinch reuses what's
	/// already decoded instead of decoding (and storing) every photo again per level: one per row at the
	/// screen's width, 3 and 5 per row at the 3-per-row size, and the dense levels at the 9-per-row size.
	static func pixels(columns: Int, in cv: UICollectionView) -> CGFloat {
		let scale = cv.traitCollection.displayScale
		switch columns {
		case 1: return min(cv.bounds.width * scale, 1400).rounded()
		case ...5: return (GalleryCoordinator.tileWidth(cv, 3) * scale).rounded()
		default: return (GalleryCoordinator.tileWidth(cv, 9) * scale).rounded()
		}
	}

	/// The request for a tile's picture. One per row uses the 1600 px display version; the others the
	/// 480 px thumbnail. ImageIO decodes straight at the size (a thumbnail), not the whole file first.
	static func request(_ m: Media, columns: Int, size px: CGFloat) -> ImageRequest? {
		let url = columns == 1 ? m.fullURL : m.gridURL
		guard let u = URL(string: url), !url.isEmpty else { return nil }
		let h = columns == 1 ? (px / max(m.aspect ?? 1, 0.2)).rounded() : px
		var r = ImageRequest(url: u)
		r.thumbnail = ImageRequest.ThumbnailOptions(size: CGSize(width: px, height: h), unit: .pixels, contentMode: .aspectFill)
		r.imageID = mediaKey(url)
		return r
	}

	/// One photo per row: the cell is as wide as the grid (whatever the layout says mid-pinch).
	private var oneUp: Bool { bounds.width >= (superview?.bounds.width ?? .greatestFiniteMagnitude) * 0.6 }

	func show(_ m: Media, columns: Int, size: CGFloat, palette: Palette, selected: Bool? = nil) {
		check.isHidden = selected == nil
		check.image = UIImage(systemName: selected == true ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold))?
			.withTintColor(selected == true ? UIColor(Ink.butter) : .white, renderingMode: .alwaysOriginal)
		image.alpha = selected == true ? 0.7 : 1
		task?.cancel()
		image.image = PlaceholderCache.image(m.placeholder).map { UIImage(cgImage: $0) }
		let pending = m.isPending
		dim.isHidden = !pending
		if pending { spinner.startAnimating() } else { spinner.stopAnimating() }
		spinner.isHidden = !pending || columns >= 9

		if m.isVideo, let d = m.durationS, columns <= 3 {
			duration.text = String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)
			duration.isHidden = false
		} else {
			duration.isHidden = true
		}
		let reactions = Self.counts(m, size: 11)
		pill.attributedText = reactions
		pill.isHidden = columns != 3 || reactions == nil
		info.isHidden = columns != 1
		counts.isHidden = columns != 1
		if columns == 1 {
			info.textColor = UIColor(palette.text)
			info.text = "\(m.uploader.name.isEmpty ? "Alguém" : m.uploader.name) · \(Labels.moment(m.moment))"
			counts.attributedText = Self.counts(m, size: 13, always: true, color: UIColor(palette.text).withAlphaComponent(0.85))
		}
		accessibilityTraits = selected == true ? [.button, .selected] : .button
		let who = m.uploader.name.isEmpty ? "alguém" : m.uploader.name
		let likes = m.likeCount == 1 ? "1 curtida" : "\(m.likeCount) curtidas"
		let comments = m.commentCount == 1 ? "1 comentário" : "\(m.commentCount) comentários"
		accessibilityLabel = (m.isVideo ? "Vídeo de " : "Foto de ") + who + ", " + Labels.moment(m.moment) + ", " + likes + ", " + comments
		accessibilityHint = selected == nil ? nil : (selected == true ? "Toque duas vezes para desmarcar" : "Toque duas vezes para selecionar")
		// The pill and the duration change width: lay them out again (a reused cell kept the old width
		// and showed "…").
		setNeedsLayout()

		guard let req = Self.request(m, columns: columns, size: size) else { return }
		if let hit = ImagePipeline.shared.cache[req] {
			image.image = hit.image
			return
		}
		task = Task { [weak self] in
			guard let img = try? await ImagePipeline.shared.image(for: req), !Task.isCancelled, let self else { return }
			UIView.transition(with: self.image, duration: 0.15, options: .transitionCrossDissolve) { self.image.image = img }
		}
	}

	/// "♥ 3  💬 2" with SF Symbols; nil when there's nothing to show (unless `always`).
	private static func counts(_ m: Media, size: CGFloat, always: Bool = false, color: UIColor = .white) -> NSAttributedString? {
		guard always || m.likeCount > 0 || m.commentCount > 0 else { return nil }
		let out = NSMutableAttributedString()
		let cfg = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
		func add(_ symbol: String, _ n: Int, _ tint: UIColor) {
			if out.length > 0 { out.append(NSAttributedString(string: "   ")) }
			if let img = UIImage(systemName: symbol, withConfiguration: cfg)?.withTintColor(tint, renderingMode: .alwaysOriginal) {
				out.append(NSAttributedString(attachment: NSTextAttachment(image: img)))
			}
			out.append(NSAttributedString(string: " \(n)", attributes: [.foregroundColor: color, .font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)]))
		}
		let pink = UIColor(red: 1, green: 0.54, blue: 0.6, alpha: 1)
		if always || m.likeCount > 0 { add(m.liked || !always ? "heart.fill" : "heart", m.likeCount, m.liked || !always ? pink : color) }
		if always || m.commentCount > 0 { add("bubble.left.fill", m.commentCount, color) }
		return out
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		let b = contentView.bounds
		// From the cell's own size, not the level it was set up for: a pinch resizes cells without
		// setting them up again (a tile kept the one-per-row strip at three per row).
		if oneUp {
			let strip = Self.infoHeight
			let h = max(b.height - strip, 0)
			image.frame = CGRect(x: 0, y: 0, width: b.width, height: h)
			let line = max(info.font.lineHeight, counts.font.lineHeight).rounded(.up)
			info.frame = CGRect(x: 16, y: h + (strip - line) / 2, width: b.width * 0.62 - 16, height: line)
			counts.frame = CGRect(x: b.width * 0.62, y: h + (strip - line) / 2, width: b.width * 0.38 - 16, height: line)
		} else {
			image.frame = b
			info.isHidden = true
			counts.isHidden = true
		}
		dim.frame = image.frame
		check.frame = CGRect(x: image.frame.maxX - 30, y: image.frame.minY + 6, width: 24, height: 24)
		spinner.center = CGPoint(x: image.frame.midX, y: image.frame.midY)
		duration.sizeToFit()
		duration.frame.origin = CGPoint(x: image.frame.maxX - duration.frame.width - 6, y: image.frame.maxY - duration.frame.height - 5)
		pill.sizeToFit()
		let pillH = max(pill.frame.height + 6, 20)
		pill.frame = CGRect(x: 5, y: image.frame.maxY - pillH - 5, width: min(pill.frame.width + 12, b.width - 10), height: pillH)
		pill.layer.cornerRadius = pillH / 2
	}

	override func prepareForReuse() {
		super.prepareForReuse()
		task?.cancel()
		image.image = nil
	}
}
