package com.nelsul.albums.core

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

class MomentsTest {
	private val sp = ZoneId.of("America/Sao_Paulo")
	private val now = Instant.parse("2026-12-19T12:00:00Z")

	@Test fun thisYearHasNoYear() = assertEquals("Qui, 5 fev · 11:42", formatMoment("2026-02-05T14:42:00Z", now = now, zone = sp))

	@Test fun anotherYearSaysSo() = assertEquals("Sáb, 21 out 2023 · 20:10", formatMoment("2023-10-21T23:10:00Z", now = now, zone = sp))

	@Test fun aGuessedDateShowsItsDayAlone() = assertEquals("Sáb, 21 out 2023", formatMoment("2023-10-21T15:00:00Z", dayOnly = true, now = now, zone = sp))

	@Test fun newYearsEveInBrazilIsStillLastYear() =
		assertEquals("Qui, 31 dez 2026 · 22:30", formatMoment("2027-01-01T01:30:00Z", now = Instant.parse("2027-01-02T12:00:00Z"), zone = sp))
}
