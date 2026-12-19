import AlbumsKit
import Network
import Nuke
import SwiftUI
import UIKit

/// The album as one UIKit collection view, the way Apple Photos does it: the SwiftUI header (cover,
/// days, title) is the first item, the photos follow. A pinch crossfades between zoom levels like
/// Photos: a snapshot of the grid follows the fingers and fades out while the grid at the next level,
/// already laid out and loading its pictures, grows in under it, with the photo under the fingers
/// staying there. Only two layers scale (no layout per frame), and a long pinch goes on through the
/// levels. With the header on screen it stands still (a picture of it over both layers) and only the
/// photos zoom under it. Tiles are plain image views fed by Nuke at their own pixel size, prefetched ahead of
/// scrolling; the placeholder shows first, so a fast scroll never shows an empty tile.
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

	func makeUIView(context: Context) -> GridHost {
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
		c.wanted = level
		c.headerKey = headerKey
		c.headerLevel = level
		c.headerView = AnyView(header())
		c.selection = selection
		return GridHost(cv: cv)
	}

	func updateUIView(_ host: GridHost, context: Context) {
		let cv = host.cv
		let c = context.coordinator
		let oldItems = c.items, oldSelection = c.selection
		apply(to: c)
		c.selection = selection
		c.dragGesture?.isEnabled = selection != nil
		c.wanted = level
		if c.headerKey != headerKey {
			c.headerKey = headerKey
			c.headerLevel = level
			c.headerView = AnyView(header())
			// Not reconfigureItems: the photos may have changed in the same update, before the grid
			// reloads them (UIKit would find the wrong count and abort).
			if let cell = cv.cellForItem(at: IndexPath(item: 0, section: 0)) as? HeaderCell { cell.show(c.headerView, onHeight: c.measured) }
			c.headerChanged()
		} else if c.headerLevel != level {
			// Only the size menu's tick: hosted again, not measured (the header is as tall as it was).
			c.headerLevel = level
			c.headerView = AnyView(header())
			if let cell = cv.cellForItem(at: IndexPath(item: 0, section: 0)) as? HeaderCell { cell.show(c.headerView, onHeight: c.measured) }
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
		// The level changed from the menu (a pinch has already moved the layout; one picked while a change
		// is under way is applied when it's over).
		if c.idle, GalleryCoordinator.columns(of: cv.collectionViewLayout) != level.rawValue {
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

	/// Where a level change scrolls to: the photo kept in place (`anchor`) with its center `at` points
	/// from the top of the screen, as far as the content allows. The header's last row (the title and the
	/// size menu) never lands under the status bar (`clear` tall): it shows whole below it, or not at all.
	static func landing(_ layout: UICollectionViewLayout, anchor: IndexPath, at: CGFloat, height: CGFloat, clear: CGFloat) -> CGFloat? {
		guard let a = layout.layoutAttributesForItem(at: anchor) else { return nil }
		let maxY = max(layout.collectionViewContentSize.height - height, 0)
		let y = min(max(a.center.y - at, 0), maxY)
		guard let header = layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame else { return y }
		let bottomOnScreen = header.maxY - y
		guard bottomOnScreen > 0 && bottomOnScreen < clear else { return y }
		let below = max(header.maxY - clear, 0), gone = min(header.maxY, maxY)
		return abs(below - y) < abs(gone - y) ? below : gone
	}

	/// Scrolled as it was, as far as the content allows.
	static func kept(_ y: CGFloat, height: CGFloat) -> (UICollectionViewLayout) -> CGFloat? {
		{ min(y, max($0.collectionViewContentSize.height - height, 0)) }
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	/// While the grid switches to this layout: where it's scrolled to. UIKit asks before it places the
	/// tiles, so they're set up once, already where they land.
	var landing: ((UICollectionViewLayout) -> CGFloat?)?

	override func targetContentOffset(forProposedContentOffset proposed: CGPoint) -> CGPoint {
		guard let y = landing?(self) else { return super.targetContentOffset(forProposedContentOffset: proposed) }
		return CGPoint(x: 0, y: y)
	}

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

/// Holds the grid and, during a pinch, the snapshot of the level being left above it.
final class GridHost: UIView {
	let cv: GridView

	init(cv: GridView) {
		self.cv = cv
		super.init(frame: .zero)
		clipsToBounds = true
		addSubview(cv)
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	override func layoutSubviews() {
		super.layoutSubviews()
		// Through bounds and center, which stay right while the grid is scaled for a pinch (a frame
		// doesn't). The bounds' origin is the scroll position: kept.
		cv.bounds = CGRect(origin: cv.bounds.origin, size: bounds.size)
		cv.center = CGPoint(x: bounds.midX, y: bounds.midY)
	}
}

/// The grid's collection view. When its width changes, even while it's off screen behind a photo seen
/// sideways, the tiles and the header are sized again for the new width before it lays out.
final class GridView: UICollectionView {
	private var laidOutWidth: CGFloat = 0

	override func layoutSubviews() {
		if bounds.width != laidOutWidth, bounds.width > 0 {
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
	/// The level the header's size menu was hosted with.
	var headerLevel = GalleryLevel.three
	/// The level the binding holds: the menu writes it, a pinch only once it lands.
	var wanted = GalleryLevel.three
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
	/// Close levels keep their tiles decoded in memory (a scroll back shows them at once); the dense
	/// ones only on disk (hundreds of tiles).
	private let nearPrefetcher = ImagePrefetcher(destination: .memoryCache)
	private let farPrefetcher = ImagePrefetcher(destination: .diskCache)
	/// The full-width versions of what's on screen at 3 and 5 per row, fetched to disk ahead on a cheap
	/// network, behind everything else: zooming in to one per row then decodes from disk instead of
	/// waiting for the network. (The prefetcher gives its requests its own priority.)
	private let warmer: ImagePrefetcher = {
		let p = ImagePrefetcher(destination: .diskCache)
		p.priority = .veryLow
		return p
	}()
	/// What `warmer` is fetching, by media key.
	private var warming: [String: ImageRequest] = [:]
	/// Wi-Fi or wired, not in Low Data Mode: only then are photos fetched ahead. The requests themselves
	/// aren't restricted: a tile asking for the same photo joins its download, and must work anywhere.
	private let network = NWPathMonitor()
	private var cheap = false
	private var dragStart: Int?
	private var dragOn = true
	private var dragBase: Set<String> = []
	/// A level change in progress: the grid is already at `to`, the snapshot shows `from`.
	private struct Step {
		let from: GalleryLevel, to: GalleryLevel
		let snapshot: UIView
		/// Where both layers scale around (in the host), so the anchor is in the same place on both.
		let pivot: CGPoint
		/// A tile at `to` over a tile at `from`: above 1 zooming in.
		let ratio: CGFloat
		/// How much the layers scale over the step: the ratio for a pinch (the photos follow the
		/// fingers), less from the menu, none from the menu over the header or with Reduce Motion (only
		/// the fade).
		let zoom: CGFloat
		/// The gesture's scale when the step began (a long pinch chains steps).
		let base: CGFloat
		/// Where the snapshot was scrolled.
		let oldOffset: CGPoint
		/// The photo kept in place, and its center on the snapshot (in the host): a long pinch carries it
		/// from step to step, and a pinch turning back keeps it.
		let anchor: IndexPath?
		let anchorAt: CGPoint?
	}
	private var step: Step?
	/// The header, standing still over a level change: a picture of it as it was, on the page's color,
	/// above both layers. Only the photos zoom; the cover, the tags, the days and the title don't move.
	private var headerCover: UIView?
	/// A step finishing or going back on its own (after the fingers lift): a new pinch waits.
	private var settling = false
	/// No level change going on: the menu and the header may change the layout.
	var idle: Bool { step == nil && !settling }
	/// The binding's level when the change began: if it's different when the change lands, the menu
	/// picked one meanwhile.
	private var asked: GalleryLevel?
	/// Tiles set up while the grid switches level (the rest on screen still show the old one).
	private var configured: Set<IndexPath>?
	/// The level the grid is switching to while UIKit places its tiles: until the switch returns, the
	/// collection view's layout is still the old one.
	private var placing: GalleryLevel?
	/// The header's height changed during a level change: the layout catches up when it lands.
	private var needsRelayout = false
	/// What the header shows changed during a level change: it's measured when the change lands.
	private var remeasure = false

	override init() {
		super.init()
		network.pathUpdateHandler = { [weak self] path in
			let cheap = path.status == .satisfied && !path.isExpensive && !path.isConstrained
			Task { @MainActor in self?.networkChanged(cheap: cheap) }
		}
		network.start(queue: DispatchQueue(label: "albums.grid.network", qos: .utility))
	}

	deinit { network.cancel() }

	private func networkChanged(cheap: Bool) {
		let was = self.cheap
		self.cheap = cheap
		// Back on Wi-Fi: what's on screen now.
		if cheap, !was { warm() }
		guard !cheap, !warming.isEmpty else { return }
		// On cellular now: what was being fetched ahead stops (a tile's own download goes on).
		warmer.stopPrefetching()
		warming = [:]
	}
	/// The width the header and tiles were sized for.
	private var sizedWidth: CGFloat = 0

	/// Did this item's picked state change since `old`?
	func selectionChanged(_ id: String, from old: Set<String>?) -> Bool {
		(old?.contains(id) ?? false) != (selection?.contains(id) ?? false) || (old == nil) != (selection == nil)
	}

	/// The columns a layout shows.
	static func columns(of layout: UICollectionViewLayout) -> Int { (layout as? GridLayout)?.columns ?? 3 }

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
			// During a level change its picture stands in for it (`headerCover`).
			cell.alpha = headerCover == nil ? 1 : 0
			return cell
		}
		let cell = cv.dequeueReusableCell(withReuseIdentifier: "p", for: path) as! PhotoCell
		configured?.insert(path)
		let columns = placing?.rawValue ?? Self.columns(of: cv.collectionViewLayout)
		let m = items[path.item]
		// One per row: the same photo's tile from 3 per row (decoded in memory after a pinch) stands in
		// for a square photo until the full-width version is ready; sharper than the placeholder.
		let stand = columns == 1 ? PhotoCell.request(m, columns: 3, size: PhotoCell.pixels(columns: 3, in: cv)) : nil
		cell.show(m, columns: columns, size: PhotoCell.pixels(columns: columns, in: cv), palette: palette,
			selected: selection.map { $0.contains(m.id) }, standIn: stand)
		return cell
	}

	func collectionView(_ cv: UICollectionView, prefetchItemsAt paths: [IndexPath]) {
		let cols = placing?.rawValue ?? level.rawValue
		let reqs = paths.filter { $0.section == 1 && $0.item < items.count }
			.compactMap { PhotoCell.request(items[$0.item], columns: cols, size: PhotoCell.pixels(columns: cols, in: cv)) }
		(cols <= 5 ? nearPrefetcher : farPrefetcher).startPrefetching(with: reqs)
	}

	func collectionView(_ cv: UICollectionView, cancelPrefetchingForItemsAt paths: [IndexPath]) {
		let cols = placing?.rawValue ?? level.rawValue
		let reqs = paths.filter { $0.section == 1 && $0.item < items.count }
			.compactMap { PhotoCell.request(items[$0.item], columns: cols, size: PhotoCell.pixels(columns: cols, in: cv)) }
		(cols <= 5 ? nearPrefetcher : farPrefetcher).stopPrefetching(with: reqs)
	}

	// MARK: Layout

	/// What the header shows changed: it's measured again, now or (under a level change, where everything
	/// would shift) once the change lands.
	func headerChanged() {
		guard idle else { remeasure = true; return }
		headerHeight = nil
		collectionView?.collectionViewLayout.invalidateLayout()
	}

	/// The header's real height, reported once it's drawn: fixes the first guess.
	func measured(_ height: CGFloat) {
		let h = height.rounded(.up)
		guard abs((headerHeight ?? 0) - h) > 0.5, collectionView != nil else { return }
		headerHeight = h
		guard idle else { needsRelayout = true; return }
		DispatchQueue.main.async { [weak self] in
			guard let self, let cv = self.collectionView else { return }
			// Not under a level change that began meanwhile (everything would shift): when it lands.
			if self.idle { cv.collectionViewLayout.invalidateLayout() } else { self.needsRelayout = true }
		}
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

	func scrollViewDidEndDragging(_ sv: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { warm() } }
	func scrollViewDidEndDecelerating(_ sv: UIScrollView) { warm() }

	/// Where the scrolling (or a level change) stops at 3 or 5 per row: the full-width versions of the
	/// photos on screen go to disk, on a cheap network only, behind everything else. What's no longer on
	/// screen stops; at 7 and 9 per row everything stops (at one per row it goes on: those are the
	/// photos around).
	private func warm() {
		guard let cv = collectionView, idle, level != .one else { return }
		var next: [String: ImageRequest] = [:]
		if cheap, level == .three || level == .five {
			// The ones nearest the middle first (up to 40: a tall phone shows more at 5 per row).
			let mid = cv.contentOffset.y + cv.bounds.height / 2
			let centers = cv.indexPathsForVisibleItems.filter { $0.section == 1 && $0.item < items.count }
				.map { ($0, cv.layoutAttributesForItem(at: $0).map { abs($0.center.y - mid) } ?? .greatestFiniteMagnitude) }
			for (path, _) in centers.sorted(by: { $0.1 < $1.1 }) where next.count < 40 {
				let m = items[path.item]
				guard !m.isPending, !m.fullURL.isEmpty, let u = URL(string: m.fullURL) else { continue }
				var r = ImageRequest(url: u)
				let key = mediaKey(m.fullURL)
				r.imageID = key
				next[key] = r
			}
		}
		let gone = warming.filter { next[$0.key] == nil }.map(\.value)
		if !gone.isEmpty { warmer.stopPrefetching(with: gone) }
		let new = next.filter { warming[$0.key] == nil }.map(\.value)
		if !new.isEmpty { warmer.startPrefetching(with: new) }
		warming = next
	}

	@objc func refresh(_ control: UIRefreshControl) {
		Task { @MainActor in
			await onRefresh()
			control.endRefreshing()
		}
	}

	/// How a level change moves the layers.
	private enum Motion {
		/// With the fingers: the photo under them stays there.
		case fingers
		/// From the menu: around the middle of the screen, with less zoom (nothing to follow), none with
		/// Reduce Motion.
		case menu
		/// From the menu with the header on screen: nothing moves (the header stays where it is, the
		/// photos under it fade to the new level).
		case still
	}

	/// Changes the level from the menu: the same crossfade as a pinch.
	func move(to target: GalleryLevel, animated: Bool) {
		guard let cv = collectionView, let host = cv.superview, idle, target != level else { return }
		let header = cv.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame
		let headerShown = header.map { $0.maxY > cv.contentOffset.y + cv.safeAreaInsets.top + 56 } ?? false
		begin(to: target, at: CGPoint(x: host.bounds.midX, y: host.bounds.midY), base: 1, motion: headerShown ? .still : .menu)
		guard let s = step else { return }
		if animated { finish(s, complete: true) } else { land(s, complete: true) }
	}

	/// The photo nearest the middle of the screen.
	private func middle(_ cv: UICollectionView) -> IndexPath? {
		let mid = CGPoint(x: cv.bounds.midX, y: cv.contentOffset.y + cv.bounds.height / 2)
		return cv.indexPathsForVisibleItems.filter { $0.section == 1 }.min { distance(cv, $0, mid) < distance(cv, $1, mid) }
	}

	private func distance(_ cv: UICollectionView, _ p: IndexPath, _ to: CGPoint) -> CGFloat {
		guard let c = cv.layoutAttributesForItem(at: p)?.center else { return .greatestFiniteMagnitude }
		return hypot(c.x - to.x, c.y - to.y)
	}

	// MARK: Pinch: a crossfade between levels, like Photos

	/// The next level in a direction (closer: fewer per row), if any.
	private func neighbor(of l: GalleryLevel, closer: Bool) -> GalleryLevel? {
		let n = closer ? l.closer : l.farther
		return n == l ? nil : n
	}

	@objc func pinch(_ g: UIPinchGestureRecognizer) {
		guard let cv = collectionView, let host = cv.superview else { return }
		switch g.state {
		case .changed:
			// While a step settles the pinch waits, and takes over from scale 1 (no jump).
			guard !settling else { g.scale = 1; return }
			let point = g.location(in: host)
			if step == nil {
				// No photos (an empty day): nothing to zoom but the header.
				guard !items.isEmpty, g.scale != 1, let next = neighbor(of: level, closer: g.scale > 1) else { return }
				begin(to: next, at: point, base: 1)
			}
			guard var s = step else { return }
			var t = progress(g.scale, s)
			// Past the next level in one gesture: it stays and the one after begins, around the same photo.
			// One level per touch event: a snapshot of a grid switched in this same event would be blank.
			if t >= 1, let next = neighbor(of: s.to, closer: s.ratio > 1) {
				let base = s.base * s.ratio
				pass(s)
				begin(to: next, at: point, base: base, anchor: s.anchor)
				guard let n = step else { return }
				s = n
				t = progress(g.scale, s)
			}
			// Back past where it began (a little, so it doesn't flip back and forth): the snapshot of the
			// level being left stays, and the grid under it goes to the other side.
			let back = s.ratio > 1 ? g.scale / s.base < 0.97 : g.scale / s.base > 1.03
			if back, let other = neighbor(of: s.from, closer: s.ratio < 1) {
				step = nil
				regrid(from: s.from, to: other, under: s.snapshot, offset: s.oldOffset, anchor: s.anchor, at: s.anchorAt, point: point, base: s.base, motion: .fingers)
				guard let n = step else { return }
				s = n
				t = progress(g.scale, s)
			}
			apply(s, t: min(max(t, 0), 1))
		case .ended, .cancelled, .failed:
			guard let s = step, !settling else { return }
			let t = progress(g.scale, s)
			// A flick finishes a short pinch, or takes it back. Relative speed (the same both ways: zooming
			// out the scale is small), and not a step barely begun (a fast pinch just past a level would
			// land on the one after).
			let v = g.velocity / max(g.scale, 0.01)
			let ahead = t > 0.1 && (s.ratio > 1 ? v > 1 : v < -1)
			let back = s.ratio > 1 ? v < -1 : v > 1
			finish(s, complete: !back && (t > 0.3 || ahead))
		default: break
		}
	}

	/// How far a step has gone, 0 to 1, from the gesture's scale (log: the same feel both ways).
	private func progress(_ scale: CGFloat, _ s: Step) -> CGFloat { log(max(scale, 0.01) / s.base) / log(s.ratio) }

	/// Starts a level change: a snapshot of the grid as it is goes on top, and the grid underneath moves
	/// to `to`. The photo kept in place is the one under `point`, or the one a long pinch carries.
	private func begin(to: GalleryLevel, at point: CGPoint, base: CGFloat, anchor carried: IndexPath? = nil, motion: Motion = .fingers) {
		guard let cv = collectionView, let host = cv.superview, step == nil else { return }
		if asked == nil { asked = wanted }
		cv.transform = .identity
		let carried = carried.flatMap { $0.item < min(items.count, cv.numberOfItems(inSection: 1)) ? $0 : nil }
		var anchor = motion == .still ? nil : carried ?? cv.indexPathForItem(at: host.convert(point, to: cv)).flatMap { $0.section == 1 ? $0 : nil } ?? middle(cv)
		guard let snapshot = cv.snapshotView(afterScreenUpdates: false) else {
			// Only off screen: the grid stays at the level it's at (a long pinch may have passed some).
			uncoverHeader()
			cv.isScrollEnabled = true
			asked = nil
			if level != wanted { setLevel(level) }
			return
		}
		snapshot.frame = host.convert(cv.bounds, from: cv)
		host.addSubview(snapshot)
		coverHeader(cv, in: host)
		if let cover = headerCover {
			// The snapshot shows only the photos: the header on it would grow and slide with them.
			let below = CALayer()
			below.backgroundColor = UIColor.black.cgColor
			below.frame = CGRect(x: 0, y: cover.frame.maxY, width: snapshot.bounds.width, height: max(snapshot.bounds.height - cover.frame.maxY, 0))
			snapshot.layer.mask = below
			host.bringSubviewToFront(cover)
		}
		// With the header on screen the grid stays scrolled as it was, so its first row is the same
		// photos at both levels, in the same place: the zoom grows out of that row, right under the
		// header. (The photo under the fingers is rows away at the other level: around it, the layers
		// would fly apart.)
		if headerCover != nil, motion != .still, !items.isEmpty { anchor = IndexPath(item: 0, section: 1) }
		let at = anchor.flatMap { cv.layoutAttributesForItem(at: $0) }.map { cv.convert($0.center, to: host) }
		cv.isScrollEnabled = false
		regrid(from: level, to: to, under: snapshot, offset: cv.contentOffset, anchor: anchor, at: at, point: point, base: base, motion: motion)
	}

	/// Puts the grid under the snapshot (which shows `from`, scrolled to `offset`) at `to`, scrolled so the
	/// anchor lands where the zoom carries it. Its tiles are set up for `to` now, so their pictures load
	/// while the fingers are still moving.
	private func regrid(from: GalleryLevel, to: GalleryLevel, under snapshot: UIView, offset: CGPoint, anchor: IndexPath?, at old: CGPoint?, point: CGPoint, base: CGFloat, motion: Motion) {
		guard let cv = collectionView, let host = cv.superview else { return }
		cv.transform = .identity
		// A photo carried from before photos arrived or went may no longer be there.
		let anchor = anchor.flatMap { $0.section == 1 && $0.item < min(items.count, cv.numberOfItems(inSection: 1)) ? $0 : nil }
		let old = anchor == nil ? nil : old
		let width = cv.bounds.width
		let fromW = from == .one ? width : Self.tileWidth(cv, from.rawValue)
		let toW = to == .one ? width : Self.tileWidth(cv, to.rawValue)
		let ratio = toW / max(fromW, 1)
		let zoom: CGFloat = switch motion {
		case .fingers: ratio
		case .menu: UIAccessibility.isReduceMotionEnabled ? 1 : pow(ratio, 0.25)
		case .still: 1
		}
		let layout = GridLayout(columns: to.rawValue)
		// With the header on screen the grid stays scrolled as it was: the header doesn't move, and the
		// photos zoom under it.
		if motion == .still || headerCover != nil {
			layout.landing = GridLayout.kept(offset.y, height: cv.bounds.height)
		} else if let anchor, let old {
			// Where the photo lands: as far from the fingers as it was, times the zoom (the layers' zoom:
			// less from the menu), and on screen (a long pinch could carry it ever further).
			let height = cv.bounds.height, clear = cv.safeAreaInsets.top + 56
			let at = min(max(point.y + zoom * (old.y - point.y), 0), height)
			layout.landing = { GridLayout.landing($0, anchor: anchor, at: at, height: height, clear: clear) }
		}
		configured = []
		placing = to
		cv.setCollectionViewLayout(layout, animated: false)
		if let y = layout.landing?(layout), abs(cv.contentOffset.y - y) > 0.5 { cv.contentOffset = CGPoint(x: 0, y: y) }
		layout.landing = nil
		cv.layoutIfNeeded()
		let fresh = configured ?? []
		configured = nil
		placing = nil
		var pivot = point
		if let anchor, let old, let attrs = cv.layoutAttributesForItem(at: anchor) {
			let new = cv.convert(attrs.center, to: host)
			// The point both layers scale around: the photo is in the same place on both all the way.
			if abs(zoom - 1) > 0.001 {
				pivot = CGPoint(x: (old.x - new.x / zoom) / (1 - 1 / zoom), y: (old.y - new.y / zoom) / (1 - 1 / zoom))
			}
			// The photo under the fingers first.
			if anchor.item < items.count, var r = PhotoCell.request(items[anchor.item], columns: to.rawValue, size: PhotoCell.pixels(columns: to.rawValue, in: cv)) {
				r.priority = .veryHigh
				Task { _ = try? await ImagePipeline.shared.image(for: r) }
			}
		}
		// Tiles still on screen from the level before (the ones placed just now are already set up).
		cv.reconfigureItems(at: cv.indexPathsForVisibleItems.filter { $0.section == 1 && !fresh.contains($0) })
		if headerCover != nil { cv.cellForItem(at: IndexPath(item: 0, section: 0))?.alpha = 0 }
		let s = Step(from: from, to: to, snapshot: snapshot, pivot: pivot, ratio: ratio, zoom: zoom, base: base, oldOffset: offset, anchor: anchor, anchorAt: old)
		step = s
		apply(s, t: 0)
	}

	/// The two layers at `t` (0: as it was, 1: the new level): the snapshot grows (or shrinks) with the
	/// fingers and fades; the grid underneath goes from the old tiles' size to its own.
	private func apply(_ s: Step, t: CGFloat) {
		guard let cv = collectionView, let host = cv.superview else { return }
		let scale = pow(s.zoom, t)
		s.snapshot.transform = Self.scaling(scale, around: s.pivot, in: host)
		cv.transform = Self.scaling(scale / s.zoom, around: s.pivot, in: host)
		// Quicker than linear in the middle, like Photos: mostly one level or the other.
		let fade = t * t * (3 - 2 * t)
		s.snapshot.alpha = 1 - fade
	}

	/// Puts a picture of the header, where it is, above the layers of a level change, and hides the
	/// real one under it. Nothing when the header isn't on screen.
	private func coverHeader(_ cv: UICollectionView, in host: UIView) {
		guard headerCover == nil, let frame = cv.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame else { return }
		let visible = frame.intersection(cv.bounds)
		guard !visible.isNull, visible.height > 1,
			let picture = cv.resizableSnapshotView(from: visible, afterScreenUpdates: false, withCapInsets: .zero) else { return }
		let cover = UIView(frame: host.convert(visible, from: cv))
		// The page's color under it: photos zooming behind don't show through its gaps.
		cover.backgroundColor = UIColor(palette.bg)
		cover.clipsToBounds = true
		cover.isUserInteractionEnabled = false
		picture.frame = cover.bounds
		cover.addSubview(picture)
		host.addSubview(cover)
		headerCover = cover
		cv.cellForItem(at: IndexPath(item: 0, section: 0))?.alpha = 0
	}

	private func uncoverHeader() {
		guard let cover = headerCover else { return }
		headerCover = nil
		collectionView?.cellForItem(at: IndexPath(item: 0, section: 0))?.alpha = 1
		cover.removeFromSuperview()
	}

	/// A scale around a point of the host, for a view centered in it.
	private static func scaling(_ k: CGFloat, around p: CGPoint, in host: UIView) -> CGAffineTransform {
		let dx = p.x - host.bounds.midX, dy = p.y - host.bounds.midY
		return CGAffineTransform(translationX: dx, y: dy).scaledBy(x: k, y: k).translatedBy(x: -dx, y: -dy)
	}

	/// The fingers lifted (or the menu asked): the rest of the way, or back, on a spring.
	private func finish(_ s: Step, complete: Bool) {
		settling = true
		UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
			self.apply(s, t: complete ? 1 : 0)
		} completion: { _ in
			self.settling = false
			self.land(s, complete: complete)
		}
	}

	/// A long pinch went past a level: it stays for now, and its snapshot goes (the next step takes one).
	private func pass(_ s: Step) {
		s.snapshot.removeFromSuperview()
		collectionView?.transform = .identity
		step = nil
	}

	/// The change is over: the new level stays, or the old one comes back where it was scrolled (under
	/// the snapshot, so nothing jumps); then the snapshot goes. Only now does the binding learn the level
	/// (once: the header isn't hosted again mid-pinch), unless the menu picked another one meanwhile:
	/// then the grid goes there.
	private func land(_ s: Step, complete: Bool) {
		guard let cv = collectionView else { return }
		cv.transform = .identity
		if !complete {
			let layout = GridLayout(columns: s.from.rawValue)
			layout.landing = GridLayout.kept(s.oldOffset.y, height: cv.bounds.height)
			configured = []
			placing = s.from
			cv.setCollectionViewLayout(layout, animated: false)
			if let y = layout.landing?(layout), abs(cv.contentOffset.y - y) > 0.5 { cv.contentOffset = CGPoint(x: 0, y: y) }
			layout.landing = nil
			cv.layoutIfNeeded()
			let fresh = configured ?? []
			configured = nil
			placing = nil
			cv.reconfigureItems(at: cv.indexPathsForVisibleItems.filter { $0.section == 1 && !fresh.contains($0) })
		}
		s.snapshot.removeFromSuperview()
		uncoverHeader()
		cv.isScrollEnabled = true
		step = nil
		let landed = complete ? s.to : s.from
		let menuPicked = asked.map { $0 != wanted } ?? false
		asked = nil
		if remeasure {
			remeasure = false
			headerHeight = nil
			needsRelayout = true
		}
		if needsRelayout {
			needsRelayout = false
			cv.collectionViewLayout.invalidateLayout()
		}
		if menuPicked, wanted != landed {
			move(to: wanted, animated: true)
			return
		}
		if landed != wanted {
			// The binding learns it on the next update: a pinch beginning before that starts from here.
			wanted = landed
			setLevel(landed)
		}
		warm()
	}

	// MARK: Drag to select

	func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
		guard g === dragGesture else { return true }
		guard selection != nil, let pan = g as? UIPanGestureRecognizer, let cv = collectionView, idle else { return false }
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

	func show(_ m: Media, columns: Int, size: CGFloat, palette: Palette, selected: Bool? = nil, standIn: ImageRequest? = nil) {
		check.isHidden = selected == nil
		check.image = UIImage(systemName: selected == true ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold))?
			.withTintColor(selected == true ? UIColor(Ink.butter) : .white, renderingMode: .alwaysOriginal)
		image.alpha = selected == true ? 0.7 : 1
		task?.cancel()
		// Round corners where the kind has them (a trip's photos are stickers on the page): less in a
		// denser grid, none past 5 per row or at full width.
		image.layer.cornerRadius = columns == 1 || columns > 5 ? 0 : palette.tileRadius * (columns <= 3 ? 1 : 0.6)
		image.layer.cornerCurve = .continuous
		dim.layer.cornerRadius = image.layer.cornerRadius
		dim.layer.cornerCurve = .continuous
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
			info.text = "\(m.uploader.name.isEmpty ? "Alguém" : m.uploader.name) · \(m.when)"
			counts.attributedText = Self.counts(m, size: 13, always: true, color: UIColor(palette.text).withAlphaComponent(0.85))
		}
		accessibilityTraits = selected == true ? [.button, .selected] : .button
		let who = m.uploader.name.isEmpty ? "alguém" : m.uploader.name
		let likes = m.likeCount == 1 ? "1 curtida" : "\(m.likeCount) curtidas"
		let comments = m.commentCount == 1 ? "1 comentário" : "\(m.commentCount) comentários"
		accessibilityLabel = (m.isVideo ? "Vídeo de " : "Foto de ") + who + ", " + m.when + ", " + likes + ", " + comments
		accessibilityHint = selected == nil ? nil : (selected == true ? "Toque duas vezes para desmarcar" : "Toque duas vezes para selecionar")
		// The pill and the duration change width: lay them out again (a reused cell kept the old width
		// and showed "…").
		setNeedsLayout()

		guard let req = Self.request(m, columns: columns, size: size) else { return }
		if let hit = ImagePipeline.shared.cache[req] {
			image.image = hit.image
			return
		}
		// A near-square photo's smaller tile, already decoded, while the full width loads (a square crop
		// of a wide photo would jump when the real one arrives: those keep the placeholder).
		if let standIn, let a = m.aspect, (0.85...1.18).contains(a), let hit = ImagePipeline.shared.cache[standIn] { image.image = hit.image }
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
