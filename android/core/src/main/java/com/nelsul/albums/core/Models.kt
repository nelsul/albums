package com.nelsul.albums.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// The shapes of api/API.md. Fields are only added on the server, never renamed or removed,
// so unknown fields are ignored and new ones get defaults.

@Serializable
data class Person(
	val id: String,
	val name: String = "",
	val handle: String = "",
	@SerialName("avatar_url") val avatarUrl: String = "",
)

/** The kinds of album. Each one has its own look inside the album. */
enum class AlbumKind(val id: String, val label: String) {
	Trip("trip", "Viagem"),
	Wedding("wedding", "Casamento"),
	Birthday("birthday", "Aniversário"),
	DayOut("day_out", "Rolê de dia"),
	NightOut("night_out", "Rolê de noite"),
	Christmas("christmas", "Natal"),
	Other("other", "Outro");

	companion object {
		/** Kinds this app doesn't know yet (added on the server later) show as Other. */
		fun of(id: String) = entries.firstOrNull { it.id == id } ?: Other

		/** The kinds this app knows, as edits send them in `X-Albums-Kinds` (api/API.md). */
		val known get() = entries.joinToString(",") { it.id }
	}
}

@Serializable
data class Album(
	val id: String,
	val kind: String,
	val title: String,
	val place: String = "",
	@SerialName("starts_on") val startsOn: String? = null,
	@SerialName("ends_on") val endsOn: String? = null,
	@SerialName("invite_code") val inviteCode: String = "",
	val role: String = "member",
	@SerialName("member_count") val memberCount: Int = 1,
	@SerialName("created_by") val createdBy: String = "",
	/** The cover the owner chose (signed), empty for automatic (the newest photo). */
	@SerialName("cover_url") val coverUrl: String = "",
	@SerialName("cover_media_id") val coverMediaId: String? = null,
	/** The newest ready photo (signed), "" when there's none: the automatic cover. Null from older servers. */
	@SerialName("auto_cover_url") val autoCoverUrl: String? = null,
) {
	val albumKind get() = AlbumKind.of(kind)
	val isOwner get() = role == "owner"

	/**
	 * The `kind` an edit sends: null unless the owner picked another kind. A kind this app doesn't know shows
	 * as Other, so leaving the picker there keeps it.
	 */
	fun kindChange(picked: AlbumKind): String? = picked.takeIf { it != albumKind }?.id
}

@Serializable
data class NewAlbum(
	val kind: String,
	val title: String,
	val place: String = "",
	@SerialName("starts_on") val startsOn: String? = null,
	@SerialName("ends_on") val endsOn: String? = null,
)

@Serializable
data class Member(
	val id: String,
	val name: String = "",
	val handle: String = "",
	@SerialName("avatar_url") val avatarUrl: String = "",
	val role: String = "member",
)

@Serializable
data class InvitePreview(
	@SerialName("album_id") val albumId: String,
	val kind: String,
	val title: String,
	val place: String = "",
	@SerialName("starts_on") val startsOn: String? = null,
	@SerialName("ends_on") val endsOn: String? = null,
	@SerialName("member_count") val memberCount: Int = 1,
	val owner: Person,
	@SerialName("is_member") val isMember: Boolean = false,
	/** The chosen cover, else the newest photo: all someone outside sees of the album. */
	@SerialName("cover_url") val coverUrl: String = "",
	/** member, invited (waiting for my answer), requested (waiting for the owner), or "". */
	val state: String = "",
	/** In my waiting list: who invited me, and since when. */
	@SerialName("invited_by") val invitedBy: Person? = null,
	val since: String? = null,
) {
	val isInvited get() = state == "invited"
	val isRequested get() = state == "requested"
}

/** Someone the owner invited, or someone asking to join (the owner's side). */
@Serializable
data class Waiting(
	val id: String,
	val name: String = "",
	val handle: String = "",
	@SerialName("avatar_url") val avatarUrl: String = "",
	@SerialName("invited_by") val invitedBy: Person? = null,
	val since: String = "",
)

@Serializable
data class AlbumWaiting(val invited: List<Waiting> = emptyList(), val requests: List<Waiting> = emptyList())

@Serializable
data class InviteResult(val person: Person, val state: String)

/** What the code did: I'm in ([album]), or I asked the owner ([requested]). */
data class JoinResult(val album: Album?, val requested: InvitePreview?)

