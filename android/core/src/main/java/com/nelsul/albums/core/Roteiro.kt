package com.nelsul.albums.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import java.time.LocalDate

/** A trip's itinerary (api/API.md, "Roteiro"). Everyone in the album reads it; only the owner changes it. */
@Serializable
data class Roteiro(
	val places: List<TripPlace> = emptyList(),
	val stops: List<TripStop> = emptyList(),
	val stays: List<TripStay> = emptyList(),
	/** Days with their own title or note (older servers don't send them). */
	val days: List<TripDay> = emptyList(),
) {
	fun title(day: LocalDate) = days.firstOrNull { it.day == day.toString() }?.title.orEmpty()
	fun place(id: String?) = id?.let { i -> places.firstOrNull { it.id == i } }
	fun stops(day: LocalDate) = stops.filter { it.day == day.toString() }

	/** The days a place is on, in order (none: it's only in the trip's places, waiting for a day). */
	fun daysOf(placeId: String): List<LocalDate> =
		stops.filter { it.placeId == placeId }.mapNotNull { Trips.parse(it.day) }.distinct().sorted()

	/** What to send for [day] to put a place on it: its stops, and the place at the end. */
	fun adding(placeId: String, day: LocalDate): List<StopInput> = stops(day).map(::StopInput) + StopInput(placeId = placeId)

	/** What to send for [day] to take a place off it: its stops without that place. */
	fun removing(placeId: String, day: LocalDate): List<StopInput> = stops(day).filter { it.placeId != placeId }.map(::StopInput)

	/**
	 * What to send for [day] to move a stop there from another day: its stops, with the stop in its place by time (or at
	 * the end). Sent with its id, the API takes it off the other day and keeps its "Fomos!".
	 */
	fun moving(stop: TripStop, day: LocalDate): List<StopInput> {
		val current = stops(day).filter { it.id != stop.id }
		return current.map(::StopInput).toMutableList().apply { add(Stops.insertionIndex(stop.time, current), StopInput(stop)) }
	}

	/**
	 * The stay someone wakes up in on a day, and the one they sleep in that night (they differ on the day they
	 * move). A stay covers the nights from check-in to the day before check-out.
	 */
	fun stays(userId: String?, day: LocalDate): Pair<TripStay?, TripStay?> {
		val mine = stays.filter { userId == null || it.guests.isEmpty() || userId in it.guests }
		fun sleeps(s: TripStay, d: LocalDate) =
			(Trips.parse(s.checkIn)?.let { !d.isBefore(it) } ?: true) && (Trips.parse(s.checkOut)?.let { d.isBefore(it) } ?: true)
		val yesterday = day.minusDays(1)
		val morning = mine.firstOrNull { sleeps(it, yesterday) } ?: mine.firstOrNull { sleeps(it, day) }
		val night = mine.firstOrNull { sleeps(it, day) } ?: mine.firstOrNull { sleeps(it, yesterday) }
		return morning to night
	}
}

@Serializable data class TripDay(val day: String, val title: String = "", val note: String = "")

@Serializable data class PlaceImage(val id: String, val url: String)

@Serializable
data class TripPlace(
	val id: String,
	val name: String,
	val category: String = "outro",
	val address: String = "",
	val lat: Double,
	val lng: Double,
	val hours: String = "",
	val note: String = "",
	val link: String = "",
	/** Media ids: added by hand (newest first), then the album's photos taken within 150 m. */
	val photos: List<String> = emptyList(),
	/** Pictures the owner added to the place. */
	val images: List<PlaceImage> = emptyList(),
) {
	val categoryLabel get() = when (category) { "comer" -> "Comer"; "passeio" -> "Passeio"; else -> "Outro" }
}

@Serializable
data class TripStop(
	val id: String,
	val day: String,
	val time: String = "",
	@SerialName("place_id") val placeId: String? = null,
	val label: String = "",
	val transport: String = "",
	val note: String = "",
	@SerialName("visited_at") val visitedAt: String? = null,
)

@Serializable
data class TripStay(
	val id: String,
	val kind: String = "casa",
	val name: String,
	val address: String = "",
	val lat: Double,
	val lng: Double,
	val link: String = "",
	@SerialName("check_in") val checkIn: String? = null,
	@SerialName("check_out") val checkOut: String? = null,
	val guests: List<String> = emptyList(),
) {
	val kindLabel get() = when (kind) { "casa" -> "Casa"; "hotel" -> "Hotel"; "airbnb" -> "Airbnb"; else -> kind }
}

/** A place found in OpenStreetMap, or read from a Google Maps link. */
@Serializable
data class PlaceResult(val name: String, val detail: String = "", val lat: Double, val lng: Double, val hours: String? = null, val link: String? = null)

