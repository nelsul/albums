import Foundation

// The shapes of api/API.md. Fields are only added on the server, never renamed or removed, so unknown
// fields are ignored and missing ones get defaults (see `decodeIfPresent` below). Times stay ISO 8601
// strings, as the API sends them; `Moments` parses them.

public struct Person: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var name: String
	public var handle: String
	public var avatarURL: String

	enum CodingKeys: String, CodingKey { case id, name, handle, avatarURL = "avatar_url" }

	public init(id: String, name: String = "", handle: String = "", avatarURL: String = "") {
		self.id = id; self.name = name; self.handle = handle; self.avatarURL = avatarURL
	}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
		handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? ""
		avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL) ?? ""
	}
}

/// The kinds of album. Each one has its own look inside the album.
public enum AlbumKind: String, CaseIterable, Sendable {
	case trip, wedding, birthday, dayOut = "day_out", nightOut = "night_out", other

	public static func of(_ id: String) -> AlbumKind { AlbumKind(rawValue: id) ?? .other }

	public var label: String {
		switch self {
		case .trip: "Viagem"
		case .wedding: "Casamento"
		case .birthday: "Aniversário"
		case .dayOut: "Rolê de dia"
		case .nightOut: "Rolê de noite"
		case .other: "Outro"
		}
	}
}

public struct Album: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var kind: String
	public var title: String
	public var place: String
	public var startsOn: String?
	public var endsOn: String?
	public var inviteCode: String
	public var role: String
	public var memberCount: Int
	public var createdBy: String
	/// The cover the owner chose (signed), empty for automatic (the newest photo).
	public var coverURL: String
	public var coverMediaID: String?

	enum CodingKeys: String, CodingKey {
		case id, kind, title, place, role
		case startsOn = "starts_on", endsOn = "ends_on", inviteCode = "invite_code", memberCount = "member_count", createdBy = "created_by"
		case coverURL = "cover_url", coverMediaID = "cover_media_id"
	}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		kind = try c.decode(String.self, forKey: .kind)
		title = try c.decode(String.self, forKey: .title)
		place = try c.decodeIfPresent(String.self, forKey: .place) ?? ""
		startsOn = try c.decodeIfPresent(String.self, forKey: .startsOn)
		endsOn = try c.decodeIfPresent(String.self, forKey: .endsOn)
		inviteCode = try c.decodeIfPresent(String.self, forKey: .inviteCode) ?? ""
		role = try c.decodeIfPresent(String.self, forKey: .role) ?? "member"
		memberCount = try c.decodeIfPresent(Int.self, forKey: .memberCount) ?? 1
		createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy) ?? ""
		coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL) ?? ""
		coverMediaID = try c.decodeIfPresent(String.self, forKey: .coverMediaID)
	}

	public var albumKind: AlbumKind { .of(kind) }
	public var isOwner: Bool { role == "owner" }
}

public struct NewAlbum: Encodable, Sendable {
	public var kind: String
	public var title: String
	public var place: String
	public var startsOn: String?
	public var endsOn: String?

	enum CodingKeys: String, CodingKey { case kind, title, place, startsOn = "starts_on", endsOn = "ends_on" }

	public init(kind: AlbumKind, title: String, place: String = "", startsOn: String? = nil, endsOn: String? = nil) {
		self.kind = kind.rawValue; self.title = title; self.place = place; self.startsOn = startsOn; self.endsOn = endsOn
	}
}

public struct Member: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var name: String
	public var handle: String
	public var avatarURL: String
	public var role: String

	enum CodingKeys: String, CodingKey { case id, name, handle, role, avatarURL = "avatar_url" }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
		handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? ""
		avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL) ?? ""
		role = try c.decodeIfPresent(String.self, forKey: .role) ?? "member"
	}

	public var person: Person { Person(id: id, name: name, handle: handle, avatarURL: avatarURL) }
}

