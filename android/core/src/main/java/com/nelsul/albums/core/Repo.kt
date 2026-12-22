package com.nelsul.albums.core

import android.content.Context
import android.os.SystemClock
import android.util.Log
import com.nelsul.albums.core.Feeds.mergeTop
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** What the screens show, kept for the life of the process so going back is instant. */
object Repo {
	val me = MutableStateFlow<Person?>(null)
	val albums = MutableStateFlow<List<Album>?>(null)
	/** The newest photo of each album: its cover unless the owner chose one (see [coverOf]). */
	val covers = MutableStateFlow<Map<String, String>>(emptyMap())
	/** Unread notifications, for the bell. */
	val unread = MutableStateFlow(0)
	/** Albums I'm invited to, and albums I asked to join: only their cover, name and owner. */
	val waiting = MutableStateFlow<List<InvitePreview>>(emptyList())

	suspend fun loadWaiting() { waiting.value = Api.waiting() }

	/** A newer build of this app to install, when there is one: the home screen says so. */
	val update = MutableStateFlow<AppRelease?>(null)

	/** Asks the server which build is the newest; [build] is this app's versionCode. */
	suspend fun checkUpdate(build: Int) { update.value = newer(Api.release().android, build) }

	/** The release, when it's newer than [build] and says where to get it. */
	fun newer(release: AppRelease, build: Int): AppRelease? = release.takeIf { it.build > build && it.url.startsWith("https://") }
	/** Each album's photos and videos, newest moment first. */
	val feeds = MutableStateFlow<Map<String, List<Media>>>(emptyMap())

	/** Me at the account service. A new account has only its email until it picks a name and an @. */
	val account = MutableStateFlow<AccountMe?>(null)

	/** Who I am at the account service; answers whether the profile still needs setting up. */
	suspend fun loadAccount(): Boolean {
		val a = People.me()
		account.value = a
		return a.needsProfile
	}

	/** Friends and friend requests, from the account service. */
	val friends = MutableStateFlow<List<PublicUser>?>(null)
	val requests = MutableStateFlow(FriendRequests())

	suspend fun loadPeople() = coroutineScope {
		val f = async { People.friends() }
		val r = async { People.requests() }
		friends.value = f.await()
		requests.value = r.await()
	}

	/** Friendship changes go to the account service, then the lists are fetched again. */
	suspend fun befriend(handle: String): Relation = People.requestFriend(handle).also { runCatching { loadPeople() } }
	suspend fun accept(requestId: String) { People.accept(requestId); runCatching { loadPeople() } }
	suspend fun decline(requestId: String) { People.decline(requestId); runCatching { loadPeople() } }
	suspend fun cancel(requestId: String) { People.cancel(requestId); runCatching { loadPeople() } }
	suspend fun unfriend(accountId: String) { People.unfriend(accountId); runCatching { loadPeople() } }

	/** After a profile change at the account service: copy it into Albums now. */
	suspend fun refreshMe() {
		me.value = Api.syncMe()
	}

	/**
	 * Deletes an album for everyone (only its owner can) and forgets it on this phone: its uploads
	 * under way, its photos in the feed, what was kept of it.
	 */
	suspend fun eraseAlbum(id: String) {
		Api.deleteAlbum(id)
		com.nelsul.albums.core.upload.Uploads.dropAlbum(id)
		dropAlbum(id)
	}

	/** I left an album, or it's gone: forget it here. */
	fun dropAlbum(id: String) {
		HomeFeed.forgetAlbum(id)
		albums.update { l -> l?.filterNot { it.id == id } }
		// What was kept of it on this phone goes with it.
		KeptPhotos.pruneAlbums((albums.value ?: emptyList()).mapTo(HashSet()) { it.id })
		feeds.update { it - id }
		covers.update { it - id }
	}

	/** The home screen as last seen, so a launch shows it at once (refreshed behind). */
	@Serializable
	private data class HomeSnapshot(
		val me: Person? = null, val albums: List<Album> = emptyList(), val covers: Map<String, String> = emptyMap(), val waiting: List<InvitePreview> = emptyList(),
		/** Whose home it is (a hash of the session): another person's is never shown. */
		val owner: String = "",
	)

	internal fun fingerprint(session: String?) = session?.let {
		java.security.MessageDigest.getInstance("SHA-256").digest(it.toByteArray()).take(12).joinToString("") { b -> "%02x".format(b) }
	}.orEmpty()

