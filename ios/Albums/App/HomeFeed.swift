import AlbumsKit
import Foundation

/// The home feed: the photos and videos of every album the person is in, newest first, a page at a
/// time. The last first page is kept on disk, so the app opens on photos, with or without a connection
/// (their pictures come from the picture cache, by their path).
final class HomeFeed: ObservableObject {
	static let shared = HomeFeed()
	private static let page = 30
	/// The server's most per request.
	private static let most = 500

	/// nil until the first answer (or the saved page).
	@Published private(set) var items: [Media]?
	@Published private(set) var loadingMore = false
	private var next: String?
	private var restored = false

	var hasMore: Bool { next != nil }

	private static let file = URL.cachesDirectory.appending(path: "home-feed.json")
	private static let disk = DispatchQueue(label: "com.nelsul.albums.homefeed", qos: .utility)

	/// What the last launch saw, shown while the first answer is on its way.
	func restore() async {
		guard !restored, items == nil else { return }
		restored = true
		let file = Self.file
		let saved: [Media]? = await withCheckedContinuation { done in
			Self.disk.async { done.resume(returning: (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Media].self, from: $0) }) }
		}
		if items == nil, let saved, !saved.isEmpty { items = saved }
	}

	/// The top of the feed again: as much as is shown now (a like, a photo deleted or a new one show
	/// without the list jumping), a page at least.
	func load() async throws {
		let session = TokenStore.shared.token
		let page = try await API.homeFeed(limit: min(max(items?.count ?? 0, Self.page), Self.most))
		guard TokenStore.shared.token == session else { return }
		items = page.items
		next = page.next
		let first = Array(page.items.prefix(Self.page)), file = Self.file
		Self.disk.async { if let json = try? JSONEncoder().encode(first) { try? json.write(to: file, options: .atomic) } }
	}

	/// The next page, when the end of the list comes near.
	func more() async {
		guard let cursor = next, !loadingMore, let have = items else { return }
		loadingMore = true
		defer { loadingMore = false }
		guard let page = try? await API.homeFeed(before: cursor) else { return }
		// The list may have been loaded again meanwhile: only a page that still continues it is added.
		guard next == cursor, items?.count == have.count else { return }
		let known = Set(have.map(\.id))
		items = have + page.items.filter { !known.contains($0.id) }
		next = page.next
	}

	/// Changes one item in place (a like).
	func patch(_ id: String, _ change: (inout Media) -> Void) {
		guard let i = items?.firstIndex(where: { $0.id == id }) else { return }
		change(&items![i])
	}

	/// An album deleted or left: its photos leave the feed.
	func forget(album id: String) {
		items?.removeAll { $0.albumID == id }
	}

	/// Signed out: the next person doesn't see this one's photos.
	func clear() {
		items = nil
		next = nil
		restored = false
		let file = Self.file
		Self.disk.async { try? FileManager.default.removeItem(at: file) }
	}
}
