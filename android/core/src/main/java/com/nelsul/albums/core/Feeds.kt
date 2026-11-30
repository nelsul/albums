package com.nelsul.albums.core

import java.time.Instant
import java.time.OffsetDateTime

/** An album's feed as the apps keep it: newest moment first, then by id, the order the API sends. */
object Feeds {
	fun momentOf(m: Media): Instant = runCatching { OffsetDateTime.parse(m.moment).toInstant() }.getOrDefault(Instant.EPOCH)

	val order: Comparator<Media> = compareByDescending<Media> { momentOf(it) }.thenByDescending { it.id }

	/**
	 * Puts a fresh first page over a loaded feed: the page wins for everything from its newest item down to
	 * its oldest (new items appear, deleted ones go), and what's older than the page stays as loaded.
	 */
	fun mergeTop(old: List<Media>, page: List<Media>): List<Media> {
		if (page.isEmpty()) return old
		val oldest = page.last()
		val ids = page.mapTo(HashSet()) { it.id }
		val older = old.filter { order.compare(it, oldest) > 0 && it.id !in ids }
		return (page + older).sortedWith(order)
	}
}
