package com.nelsul.albums.lite

import com.nelsul.albums.core.Album
import com.nelsul.albums.core.Feeds.mergeTop
import com.nelsul.albums.core.FriendRequests
import com.nelsul.albums.core.People
import com.nelsul.albums.core.PublicUser
import com.nelsul.albums.core.Relation
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Person
import com.nelsul.albums.core.Trips
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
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
	val waiting = MutableStateFlow<List<com.nelsul.albums.core.InvitePreview>>(emptyList())

	suspend fun loadWaiting() { waiting.value = Api.waiting() }
	/** Each album's photos and videos, newest moment first. */
	val feeds = MutableStateFlow<Map<String, List<Media>>>(emptyMap())

	/** Me at the account service. A new account has only its email until it picks a name and an @. */
	val account = MutableStateFlow<com.nelsul.albums.core.AccountMe?>(null)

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

	/** I left an album, or it's gone: forget it here. */
	fun dropAlbum(id: String) {
		albums.update { l -> l?.filterNot { it.id == id } }
		feeds.update { it - id }
		covers.update { it - id }
	}

	suspend fun loadHome() = coroutineScope {
		val meJob = async { runCatching { Api.me() }.getOrNull() }
		val list = Api.albums()
		albums.value = list
		meJob.await()?.let { me.value = it }
		launch { runCatching { Api.unreadNotifications() }.getOrNull()?.let { unread.value = it } }
		launch { runCatching { loadWaiting() } }
		// Automatic covers: the newest photo of each album without a chosen one (one small request each).
		list.filter { it.id !in covers.value && it.coverUrl.isEmpty() }.map { a ->
			async { runCatching { Api.feed(a.id, limit = 1).items.firstOrNull()?.coverUrl?.takeIf { it.isNotEmpty() } }.getOrNull()?.let { a.id to it } }
		}.awaitAll().filterNotNull().let { found -> covers.update { it + found } }
	}

	suspend fun loadAlbum(id: String): Album {
		val a = Api.album(id)
		albums.update { list -> list?.let { l -> if (l.any { it.id == id }) l.map { if (it.id == id) a else it } else listOf(a) + l } }
		return a
	}

	/** How many items one request brings (the API's maximum). */
	private const val PAGE = 100

	/**
	 * The whole album, newest moment first. The first page shows at once and the rest follows page by page
	 * (the list is small: what weighs is the pictures, and the grid only loads the ones on screen). When
	 * the album is already on screen, the new list replaces it in one go once complete.
	 */
	suspend fun loadFeed(albumId: String) {
		val showing = feeds.value[albumId] != null
		val all = mutableListOf<Media>()
		var next: String? = null
		do {
			val page = Api.feed(albumId, before = next, limit = PAGE)
			all += page.items
			next = page.next
			if (!showing) feeds.update { it + (albumId to all.toList()) }
		} while (next != null)
		feeds.update { it + (albumId to all.toList()) }
		all.firstOrNull { it.coverUrl.isNotEmpty() }?.let { m -> covers.update { it + (albumId to m.coverUrl) } }
	}

	/**
	 * A light look for what changed while the album is open: the first page (where new photos land), merged
	 * into what's loaded, plus these items one by one (this phone's uploads, wherever their date puts them).
	 */
	suspend fun refreshFeed(albumId: String, items: Collection<String> = emptyList()) {
		val old = feeds.value[albumId] ?: return loadFeed(albumId)
		val page = Api.feed(albumId, limit = PAGE)
		val merged = if (page.next == null) page.items else mergeTop(old, page.items)
		val extra = items.filter { id -> merged.none { it.id == id } || merged.first { it.id == id }.isPending }
			.mapNotNull { id -> runCatching { Api.media(id) }.getOrNull() }.associateBy { it.id }
		feeds.update { it + (albumId to merged.map { m -> extra[m.id] ?: m }) }
	}

	fun forget(mediaId: String, albumId: String) = feeds.update { m -> m + (albumId to (m[albumId] ?: emptyList()).filterNot { it.id == mediaId }) }

	/** Changes one item of an album's feed in place (a like, a new comment count). */
	fun patch(albumId: String, mediaId: String, change: (Media) -> Media) =
		feeds.update { m -> m[albumId]?.let { l -> m + (albumId to l.map { if (it.id == mediaId) change(it) else it }) } ?: m }

	/** Replaces one album as the server now has it (after changing its cover). */
	fun put(a: Album) = albums.update { l -> l?.map { if (it.id == a.id) a else it } }

	fun clear() {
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
private val momentFormat = DateTimeFormatter.ofPattern("EEE, d MMM · HH:mm", ptBR)

/** "Qua, 5 fev · 11:42", in the phone's time zone. */
fun formatMoment(iso: String): String = runCatching {
	java.time.Instant.parse(iso).atZone(ZoneId.systemDefault()).format(momentFormat).replace(".", "").replaceFirstChar { it.uppercase() }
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

/** The cover to show: the one the owner chose, else the newest photo. */
fun coverOf(a: Album, covers: Map<String, String>): String? = a.coverUrl.ifEmpty { covers[a.id] }
