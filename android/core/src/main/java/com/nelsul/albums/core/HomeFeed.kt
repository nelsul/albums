package com.nelsul.albums.core

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File

/**
 * The home feed: the photos and videos of every album the person is in, newest first, a page at a time
 * (like iOS's `HomeFeed`). The last first page is kept on disk, so the app opens on photos, with or
 * without a connection (their pictures come from the picture cache, by their path).
 */
object HomeFeed {
	private const val PAGE = 30
	/** The server's most per request. */
	private const val MOST = 500

	/** null until the first answer (or the saved page). */
	val items = MutableStateFlow<List<Media>?>(null)
	val loadingMore = MutableStateFlow(false)
	private var next: String? = null
	private var file: File? = null
	private var restored = false

	val hasMore get() = next != null

	@Serializable
	private data class Saved(val owner: String = "", val items: List<Media> = emptyList())

	fun init(context: Context) { file = File(context.cacheDir, "home-feed.json") }

	/** What the last launch saw, shown while the first answer is on its way. */
	suspend fun restore() {
		if (restored || items.value != null) return
		restored = true
		val f = file ?: return
		val session = TokenStore.token ?: return
		val saved = withContext(Dispatchers.IO) {
			runCatching { Http.json.decodeFromString<Saved>(f.readText()) }.getOrNull()?.takeIf { it.owner == Repo.fingerprint(session) }?.items
		}
		if (items.value == null && TokenStore.token == session && !saved.isNullOrEmpty()) items.value = saved
	}

	/**
	 * The top of the feed again: as much as is shown now (a like, a photo deleted or a new one show
	 * without the list jumping), a page at least.
	 */
	suspend fun load() {
		val session = TokenStore.token
		val page = Api.homeFeed(limit = (items.value?.size ?: 0).coerceIn(PAGE, MOST))
		if (TokenStore.token != session) return
		items.value = page.items
		next = page.next
		val f = file ?: return
		val first = Saved(Repo.fingerprint(session), page.items.take(PAGE))
		withContext(Dispatchers.IO) { if (TokenStore.token == session) runCatching { f.writeText(Http.json.encodeToString(Saved.serializer(), first)) } }
	}

	/** The next page, when the end of the list comes near. */
	suspend fun more() {
		val cursor = next ?: return
		val have = items.value ?: return
		if (loadingMore.value) return
		loadingMore.value = true
		try {
			val page = runCatching { Api.homeFeed(before = cursor) }.getOrNull() ?: return
			// The list may have been loaded again meanwhile: only a page that still continues it is added.
			if (next != cursor || items.value?.size != have.size) return
			val known = have.mapTo(HashSet()) { it.id }
			items.value = have + page.items.filter { it.id !in known }
			next = page.next
		} finally { loadingMore.value = false }
	}

	/** Changes one item in place (a like). */
	fun patch(id: String, change: (Media) -> Media) = items.update { l -> l?.map { if (it.id == id) change(it) else it } }

	/** An album deleted or left: its photos leave the feed. */
	fun forgetAlbum(albumId: String) = items.update { l -> l?.filter { it.albumId != albumId } }

	/** A photo deleted: gone from the feed too. */
	fun forget(id: String) = items.update { l -> l?.filter { it.id != id } }

	/** Signed out: the next person doesn't see this one's photos. */
	fun clear() {
		items.value = null
		next = null
		restored = false
		file?.delete()
	}
}
