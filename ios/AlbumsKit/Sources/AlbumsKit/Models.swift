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

/// The kinds of album. Each one has its own look inside the album. `other` is the catch-all and stays
/// last; an id this version doesn't know (a kind added on the server later) shows as `other`.
public enum AlbumKind: String, CaseIterable, Sendable {
	case trip, wedding, birthday, dayOut = "day_out", nightOut = "night_out", christmas, other

	public static func of(_ id: String) -> AlbumKind { AlbumKind(rawValue: id) ?? .other }

	/// The kinds this app knows, as edits send them in `X-Albums-Kinds` (api/API.md).
	public static var known: String { allCases.map(\.rawValue).joined(separator: ",") }

	public var label: String {
		switch self {
		case .trip: "Viagem"
		case .wedding: "Casamento"
		case .birthday: "Aniversário"
		case .dayOut: "Rolê de dia"
		case .nightOut: "Rolê de noite"
		case .christmas: "Natal"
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
	/// The automatic cover (the newest ready photo, signed), so the home needs no request per album.
	/// Empty when there's no picture yet; nil from an older server that doesn't send it.
	public var autoCoverURL: String?

	enum CodingKeys: String, CodingKey {
		case id, kind, title, place, role
		case startsOn = "starts_on", endsOn = "ends_on", inviteCode = "invite_code", memberCount = "member_count", createdBy = "created_by"
		case coverURL = "cover_url", coverMediaID = "cover_media_id", autoCoverURL = "auto_cover_url"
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
		autoCoverURL = try c.decodeIfPresent(String.self, forKey: .autoCoverURL)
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
	/// The chosen cover, else the newest photo: all someone outside sees of the album.
	public var coverURL: String
	/// member, invited (waiting for my answer), requested (waiting for the owner), or "".
	public var state: String
	/// In my waiting list: who invited me, and since when.
	public var invitedBy: Person?
	public var since: String?

	public var isInvited: Bool { state == "invited" }
	public var isRequested: Bool { state == "requested" }

	enum CodingKeys: String, CodingKey {
		case kind, title, place, owner, state, since
		case albumID = "album_id", startsOn = "starts_on", endsOn = "ends_on", memberCount = "member_count", isMember = "is_member"
		case coverURL = "cover_url", invitedBy = "invited_by"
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
		coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL) ?? ""
		state = try c.decodeIfPresent(String.self, forKey: .state) ?? (isMember ? "member" : "")
		invitedBy = try c.decodeIfPresent(Person.self, forKey: .invitedBy)
		since = try c.decodeIfPresent(String.self, forKey: .since)
	}
}

/// Someone the owner invited, or someone asking to join (the owner's side).
public struct Waiting: Codable, Hashable, Sendable, Identifiable {
	public var id: String
	public var name: String
	public var handle: String
	public var avatarURL: String
	public var invitedBy: Person?

	enum CodingKeys: String, CodingKey { case id, name, handle, avatarURL = "avatar_url", invitedBy = "invited_by" }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
		handle = try c.decodeIfPresent(String.self, forKey: .handle) ?? ""
		avatarURL = try c.decodeIfPresent(String.self, forKey: .avatarURL) ?? ""
		invitedBy = try c.decodeIfPresent(Person.self, forKey: .invitedBy)
	}

	public var person: Person { Person(id: id, name: name, handle: handle, avatarURL: avatarURL) }
}

public struct AlbumWaiting: Codable, Hashable, Sendable {
	public var invited: [Waiting]
	public var requests: [Waiting]
	public init(invited: [Waiting] = [], requests: [Waiting] = []) { self.invited = invited; self.requests = requests }
}

/// What the code did: I'm in (`album`), or I asked the owner (`requested`).
public enum JoinResult: Sendable {
	case joined(Album)
	case requested(InvitePreview)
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
	/// `takenAt` is the album's first day at noon, the server's guess: the file had no date (api/API.md).
	public var takenGuessed: Bool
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
		case takenAt = "taken_at", takenGuessed = "taken_guessed", createdAt = "created_at", durationS = "duration_s"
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
		takenGuessed = try c.decodeIfPresent(Bool.self, forKey: .takenGuessed) ?? false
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
	/// "Qua, 5 fev · 11:42": when it was taken, as the screens write it (`Labels.moment`). A guessed
	/// date shows its day alone.
	public var when: String { Labels.moment(moment, dayOnly: takenGuessed) }
	/// Still on its way or being optimized: show the low-res picture, it sharpens by itself.
	public var isPending: Bool { status != "ready" || processing == "pending" }
	/// For the grid: the square thumbnail, else the phone's preview.
	public var gridURL: String { thumbURL.isEmpty ? previewURL : thumbURL }
	/// For full screen: the optimized display version (photos, WebP) or the poster (videos). Never the
	/// original: the apps show only the server's optimized versions, and the original is only for
	/// saving to the phone. Until it's processed, the phone's preview or the thumbnail.
	public var fullURL: String {
		if isVideo { return firstNonEmpty(posterURL, previewURL, thumbURL) }
		return firstNonEmpty(displayURL, previewURL, thumbURL)
	}
	/// A quick picture to show under `fullURL` while it loads: the phone's preview, with the photo's own
	/// shape. Never the square thumbnail, which would stick out around a wide or tall photo.
	public var quickURL: String { previewURL }
	/// Can be saved to the phone: the original is in (`url` only comes with ready media).
	public var canSave: Bool { !url.isEmpty }
	/// The file name to save the original as: its own, else one made from the id and the type.
	public var saveName: String {
		let own = (originalName.split(separator: "/").last.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
		if !own.isEmpty { return own }
		let ext: String
		switch contentType.lowercased() {
		case "image/heic": ext = "heic"
		case "image/heif": ext = "heif"
		case "image/png": ext = "png"
		case "image/webp": ext = "webp"
		case "image/gif": ext = "gif"
		case "video/quicktime": ext = "mov"
		case "video/mp4": ext = "mp4"
		default: ext = isVideo ? "mp4" : "jpg"
		}
		return "\(id).\(ext)"
	}
	/// Width over height, when the server knows them (once processed).
	public var aspect: Double? {
		guard let width, let height, width > 0, height > 0 else { return nil }
		return Double(width) / Double(height)
	}
	/// What the video player opens: the optimized 720p MP4 (H.264, plays everywhere). Empty until the
	/// server has made it: never the original.
	public var playURL: String { videoURL }
	/// For covers: a screen-sized version when there is one.
	public var coverURL: String { firstNonEmpty(displayURL, posterURL, thumbURL, previewURL) }
}

func firstNonEmpty(_ values: String...) -> String { values.first { !$0.isEmpty } ?? "" }

/// The newest build of an app that people can install, and where from (`GET /api/app/release`).
public struct AppRelease: Codable, Hashable, Sendable {
	public var version: String
	/// What an app compares with its own build number (CFBundleVersion).
	public var build: Int
	/// Where to get it: on iOS, the app's page in TestFlight.
	public var url: String

	public init(version: String, build: Int, url: String) {
		self.version = version
		self.build = build
		self.url = url
	}

	/// This release, when it's newer than `build` and says where to get it.
	public func newer(than build: Int) -> AppRelease? { self.build > build && url.hasPrefix("https://") ? self : nil }
}

public struct Releases: Codable, Sendable {
	public var android: AppRelease
	public var ios: AppRelease
}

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
