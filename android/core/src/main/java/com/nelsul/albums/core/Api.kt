package com.nelsul.albums.core

import android.util.Log
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Response
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerialName
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

class ApiError(val status: Int, override val message: String) : Exception(message) {
	val isUnauthorized get() = status == 401
}

/**
 * HTTP for both services: the Albums API (api/API.md) and the account service (login). Both answer
 * errors as {"error": "..."} in Portuguese, ready to show. The session goes as a bearer token; the app
 * sends no Origin and no cookie, which the account service treats as a native app.
 */
object Http {
	val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true; encodeDefaults = false }
	val client: OkHttpClient = OkHttpClient.Builder()
		.connectTimeout(15, TimeUnit.SECONDS)
		.readTimeout(30, TimeUnit.SECONDS)
		.build()
	private val jsonType = "application/json".toMediaType()

	fun request(base: String, method: String, path: String, query: Map<String, String?> = emptyMap(), body: RequestBody? = null): Request {
		val url = (base.trimEnd('/') + path).toHttpUrl().newBuilder().apply { query.forEach { (k, v) -> if (v != null) addQueryParameter(k, v) } }.build()
		return Request.Builder()
			.url(url)
			.method(method, body ?: if (method == "POST" || method == "PUT" || method == "PATCH") ByteArray(0).toRequestBody() else null)
			.header("accept", "application/json")
			.apply { TokenStore.token?.let { header("authorization", "Bearer $it") } }
			.build()
	}

	private class Answer(val code: Int, val ok: Boolean, val text: String)

	/**
	 * Sends the request and reads the answer on OkHttp's threads. A screen that leaves cancels the call itself
	 * (not just stops waiting for it), and a call cancelled that way is never "Sem conexão".
	 */
	suspend fun execute(req: Request): String {
		val call = client.newCall(req)
		val r = try {
			suspendCancellableCoroutine<Answer> { cont ->
				cont.invokeOnCancellation { call.cancel() }
				call.enqueue(object : Callback {
					override fun onFailure(call: Call, e: IOException) = cont.resumeWithException(e)
					override fun onResponse(call: Call, response: Response) {
						val answer = try {
							response.use { Answer(it.code, it.isSuccessful, it.body.string()) }
						} catch (e: IOException) {
							cont.resumeWithException(e)
							return
						}
						cont.resume(answer)
					}
				})
			}
		} catch (e: IOException) {
			currentCoroutineContext().ensureActive()
			Log.w("Http", "${req.method} ${req.url.encodedPath} failed: ${e.message}")
			throw ApiError(0, "Sem conexão. Tente de novo em instantes.")
		}
		if (!r.ok) {
			val message = runCatching { json.parseToJsonElement(r.text).jsonObject["error"]?.jsonPrimitive?.content }.getOrNull()
			throw ApiError(r.code, message ?: "Algo deu errado (${r.code}).")
		}
		return r.text
	}

	inline fun <reified B> jsonBody(body: B): RequestBody = json.encodeToString(body).toRequestBody("application/json".toMediaType())
}

/** The Albums API. */
object Api {
	val base: String = BuildConfig.API_BASE_URL

	/** Read off the main thread: a page of 500 photos is a big answer. */
	suspend inline fun <reified T> get(path: String, query: Map<String, String?> = emptyMap()): T {
		val text = Http.execute(Http.request(base, "GET", path, query))
		return kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { Http.json.decodeFromString(text) }
	}

	suspend inline fun <reified B, reified T> post(path: String, body: B): T =
		Http.json.decodeFromString(Http.execute(Http.request(base, "POST", path, body = Http.jsonBody(body))))

	suspend inline fun <reified T> postEmpty(path: String): T =
		Http.json.decodeFromString(Http.execute(Http.request(base, "POST", path)))

	suspend fun delete(path: String) { Http.execute(Http.request(base, "DELETE", path)) }

	suspend fun me(): Person = get("/api/me")
	suspend fun syncMe(): Person = postEmpty("/api/me/sync")
	suspend fun albums(): List<Album> = get("/api/albums")
	suspend fun album(id: String): Album = get("/api/albums/$id")
	suspend fun createAlbum(a: NewAlbum): Album = post("/api/albums", a)
	/** Owner only: the album, its photos and videos, gone for everyone. */
	suspend fun deleteAlbum(id: String) = delete("/api/albums/$id")
	suspend fun members(albumId: String): List<Member> = get("/api/albums/$albumId/members")
	/** The owner removes someone, or I leave (my own id). */
	suspend fun removeMember(albumId: String, userId: String) = delete("/api/albums/$albumId/members/$userId")
	suspend fun feed(albumId: String, before: String? = null, limit: Int = 60): Feed {
		val asked = android.os.SystemClock.elapsedRealtime()
		return get<Feed>("/api/albums/$albumId/media", mapOf("before" to before, "limit" to limit.toString())).also { it.at = asked }
	}
	/** The photos and videos of every album I'm in, newest moment first (`GET /api/feed`). */
	/** Which build of each app is the newest. */
	suspend fun release(): Releases = get("/api/app/release")
	suspend fun homeFeed(before: String? = null, limit: Int = 30): Feed = get("/api/feed", mapOf("before" to before, "limit" to limit.toString()))
	suspend fun media(id: String): Media = get("/api/media/$id")
	suspend fun deleteMedia(id: String) = delete("/api/media/$id")
	@Serializable private data class Caption(val caption: String)
	/** Only whoever sent it; up to 2000 characters. */
	suspend fun setCaption(id: String, caption: String): Media = Http.json.decodeFromString(
		Http.execute(Http.request(base, "PATCH", "/api/media/$id", body = Http.jsonBody(Caption(caption)))))

