package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId

class TripsTest {
	private val start = LocalDate.of(2027, 2, 3)
	private val end = LocalDate.of(2027, 2, 10)
	private val sp = ZoneId.of("America/Sao_Paulo")

	@Test fun days() {
		assertEquals(8, Trips.days(start, end).size)
		assertEquals(start, Trips.days(start, end).first())
		assertEquals(1, Trips.days(start, start).size)
		assertEquals(0, Trips.days(end, start).size)
		assertEquals(0, Trips.days(null, end).size)
	}

	@Test fun dayNumberUsesLocalTime() {
		// 02:30 UTC on the 5th is still the 4th in São Paulo: day 2.
		assertEquals(2, Trips.dayNumber(start, end, "2027-02-05T02:30:00Z", sp))
		assertEquals(3, Trips.dayNumber(start, end, "2027-02-05T12:00:00Z", sp))
		assertNull(Trips.dayNumber(start, end, "2027-03-01T12:00:00Z", sp))
		assertNull(Trips.dayNumber(start, end, "not a date", sp))
	}

	@Test fun today() {
		assertEquals(3, Trips.today(start, end, LocalDate.of(2027, 2, 5)))
		assertNull(Trips.today(start, end, LocalDate.of(2027, 2, 11)))
	}

	@Test fun range() {
		assertEquals("3–10 fev", Trips.range(start, end))
		assertEquals("28 jan – 4 fev", Trips.range(LocalDate.of(2027, 1, 28), LocalDate.of(2027, 2, 4)))
		assertEquals("3 fev", Trips.range(start, null))
		assertEquals("", Trips.range(null, end))
		// On an album's tag another year says so.
		val today = LocalDate.of(2026, 12, 19)
		assertEquals("21 out 2023", Trips.dated(LocalDate.of(2023, 10, 21), null, today))
		assertEquals("11–16 nov 2025", Trips.dated(LocalDate.of(2025, 11, 11), LocalDate.of(2025, 11, 16), today))
		assertEquals("28 dez – 4 jan", Trips.dated(LocalDate.of(2025, 12, 28), LocalDate.of(2026, 1, 4), today))
	}
}