	private var homeFile: File? = null

	/** At launch, with a session: the home screen from the last time, before the network answers. */
	fun restore(context: Context) {
		HomeFeed.init(context)
		KeptPhotos.init(context)
		val f = File(context.noBackupFilesDir, "home.json").also { homeFile = it }
		if (TokenStore.token == null || !f.exists()) return
		runCatching { Http.json.decodeFromString<HomeSnapshot>(f.readText()) }
			.onFailure { Log.w("Repo", "unreadable home cache", it); f.delete() }
			.getOrNull()?.takeIf { it.owner == fingerprint(TokenStore.token) }?.let { h ->
				if (albums.value == null) albums.value = h.albums
				if (me.value == null) me.value = h.me
				covers.update { h.covers + it }
				if (waiting.value.isEmpty()) waiting.value = h.waiting
			}
	}

	private suspend fun saveHome(session: String?) {
		val f = homeFile ?: return
		val h = HomeSnapshot(me.value, albums.value ?: return, covers.value, waiting.value, fingerprint(session))
		withContext(Dispatchers.IO) {
			// Not after a sign-out that happened meanwhile (it deleted the file).
			if (same(session)) runCatching { f.writeText(Http.json.encodeToString(h)) }
		}
	}

	/** Answers from a session that ended meanwhile (signed out, or another person signed in) are dropped. */
	private fun same(session: String?) = session != null && TokenStore.token == session

	suspend fun loadHome() = coroutineScope {
		val session = TokenStore.token
		val meJob = async { runCatching { Api.me() }.getOrNull() }
		val waitingJob = async { runCatching { Api.waiting() }.getOrNull() }
		val list = Api.albums()
		if (!same(session)) return@coroutineScope
		albums.value = list
		// Photos kept of an album the person left (or of another account's) go.
		KeptPhotos.pruneAlbums(list.mapTo(HashSet()) { it.id })
		meJob.await()?.let { if (same(session)) { me.value = it; com.nelsul.albums.core.upload.Uploads.claim(it.id) } }
		launch { runCatching { Api.unreadNotifications() }.getOrNull()?.let { if (same(session)) unread.value = it } }
		// Automatic covers come with each album; only an older server needs one small request per album.
		list.filter { it.autoCoverUrl == null && it.id !in covers.value && it.coverUrl.isEmpty() }.map { a ->
			async { runCatching { Api.feed(a.id, limit = 1).items.firstOrNull()?.coverUrl?.takeIf { it.isNotEmpty() } }.getOrNull()?.let { a.id to it } }
		}.awaitAll().filterNotNull().let { found -> if (found.isNotEmpty() && same(session)) covers.update { it + found } }
		waitingJob.await()?.let { if (same(session)) waiting.value = it }
		if (same(session)) saveHome(session)
	}

	suspend fun loadAlbum(id: String): Album {
		val session = TokenStore.token
		val a = Api.album(id)
		// Opened by a link or a notification right after signing in, before the home loaded: the list comes with
		// it (the album is shown from the list, and without one it stayed on "Carregando…").
		if (albums.value == null) {
			val list = Api.albums()
			if (same(session)) albums.compareAndSet(null, list)
		}
		// And who I am: what I may do with my own photos (the caption, deleting) depends on it.
		if (me.value == null) try {
			val mine = Api.me()
			if (same(session)) { me.value = mine; com.nelsul.albums.core.upload.Uploads.claim(mine.id) }
		} catch (e: ApiError) { if (e.isUnauthorized) throw e }
		if (same(session)) albums.update { list -> list?.let { l -> if (l.any { it.id == id }) l.map { if (it.id == id) a else it } else listOf(a) + l } }
		return a
	}

	/** How many items one request brings (the API's maximum; older servers allow 100). */
	private var page = 500

	/** One page, falling back to 100 per page once on an older server (it answers 400 above that). */
	private suspend fun feedPage(albumId: String, before: String? = null): Feed = try {
		Api.feed(albumId, before = before, limit = page)
	} catch (e: ApiError) {
		if (e.status != 400 || page == 100) throw e
		page = 100
		Api.feed(albumId, before = before, limit = page)
	}

	/** When each album's feed was last loaded whole (elapsed realtime), and last looked at for changes. */
	private val loadedAt = mutableMapOf<String, Long>()
	private val lookedAt = mutableMapOf<String, Long>()