public struct InvitePreview: Codable, Hashable, Sendable {
	public var albumID: String
	public var kind: String
	public var title: String
	public var place: String
	public var startsOn: String?
	public var endsOn: String?
	public var memberCount: Int
	public var owner: Person
	public var isMember: Bool

	enum CodingKeys: String, CodingKey {
		case kind, title, place, owner
		case albumID = "album_id", startsOn = "starts_on", endsOn = "ends_on", memberCount = "member_count", isMember = "is_member"
	}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		albumID = try c.decode(String.self, forKey: .albumID)
		kind = try c.decode(String.self, forKey: .kind)
		title = try c.decode(String.self, forKey: .title)
		place = try c.decodeIfPresent(String.self, forKey: .place) ?? ""
		startsOn = try c.decodeIfPresent(String.self, forKey: .startsOn)
		endsOn = try c.decodeIfPresent(String.self, forKey: .endsOn)
		memberCount = try c.decodeIfPresent(Int.self, forKey: .memberCount) ?? 1
		owner = try c.decode(Person.self, forKey: .owner)
		isMember = try c.decodeIfPresent(Bool.self, forKey: .isMember) ?? false
	}
}

/// A photo or video in an album.
public struct Media: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var albumID: String
	public var kind: String
	public var contentType: String
	public var sizeBytes: Int64
	public var originalName: String
	public var takenAt: String?
	public var createdAt: String
	public var status: String
	public var uploader: Person
	/// The original.
	public var url: String
	/// The optimized versions (api/API.md): pending, done or failed.
	public var processing: String
	public var width: Int?
	public var height: Int?
	public var durationS: Double?
	/// A ~24 px JPEG as a data: URI, shown blurred until something better loads.
	public var placeholder: String
	public var thumbURL: String
	public var displayURL: String
	public var posterURL: String
	public var videoURL: String
	/// The low-res picture the uploader's phone sent while the original travels.
	public var previewURL: String
	public var caption: String
	public var lat: Double?
	public var lng: Double?
	public var likeCount: Int
	public var liked: Bool
	public var commentCount: Int

	enum CodingKeys: String, CodingKey {
		case id, kind, status, uploader, url, processing, width, height, placeholder, caption, lat, lng, liked
		case albumID = "album_id", contentType = "content_type", sizeBytes = "size_bytes", originalName = "original_name"
		case takenAt = "taken_at", createdAt = "created_at", durationS = "duration_s"
		case thumbURL = "thumb_url", displayURL = "display_url", posterURL = "poster_url", videoURL = "video_url", previewURL = "preview_url"
		case likeCount = "like_count", commentCount = "comment_count"
	}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		func s(_ k: CodingKeys) throws -> String { try c.decodeIfPresent(String.self, forKey: k) ?? "" }
		id = try c.decode(String.self, forKey: .id)
		albumID = try c.decode(String.self, forKey: .albumID)
		kind = try c.decode(String.self, forKey: .kind)
		contentType = try s(.contentType)
		sizeBytes = try c.decodeIfPresent(Int64.self, forKey: .sizeBytes) ?? 0
		originalName = try s(.originalName)
		takenAt = try c.decodeIfPresent(String.self, forKey: .takenAt)
		createdAt = try s(.createdAt)
		status = try c.decodeIfPresent(String.self, forKey: .status) ?? "ready"
		uploader = try c.decode(Person.self, forKey: .uploader)
		url = try s(.url)
		processing = try c.decodeIfPresent(String.self, forKey: .processing) ?? "pending"
		width = try c.decodeIfPresent(Int.self, forKey: .width)
		height = try c.decodeIfPresent(Int.self, forKey: .height)
		durationS = try c.decodeIfPresent(Double.self, forKey: .durationS)
		placeholder = try s(.placeholder)
		thumbURL = try s(.thumbURL)
		displayURL = try s(.displayURL)
		posterURL = try s(.posterURL)
		videoURL = try s(.videoURL)
		previewURL = try s(.previewURL)
		caption = try s(.caption)
		lat = try c.decodeIfPresent(Double.self, forKey: .lat)
		lng = try c.decodeIfPresent(Double.self, forKey: .lng)
		likeCount = try c.decodeIfPresent(Int.self, forKey: .likeCount) ?? 0
		liked = try c.decodeIfPresent(Bool.self, forKey: .liked) ?? false
		commentCount = try c.decodeIfPresent(Int.self, forKey: .commentCount) ?? 0
	}

	public var isVideo: Bool { kind == "video" }
	/// When it happened: when taken, else when sent.
	public var moment: String { takenAt ?? createdAt }
	/// Still on its way or being optimized: show the low-res picture, it sharpens by itself.
	public var isPending: Bool { status != "ready" || processing == "pending" }
	/// For the grid: the square thumbnail, else the phone's preview.
	public var gridURL: String { thumbURL.isEmpty ? previewURL : thumbURL }
	/// For full screen, the best there is: the display version (photos) or the poster (videos).
	public var fullURL: String {
		if isVideo { return firstNonEmpty(posterURL, previewURL, thumbURL) }
		// The original is decoded on the phone only as a last resort (HEIC originals are big).
		return firstNonEmpty(displayURL, previewURL, url)
	}
	/// A quick picture to show under `fullURL` while it loads.
	public var quickURL: String { firstNonEmpty(thumbURL, previewURL) }
	/// What the video player should open: the light MP4, else the original.
	public var playURL: String { firstNonEmpty(videoURL, url) }
	/// For covers: a screen-sized version when there is one.
	public var coverURL: String { firstNonEmpty(displayURL, posterURL, thumbURL, previewURL) }
}

