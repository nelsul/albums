import Foundation

/// An error from either service. Both answer {"error": "..."} in Portuguese, ready to show.
public struct APIError: Error, Sendable, LocalizedError {
	public let status: Int
	public let message: String
	/// The request got no answer at all (no connection, a timeout).
	public var offline = false
	public var isUnauthorized: Bool { status == 401 }
	/// No answer, or the server stumbling (5xx, 429): the same request may well work in a moment, so
	/// work that goes on by itself (uploads) waits and tries again instead of giving up.
	public var isTemporary: Bool { offline || status >= 500 || status == 429 }
	public var errorDescription: String? { message }
}

/// Where the two services are. Read from the app's Info.plist (`AlbumsAPIBaseURL`, `AccountsBaseURL`),
/// set per build configuration: the local stack in Debug, production in Release.
public enum Endpoints {
	public static let api = url("AlbumsAPIBaseURL", default: "https://albums.nelsul.com")
	public static let accounts = url("AccountsBaseURL", default: "https://accounts.nelsul.com")

	static func url(_ key: String, default value: String) -> URL {
		let s = (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 } ?? value
		return URL(string: s)!
	}
}

/// HTTP for both services. The session goes as a bearer token; the app sends no cookie and no Origin,
/// which the account service treats as a native app.
public enum HTTP {
	static let session: URLSession = {
		let c = URLSessionConfiguration.default
		c.timeoutIntervalForRequest = 30
		c.httpCookieAcceptPolicy = .never
		c.httpShouldSetCookies = false
		return URLSession(configuration: c)
	}()

	static let decoder = JSONDecoder()
	static let encoder = JSONEncoder()

	public static func request(_ base: URL, _ method: String, _ path: String, query: [String: String?] = [:], body: Data? = nil, contentType: String = "application/json") -> URLRequest {
		var comps = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
		let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
		if !items.isEmpty { comps.queryItems = items.sorted { $0.name < $1.name } }
		var r = URLRequest(url: comps.url!)
		r.httpMethod = method
		r.setValue("application/json", forHTTPHeaderField: "Accept")
		if let body {
			r.httpBody = body
			r.setValue(contentType, forHTTPHeaderField: "Content-Type")
		}
		if let token = TokenStore.shared.token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
		return r
	}

	/// Runs a request and answers its body, or throws an `APIError` with the server's message.
	@discardableResult
	public static func send(_ r: URLRequest) async throws -> Data {
		let data: Data, response: URLResponse
		do {
			(data, response) = try await session.data(for: r)
		} catch {
			// A request cancelled because its screen went away (SwiftUI cancels a `.task` when the view
			// leaves) isn't a lost connection: say so, and screens show nothing for it.
			if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled { throw CancellationError() }
			throw APIError(status: 0, message: "Sem conexão. Tente de novo em instantes.", offline: true)
		}
		let code = (response as? HTTPURLResponse)?.statusCode ?? 0
		guard (200..<300).contains(code) else {
			let msg = (try? decoder.decode([String: String].self, from: data))?["error"]
			throw APIError(status: code, message: msg ?? "Algo deu errado (\(code)).")
		}
		return data
	}

	/// Did the work stop because its screen went away (nothing to show), rather than fail?
	public static func cancelled(_ error: Error) -> Bool {
		error is CancellationError || (error as? URLError)?.code == .cancelled
	}

	public static func json<T: Decodable>(_ type: T.Type = T.self, _ r: URLRequest) async throws -> T {
		let data = try await send(r)
		do { return try decoder.decode(T.self, from: data) } catch {
			throw APIError(status: 0, message: "Resposta inesperada do servidor. Atualize o app.")
		}
	}

	public static func body<B: Encodable>(_ b: B) -> Data { (try? encoder.encode(b)) ?? Data() }
}

/// The Albums API (api/API.md).
public enum API {
	static var base: URL { Endpoints.api }

	static func get<T: Decodable>(_ path: String, query: [String: String?] = [:]) async throws -> T {
		try await HTTP.json(T.self, HTTP.request(base, "GET", path, query: query))
	}

	static func send<B: Encodable, T: Decodable>(_ method: String, _ path: String, _ body: B) async throws -> T {
		try await HTTP.json(T.self, HTTP.request(base, method, path, body: HTTP.body(body)))
	}