	/**
	 * Opening an album: the first time, the whole feed; back within a minute (from a photo, from its people),
	 * nothing; later, a light look at the top (new photos) instead of every page again.
	 */
	suspend fun openFeed(albumId: String) {
		// The list kept on this phone shows at once, before the server answers (and it's all there is
		// without the network).
		if (feeds.value[albumId] == null) KeptPhotos.savedFeed(albumId)?.let { saved ->
			if (feeds.value[albumId] == null && saved.isNotEmpty()) feeds.update { it + (albumId to saved) }
		}
		val at = loadedAt[albumId]
		when {
			feeds.value[albumId] == null || at == null -> loadFeed(albumId)
			SystemClock.elapsedRealtime() - at < 60_000 -> Unit
			// The top, plus what was still sharpening wherever it is (an older date puts it past the first page).
			else -> refreshFeed(albumId, feeds.value[albumId].orEmpty().filter { it.isPending && it.processing != "failed" }.take(50).map { it.id }, force = true)
		}
	}

	/**
	 * The whole album, newest moment first. The first page shows at once and the rest follows in one go
	 * once complete (not page by page: each change redraws the grid). When the album is already on screen,
	 * the new list replaces it once complete.
	 */
	/**
	 * Feeds being loaded: a second load of the same album waits for the first instead of asking again. The
	 * load belongs to no screen (a photo opened over its album, then left, would cancel the album's load
	 * too): each screen only stops waiting for it.
	 */
	private val loading = java.util.concurrent.ConcurrentHashMap<String, kotlinx.coroutines.Deferred<Unit>>()
	private val loads = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.Main.immediate)

	suspend fun loadFeed(albumId: String) {
		val load = loading[albumId]?.takeIf { it.isActive } ?: loads.async { loadFeedNow(albumId) }.also { d ->
			loading[albumId] = d
			d.invokeOnCompletion { loading.remove(albumId, d) }
		}
		load.await()
	}

	private suspend fun loadFeedNow(albumId: String) {
		val session = TokenStore.token
		val showing = feeds.value[albumId] != null
		val all = mutableListOf<Media>()
		var next: String? = null
		do {
			val p = feedPage(albumId, before = next)
			all += p.items
			next = p.next
			if (!showing && all.size == p.items.size && next != null && same(session)) feeds.update { it + (albumId to all.toList()) }
		} while (next != null)
		if (!same(session)) return
		feeds.update { it + (albumId to all.toList()) }
		// The whole album is known: what's kept of photos no longer in it goes, and the list is kept.
		KeptPhotos.prune(albumId, all.mapTo(HashSet()) { it.id })
		KeptPhotos.saveFeed(all.toList(), albumId)
		loadedAt[albumId] = SystemClock.elapsedRealtime()
		lookedAt[albumId] = loadedAt.getValue(albumId)
		all.firstOrNull { it.coverUrl.isNotEmpty() }?.let { m -> covers.update { it + (albumId to m.coverUrl) } }
	}

	/**
	 * A light look for what changed while the album is open: the first page (where new photos land), merged
	 * into what's loaded (off the main thread), plus these items, all at once (this phone's uploads, wherever
	 * their date puts them). Without [items], at most every 30 seconds.
	 */
	suspend fun refreshFeed(albumId: String, items: Collection<String> = emptyList(), force: Boolean = false) {
		if (feeds.value[albumId] == null) return loadFeed(albumId)
		val now = SystemClock.elapsedRealtime()
		if (!force && items.isEmpty() && lookedAt[albumId]?.let { now - it < 30_000 } == true) return
		val session = TokenStore.token
		// A light look: the top 100 (new photos land there), not a whole page of 500 every few seconds.
		val p = Api.feed(albumId, limit = 100)
		val extra = coroutineScope {
			items.filter { id -> p.items.none { it.id == id && !it.isPending } }
				.map { id -> async { runCatching { Api.media(id) }.getOrNull() } }.awaitAll().filterNotNull()
		}
		// Merged against the feed as it is when writing: a like or a deletion made meanwhile isn't undone.
		repeat(3) {
			if (!same(session)) return
			val base = feeds.value[albumId] ?: return
			val gone = forgotten.filterValues { SystemClock.elapsedRealtime() - it < 120_000 }.keys
			val result = withContext(Dispatchers.Default) {
				val merged = if (p.next == null) p.items else mergeTop(base, p.items)
				val local = base.associateBy { it.id }
				extra.fold(merged) { l, m -> Feeds.inserting(l, m) }
					.filter { it.id !in gone }
					// What this phone changed in the meantime (a like) wins over the older answer.
					.map { m -> local[m.id]?.takeIf { it.likedAt > 0 && it.likedAt > p.at } ?: m }
			}
			if (feeds.value[albumId] === base) {
				feeds.update { it + (albumId to result) }
				KeptPhotos.saveFeed(result, albumId)
				lookedAt[albumId] = SystemClock.elapsedRealtime()
				return
			}
		}
	}

	/** Deleted here lately: an answer that left before the deletion doesn't bring them back. */
	private val forgotten = java.util.concurrent.ConcurrentHashMap<String, Long>()

	fun forget(mediaId: String, albumId: String) {
		HomeFeed.forget(mediaId)
		KeptPhotos.remove(mediaId, albumId)
		forgotten[mediaId] = SystemClock.elapsedRealtime()
		feeds.update { m -> m + (albumId to (m[albumId] ?: emptyList()).filterNot { it.id == mediaId }) }
	}

	/** Changes one item of an album's feed in place (a like, a new comment count). */
	fun patch(albumId: String, mediaId: String, change: (Media) -> Media) {
		HomeFeed.patch(mediaId, change)
		feeds.update { m -> m[albumId]?.let { l -> m + (albumId to l.map { if (it.id == mediaId) change(it).copy(likedAt = SystemClock.elapsedRealtime()) else it }) } ?: m }
	}

	/** Replaces one album as the server now has it (after changing its cover). */
	fun put(a: Album) = albums.update { l -> l?.map { if (it.id == a.id) a else it } }

	fun clear() {
		HomeFeed.clear()
		homeFile?.delete()
		loadedAt.clear()
		lookedAt.clear()
		me.value = null
		account.value = null
		friends.value = null
		requests.value = FriendRequests()
		albums.value = null
		covers.value = emptyMap()
		unread.value = 0
		waiting.value = emptyList()
		feeds.value = emptyMap()
	}

	/** Is the album's event going on today? */
	fun happeningNow(a: Album): Boolean = Trips.today(Trips.parse(a.startsOn), Trips.parse(a.endsOn ?: a.startsOn)) != null
}

