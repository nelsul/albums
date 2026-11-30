import AlbumsKit
import Foundation

/// What the screens show, kept for the life of the process so going back is instant. The same as
/// Android's Repo (android/lite/.../Repo.kt).
final class Repo: ObservableObject {
	@Published var signedIn = TokenStore.shared.token != nil
	@Published var path: [Route] = []
	@Published var me: Person?
	@Published var albums: [Album]?
	/// The newest photo of each album, used as its cover.
	@Published var covers: [String: String] = [:]
	/// Each album's photos and videos, newest moment first.
	@Published var feeds: [String: [Media]] = [:]

	func loadHome() async throws {
		async let meNow = try? API.me()
		let list = try await API.albums()
		albums = list
		if let m = await meNow { me = m }
		// Covers: the newest photo of each album (one small request each).
		await withTaskGroup(of: (String, String)?.self) { group in
			for a in list where covers[a.id] == nil {
				group.addTask {
					guard let url = try? await API.feed(a.id, limit: 1).items.first?.coverURL, !url.isEmpty else { return nil }
					return (a.id, url)
				}
			}
			for await found in group { if let (id, url) = found { covers[id] = url } }
		}
	}

	@discardableResult
	func loadAlbum(_ id: String) async throws -> Album {
		let a = try await API.album(id)
		if let i = albums?.firstIndex(where: { $0.id == id }) { albums?[i] = a } else { albums = [a] + (albums ?? []) }
		return a
	}

	/// The whole album, newest moment first. The first page shows at once and the rest follows page by
	/// page (the list is small: what weighs is the pictures, and the grid only loads the ones on screen).
	/// When the album is already on screen, the new list replaces it in one go once complete.
	func loadFeed(_ albumID: String) async throws {
		let showing = feeds[albumID] != nil
		var all: [Media] = []
		var next: String?
		repeat {
			let page = try await API.feed(albumID, before: next, limit: 100)
			all += page.items
			next = page.next
			if !showing { feeds[albumID] = all }
		} while next != nil
		feeds[albumID] = all
		if let cover = all.first(where: { !$0.coverURL.isEmpty })?.coverURL { covers[albumID] = cover }
	}

	/// A light look for what changed while the album is open: the first page (where new photos land),
	/// merged into what's loaded, plus these items one by one (this phone's uploads, wherever their date
	/// puts them).
	func refreshFeed(_ albumID: String, items: [String] = []) async throws {
		guard let old = feeds[albumID] else { return try await loadFeed(albumID) }
		let page = try await API.feed(albumID, limit: 100)
		var merged = page.next == nil ? page.items : Feeds.mergeTop(old, page.items)
		for id in items where merged.first(where: { $0.id == id })?.isPending != false {
			guard let fresh = try? await API.media(id) else { continue }
			if let i = merged.firstIndex(where: { $0.id == id }) { merged[i] = fresh } else { merged = (merged + [fresh]).sorted(by: Feeds.before) }
		}
		feeds[albumID] = merged
	}

	/// Changes one item of an album's feed in place (a like, a new comment count).
	func patch(_ albumID: String, _ mediaID: String, _ change: (inout Media) -> Void) {
		guard var list = feeds[albumID], let i = list.firstIndex(where: { $0.id == mediaID }) else { return }
		change(&list[i])
		feeds[albumID] = list
	}

	func forget(_ mediaID: String, in albumID: String) {
		feeds[albumID]?.removeAll { $0.id == mediaID }
	}

	func album(_ id: String) -> Album? { albums?.first { $0.id == id } }

	/// Is the album's event going on today?
	func happeningNow(_ a: Album) -> Bool { Trips.today(Day(a.startsOn), Day(a.endsOn ?? a.startsOn)) != nil }

	func signedInNow() async {
		me = try? await API.syncMe()
		signedIn = true
	}

	/// A 401 anywhere means the session is gone: back to the welcome screen.
	func expired() {
		TokenStore.shared.clear()
		reset()
	}

	func signOut() async {
		await Accounts.logout()
		reset()
	}

	private func reset() {
		path = []
		me = nil
		albums = nil
		covers = [:]
		feeds = [:]
		signedIn = false
	}

	/// Shows an API error, or signs out when the session is gone.
	func handle(_ error: Error) -> String? {
		if let e = error as? APIError {
			if e.isUnauthorized { expired(); return nil }
			return e.message
		}
		return "Algo deu errado. Tente de novo."
	}
}
