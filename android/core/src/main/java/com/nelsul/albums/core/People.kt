package com.nelsul.albums.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.RequestBody.Companion.toRequestBody

// Profiles and friends live in the shared account service (github.com/nelsul/accounts), the same for
// every nelsul.com app: changing the photo or a friend here changes it in Cotinha and Games Night too.
// It knows people by its own account ids and by @, not by the Albums ids, so the app goes by @.

/** The logged-in person, as the account service has them. */
@Serializable
data class AccountMe(
	val id: String,
	val email: String = "",
	val name: String = "",
	val handle: String = "",
	@SerialName("avatar_url") val avatarUrl: String = "",
) {
	/** A new account (the account service creates it with just the email) still needs a name and an @. */
	val needsProfile get() = name.isBlank() || handle.isEmpty()
}

/** The @ rule of the account service: 3 to 20 lowercase letters, digits, dot or underscore. */
object Handles {
	private val rule = Regex("^[a-z0-9._]{3,20}$")

	fun isValid(h: String) = rule.matches(h)

	/** What people may type: the @ dropped, lowercase, only allowed characters, at most 20. */
	fun clean(raw: String) = raw.trim().removePrefix("@").lowercase().filter { it in 'a'..'z' || it in '0'..'9' || it == '.' || it == '_' }.take(20)

	/** A first suggestion for a new account, from the name ("Ana Lúcia" → "analucia"), else the email. */
	fun suggestion(name: String, email: String): String {
		val folded = java.text.Normalizer.normalize(name, java.text.Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "")
		var s = clean(folded.replace(" ", ""))
		if (s.length < 3) s = clean(email.substringBefore("@"))
		return if (s.length >= 3) s else ""
	}
}

/** Someone else, as the account service shows them. */
@Serializable
data class PublicUser(
	val id: String,
	val name: String = "",
	val handle: String = "",
	@SerialName("avatar_url") val avatarUrl: String = "",
)

/** How I relate to someone: self, friend, request_sent, request_received or none. */
enum class Relation(val id: String) {
	Self("self"), Friend("friend"), RequestSent("request_sent"), RequestReceived("request_received"), None("none");

	companion object {
		fun of(id: String) = entries.firstOrNull { it.id == id } ?: None
	}
}

@Serializable
data class UserWithRelation(
	val id: String,
	val name: String = "",
	val handle: String = "",
	@SerialName("avatar_url") val avatarUrl: String = "",
	val relation: String = "none",
) {
	val rel get() = Relation.of(relation)
	val user get() = PublicUser(id, name, handle, avatarUrl)
}

@Serializable
data class FriendRequest(val id: String, val user: PublicUser, @SerialName("created_at") val createdAt: String = "")

@Serializable
data class FriendRequests(val incoming: List<FriendRequest> = emptyList(), val outgoing: List<FriendRequest> = emptyList())

@Serializable
data class HandleCheck(val handle: String = "", val valid: Boolean = false, val available: Boolean = false)

object People {
	private val base get() = Accounts.base

	@Serializable private data class NameEdit(val name: String)
	@Serializable private data class HandleEdit(val handle: String)
	@Serializable private data class SendRequest(val handle: String)
	@Serializable private data class RelationOut(val relation: String = "none")

	private suspend inline fun <reified T> get(path: String, query: Map<String, String?> = emptyMap()): T =
		Http.json.decodeFromString(Http.execute(Http.request(base, "GET", path, query)))

	private suspend inline fun <reified B, reified T> send(method: String, path: String, body: B): T =
		Http.json.decodeFromString(Http.execute(Http.request(base, method, path, body = Http.jsonBody(body))))

	suspend fun me(): AccountMe = get("/api/me")
	suspend fun setName(name: String): AccountMe = send("PATCH", "/api/me", NameEdit(name))
	suspend fun setHandle(handle: String): AccountMe = send("PATCH", "/api/me", HandleEdit(handle))
	suspend fun checkHandle(handle: String): HandleCheck = get("/api/handles/available", mapOf("handle" to handle))

	/** A new photo (JPEG bytes). The account service resizes it. */
	suspend fun setAvatar(jpeg: ByteArray): AccountMe {
		val body = MultipartBody.Builder().setType(MultipartBody.FORM)
			.addFormDataPart("file", "avatar.jpg", jpeg.toRequestBody("image/jpeg".toMediaType())).build()
		return Http.json.decodeFromString(Http.execute(Http.request(base, "POST", "/api/me/avatar", body = body)))
	}

	suspend fun removeAvatar(): AccountMe = Http.json.decodeFromString(Http.execute(Http.request(base, "DELETE", "/api/me/avatar")))

	suspend fun friends(): List<PublicUser> = get("/api/friends")
	suspend fun requests(): FriendRequests = get("/api/friend-requests")
	suspend fun search(q: String): List<UserWithRelation> = get("/api/users/search", mapOf("q" to q))
	suspend fun byHandle(handle: String): UserWithRelation = get("/api/users/by-handle/${handle.trim().removePrefix("@")}")

	/** Asks to be friends. Answers the new relation (friend when they had already asked me). */
	suspend fun requestFriend(handle: String): Relation = Relation.of(send<SendRequest, RelationOut>("POST", "/api/friend-requests", SendRequest(handle)).relation)

	suspend fun accept(requestId: String) { Http.execute(Http.request(base, "POST", "/api/friend-requests/$requestId/accept")) }
	suspend fun decline(requestId: String) { Http.execute(Http.request(base, "POST", "/api/friend-requests/$requestId/decline")) }
	suspend fun cancel(requestId: String) { Http.execute(Http.request(base, "POST", "/api/friend-requests/$requestId/cancel")) }
	suspend fun unfriend(accountId: String) { Http.execute(Http.request(base, "DELETE", "/api/friends/$accountId")) }
}