private val ptBR = Locale.forLanguageTag("pt-BR")
/**
 * "Qua, 5 fev · 11:42", in the phone's time zone, and with its year once that isn't this one: "Sáb, 21
 * out 2023 · 20:10" (a feed runs across years, and "21 out" alone reads as this year's). [dayOnly]
 * leaves the hour out, for a date whose hour isn't known.
 */
fun formatMoment(iso: String, dayOnly: Boolean = false, now: java.time.Instant = java.time.Instant.now(), zone: ZoneId = ZoneId.systemDefault()): String = runCatching {
	val at = java.time.Instant.parse(iso).atZone(zone)
	val pattern = "EEE, d MMM" + (if (at.year == now.atZone(zone).year) "" else " yyyy") + (if (dayOnly) "" else " · HH:mm")
	at.format(DateTimeFormatter.ofPattern(pattern, ptBR)).replace(".", "").replaceFirstChar { it.uppercase() }
}.getOrDefault("")

/** "agora", "5 min", "3 h", "2 d", else "5 fev": how long ago, for comments. */
fun formatAgo(iso: String): String = runCatching {
	val then = java.time.Instant.parse(iso)
	val d = java.time.Duration.between(then, java.time.Instant.now())
	when {
		d.toMinutes() < 1 -> "agora"
		d.toHours() < 1 -> "${d.toMinutes()} min"
		d.toDays() < 1 -> "${d.toHours()} h"
		d.toDays() < 7 -> "${d.toDays()} d"
		else -> then.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMM", ptBR)).replace(".", "")
	}
}.getOrDefault("")

fun today(): LocalDate = LocalDate.now()

/** The cover to show: the one the owner chose, else the newest photo (sent with the album; looked up on older servers). */
fun coverOf(a: Album, covers: Map<String, String>): String? = a.coverUrl.ifEmpty { a.autoCoverUrl?.takeIf { it.isNotEmpty() } ?: covers[a.id] }

/** A presigned URL without its signature: the same file all day and every day after. */
fun mediaKey(url: String) = url.substringBefore('?')
