package com.nelsul.albums.core

import java.time.Instant
import java.time.OffsetDateTime

/** An album's feed as the apps keep it: newest moment first, then by id, the order the API sends. */
object Feeds {
	fun momentOf(m: Media): Instant = runCatching { OffsetDateTime.parse(m.moment).toInstant() }.getOrDefault(Instant.EPOCH)

	val order: Comparator<Media> = compareByDescending<Media> { momentOf(it) }.thenByDescending { it.id }

	/** Sorted in the feed's order, each moment read once (not twice per comparison: 5,000 items took over a second). */
	fun sorted(items: List<Media>): List<Media> =
		items.map { it to momentOf(it) }.sortedWith(compareByDescending<Pair<Media, Instant>> { it.second }.thenByDescending { it.first.id }).map { it.first }

	/**
	 * Puts a fresh first page over a loaded feed: the page wins for everything from its newest item down to
	 * its oldest (new items appear, deleted ones go), and what's older than the page stays as loaded. The
	 * page comes sorted and everything kept is older than it, so the two just follow each other (linear).
	 */
	fun mergeTop(old: List<Media>, page: List<Media>): List<Media> {
		if (page.isEmpty()) return old
		val oldest = page.last()
		val oldestAt = momentOf(oldest)
		val ids = page.mapTo(HashSet()) { it.id }
		val older = old.filter { m ->
			if (m.id in ids) return@filter false
			val at = momentOf(m)
			at < oldestAt || (at == oldestAt && m.id < oldest.id)
		}
		return page + older
	}

	/** The feed with one item put in its place (an upload with an older date), by binary search. */
	fun inserting(items: List<Media>, m: Media): List<Media> {
		val rest = items.filterNot { it.id == m.id }
		val at = momentOf(m)
		var lo = 0
		var hi = rest.size
		while (lo < hi) {
			val mid = (lo + hi) ushr 1
			val x = rest[mid]
			val xAt = momentOf(x)
			// Does x come before m? Newer first, then the larger id.
			if (xAt > at || (xAt == at && x.id > m.id)) lo = mid + 1 else hi = mid
		}
		return rest.subList(0, lo) + m + rest.subList(lo, rest.size)
	}
}