	@Serializable private data class Unread(val unread: Int = 0)
	@Serializable private data class CoverMedia(@SerialName("media_id") val mediaId: String)

	suspend fun notifications(before: String? = null): Notifications = get("/api/notifications", mapOf("before" to before))
	suspend fun unreadNotifications(): Int = get<Unread>("/api/notifications/unread").unread
	suspend fun readNotifications() { Http.execute(Http.request(base, "POST", "/api/notifications/read")) }

	/** The owner's cover: one of the album's photos, a photo of its own (JPEG), or automatic. */
	suspend fun setCover(albumId: String, mediaId: String): Album = Http.json.decodeFromString(
		Http.execute(Http.request(base, "PUT", "/api/albums/$albumId/cover", body = Http.jsonBody(CoverMedia(mediaId)))))
	suspend fun setCoverPhoto(albumId: String, jpeg: ByteArray): Album = Http.json.decodeFromString(
		Http.execute(Http.request(base, "PUT", "/api/albums/$albumId/cover", body = jpeg.toRequestBody("image/jpeg".toMediaType()))))
	suspend fun clearCover(albumId: String): Album = Http.json.decodeFromString(Http.execute(Http.request(base, "DELETE", "/api/albums/$albumId/cover")))

	@Serializable data class NewComment(val body: String)
	suspend fun like(mediaId: String): LikeState = Http.json.decodeFromString(Http.execute(Http.request(base, "PUT", "/api/media/$mediaId/like")))
	suspend fun unlike(mediaId: String): LikeState = Http.json.decodeFromString(Http.execute(Http.request(base, "DELETE", "/api/media/$mediaId/like")))
	suspend fun likes(mediaId: String): List<Person> = get("/api/media/$mediaId/likes")
	suspend fun comments(mediaId: String): List<Comment> = get("/api/media/$mediaId/comments")
	suspend fun comment(mediaId: String, body: String): Comment = post("/api/media/$mediaId/comments", NewComment(body))
	suspend fun deleteComment(id: String) = delete("/api/comments/$id")
	suspend fun invite(code: String): InvitePreview = get("/api/invites/${code.trim()}")
	/** In at once (already in, or invited), or a request the owner has to approve. */
	suspend fun join(code: String): JoinResult {
		val text = Http.execute(Http.request(base, "POST", "/api/invites/${code.trim()}/join"))
		val obj = Http.json.parseToJsonElement(text).jsonObject
		return if ("album_id" in obj) JoinResult(null, Http.json.decodeFromString<InvitePreview>(text))
		else JoinResult(Http.json.decodeFromString<Album>(text), null)
	}

	/** Albums I'm invited to and albums I asked to join. */
	suspend fun waiting(): List<InvitePreview> = get("/api/albums/waiting")
	suspend fun acceptInvite(albumId: String): Album = postEmpty("/api/albums/$albumId/invite/accept")
	suspend fun declineInvite(albumId: String) { Http.execute(Http.request(base, "POST", "/api/albums/$albumId/invite/decline")) }
	suspend fun withdrawRequest(albumId: String) = delete("/api/albums/$albumId/request")

	/** The owner's side: invites not answered yet, and requests to join. */
	suspend fun albumWaiting(albumId: String): AlbumWaiting = get("/api/albums/$albumId/invites")
	suspend fun inviteFriend(albumId: String, accountId: String): InviteResult = post("/api/albums/$albumId/invites", InviteBody(accountId))
	suspend fun cancelInvite(albumId: String, userId: String) = delete("/api/albums/$albumId/invites/$userId")
	suspend fun approve(albumId: String, userId: String): Member = postEmpty("/api/albums/$albumId/requests/$userId/approve")
	suspend fun decline(albumId: String, userId: String) = delete("/api/albums/$albumId/requests/$userId")
	suspend fun forgetSession() { runCatching { Http.execute(Http.request(base, "POST", "/api/session/forget")) } }
}

/** Login at the account service (github.com/nelsul/accounts): an email code, then a session token. */
object Accounts {
	val base: String = BuildConfig.ACCOUNTS_BASE_URL

	@Serializable private data class CodeRequest(val email: String, val app: String = "albums")
	@Serializable private data class Verify(val email: String, val code: String)
	@Serializable private data class Verified(@SerialName("session_token") val sessionToken: String = "")

	suspend fun requestCode(email: String) {
		Http.execute(Http.request(base, "POST", "/api/auth/request-code", body = Http.jsonBody(CodeRequest(email.trim()))))
	}

	/** Checks the code and keeps the session. */
	suspend fun verify(email: String, code: String) {
		val v: Verified = Http.json.decodeFromString(Http.execute(Http.request(base, "POST", "/api/auth/verify", body = Http.jsonBody(Verify(email.trim(), code.trim())))))
		if (v.sessionToken.isEmpty()) throw ApiError(0, "O login não devolveu uma sessão. Atualize o app.")
		TokenStore.save(v.sessionToken)
	}

	/** Ends the session at the account service and here. */
	suspend fun logout() {
		Api.forgetSession()
		runCatching { Http.execute(Http.request(base, "POST", "/api/auth/logout")) }
		TokenStore.clear()
	}
}

@Serializable
data class InviteBody(@SerialName("account_id") val accountId: String)