	static func call(_ method: String, _ path: String) async throws {
		try await HTTP.send(HTTP.request(base, method, path, body: method == "GET" || method == "DELETE" ? nil : Data()))
	}

	public static func me() async throws -> Person { try await get("/api/me") }
	public static func syncMe() async throws -> Person { try await HTTP.json(Person.self, HTTP.request(base, "POST", "/api/me/sync", body: Data())) }
	public static func albums() async throws -> [Album] { try await get("/api/albums") }
	public static func album(_ id: String) async throws -> Album { try await get("/api/albums/\(id)") }
	public static func createAlbum(_ a: NewAlbum) async throws -> Album { try await send("POST", "/api/albums", a) }
	/// Owner only: the album, its photos and videos, gone for everyone.
	public static func deleteAlbum(_ id: String) async throws { try await call("DELETE", "/api/albums/\(id)") }
	public static func members(_ albumID: String) async throws -> [Member] { try await get("/api/albums/\(albumID)/members") }
	/// The owner removes someone, or I leave (my own id).
	public static func removeMember(_ albumID: String, _ userID: String) async throws { try await call("DELETE", "/api/albums/\(albumID)/members/\(userID)") }
	public static func feed(_ albumID: String, before: String? = nil, limit: Int = 60) async throws -> Feed {
		try await get("/api/albums/\(albumID)/media", query: ["before": before, "limit": String(limit)])
	}
	/// Which build of each app is the newest.
	public static func release() async throws -> Releases { try await get("/api/app/release") }
	/// The home feed: the photos and videos of every album I'm in, newest moment first, in pages like an album's.
	public static func homeFeed(before: String? = nil, limit: Int = 30) async throws -> Feed {
		try await get("/api/feed", query: ["before": before, "limit": String(limit)])
	}
	public static func media(_ id: String) async throws -> Media { try await get("/api/media/\(id)") }
	public static func deleteMedia(_ id: String) async throws { try await call("DELETE", "/api/media/\(id)") }
	public static func setCaption(_ id: String, _ caption: String) async throws -> Media { try await send("PATCH", "/api/media/\(id)", ["caption": caption]) }
	public static func invite(_ code: String) async throws -> InvitePreview { try await get("/api/invites/\(clean(code))") }
	/// In at once (already in, or invited), or a request the owner has to approve (202 with the preview).
	public static func join(_ code: String) async throws -> JoinResult {
		let data = try await HTTP.send(HTTP.request(base, "POST", "/api/invites/\(clean(code))/join", body: Data()))
		if let p = try? HTTP.decoder.decode(InvitePreview.self, from: data) { return .requested(p) }
		do { return .joined(try HTTP.decoder.decode(Album.self, from: data)) } catch {
			throw APIError(status: 0, message: "Resposta inesperada do servidor. Atualize o app.")
		}
	}

	/// Albums I'm invited to and albums I asked to join.
	public static func waiting() async throws -> [InvitePreview] { try await get("/api/albums/waiting") }
	public static func acceptInvite(_ albumID: String) async throws -> Album { try await HTTP.json(Album.self, HTTP.request(base, "POST", "/api/albums/\(albumID)/invite/accept", body: Data())) }
	public static func declineInvite(_ albumID: String) async throws { try await call("POST", "/api/albums/\(albumID)/invite/decline") }
	public static func withdrawRequest(_ albumID: String) async throws { try await call("DELETE", "/api/albums/\(albumID)/request") }

	/// The owner's side: invites not answered yet, and requests to join.
	public static func albumWaiting(_ albumID: String) async throws -> AlbumWaiting { try await get("/api/albums/\(albumID)/invites") }
	public static func inviteFriend(_ albumID: String, accountID: String) async throws {
		try await HTTP.send(HTTP.request(base, "POST", "/api/albums/\(albumID)/invites", body: HTTP.body(["account_id": accountID])))
	}
	public static func cancelInvite(_ albumID: String, _ userID: String) async throws { try await call("DELETE", "/api/albums/\(albumID)/invites/\(userID)") }
	public static func approve(_ albumID: String, _ userID: String) async throws { try await call("POST", "/api/albums/\(albumID)/requests/\(userID)/approve") }
	public static func decline(_ albumID: String, _ userID: String) async throws { try await call("DELETE", "/api/albums/\(albumID)/requests/\(userID)") }