/** A new or changed place; null fields stay as they are. */
@Serializable
data class PlaceInput(
	val name: String? = null, val category: String? = null, val address: String? = null,
	val lat: Double? = null, val lng: Double? = null, val hours: String? = null, val note: String? = null, val link: String? = null,
)

@Serializable
data class StopInput(
	val id: String? = null,
	val time: String = "",
	@SerialName("place_id") val placeId: String? = null,
	val label: String = "",
	val transport: String = "",
	val note: String = "",
) {
	constructor(s: TripStop) : this(s.id, s.time, s.placeId, s.label, s.transport, s.note)
}

@Serializable
data class StayInput(
	val kind: String, val name: String, val address: String, val lat: Double, val lng: Double, val link: String,
	@SerialName("check_in") val checkIn: String, @SerialName("check_out") val checkOut: String, val guests: List<String>,
)

@Serializable private data class DayBody(val stops: List<StopInput>, val title: String? = null, val note: String? = null)
@Serializable private data class Visited(val visited: Boolean)
@Serializable private data class MediaRef(@SerialName("media_id") val mediaId: String)
@Serializable private data class LinkBody(val url: String)
@Serializable private data class Code(@SerialName("invite_code") val inviteCode: String = "")

private suspend inline fun <reified B, reified T> Api.send(method: String, path: String, body: B): T =
	Http.json.decodeFromString(Http.execute(Http.request(base, method, path, body = Http.jsonBody(body))))

/**
 * Album edits (owner only): dates are always sent, null clears them; `kind` changes only when passed. The kinds
 * this app knows go along, so the API lets "other" replace one of them (api/API.md).
 */
suspend fun Api.updateAlbum(id: String, title: String, place: String, startsOn: String?, endsOn: String?, kind: String? = null): Album {
	val body = buildJsonObject {
		kind?.let { put("kind", it) }
		put("title", title); put("place", place)
		put("starts_on", startsOn?.let { JsonPrimitive(it) } ?: JsonNull)
		put("ends_on", endsOn?.let { JsonPrimitive(it) } ?: JsonNull)
	}
	val req = Http.request(base, "PATCH", "/api/albums/$id", body = body.toString().toRequestBody("application/json".toMediaType()))
		.newBuilder().header("X-Albums-Kinds", AlbumKind.known).build()
	return Http.json.decodeFromString(Http.execute(req))
}

/** A new invite code: links shared before stop working. */
suspend fun Api.newInviteCode(id: String): String = postEmpty<Code>("/api/albums/$id/invite-code").inviteCode

suspend fun Api.roteiro(albumId: String): Roteiro = get("/api/albums/$albumId/roteiro")
suspend fun Api.addPlace(albumId: String, p: PlaceInput): TripPlace = send("POST", "/api/albums/$albumId/roteiro/places", p)
suspend fun Api.updatePlace(albumId: String, placeId: String, p: PlaceInput): TripPlace = send("PATCH", "/api/albums/$albumId/roteiro/places/$placeId", p)
suspend fun Api.deletePlace(albumId: String, placeId: String) = delete("/api/albums/$albumId/roteiro/places/$placeId")
suspend fun Api.addPlaceImage(albumId: String, placeId: String, jpeg: ByteArray): TripPlace = Http.json.decodeFromString(
	Http.execute(Http.request(base, "POST", "/api/albums/$albumId/roteiro/places/$placeId/images", body = jpeg.toRequestBody("image/jpeg".toMediaType()))))
suspend fun Api.deletePlaceImage(albumId: String, placeId: String, imageId: String) = delete("/api/albums/$albumId/roteiro/places/$placeId/images/$imageId")
suspend fun Api.addPlacePhoto(albumId: String, placeId: String, mediaId: String) {
	Http.execute(Http.request(base, "POST", "/api/albums/$albumId/roteiro/places/$placeId/photos", body = Http.jsonBody(MediaRef(mediaId))))
}
suspend fun Api.removePlacePhoto(albumId: String, placeId: String, mediaId: String) = delete("/api/albums/$albumId/roteiro/places/$placeId/photos/$mediaId")
suspend fun Api.putDay(albumId: String, day: LocalDate, stops: List<StopInput>, title: String? = null): Roteiro =
	send("PUT", "/api/albums/$albumId/roteiro/days/$day", DayBody(stops, title))
suspend fun Api.setVisited(albumId: String, stopId: String, visited: Boolean) {
	Http.execute(Http.request(base, "POST", "/api/albums/$albumId/roteiro/stops/$stopId/visited", body = Http.jsonBody(Visited(visited))))
}
suspend fun Api.addStay(albumId: String, s: StayInput): TripStay = send("POST", "/api/albums/$albumId/roteiro/stays", s)
suspend fun Api.updateStay(albumId: String, stayId: String, s: StayInput): TripStay = send("PATCH", "/api/albums/$albumId/roteiro/stays/$stayId", s)
suspend fun Api.deleteStay(albumId: String, stayId: String) = delete("/api/albums/$albumId/roteiro/stays/$stayId")

