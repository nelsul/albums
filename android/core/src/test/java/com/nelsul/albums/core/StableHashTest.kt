package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Test

class StableHashTest {
	// The same numbers as AlbumsKitTests on iOS: a person's avatar has the same color on both.
	@Test fun sameAsIos() {
		assertEquals(409224, stableHash("ana"))
		assertEquals(2353, stableHash("bruno"))
		assertEquals(371882, stableHash("davi"))
		assertEquals(368519, stableHash("joão"))
		assertEquals(5381, stableHash(""))
	}
}
