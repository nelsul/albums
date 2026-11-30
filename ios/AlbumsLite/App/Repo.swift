import AlbumsKit
import Foundation

/// What the screens show, kept for the life of the process so going back is instant. The same as
/// Android's Repo (android/lite/.../Repo.kt).
final class Repo: ObservableObject {
	@Published var signedIn = TokenStore.shared.token != nil
	@Published var path: [Route] = []
	@Published var me: Person?
	@Published var albums: [Album]?
	/// The newest photo of each album: its cover unless the owner chose one (see `coverOf`).
	@Published var covers: [String: String] = [:]
	/// Unread notifications, for the bell.
	@Published var unread = 0
	/// Albums I'm invited to, and albums I asked to join: only their cover, name and owner.
	@Published var waiting: [InvitePreview] = []
	/// Each album's photos and videos, newest moment first.
	@Published var feeds: [String: [Media]] = [:]
	/// Me at the account service. A new account has only its email until it picks a name and an @.
	@Published var account: AccountMe?
	/// Friends and friend requests, from the account service.
	@Published var friends: [Person]?
	@Published var requests = FriendRequests()

	/// True while a signed-in account still lacks a name or an @ (the new-account screen shows).
	var needsProfile: Bool { account?.needsProfile == true }

	func loadWaiting() async throws { waiting = try await API.waiting() }

	func loadHome() async throws {
		async let meNow = try? API.me()
		let list = try await API.albums()
		albums = list
		if let m = await meNow { me = m }
		if let n = try? await API.unreadNotifications() { unread = n }
		if let w = try? await API.waiting() { waiting = w }
		// Automatic covers: the newest photo of each album without a chosen one (one small request each).
		await withTaskGroup(of: (String, String)?.self) { group in
			for a in list where covers[a.id] == nil && a.coverURL.isEmpty {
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

	/// The cover to show: the one the owner chose, else the newest photo.
	func coverOf(_ a: Album) -> String? { a.coverURL.isEmpty ? covers[a.id] : a.coverURL }

	/// Replaces one album as the server now has it (after changing its cover).
	func put(_ a: Album) {
		if let i = albums?.firstIndex(where: { $0.id == a.id }) { albums?[i] = a }
	}

	/// Is the album's event going on today?
	func happeningNow(_ a: Album) -> Bool { Trips.today(Day(a.startsOn), Day(a.endsOn ?? a.startsOn)) != nil }

	func signedInNow() async {
		account = try? await People.me()
		me = try? await API.syncMe()
		signedIn = true
	}

	/// Who I am at the account service (on launch, so a new account half set up comes back to finish).
	func loadAccount() async {
		do { account = try await People.me() } catch { _ = handle(error) }
	}

	/// After a profile change at the account service: keep it, and copy it into Albums now.
	func took(_ a: AccountMe) async {
		account = a
		if let m = try? await API.syncMe() { me = m }
	}

	func loadPeople() async throws {
		async let f = People.friends()
		async let r = People.requests()
		friends = try await f
		requests = try await r
	}

	/// Friendship changes go to the account service, then the lists are fetched again.
	@discardableResult
	func befriend(_ handle: String) async throws -> Relation {
		let r = try await People.requestFriend(handle)
		try? await loadPeople()
		return r
	}
	func accept(_ id: String) async throws { try await People.accept(id); try? await loadPeople() }
	func decline(_ id: String) async throws { try await People.decline(id); try? await loadPeople() }
	func cancel(_ id: String) async throws { try await People.cancel(id); try? await loadPeople() }
	func unfriend(_ accountID: String) async throws { try await People.unfriend(accountID); try? await loadPeople() }

	/// I left an album, or it's gone: forget it here.
	func dropAlbum(_ id: String) {
		albums?.removeAll { $0.id == id }
		feeds[id] = nil
		covers[id] = nil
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
		account = nil
		friends = nil
		requests = FriendRequests()
		albums = nil
		covers = [:]
		feeds = [:]
		unread = 0
		waiting = []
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