/** OpenStreetMap places near a point. */
suspend fun Api.searchPlaces(q: String, lat: Double, lng: Double): List<PlaceResult> =
	get("/api/places", mapOf("q" to q, "lat" to lat.toString(), "lng" to lng.toString()))
/** A Google Maps link, or the text Google Maps shares, read for its name and position. */
suspend fun Api.placeFromLink(text: String): PlaceResult = send("POST", "/api/places/from-link", LinkBody(text))

/** A day's stops in time order: how the apps read and write a stop's time ("9h", "14h30"). */
object Stops {
	/** Minutes since midnight of "9h", "14h30", "14:30" or "9"; null when it isn't a time. */
	fun minutes(time: String): Int? {
		val t = time.lowercase().trim()
		if (t.isEmpty()) return null
		val parts = t.split('h', ':').filter { it.isNotEmpty() }
		val h = parts.firstOrNull()?.toIntOrNull()?.takeIf { it in 0..23 } ?: return null
		val m = if (parts.size > 1) parts[1].take(2).toIntOrNull() ?: 0 else 0
		if (m !in 0..59) return null
		return h * 60 + m
	}

	/** "9h", "14h30": how the app writes a time. */
	fun label(minutes: Int): String {
		val h = minutes / 60
		val m = minutes % 60
		return if (m == 0) "${h}h" else "${h}h${m.toString().padStart(2, '0')}"
	}

	/** Where a stop at [time] goes among the day's: after the last one at or before it; without a time, at the end. */
	fun insertionIndex(time: String, stops: List<TripStop>): Int {
		val t = minutes(time) ?: return stops.size
		val last = stops.indexOfLast { s -> minutes(s.time)?.let { it <= t } == true }
		if (last >= 0) return last + 1
		val first = stops.indexOfFirst { minutes(it.time) != null }
		return if (first >= 0) first else stops.size
	}
}

/** Opening hours as the place's page wrote them, made Brazilian: "8 AM–8 PM" → "8h–20h", "Closed" → "Fechado". */
object Hours {
	private val words = listOf("Open 24 hours" to "Aberto 24 horas", "Closed" to "Fechado", "Monday" to "Segunda", "Tuesday" to "Terça", "Wednesday" to "Quarta",
		"Thursday" to "Quinta", "Friday" to "Sexta", "Saturday" to "Sábado", "Sunday" to "Domingo")
	private val clock = Regex("""(\d{1,2})(?::(\d{2}))?\s?([AaPp])\.?[Mm]\.?""")

	private val osmDays = mapOf("Mo" to "seg", "Tu" to "ter", "We" to "qua", "Th" to "qui", "Fr" to "sex", "Sa" to "sáb", "Su" to "dom", "PH" to "feriados")
	private val osmDay = Regex("""\b(Mo|Tu|We|Th|Fr|Sa|Su|PH)\b""")
	private val osmTime = Regex("""(\d{1,2}):(\d{2})""")

	fun portuguese(s: String): String {
		// OpenStreetMap's way (what the place search saves): "Tu-Su 10:00-18:00; Mo off".
		if (osmDay.containsMatchIn(s) || s.trim() == "24/7") return osm(s)
		var out = s
		for ((en, pt) in words) out = out.replace(en, pt)
		return clock.replace(out) { m ->
			var h = m.groupValues[1].toInt()
			val min = m.groupValues[2].toIntOrNull() ?: 0
			val pm = m.groupValues[3].lowercase() == "p"
			if (pm && h < 12) h += 12
			if (!pm && h == 12) h = 0
			Stops.label(h * 60 + min)
		}
	}

	/** "Tu-Su 10:00-18:00; Mo off" → "ter–dom 10h–18h · seg fechado"; "24/7" → "Aberto 24 horas". */
	private fun osm(s: String): String {
		if (s.trim() == "24/7") return "Aberto 24 horas"
		var out = osmDay.replace(s) { osmDays.getValue(it.value) }
		out = osmTime.replace(out) { m -> Stops.label(m.groupValues[1].toInt() * 60 + m.groupValues[2].toInt()) }
		out = out.replace(Regex("""\s*;\s*"""), " · ").replace(Regex("""\b(off|closed)\b"""), "fechado")
		// Ranges of days and hours with a dash, as written in Portuguese.
		return out.replace(Regex("""(?<=\p{L}|h|\d)-(?=\p{L}|\d)"""), "–").replace(",", ", ").replace(Regex(""",\s+"""), ", ")
	}
}
