import SwiftUI
import UIKit

/// A full-screen page that zooms with a pinch and, once zoomed, moves under a finger: a photo or a
/// video in the photo screen, like the Photos app. UIKit's own scroll view (the pinch stays under the
/// fingers, the edges bounce) with the SwiftUI page inside. At its normal size it doesn't scroll, so a
/// swipe goes to the pages around it; zoomed, a drag moves the picture, as far as the picture goes.
/// It goes back to its normal size when it leaves the screen.
struct Zoomable<Content: View>: UIViewRepresentable {
	/// The page on screen. Off it, the zoom goes back to 1.
	var active = true
	/// The picture's width over its height, when known: a zoomed page stops at the picture's edges,
	/// not at the black around it.
	var aspect: Double?
	/// Told when the page starts or stops being zoomed.
	var onZoom: (Bool) -> Void = { _ in }
	/// The page, and whether it's zoomed now (to draw it sharper).
	@ViewBuilder var content: (Bool) -> Content

	func makeCoordinator() -> Coordinator { Coordinator(self) }

	func makeUIView(context: Context) -> ZoomView {
		let c = context.coordinator
		let scroll = ZoomView(page: c.host.view)
		scroll.delegate = c
		return scroll
	}

	func updateUIView(_ scroll: ZoomView, context: Context) {
		let c = context.coordinator
		c.parent = self
		c.environment = context.environment
		c.draw()
		scroll.aspect = aspect
		if !active, scroll.zoomScale != 1 { scroll.unzoom() }
	}

	/// The size it's offered, whatever the scroll view inside would ask for: a page among lazy pages
	/// has to say its size before it's drawn, or the pages open on the wrong one.
	func sizeThatFits(_ proposal: ProposedViewSize, uiView: ZoomView, context: Context) -> CGSize? {
		proposal.replacingUnspecifiedDimensions()
	}

	final class Coordinator: NSObject, UIScrollViewDelegate {
		var parent: Zoomable
		let host: UIHostingController<AnyView>
		var zoomed = false
		/// What the page around this one knows (the text size, the people, the settings): a hosting
		/// controller starts without it.
		var environment: EnvironmentValues?

		init(_ parent: Zoomable) {
			self.parent = parent
			host = UIHostingController(rootView: AnyView(EmptyView()))
			host.view.backgroundColor = .clear
			// The page goes under the clock and the home bar: not pushed out of their way.
			if #available(iOS 16.4, *) { host.safeAreaRegions = [] }
		}

		func draw() {
			let page = parent.content(zoomed).ignoresSafeArea()
			host.rootView = environment.map { AnyView(page.environment(\.self, $0)) } ?? AnyView(page)
		}

		func viewForZooming(in scrollView: UIScrollView) -> UIView? { host.view }

		/// Let go at (or under) its size: exactly its size again, so nothing is left to scroll.
		func scrollViewDidEndZooming(_ scroll: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
			if scale <= 1.01 { (scroll as? ZoomView)?.unzoom() }
		}

		func scrollViewDidZoom(_ scroll: UIScrollView) {
			let now = scroll.zoomScale > 1.01
			// Only a zoomed page takes a finger's drag: at its size every swipe belongs to the pages.
			scroll.isScrollEnabled = now
			(scroll as? ZoomView)?.keepToPicture()
			guard now != zoomed else { return }
			zoomed = now
			draw()
			parent.onZoom(now)
		}
	}
}

/// The scroll view of a `Zoomable`: its page fills it at zoom 1, and a new size (the phone turned)
/// starts from there again.
final class ZoomView: UIScrollView {
	private let page: UIView
	private var laidOut = CGSize.zero
	/// The picture's width over its height (`Zoomable.aspect`).
	var aspect: Double? { didSet { if aspect != oldValue { keepToPicture() } } }

	init(page: UIView) {
		self.page = page
		super.init(frame: .zero)
		minimumZoomScale = 1
		maximumZoomScale = 5
		bouncesZoom = true
		showsVerticalScrollIndicator = false
		showsHorizontalScrollIndicator = false
		contentInsetAdjustmentBehavior = .never
		backgroundColor = .clear
		// A tap on the page (hide the buttons, like) isn't held back waiting for a drag.
		delaysContentTouches = false
		// Not until it's zoomed (`scrollViewDidZoom`): a swipe goes to the pages. The pinch still zooms.
		isScrollEnabled = false
		addSubview(page)
	}

	required init?(coder: NSCoder) { fatalError("not used") }

	/// Back to its size, with nothing left to scroll.
	func unzoom() {
		if zoomScale != 1 { setZoomScale(1, animated: false) }
		contentInset = .zero
		contentOffset = .zero
		isScrollEnabled = false
	}

	/// A zoomed page moves as far as its picture goes: the black beside a photo that doesn't fill the
	/// screen is left out of what scrolls, and while the picture is still shorter (or narrower) than
	/// the screen it stays in the middle.
	func keepToPicture() {
		let screen = bounds.size
		guard let aspect, aspect > 0, screen.width > 0, screen.height > 0, zoomScale > 1 else {
			if contentInset != .zero { contentInset = .zero }
			return
		}
		let wide = aspect > screen.width / screen.height
		let picture = wide
			? CGSize(width: screen.width, height: screen.width / aspect)
			: CGSize(width: screen.height * aspect, height: screen.height)
		let zoom = zoomScale
		let x = min((screen.width - picture.width) / 2 * zoom, screen.width * (zoom - 1) / 2)
		let y = min((screen.height - picture.height) / 2 * zoom, screen.height * (zoom - 1) / 2)
		let inset = UIEdgeInsets(top: -y, left: -x, bottom: -y, right: -x)
		if contentInset != inset { contentInset = inset }
	}

	override func layoutSubviews() {
		super.layoutSubviews()
		guard bounds.size != laidOut, bounds.width > 0 else { return }
		laidOut = bounds.size
		zoomScale = 1
		page.frame = CGRect(origin: .zero, size: bounds.size)
		contentSize = bounds.size
		contentInset = .zero
		contentOffset = .zero
		isScrollEnabled = false
	}
}