func firstNonEmpty(_ values: String...) -> String { values.first { !$0.isEmpty } ?? "" }

public struct Feed: Codable, Sendable {
	public var items: [Media]
	public var next: String?
}

public struct Comment: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var mediaID: String
	public var author: Person
	public var body: String
	public var createdAt: String

	enum CodingKeys: String, CodingKey { case id, author, body, mediaID = "media_id", createdAt = "created_at" }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		mediaID = try c.decodeIfPresent(String.self, forKey: .mediaID) ?? ""
		author = try c.decode(Person.self, forKey: .author)
		body = try c.decode(String.self, forKey: .body)
		createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
	}
}

public struct LikeState: Codable, Sendable {
	public var likeCount: Int
	public var liked: Bool
	enum CodingKeys: String, CodingKey { case liked, likeCount = "like_count" }
}

/// Something that happened that I should know (api/API.md "Notifications"). `text` is ready to show.
public struct AppNotification: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var kind: String
	public var text: String
	public var actor: Person
	public var albumID: String
	public var albumTitle: String
	public var mediaID: String?
	public var thumbURL: String
	public var count: Int
	public var createdAt: String
	public var read: Bool

	enum CodingKeys: String, CodingKey {
		case id, kind, text, actor, count, read
		case albumID = "album_id", albumTitle = "album_title", mediaID = "media_id", thumbURL = "thumb_url", createdAt = "created_at"
	}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
		text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
		actor = try c.decode(Person.self, forKey: .actor)
		albumID = try c.decode(String.self, forKey: .albumID)
		albumTitle = try c.decodeIfPresent(String.self, forKey: .albumTitle) ?? ""
		mediaID = try c.decodeIfPresent(String.self, forKey: .mediaID)
		thumbURL = try c.decodeIfPresent(String.self, forKey: .thumbURL) ?? ""
		count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 1
		createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
		read = try c.decodeIfPresent(Bool.self, forKey: .read) ?? false
	}
}

public struct NotificationPage: Codable, Sendable {
	public var items: [AppNotification]
	public var next: String?
	public var unread: Int

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		items = try c.decodeIfPresent([AppNotification].self, forKey: .items) ?? []
		next = try c.decodeIfPresent(String.self, forKey: .next)
		unread = try c.decodeIfPresent(Int.self, forKey: .unread) ?? 0
	}
	enum CodingKeys: String, CodingKey { case items, next, unread }
}
