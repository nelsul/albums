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
