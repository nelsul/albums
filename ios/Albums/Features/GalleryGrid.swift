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
	/// Changes when the header's size may change (so it's measured again).
	let headerKey: AnyHashable
	@ViewBuilder let header: () -> Header
	/// The tapped item and its tile's frame on screen (for the zoom into the photo).
	let open: (Media, CGRect) -> Void
	let refresh: () async -> Void
	/// The scroll position, for the cover's parallax.
	let scroll: ScrollState
	/// Ids picked while selecting; nil when not selecting.
	var selection: Set<String>? = nil
	var toggle: (Media) -> Void = { _ in }

	func makeCoordinator() -> GalleryCoordinator { GalleryCoordinator() }

	func makeUIView(context: Context) -> UICollectionView {
		let cv = UICollectionView(frame: .zero, collectionViewLayout: GridLayout(columns: level.rawValue))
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
		let refresh = UIRefreshControl()
		refresh.tintColor = .white
		refresh.addTarget(c, action: #selector(GalleryCoordinator.refresh(_:)), for: .valueChanged)
		cv.refreshControl = refresh
		c.collectionView = cv
		apply(to: c)
		c.selection = selection
		c.toggle = toggle
		return cv
	}

	func updateUIView(_ cv: UICollectionView, context: Context) {
		let c = context.coordinator
		let oldItems = c.items, oldKey = c.headerKey
		apply(to: c)
		let selectionChanged = c.selection != selection
		c.selection = selection
		c.toggle = toggle
		if selectionChanged, oldItems == items {
			cv.reconfigureItems(at: cv.indexPathsForVisibleItems.filter { $0.section == 1 })
		}
		if oldItems != items {
			cv.reloadData()
		} else if oldKey != headerKey {
			c.headerHeight = nil
			if let cell = cv.cellForItem(at: IndexPath(item: 0, section: 0)) as? HeaderCell { cell.show(c.headerView, onHeight: c.measured) }
			cv.collectionViewLayout.invalidateLayout()
		} else if let cell = cv.cellForItem(at: IndexPath(item: 0, section: 0)) as? HeaderCell {
			cell.show(c.headerView, onHeight: c.measured)
		}
		// The level changed from the menu (a pinch has already moved the layout).
		if c.transition == nil, (cv.collectionViewLayout as? GridLayout)?.columns != level.rawValue {
			c.move(to: level, animated: true)
		}
	}

	private func apply(to c: GalleryCoordinator) {
		c.items = items
		c.palette = palette
		c.headerKey = headerKey
		c.headerView = AnyView(header())
		c.open = open
		c.onRefresh = refresh
		c.scroll = scroll
		c.setLevel = { level = $0 }
	}
}

/// The scroll offset, observed only by the cover (the album screen doesn't redraw while scrolling).
final class ScrollState: ObservableObject {
	@Published var y: CGFloat = 0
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
}

final class GalleryCoordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UICollectionViewDataSourcePrefetching {
	var items: [Media] = []
	var palette = Palette.of(.other)
	var headerKey: AnyHashable = 0
	var headerView = AnyView(EmptyView())
	var headerHeight: CGFloat?
	var open: (Media, CGRect) -> Void = { _, _ in }
	var selection: Set<String>?
	var toggle: (Media) -> Void = { _ in }
	var onRefresh: () async -> Void = {}
	var setLevel: (GalleryLevel) -> Void = { _ in }
	var scroll: ScrollState?
	weak var collectionView: UICollectionView?
	var transition: UICollectionViewTransitionLayout?
	private var target: GalleryLevel?
	private var anchor: (path: IndexPath, screenY: CGFloat)?
	private let prefetcher = ImagePrefetcher(destination: .diskCache)

	private var level: GalleryLevel {
		GalleryLevel(rawValue: (collectionView?.collectionViewLayout as? GridLayout)?.columns ?? 3) ?? .three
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
		let layout = cv.collectionViewLayout as? GridLayout
		cell.show(items[path.item], columns: layout?.columns ?? 3, width: tileWidth(cv, layout?.columns ?? 3), scale: cv.traitCollection.displayScale, palette: palette,
			selected: selection.map { $0.contains(items[path.item].id) })
		return cell
	}