	public static func like(_ mediaID: String) async throws -> LikeState { try await HTTP.json(LikeState.self, HTTP.request(base, "PUT", "/api/media/\(mediaID)/like", body: Data())) }
	public static func unlike(_ mediaID: String) async throws -> LikeState { try await HTTP.json(LikeState.self, HTTP.request(base, "DELETE", "/api/media/\(mediaID)/like")) }
	public static func likes(_ mediaID: String) async throws -> [Person] { try await get("/api/media/\(mediaID)/likes") }
	public static func comments(_ mediaID: String) async throws -> [Comment] { try await get("/api/media/\(mediaID)/comments") }
	public static func comment(_ mediaID: String, _ body: String) async throws -> Comment { try await send("POST", "/api/media/\(mediaID)/comments", ["body": body]) }
	public static func deleteComment(_ id: String) async throws { try await call("DELETE", "/api/comments/\(id)") }

	// Uploading (api/API.md "Uploading"): start, part URLs, a preview, then complete.

	public struct Started: Decodable, Sendable {
		public let media: Media
		public let partSize: Int64
		public let partCount: Int
		enum CodingKeys: String, CodingKey { case media, partSize = "part_size", partCount = "part_count" }
	}

	public static func startUpload(_ albumID: String, filename: String, contentType: String, size: Int64, takenAt: String?) async throws -> Started {
		struct In: Encodable { let filename: String; let content_type: String; let size: Int64; let taken_at: String? }
		return try await send("POST", "/api/albums/\(albumID)/media", In(filename: filename, content_type: contentType, size: size, taken_at: takenAt))
	}

	/// Signed PUT URLs for parts (numbered from 1), up to 100 per call.
	public static func partURLs(_ mediaID: String, parts: [Int]) async throws -> [Int: String] {
		struct Part: Decodable { let number: Int; let url: String }
		struct Out: Decodable { let parts: [Part] }
		let out: Out = try await send("POST", "/api/media/\(mediaID)/parts", ["parts": parts])
		return Dictionary(out.parts.map { ($0.number, $0.url) }, uniquingKeysWith: { a, _ in a })
	}

	/// The low-res JPEG the album shows while the original travels (up to 512 KB).
	public static func sendPreview(_ mediaID: String, jpeg: Data) async throws {
		try await HTTP.send(HTTP.request(base, "PUT", "/api/media/\(mediaID)/preview", body: jpeg, contentType: "image/jpeg"))
	}

	/// The "complete" request, for a background upload task (its body is a file).
	public static func completeRequest(_ mediaID: String) -> URLRequest {
		var r = HTTP.request(base, "POST", "/api/media/\(mediaID)/complete")
		r.setValue("application/json", forHTTPHeaderField: "Content-Type")
		return r
	}

	public static func completeBody(etags: [String]) -> Data { HTTP.body(["etags": etags]) }
	/// "Complete", asked right now (the app is running). Throws the server's status, or `offline`.
	public static func completeUpload(_ mediaID: String, etags: [String]) async throws {
		try await HTTP.send(HTTP.request(base, "POST", "/api/media/\(mediaID)/complete", body: completeBody(etags: etags)))
	}

	public static func notifications(before: String? = nil) async throws -> NotificationPage { try await get("/api/notifications", query: ["before": before]) }
	public static func unreadNotifications() async throws -> Int {
		struct Out: Decodable { let unread: Int }
		return try await HTTP.json(Out.self, HTTP.request(base, "GET", "/api/notifications/unread")).unread
	}
	public static func readNotifications() async throws { try await call("POST", "/api/notifications/read") }

