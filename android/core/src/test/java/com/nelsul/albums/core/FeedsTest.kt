package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Test

class FeedsTest {
	private fun m(id: String, at: String, likes: Int = 0) = Media(id = id, albumId = "a", kind = "photo", uploader = Person("u"), takenAt = at, likeCount = likes)

	@Test fun aFreshFirstPageReplacesTheTopAndKeepsTheRest() {
		val old = listOf(m("e", "2026-11-18T10:00:00Z"), m("d", "2026-11-17T10:00:00Z"), m("c", "2026-11-16T10:00:00Z"), m("b", "2026-11-12T10:00:00Z"), m("a", "2026-11-11T10:00:00Z"))
		// Since: "f" arrived, "e" was deleted, "d" got a like. The page reaches down to "c".
		val page = listOf(m("f", "2026-11-19T09:00:00-03:00"), m("d", "2026-11-17T10:00:00Z", likes = 1), m("c", "2026-11-16T10:00:00Z"))
		val merged = Feeds.mergeTop(old, page)
		assertEquals(listOf("f", "d", "c", "b", "a"), merged.map { it.id })
		assertEquals(1, merged[1].likeCount)
	}

	@Test fun anUploadWithAnOldDateLandsInItsPlace() {
		val old = listOf(m("c", "2026-11-16T10:00:00Z"), m("a", "2026-11-11T10:00:00Z"))
		val page = listOf(m("c", "2026-11-16T10:00:00Z"), m("b", "2026-11-12T10:00:00Z"))
		assertEquals(listOf("c", "b", "a"), Feeds.mergeTop(old, page).map { it.id })
	}

	@Test fun sortingReadsTheFeedsOrder() {
		val items = listOf(m("a", "2026-11-11T10:00:00Z"), m("c", "2026-11-16T10:00:00Z"), m("b", "2026-11-16T10:00:00Z"), m("d", "2026-11-17T07:00:00-03:00"))
		assertEquals(listOf("d", "c", "b", "a"), Feeds.sorted(items).map { it.id })
	}

	@Test fun anItemIsInsertedInItsPlace() {
		val items = listOf(m("d", "2026-11-17T10:00:00Z"), m("b", "2026-11-12T10:00:00Z"), m("a", "2026-11-11T10:00:00Z"))
		assertEquals(listOf("d", "c", "b", "a"), Feeds.inserting(items, m("c", "2026-11-16T10:00:00Z")).map { it.id })
		assertEquals(listOf("e", "d", "b", "a"), Feeds.inserting(items, m("e", "2026-11-19T10:00:00Z")).map { it.id })
		assertEquals(listOf("d", "b", "a", "z"), Feeds.inserting(items, m("z", "2026-11-01T10:00:00Z")).map { it.id })
		// Already there (it sharpened): replaced in place, not doubled.
		assertEquals(listOf("d", "b", "a"), Feeds.inserting(items, m("b", "2026-11-12T10:00:00Z", likes = 2)).map { it.id })
	}

	@Test fun anEmptyPageChangesNothing() {
		val old = listOf(m("a", "2026-11-11T10:00:00Z"))
		assertEquals(old, Feeds.mergeTop(old, emptyList()))
	}
}
