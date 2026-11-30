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
	Other("other", "Outro");

	companion object {
		fun of(id: String) = entries.firstOrNull { it.id == id } ?: Other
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
) {
	val albumKind get() = AlbumKind.of(kind)
	val isOwner get() = role == "owner"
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
)

@Serializable
data class Media(
	val id: String,
	@SerialName("album_id") val albumId: String,
	val kind: String,
	@SerialName("content_type") val contentType: String = "",
	@SerialName("size_bytes") val sizeBytes: Long = 0,
	@SerialName("original_name") val originalName: String = "",
	@SerialName("taken_at") val takenAt: String? = null,
	@SerialName("created_at") val createdAt: String = "",
	val status: String = "ready",
	val uploader: Person,
	val url: String = "",
) {
	val isVideo get() = kind == "video"
	/** When it happened: when taken, else when sent. */
	val moment get() = takenAt ?: createdAt
}

@Serializable
data class Feed(val items: List<Media> = emptyList(), val next: String? = null)