	/// The owner's cover: one of the album's photos, a photo of its own (JPEG), or automatic.
	public static func setCover(_ albumID: String, mediaID: String) async throws -> Album { try await send("PUT", "/api/albums/\(albumID)/cover", ["media_id": mediaID]) }
	public static func setCoverPhoto(_ albumID: String, jpeg: Data) async throws -> Album {
		try await HTTP.json(Album.self, HTTP.request(base, "PUT", "/api/albums/\(albumID)/cover", body: jpeg, contentType: "image/jpeg"))
	}
	/// Owner only: title, place and dates (the kind stays). Empty dates are cleared.
	/// `kind` changes only when passed. The kinds this app knows go along, so the API lets `other`
	/// replace one of them (api/API.md).
	public static func updateAlbum(_ albumID: String, title: String, place: String, startsOn: String?, endsOn: String?, kind: AlbumKind? = nil) async throws -> Album {
		struct In: Encodable {
			let kind: String?
			let title: String, place: String
			let startsOn: String?, endsOn: String?
			enum CodingKeys: String, CodingKey { case kind, title, place, startsOn = "starts_on", endsOn = "ends_on" }
			func encode(to e: Encoder) throws {
				var c = e.container(keyedBy: CodingKeys.self)
				try c.encodeIfPresent(kind, forKey: .kind)
				try c.encode(title, forKey: .title)
				try c.encode(place, forKey: .place)
				try c.encode(startsOn, forKey: .startsOn) // null clears the date
				try c.encode(endsOn, forKey: .endsOn)
			}
		}
		var r = HTTP.request(base, "PATCH", "/api/albums/\(albumID)", body: HTTP.body(In(kind: kind?.rawValue, title: title, place: place, startsOn: startsOn, endsOn: endsOn)))
		r.setValue(AlbumKind.known, forHTTPHeaderField: "X-Albums-Kinds")
		return try await HTTP.json(Album.self, r)
	}
	/// Owner only: a new code; links and codes shared before stop working.
	public static func newInviteCode(_ albumID: String) async throws -> String {
		struct Out: Decodable { let invite_code: String }
		return try await HTTP.json(Out.self, HTTP.request(base, "POST", "/api/albums/\(albumID)/invite-code", body: Data())).invite_code
	}
	/// This phone gets my push notifications (`token` as hex, `app` the bundle id).
	public static func addDevice(token: String, app: String, sandbox: Bool) async throws {
		struct In: Encodable { let token: String, platform = "ios", app: String, sandbox: Bool }
		try await HTTP.send(HTTP.request(base, "POST", "/api/me/devices", body: HTTP.body(In(token: token, app: app, sandbox: sandbox))))
	}
	public static func removeDevice(token: String) async throws { try await call("DELETE", "/api/me/devices/\(token)") }
	public static func clearCover(_ albumID: String) async throws -> Album { try await HTTP.json(Album.self, HTTP.request(base, "DELETE", "/api/albums/\(albumID)/cover")) }

	public static func forgetSession() async { _ = try? await HTTP.send(HTTP.request(base, "POST", "/api/session/forget", body: Data())) }

	static func clean(_ code: String) -> String {
		code.trimmingCharacters(in: .whitespaces).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
	}
}

/// Login at the account service (github.com/nelsul/accounts): an email code, then a session token.
public enum Accounts {
	static var base: URL { Endpoints.accounts }

	public static func requestCode(_ email: String) async throws {
		struct In: Encodable { let email: String; let app = "albums" }
		try await HTTP.send(HTTP.request(base, "POST", "/api/auth/request-code", body: HTTP.body(In(email: email.trimmingCharacters(in: .whitespaces)))))
	}

	/// Checks the code and keeps the session.
	public static func verify(_ email: String, _ code: String) async throws {
		struct In: Encodable { let email: String; let code: String }
		struct Out: Decodable { let session_token: String? }
		let out = try await HTTP.json(Out.self, HTTP.request(base, "POST", "/api/auth/verify",
			body: HTTP.body(In(email: email.trimmingCharacters(in: .whitespaces), code: code.trimmingCharacters(in: .whitespaces)))))
		guard let token = out.session_token, !token.isEmpty else { throw APIError(status: 0, message: "O login não devolveu uma sessão. Atualize o app.") }
		TokenStore.shared.save(token)
	}

	/// Ends the session at the account service and here.
	public static func logout() async {
		await API.forgetSession()
		_ = try? await HTTP.send(HTTP.request(base, "POST", "/api/auth/logout", body: Data()))
		TokenStore.shared.clear()
	}
}
