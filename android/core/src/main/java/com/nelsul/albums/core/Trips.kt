package com.nelsul.albums.core

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

/** Days, dates and their Portuguese labels for albums with a start and an end (trips first of all). */
object Trips {
	private val ptBR = Locale.forLanguageTag("pt-BR")
	private val dayMonth = DateTimeFormatter.ofPattern("d MMM", ptBR)
	private val month = DateTimeFormatter.ofPattern("MMM", ptBR)

	fun parse(date: String?): LocalDate? = date?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

	/** Every day of the trip, first to last. Empty without both dates; capped so a typo can't make 10 000 tickets. */
	fun days(start: LocalDate?, end: LocalDate?): List<LocalDate> {
		if (start == null || end == null || end.isBefore(start)) return emptyList()
		val n = ChronoUnit.DAYS.between(start, end).coerceAtMost(365)
		return (0..n).map { start.plusDays(it) }
	}

	/** Which day of the trip (from 1) a moment falls on, in the phone's time zone; null outside the trip. */
	fun dayNumber(start: LocalDate?, end: LocalDate?, moment: String?, zone: ZoneId = ZoneId.systemDefault()): Int? {
		if (start == null || end == null || moment == null) return null
		val day = runCatching { Instant.parse(moment).atZone(zone).toLocalDate() }.getOrNull() ?: return null
		if (day.isBefore(start) || day.isAfter(end)) return null
		return ChronoUnit.DAYS.between(start, day).toInt() + 1
	}

	/** Today's day of the trip, or null when it isn't happening. */
	fun today(start: LocalDate?, end: LocalDate?, today: LocalDate = LocalDate.now()): Int? {
		if (start == null || end == null || today.isBefore(start) || today.isAfter(end)) return null
		return ChronoUnit.DAYS.between(start, today).toInt() + 1
	}

	/** "3–10 fev", "28 jan – 4 fev", "12 jan" — short and in Portuguese. */
	fun range(start: LocalDate?, end: LocalDate?): String {
		if (start == null) return ""
		if (end == null || end == start) return start.format(dayMonth).clean()
		return if (start.month == end.month && start.year == end.year) "${start.dayOfMonth}–${end.dayOfMonth} ${end.format(month).clean()}"
		else "${start.format(dayMonth).clean()} – ${end.format(dayMonth).clean()}"
	}

	/**
	 * An album's days on its tag: [range], with the year once it isn't this one ("21 out 2023"): an album
	 * of years ago doesn't read as this year's.
	 */
	fun dated(start: LocalDate?, end: LocalDate?, today: LocalDate = LocalDate.now()): String {
		if (start == null) return ""
		val year = (end ?: start).year
		return if (year == today.year) range(start, end) else "${range(start, end)} $year"
	}

	// Java writes "fev." for short months in pt-BR; the design uses "fev".
	private fun String.clean() = replace(".", "")
}

/** "11/11": how the apps name a trip's days. */
val LocalDate.short: String get() = "%02d/%02d".format(dayOfMonth, monthValue)
/** "SEX": the weekday, short, in Portuguese. */
val LocalDate.weekdayShort: String get() = listOf("SEG", "TER", "QUA", "QUI", "SEX", "SÁB", "DOM")[dayOfWeek.value - 1]
