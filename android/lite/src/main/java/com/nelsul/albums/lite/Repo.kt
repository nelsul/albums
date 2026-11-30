package com.nelsul.albums.lite

import com.nelsul.albums.core.Album
import com.nelsul.albums.core.Api
import com.nelsul.albums.core.Media
import com.nelsul.albums.core.Person
import com.nelsul.albums.core.Trips
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** What the screens show, kept for the life of the process so going back is instant. */
object Repo {
	val me = MutableStateFlow<Person?>(null)
	val albums = MutableStateFlow<List<Album>?>(null)
	/** The newest photo of each album, used as its cover. */
	val covers = MutableStateFlow<Map<String, String>>(emptyMap())
	/** Each album's photos and videos, newest moment first. */
	val feeds = MutableStateFlow<Map<String, List<Media>>>(emptyMap())

	/** Lite phones: one album shows at most this many items for now. */
	private const val MAX_ITEMS = 600

	suspend fun loadHome() = coroutineScope {
		val meJob = async { runCatching { Api.me() }.getOrNull() }
		val list = Api.albums()
		albums.value = list
		meJob.await()?.let { me.value = it }
		// Covers: the newest photo of each album (one small request each).
		list.filter { it.id !in covers.value }.map { a ->
			async { runCatching { Api.feed(a.id, limit = 1).items.firstOrNull()?.coverUrl?.takeIf { it.isNotEmpty() } }.getOrNull()?.let { a.id to it } }
		}.awaitAll().filterNotNull().let { found -> covers.update { it + found } }
	}

	suspend fun loadAlbum(id: String): Album {
		val a = Api.album(id)
		albums.update { list -> list?.let { l -> if (l.any { it.id == id }) l.map { if (it.id == id) a else it } else listOf(a) + l } }
		return a
	}

	suspend fun loadFeed(albumId: String) {
		val all = mutableListOf<Media>()
		var next: String? = null
		do {
			val page = Api.feed(albumId, before = next, limit = 100)
			all += page.items
			next = page.next
		} while (next != null && all.size < MAX_ITEMS)
		feeds.update { it + (albumId to all) }
		all.firstOrNull { it.coverUrl.isNotEmpty() }?.let { m -> covers.update { it + (albumId to m.coverUrl) } }
	}

	fun forget(mediaId: String, albumId: String) = feeds.update { m -> m + (albumId to (m[albumId] ?: emptyList()).filterNot { it.id == mediaId }) }

	fun clear() {
		me.value = null
		albums.value = null
		covers.value = emptyMap()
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

fun today(): LocalDate = LocalDate.now()