@Serializable
data class Media(
	val id: String,
	@SerialName("album_id") val albumId: String,
	val kind: String,
	@SerialName("content_type") val contentType: String = "",
	@SerialName("size_bytes") val sizeBytes: Long = 0,
	@SerialName("original_name") val originalName: String = "",
	@SerialName("taken_at") val takenAt: String? = null,
	/** [takenAt] is the album's first day at noon, the server's guess: the file had no date (api/API.md). */
	@SerialName("taken_guessed") val takenGuessed: Boolean = false,
	@SerialName("created_at") val createdAt: String = "",
	val status: String = "ready",
	val uploader: Person,
	/** The original. */
	val url: String = "",
	/** The optimized versions (api/API.md): pending, done or failed. */
	val processing: String = "pending",
	val width: Int? = null,
	val height: Int? = null,
	@SerialName("duration_s") val durationS: Double? = null,
	/** A ~24 px JPEG as a data: URI, shown blurred until something better loads. */
	val placeholder: String = "",
	@SerialName("thumb_url") val thumbUrl: String = "",
	@SerialName("display_url") val displayUrl: String = "",
	@SerialName("poster_url") val posterUrl: String = "",
	@SerialName("video_url") val videoUrl: String = "",
	/** The low-res picture the uploader's phone sent while the original travels. */
	@SerialName("preview_url") val previewUrl: String = "",
	/** What the sender wrote about it, and where it was taken (null when unknown). */
	val caption: String = "",
	val lat: Double? = null,
	val lng: Double? = null,
	/** Everyone's likes and comments; [liked]: whether I liked it. */
	@SerialName("like_count") val likeCount: Int = 0,
	val liked: Boolean = false,
	@SerialName("comment_count") val commentCount: Int = 0,
	/** When this phone last changed it (elapsed realtime; not from the API): a refresh that left earlier doesn't undo it. */
	@kotlinx.serialization.Transient val likedAt: Long = 0,
) {
	val isVideo get() = kind == "video"
	/** When it happened: when taken, else when sent. */
	val moment get() = takenAt ?: createdAt
	/** "Qua, 5 fev · 11:42": when it was taken, as the screens write it. A guessed date shows its day alone. */
	val whenText get() = formatMoment(moment, dayOnly = takenGuessed)
	/** Still on its way or being optimized: show the low-res picture, it sharpens by itself. */
	val isPending get() = status != "ready" || processing == "pending"

	/** For the grid: the square thumbnail, else the phone's preview. */
	val gridUrl get() = thumbUrl.ifEmpty { previewUrl }
	/**
	 * For full screen: the optimized display version (photos, WebP) or the poster (videos). Never the original:
	 * the apps show only the server's optimized versions, the original is only for saving. Until it's processed,
	 * the phone's preview or the thumbnail.
	 */
	val fullUrl get() = if (isVideo) posterUrl.ifEmpty { previewUrl.ifEmpty { thumbUrl } } else displayUrl.ifEmpty { previewUrl.ifEmpty { thumbUrl } }
	/**
	 * A quick picture to show under [fullUrl] while it loads: the phone's preview, with the photo's own shape.
	 * Never the square thumbnail, which would stick out around a wide or tall photo.
	 */
	val quickUrl get() = previewUrl
	/** What a video player opens: the optimized 720p MP4. Empty until the server has made it: never the original. */
	val playUrl get() = videoUrl
	/** For covers: a screen-sized version when there is one. */
	val coverUrl get() = displayUrl.ifEmpty { posterUrl.ifEmpty { thumbUrl.ifEmpty { previewUrl } } }
	/** Can be saved to the phone: the original is in (`url` only comes with ready media). */
	val canSave get() = url.isNotEmpty()
	/** The file name to save the original as: its own, else one made from the id and the type. */
	val saveName: String get() {
		val own = originalName.substringAfterLast('/').trim()
		if (own.isNotEmpty()) return own
		val ext = when (contentType.lowercase()) {
			"image/heic" -> "heic"; "image/heif" -> "heif"; "image/png" -> "png"; "image/webp" -> "webp"; "image/gif" -> "gif"
			"video/quicktime" -> "mov"; "video/mp4" -> "mp4"
			else -> if (isVideo) "mp4" else "jpg"
		}
		return "$id.$ext"
	}
	val aspect get() = if (width != null && height != null && width > 0 && height > 0) width.toFloat() / height else null
}

@Serializable
data class Comment(
	val id: String,
	@SerialName("media_id") val mediaId: String = "",
	val author: Person,
	val body: String,
	@SerialName("created_at") val createdAt: String = "",
)

@Serializable
data class LikeState(@SerialName("like_count") val likeCount: Int = 0, val liked: Boolean = false)

/** The newest build of an app that people can install, and where from (`GET /api/app/release`). */
@Serializable
data class AppRelease(val version: String = "", val build: Int = 0, val url: String = "")

@Serializable
data class Releases(val android: AppRelease = AppRelease(), val ios: AppRelease = AppRelease())

@Serializable
data class Feed(val items: List<Media> = emptyList(), val next: String? = null) {
	/** When it was asked for (elapsed realtime; not from the API). */
	@kotlinx.serialization.Transient var at: Long = 0
}

/** Something that happened that I should know (api/API.md "Notifications"). [text] is ready to show. */
@Serializable
data class Notification(
	val id: String,
	val kind: String = "",
	val text: String = "",
	val actor: Person,
	/** Empty for kinds not about an album (a friend request). */
	@SerialName("album_id") val albumId: String = "",
	@SerialName("album_title") val albumTitle: String = "",
	@SerialName("media_id") val mediaId: String? = null,
	@SerialName("thumb_url") val thumbUrl: String = "",
	val count: Int = 1,
	@SerialName("created_at") val createdAt: String = "",
	val read: Boolean = false,
)

@Serializable
data class Notifications(val items: List<Notification> = emptyList(), val next: String? = null, val unread: Int = 0)
