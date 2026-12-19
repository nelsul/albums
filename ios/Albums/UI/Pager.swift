import AlbumsKit
import SwiftUI
import UIKit

/// One photo or video per screen, swiped up and down: the photo screen's pages, on every iOS. A
/// collection view that pages, with SwiftUI pages inside: only the page on screen and the one
/// arriving exist, so it's light on an iPhone 8. (A SwiftUI scroll view pages only from iOS 17, and
/// its lazy pages opened on the wrong photo once a page was a scroll view of its own, `Zoomable`,
/// and something read the screen's accessibility.) The pages are drawn again whenever the screen
/// around them is.
struct Pager<Page: View>: UIViewRepresentable {
	let items: [Media]
	@Binding var current: String?
	/// A page, and whether it's the one on screen.
	@ViewBuilder let page: (Media, Bool) -> Page

	func makeCoordinator() -> Coordinator { Coordinator(self) }

	func makeUIView(context: Context) -> PagerView {
		let layout = UICollectionViewFlowLayout()
		layout.scrollDirection = .vertical
		layout.minimumLineSpacing = 0
		layout.minimumInteritemSpacing = 0
		let cv = PagerView(frame: .zero, collectionViewLayout: layout)
		cv.isPagingEnabled = true
		cv.showsVerticalScrollIndicator = false
		cv.contentInsetAdjustmentBehavior = .never
		cv.backgroundColor = .black
		cv.isPrefetchingEnabled = false
		cv.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "page")
		cv.dataSource = context.coordinator
		cv.delegate = context.coordinator
		cv.page = { [weak c = context.coordinator] in c?.index ?? 0 }
		return cv
	}

	func updateUIView(_ cv: PagerView, context: Context) {
		let c = context.coordinator
		let sameList = c.parent.items.count == items.count && c.parent.items.first?.id == items.first?.id && c.parent.items.last?.id == items.last?.id
		c.parent = self
		if !sameList { cv.reloadData() }
		// Sent to another page from outside (not by a finger): go there.
		if let i = items.firstIndex(where: { $0.id == current }), i != c.index, !cv.isDragging, !cv.isDecelerating {
			c.index = i
			cv.settle()
		}
		// What's on screen is drawn again: the page reads the screen's state (which one is on screen,
		// which video is loaded).
		for cell in cv.visibleCells {
			if let path = cv.indexPath(for: cell), path.item < items.count { c.fill(cell, items[path.item]) }
		}
	}

	final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
		var parent: Pager
		/// The page on screen.
		var index: Int

		init(_ parent: Pager) {
			self.parent = parent
			index = parent.items.firstIndex { $0.id == parent.current } ?? 0
		}

		func fill(_ cell: UICollectionViewCell, _ m: Media) {
			let page = parent.page(m, m.id == parent.current)
			// A page under the clock or the home bar isn't pushed out of their way: photos go under them.
			cell.contentConfiguration = UIHostingConfiguration { page.frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea() }.margins(.all, 0)
		}

		func collectionView(_ cv: UICollectionView, numberOfItemsInSection section: Int) -> Int { parent.items.count }

		func collectionView(_ cv: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
			let cell = cv.dequeueReusableCell(withReuseIdentifier: "page", for: path)
			fill(cell, parent.items[path.item])
			return cell
		}

		func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize { cv.bounds.size }

		func scrollViewDidScroll(_ scroll: UIScrollView) {
			// Only a finger's scroll picks a page: turning the phone moves the offset too.
			guard scroll.isDragging || scroll.isDecelerating, scroll.bounds.height > 0, !parent.items.isEmpty else { return }
			let i = min(max(Int((scroll.contentOffset.y / scroll.bounds.height).rounded()), 0), parent.items.count - 1)
			guard i != index else { return }
			index = i
			parent.current = parent.items[i].id
		}
	}
}

/// The pager's collection view: it stays on its page when its size changes (the first layout, the
/// phone turned sideways).
final class PagerView: UICollectionView {
	var page: () -> Int = { 0 }
	private var laidOut = CGSize.zero

	override func layoutSubviews() {
		if bounds.size != laidOut {
			laidOut = bounds.size
			collectionViewLayout.invalidateLayout()
			super.layoutSubviews()
			settle()
		} else {
			super.layoutSubviews()
		}
	}

	func settle() {
		guard bounds.height > 0 else { return }
		setContentOffset(CGPoint(x: 0, y: CGFloat(page()) * bounds.height), animated: false)
	}
}
