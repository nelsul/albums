import Foundation

// Profiles and friends live in the shared account service (github.com/nelsul/accounts), the same for
// every nelsul.com app: changing the photo or a friend here changes it in Cotinha and Games Night too.
// It knows people by its own account ids and by @, not by the Albums ids, so the app goes by @.
// The same as Android's core/People.kt.

/// The signed-in person, as the account service has them. A brand-new account has only its email.
public struct AccountMe: Codable, Sendable, Equatable {
	public var id: String
	public var email: String
	public var name: String
	public var handle: String
	public var avatarURL: String

	enum CodingKeys: String, CodingKey { case id, email, name, handle, avatarURL = "avatar_url" }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
		name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
		handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? ""
		avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL) ?? ""
	}

	/// A new account still needs a name and an @ before using the app.
	public var needsProfile: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty || handle.isEmpty }
}

/// How I relate to someone.
public enum Relation: String, Sendable {
	case me = "self", friend, requestSent = "request_sent", requestReceived = "request_received", none
}

public struct UserWithRelation: Codable, Sendable, Identifiable, Hashable {
	public var id: String
	public var name: String
	public var handle: String
	public var avatarURL: String
	public var relation: String

	enum CodingKeys: String, CodingKey { case id, name, handle, relation, avatarURL = "avatar_url" }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
		handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? ""
		avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL) ?? ""
		relation = try c.decodeIfPresent(String.self, forKey: .relation) ?? "none"
	}

	public var rel: Relation { Relation(rawValue: relation) ?? .none }
	public var person: Person { Person(id: id, name: name, handle: handle, avatarURL: avatarURL) }
}

public struct FriendRequest: Codable, Sendable, Identifiable, Hashable {
	public var id: String
	public var user: Person
	public var createdAt: String
	enum CodingKeys: String, CodingKey { case id, user, createdAt = "created_at" }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		user = try c.decode(Person.self, forKey: .user)
		createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
	}
}

public struct FriendRequests: Codable, Sendable {
	public var incoming: [FriendRequest] = []
	public var outgoing: [FriendRequest] = []
	public init() {}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		incoming = try c.decodeIfPresent([FriendRequest].self, forKey: .incoming) ?? []
		outgoing = try c.decodeIfPresent([FriendRequest].self, forKey: .outgoing) ?? []
	}
	enum CodingKeys: String, CodingKey { case incoming, outgoing }
}

public struct HandleCheck: Codable, Sendable {
	public var handle: String
	public var valid: Bool
	public var available: Bool
}

/// The @ rule of the account service: 3 to 20 lowercase letters, digits, dot or underscore.
public enum Handles {
	public static func isValid(_ h: String) -> Bool {
		(3...20).contains(h.count) && h.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "_" }
	}

	/// What people may type: the @ dropped, lowercase, only allowed characters, at most 20.
	public static func clean(_ raw: String) -> String {
		let lower = raw.trimmingCharacters(in: .whitespaces).lowercased()
		let noAt = lower.hasPrefix("@") ? String(lower.dropFirst()) : lower
		return String(noAt.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "." || $0 == "_" }.prefix(20))
	}

	/// A first suggestion for a new account, from the name ("Ana Lima" → "analima"), else the email.
	public static func suggestion(name: String, email: String) -> String {
		let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
		var s = clean(folded.replacingOccurrences(of: " ", with: ""))
		if s.count < 3 { s = clean(String(email.split(separator: "@").first ?? "")) }
		return s.count >= 3 ? s : ""
	}
}

/// The account service's profile and friends API, with the same bearer session.
public enum People {
	static var base: URL { Endpoints.accounts }

	static func get<T: Decodable>(_ path: String, query: [String: String?] = [:]) async throws -> T {
		try await HTTP.json(T.self, HTTP.request(base, "GET", path, query: query))
	}

	static func send<B: Encodable, T: Decodable>(_ method: String, _ path: String, _ body: B) async throws -> T {
		try await HTTP.json(T.self, HTTP.request(base, method, path, body: HTTP.body(body)))
	}

	static func post(_ path: String) async throws {
		try await HTTP.send(HTTP.request(base, "POST", path, body: Data()))
	}

	public static func me() async throws -> AccountMe { try await get("/api/me") }
	public static func setName(_ name: String) async throws -> AccountMe { try await send("PATCH", "/api/me", ["name": name]) }
	public static func setHandle(_ handle: String) async throws -> AccountMe { try await send("PATCH", "/api/me", ["handle": handle]) }
	public static func checkHandle(_ handle: String) async throws -> HandleCheck { try await get("/api/handles/available", query: ["handle": handle]) }

	/// A new photo (JPEG). The account service resizes it.
	public static func setAvatar(jpeg: Data) async throws -> AccountMe {
		let boundary = "albums-\(UUID().uuidString)"
		var body = Data()
		body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"avatar.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
		body.append(jpeg)
		body.append(Data("\r\n--\(boundary)--\r\n".utf8))
		return try await HTTP.json(AccountMe.self, HTTP.request(base, "POST", "/api/me/avatar", body: body, contentType: "multipart/form-data; boundary=\(boundary)"))
	}

	public static func removeAvatar() async throws -> AccountMe { try await HTTP.json(AccountMe.self, HTTP.request(base, "DELETE", "/api/me/avatar")) }

	public static func friends() async throws -> [Person] { try await get("/api/friends") }
	public static func requests() async throws -> FriendRequests { try await get("/api/friend-requests") }
	public static func search(_ q: String) async throws -> [UserWithRelation] { try await get("/api/users/search", query: ["q": q]) }
	public static func byHandle(_ handle: String) async throws -> UserWithRelation { try await get("/api/users/by-handle/\(Handles.clean(handle))") }

	/// Asks to be friends. Answers the new relation (friend when they had already asked me).
	public static func requestFriend(_ handle: String) async throws -> Relation {
		struct Out: Decodable { let relation: String? }
		let out: Out = try await send("POST", "/api/friend-requests", ["handle": handle])
		return Relation(rawValue: out.relation ?? "") ?? .none
	}

	public static func accept(_ requestID: String) async throws { try await post("/api/friend-requests/\(requestID)/accept") }
	public static func decline(_ requestID: String) async throws { try await post("/api/friend-requests/\(requestID)/decline") }
	public static func cancel(_ requestID: String) async throws { try await post("/api/friend-requests/\(requestID)/cancel") }
	public static func unfriend(_ accountID: String) async throws { try await HTTP.send(HTTP.request(base, "DELETE", "/api/friends/\(accountID)")) }
}

/// The same number for the same text on every launch and every phone, Android included (core's
/// StableHash.kt): djb2 with xor over the UTF-8 bytes, in 32 bits. Picks a person's avatar color.
/// (Swift's hashValue changes per launch.)
public func stableHash(_ s: String) -> Int {
	var h: UInt32 = 5381
	for b in s.utf8 { h = (h &* 33) ^ UInt32(b) }
	return Int(h % 1_000_003)
}
