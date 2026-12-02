package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class StopsTest {
	private fun stop(time: String) = TripStop(id = time, day = "2026-11-12", time = time, placeId = "p")

	@Test fun timesAreReadAndWrittenTheBrazilianWay() {
		assertEquals(9 * 60, Stops.minutes("9h"))
		assertEquals(14 * 60 + 30, Stops.minutes("14h30"))
		assertEquals(14 * 60 + 30, Stops.minutes("14:30"))
		assertNull(Stops.minutes("de manhã"))
		assertNull(Stops.minutes(""))
		assertEquals("9h", Stops.label(9 * 60))
		assertEquals("14h05", Stops.label(14 * 60 + 5))
	}

	@Test fun aStopGoesInTimeOrder() {
		val day = listOf(stop("9h"), stop("12h"), stop(""), stop("18h"))
		assertEquals(2, Stops.insertionIndex("14h", day.take(2)))
		assertEquals(0, Stops.insertionIndex("8h", day))
		assertEquals(4, Stops.insertionIndex("19h", day))
		assertEquals(4, Stops.insertionIndex("", day))
	}

	@Test fun placesChangeDays() {
		val r = Roteiro(stops = listOf(
			TripStop("a", "2026-11-17", "9h", "p2"),
			TripStop("b", "2026-11-17", "", label = "Casa"),
			TripStop("c", "2026-11-16", "8h", "p1", visitedAt = "2026-11-16T12:00:00Z"),
			TripStop("d", "2026-11-16", "", "p2", transport = "uber"),
			TripStop("e", "2026-11-15", "", "p2"),
		))
		val d16 = java.time.LocalDate.parse("2026-11-16")
		val d17 = java.time.LocalDate.parse("2026-11-17")
		assertEquals(listOf("2026-11-15", "2026-11-16", "2026-11-17"), r.daysOf("p2").map { it.toString() })
		assertEquals(emptyList<java.time.LocalDate>(), r.daysOf("p3"))
		assertEquals(listOf("c", "d", null), r.adding("p3", d16).map { it.id })
		assertEquals("p3", r.adding("p3", d16).last().placeId)
		assertEquals(listOf("c"), r.removing("p2", d16).map { it.id })
		// 8h goes before 9h on the 17th, with its id (the API moves it and keeps "Fomos!").
		assertEquals(listOf("c", "a", "b"), r.moving(r.stops[2], d17).map { it.id })
		// Without a time, at the end; moving onto its own day changes nothing.
		assertEquals(listOf("a", "b", "d"), r.moving(r.stops[3], d17).map { it.id })
		assertEquals(listOf("c", "d"), r.moving(r.stops[3], d16).map { it.id })
	}

	@Test fun openingHoursAreMadeBrazilian() {
		assertEquals("Segunda: 8h–20h", Hours.portuguese("Monday: 8 AM–8 PM"))
		assertEquals("Domingo: Fechado", Hours.portuguese("Sunday: Closed"))
		assertEquals("12h30–0h", Hours.portuguese("12:30 PM–12 AM"))
	}

	@Test fun openStreetMapHoursAreMadeBrazilian() {
		assertEquals("ter–dom 10h–18h · seg fechado", Hours.portuguese("Tu-Su 10:00-18:00; Mo off"))
		assertEquals("seg–sex 8h–17h30, sáb 9h–12h", Hours.portuguese("Mo-Fr 08:00-17:30, Sa 09:00-12:00"))
		assertEquals("Aberto 24 horas", Hours.portuguese("24/7"))
	}
}
