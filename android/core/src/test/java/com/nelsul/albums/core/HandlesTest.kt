package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HandlesTest {
	@Test fun cleansWhatPeopleType() {
		assertEquals("ana.lima", Handles.clean(" @Ana.Lima! "))
		assertTrue(Handles.isValid("ana_l"))
		assertFalse(Handles.isValid("an"))
		assertFalse(Handles.isValid("Ana"))
	}

	@Test fun suggestsFromTheNameElseTheEmail() {
		assertEquals("analuciasouza", Handles.suggestion("Ana Lúcia Souza", "x@example.test"))
		assertEquals("bruno.dev", Handles.suggestion("", "bruno.dev@example.test"))
		assertEquals("", Handles.suggestion("Jo", "jo@example.test"))
	}

	@Test fun aNewAccountNeedsAProfile() {
		assertTrue(AccountMe(id = "1", email = "new@example.test").needsProfile)
		assertFalse(AccountMe(id = "1", email = "a@example.test", name = "Ana", handle = "ana").needsProfile)
	}
}
