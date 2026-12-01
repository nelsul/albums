import AlbumsKit
import CoreGraphics
import Foundation

/// The album's zoom levels, like Apple Photos: one whole photo per row, 3 or 5 columns, or a
/// 20-column mosaic of the whole album. The grid itself is `GalleryGrid` (UIKit).
enum GalleryLevel: Int, CaseIterable {
	case one = 1, three = 3, five = 5, mosaic = 20

	var label: String { self == .mosaic ? "Tudo" : "\(rawValue)" }
	var closer: GalleryLevel { Self(rawValue: [1, 1, 3, 5][Self.allCases.firstIndex(of: self)!])! }
	var farther: GalleryLevel { Self(rawValue: [3, 5, 20, 20][Self.allCases.firstIndex(of: self)!])! }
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