	func collectionView(_ cv: UICollectionView, prefetchItemsAt paths: [IndexPath]) {
		let cols = level.rawValue
		let reqs = paths.filter { $0.section == 1 && $0.item < items.count }
			.compactMap { PhotoCell.request(items[$0.item], columns: cols, width: tileWidth(cv, cols), scale: cv.traitCollection.displayScale) }
		prefetcher.startPrefetching(with: reqs)
	}

	func collectionView(_ cv: UICollectionView, cancelPrefetchingForItemsAt paths: [IndexPath]) {
		let cols = level.rawValue
		let reqs = paths.filter { $0.section == 1 && $0.item < items.count }
			.compactMap { PhotoCell.request(items[$0.item], columns: cols, width: tileWidth(cv, cols), scale: cv.traitCollection.displayScale) }
		prefetcher.stopPrefetching(with: reqs)
	}

	// MARK: Layout

	/// The header's real height, reported once it's drawn: fixes the first guess.
	func measured(_ height: CGFloat) {
		let h = height.rounded(.up)
		guard abs((headerHeight ?? 0) - h) > 0.5, let cv = collectionView, transition == nil else { return }
		headerHeight = h
		DispatchQueue.main.async { cv.collectionViewLayout.invalidateLayout() }
	}

	private func tileWidth(_ cv: UICollectionView, _ columns: Int) -> CGFloat {
		let gap: CGFloat = columns >= 7 ? 1 : 2
		return ((cv.bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down)
	}

	func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
		let width = cv.bounds.width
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
		let side = tileWidth(cv, columns)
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

	func scrollViewDidScroll(_ sv: UIScrollView) {
		scroll?.y = sv.contentOffset.y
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

	/// Scrolls so the anchored photo is back at the height it was on screen.
	private func land(_ keep: (path: IndexPath, screenY: CGFloat)?) {
		defer { anchor = nil }
		guard let cv = collectionView, let keep, let attrs = cv.layoutAttributesForItem(at: keep.path) else { return }
		let maxY = max(cv.contentSize.height - cv.bounds.height, 0)
		let y = min(max(attrs.center.y - keep.screenY, 0), maxY)
		cv.setContentOffset(CGPoint(x: 0, y: y), animated: false)
		cv.reconfigureItems(at: cv.indexPathsForVisibleItems.filter { $0.section == 1 })
	}

	// MARK: Pinch

	@objc func pinch(_ g: UIPinchGestureRecognizer) {
		guard let cv = collectionView else { return }
		switch g.state {
		case .began:
			let point = g.location(in: cv)
			let path = cv.indexPathForItem(at: point).flatMap { $0.section == 1 ? $0 : nil } ?? middle(cv)?.path
			anchor = path.map { ($0, point.y - cv.contentOffset.y) }
		case .changed:
			if transition == nil {
				let from = level
				let next = g.scale > 1 ? from.closer : from.farther
				guard next != from, g.scale != 1 else { return }
				target = next
				transition = cv.startInteractiveTransition(to: GridLayout(columns: next.rawValue)) { [weak self] _, finished in
					guard let self else { return }
					let keep = self.anchor
					self.transition = nil
					if finished, let t = self.target { self.setLevel(t) }
					self.target = nil
					self.land(keep)
				}
			}
			// Spreading the fingers to twice their distance, or closing them to half, completes a level.
			let progress = g.scale > 1 ? (g.scale - 1) : (1 - g.scale) * 2
			transition?.transitionProgress = min(max(progress, 0), 1)
		case .ended, .cancelled, .failed:
			guard let t = transition else { anchor = nil; return }
			// A quick flick finishes even a short pinch.
			let flick = abs(g.velocity) > 1.5
			if t.transitionProgress > 0.3 || flick { cv.finishInteractiveTransition() } else { cv.cancelInteractiveTransition() }
		default: break
		}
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
	static let infoHeight: CGFloat = 40
	private let image = UIImageView()
	private let dim = UIView()
	private let spinner = UIActivityIndicatorView(style: .medium)
	private let duration = UILabel()
	private let pill = UILabel()
	private let info = UILabel()
	private let counts = UILabel()
	private let check = UIImageView()
	private var task: Task<Void, Never>?
	private var columns = 3
	private var aspect: CGFloat = 1

	override init(frame: CGRect) {
		super.init(frame: frame)
		image.contentMode = .scaleAspectFill
		image.clipsToBounds = true
		image.backgroundColor = UIColor(white: 1, alpha: 0.06)
		dim.backgroundColor = UIColor(white: 0, alpha: 0.35)
		spinner.color = .white
		for l in [duration, pill, info, counts] { l.textColor = .white; l.adjustsFontForContentSizeCategory = false }
		duration.font = .systemFont(ofSize: 11, weight: .bold)
		duration.layer.shadowOpacity = 0.6
		duration.layer.shadowRadius = 2
		duration.layer.shadowOffset = .zero
		pill.font = .systemFont(ofSize: 11, weight: .bold)
		pill.backgroundColor = UIColor(white: 0, alpha: 0.5)
		pill.textAlignment = .center
		pill.clipsToBounds = true
		info.font = UIFont(name: "Inter", size: 14) ?? .systemFont(ofSize: 14, weight: .semibold)
		counts.font = .systemFont(ofSize: 13, weight: .bold)
		counts.textAlignment = .right
		for v in [image, dim, spinner, duration, pill, info, counts, check] { contentView.addSubview(v) }
		isAccessibilityElement = true
		accessibilityTraits = .button
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	/// The request for a tile's picture, decoded at exactly its size in pixels on this screen: sharp at
	/// every level without decoding more than shows. One per row uses the 1600 px display version; the
	/// others the 480 px thumbnail (more than a 3-per-row tile needs on a 3x screen).
	static func request(_ m: Media, columns: Int, width: CGFloat, scale: CGFloat) -> ImageRequest? {
		let url = columns == 1 ? m.fullURL : m.gridURL
		guard let u = URL(string: url), !url.isEmpty else { return nil }
		let px = (columns == 1 ? min(width * scale, 1400) : width * scale).rounded()
		let h = columns == 1 ? (px / max(m.aspect ?? 1, 0.2)).rounded() : px
		var r = ImageRequest(url: u, processors: [.resize(size: CGSize(width: px, height: h), unit: .pixels, contentMode: .aspectFill)])
		r.imageID = mediaKey(url)
		return r
	}

	func show(_ m: Media, columns: Int, width: CGFloat, scale: CGFloat, palette: Palette, selected: Bool? = nil) {
		check.isHidden = selected == nil
		check.image = UIImage(systemName: selected == true ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold))?
			.withTintColor(selected == true ? UIColor(Ink.butter) : .white, renderingMode: .alwaysOriginal)
		check.layer.shadowOpacity = 0.5
		check.layer.shadowRadius = 2
		check.layer.shadowOffset = .zero
		image.alpha = selected == true ? 0.7 : 1
		task?.cancel()
		self.columns = columns
		aspect = CGFloat(m.aspect ?? 1)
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
		accessibilityLabel = (m.isVideo ? "Vídeo de " : "Foto de ") + m.uploader.name + ", \(m.likeCount) curtidas, \(m.commentCount) comentários"

		guard let req = Self.request(m, columns: columns, width: width, scale: scale) else { return }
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
		if columns == 1 {
			let h = max(b.height - Self.infoHeight, 0)
			image.frame = CGRect(x: 0, y: 0, width: b.width, height: h)
			info.frame = CGRect(x: 16, y: h + 10, width: b.width * 0.62 - 16, height: 20)
			counts.frame = CGRect(x: b.width * 0.62, y: h + 10, width: b.width * 0.38 - 16, height: 20)
		} else {
			image.frame = b
		}
		dim.frame = image.frame
		check.frame = CGRect(x: image.frame.maxX - 30, y: image.frame.minY + 6, width: 24, height: 24)
		spinner.center = CGPoint(x: image.frame.midX, y: image.frame.midY)
		duration.sizeToFit()
		duration.frame.origin = CGPoint(x: image.frame.maxX - duration.frame.width - 6, y: image.frame.maxY - duration.frame.height - 5)
		pill.sizeToFit()
		pill.frame = CGRect(x: 5, y: image.frame.maxY - 25, width: pill.frame.width + 12, height: 20)
		pill.layer.cornerRadius = 10
	}

	override func prepareForReuse() {
		super.prepareForReuse()
		task?.cancel()
		image.image = nil
	}
}
