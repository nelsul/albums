package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AlbumKindTest {
	@Test fun knowsChristmas() {
		assertEquals(AlbumKind.Christmas, AlbumKind.of("christmas"))
		assertEquals("Natal", AlbumKind.Christmas.label)
		assertEquals(AlbumKind.Christmas, Album(id = "1", kind = "christmas", title = "Amigo oculto").albumKind)
	}

	@Test fun christmasComesRightBeforeOther() {
		val kinds = AlbumKind.entries
		assertEquals(AlbumKind.Other, kinds.last())
		assertEquals(AlbumKind.Christmas, kinds[kinds.size - 2])
	}

	@Test fun kindsFromLaterServersShowAsOther() {
		assertEquals(AlbumKind.Other, AlbumKind.of("graduation"))
		assertEquals(AlbumKind.Other, AlbumKind.of(""))
	}

	@Test fun everyKindRoundTripsItsId() {
		for (k in AlbumKind.entries) assertEquals(k, AlbumKind.of(k.id))
	}

	@Test fun anEditSendsAKindOnlyWhenTheOwnerPicksAnother() {
		val christmas = Album(id = "1", kind = "christmas", title = "Amigo oculto")
		assertNull(christmas.kindChange(AlbumKind.Christmas))
		assertEquals("other", christmas.kindChange(AlbumKind.Other))
		// A kind from a later server shows as Other: leaving the picker there keeps it.
		val later = Album(id = "2", kind = "graduation", title = "Formatura")
		assertNull(later.kindChange(AlbumKind.Other))
		assertEquals("trip", later.kindChange(AlbumKind.Trip))
	}

	@Test fun editsSayWhichKindsTheAppKnows() {
		assertEquals("trip,wedding,birthday,day_out,night_out,christmas,other", AlbumKind.known)
	}
}
