import AlbumsKit
import CoreGraphics
import Foundation

/// The album's zoom levels, like Apple Photos: one whole photo per row, then 3, 5, 7, 9, 11, 13 and
/// 15 per row. The grid itself is `GalleryGrid` (UIKit).
enum GalleryLevel: Int, CaseIterable {
	case one = 1, three = 3, five = 5, seven = 7, nine = 9, eleven = 11, thirteen = 13, fifteen = 15

	private var index: Int { Self.allCases.firstIndex(of: self)! }
	/// One level bigger (fewer per row) and one smaller (more per row), stopping at the ends.
	var closer: GalleryLevel { Self.allCases[max(index - 1, 0)] }
	var farther: GalleryLevel { Self.allCases[min(index + 1, Self.allCases.count - 1)] }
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
