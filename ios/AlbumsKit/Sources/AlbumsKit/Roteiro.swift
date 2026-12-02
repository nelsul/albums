import Foundation

/// A trip's itinerary (api/API.md, "Roteiro"). Everyone reads it; only the album's owner changes it.
public struct Roteiro: Codable, Sendable, Equatable {
	public var places: [TripPlace]
	public var stops: [TripStop]
	public var stays: [TripStay]
	/// Days with their own title (older servers don't send them).
	public var days: [TripDay]

	public init(places: [TripPlace] = [], stops: [TripStop] = [], stays: [TripStay] = [], days: [TripDay] = []) {
		self.places = places; self.stops = stops; self.stays = stays; self.days = days
	}

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		places = try c.decode([TripPlace].self, forKey: .places)
		stops = try c.decode([TripStop].self, forKey: .stops)
		stays = try c.decode([TripStay].self, forKey: .stays)
		days = try c.decodeIfPresent([TripDay].self, forKey: .days) ?? []
	}

	enum CodingKeys: String, CodingKey { case places, stops, stays, days }

	public func title(of day: Day) -> String { days.first { $0.day == day.iso }?.title ?? "" }

	public func place(_ id: String?) -> TripPlace? { id.flatMap { id in places.first { $0.id == id } } }
	public func stops(on day: Day) -> [TripStop] { stops.filter { $0.day == day.iso } }

	/// The days a place is on, in order (none: it's only in the trip's places, waiting for a day).
	public func days(of placeID: String) -> [Day] {
		var out: [Day] = []
		for s in stops where s.placeID == placeID { if let d = Day(s.day), !out.contains(d) { out.append(d) } }
		return out.sorted()
	}

	/// What to send for `day` to put a place on it: its stops, and the place at the end.
	public func adding(place placeID: String, to day: Day) -> [StopInput] {
		stops(on: day).map(StopInput.init) + [StopInput(placeID: placeID)]
	}

	/// What to send for `day` to take a place off it: its stops without that place.
	public func removing(place placeID: String, from day: Day) -> [StopInput] {
		stops(on: day).filter { $0.placeID != placeID }.map(StopInput.init)
	}

	/// What to send for `day` to move a stop there from another day: its stops, with the stop in its
	/// place by time (or at the end). Sent with its id, the API takes it off the other day and keeps
	/// its "Fomos!".
	public func moving(_ stop: TripStop, to day: Day) -> [StopInput] {
		let current = stops(on: day).filter { $0.id != stop.id }
		var out = current.map(StopInput.init)
		out.insert(StopInput(stop), at: Stops.insertionIndex(stop.time, in: current))
		return out
	}

	/// The stay someone wakes up in on a day, and the one they sleep in that night (they differ on the
	/// day they move). A stay covers the nights from check-in to the day before check-out.
	public func stays(of userID: String?, on day: Day) -> (morning: TripStay?, night: TripStay?) {
		let mine = stays.filter { userID == nil || $0.guests.isEmpty || $0.guests.contains(userID!) }
		func sleeps(_ s: TripStay, _ d: Day) -> Bool {
			(Day(s.checkIn).map { !(d < $0) } ?? true) && (Day(s.checkOut).map { d < $0 } ?? true)
		}
		let yesterday = day.adding(days: -1)
		return (mine.first { sleeps($0, yesterday) } ?? mine.first { sleeps($0, day) }, mine.first { sleeps($0, day) } ?? mine.first { sleeps($0, yesterday) })
	}
}

public struct TripDay: Codable, Sendable, Hashable {
	public var day: String
	public var title: String
	public var note: String
}

public struct TripPlace: Codable, Sendable, Identifiable, Hashable {
	public var id: String
	public var name: String
	public var category: String
	public var address: String
	public var lat: Double
	public var lng: Double
	public var hours: String
	public var note: String
	public var link: String
	public var photos: [String]
	/// Pictures the owner added to the place (older servers don't send them).
	public var images: [PlaceImage]

	enum CodingKeys: String, CodingKey { case id, name, category, address, lat, lng, hours, note, link, photos, images }

	public init(from d: Decoder) throws {
		let c = try d.container(keyedBy: CodingKeys.self)
		id = try c.decode(String.self, forKey: .id)
		name = try c.decode(String.self, forKey: .name)
		category = try c.decode(String.self, forKey: .category)
		address = try c.decode(String.self, forKey: .address)
		lat = try c.decode(Double.self, forKey: .lat)
		lng = try c.decode(Double.self, forKey: .lng)
		hours = try c.decode(String.self, forKey: .hours)
		note = try c.decode(String.self, forKey: .note)
		link = try c.decode(String.self, forKey: .link)
		photos = try c.decodeIfPresent([String].self, forKey: .photos) ?? []
		images = try c.decodeIfPresent([PlaceImage].self, forKey: .images) ?? []
	}

	public var categoryLabel: String { ["comer": "Comer", "passeio": "Passeio"][category] ?? "Outro" }
}

public struct PlaceImage: Codable, Sendable, Hashable, Identifiable {
	public var id: String
	public var url: String
}

public struct TripStop: Codable, Sendable, Identifiable, Hashable {
	public var id: String
	public var day: String
	public var time: String
	public var placeID: String?
	public var label: String
	public var transport: String
	public var note: String
	public var visitedAt: String?

	enum CodingKeys: String, CodingKey { case id, day, time, label, transport, note, placeID = "place_id", visitedAt = "visited_at" }

	/// How to get there, as people read it ("uber" → "Uber"); free text stays as typed, capitalized.
	public var transportLabel: String { Stops.transportLabel(transport) }
}

/// A day's stops: times as people type them ("9h", "14h30", "9:30") and how to get there.
public enum Stops {
	public static let transports: [(id: String, label: String)] = [("a pé", "A pé"), ("carro", "Carro"), ("uber", "Uber"), ("ônibus", "Ônibus")]

	public static func transportLabel(_ id: String) -> String {
		if let hit = transports.first(where: { $0.id == id.lowercased() }) { return hit.label }
		return id.prefix(1).uppercased() + id.dropFirst()
	}

	/// Minutes after midnight for "9h", "9h30", "14:30", "9", or nil.
	public static func minutes(_ time: String) -> Int? {
		let t = time.lowercased().trimmingCharacters(in: .whitespaces)
		guard !t.isEmpty else { return nil }
		let parts = t.split(whereSeparator: { $0 == "h" || $0 == ":" }).map(String.init)
		guard let h = parts.first.flatMap({ Int($0) }), (0...23).contains(h) else { return nil }
		let m = parts.count > 1 ? Int(parts[1].prefix(2)) ?? 0 : 0
		guard (0...59).contains(m) else { return nil }
		return h * 60 + m
	}

	/// "9h", "14h30": how the app writes a time.
	public static func label(minutes: Int) -> String {
		let h = minutes / 60, m = minutes % 60
		return m == 0 ? "\(h)h" : "\(h)h\(m < 10 ? "0" : "")\(m)"
	}

	/// Where a stop at `time` goes among a day's stops: after the last one at or before its time, so
	/// the day reads in order (stops without a time keep their place).
	public static func insertionIndex(_ time: String, in stops: [TripStop]) -> Int {
		guard let t = minutes(time) else { return stops.count }
		if let i = stops.lastIndex(where: { minutes($0.time).map { $0 <= t } ?? false }) { return i + 1 }
		return stops.firstIndex(where: { minutes($0.time) != nil }) ?? stops.count
	}
}

/// Opening hours as the place's page wrote them, made Brazilian: "8 AM–8 PM" → "8h–20h",
/// "Closed" → "Fechado".
public enum Hours {
	public static func portuguese(_ s: String) -> String {
		var out = s
		let words = [("Open 24 hours", "Aberto 24 horas"), ("Closed", "Fechado"), ("Monday", "Segunda"), ("Tuesday", "Terça"), ("Wednesday", "Quarta"),
			("Thursday", "Quinta"), ("Friday", "Sexta"), ("Saturday", "Sábado"), ("Sunday", "Domingo")]
		for (en, pt) in words { out = out.replacingOccurrences(of: en, with: pt) }
		guard let re = try? NSRegularExpression(pattern: "(\\d{1,2})(?::(\\d{2}))?\\s?([AaPp])\\.?[Mm]\\.?") else { return out }
		let ns = out as NSString
		var result = ""
		var last = 0
		for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
			result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
			var h = Int(ns.substring(with: m.range(at: 1))) ?? 0
			let min = m.range(at: 2).location == NSNotFound ? 0 : Int(ns.substring(with: m.range(at: 2))) ?? 0
			let pm = ns.substring(with: m.range(at: 3)).lowercased() == "p"
			if pm && h < 12 { h += 12 }
			if !pm && h == 12 { h = 0 }
			result += Stops.label(minutes: h * 60 + min)
			last = m.range.location + m.range.length
		}
		result += ns.substring(from: last)
		return result
	}
}

public struct TripStay: Codable, Sendable, Identifiable, Hashable {
	public var id: String
	public var kind: String
	public var name: String
	public var address: String
	public var lat: Double
	public var lng: Double
	public var link: String
	public var checkIn: String?
	public var checkOut: String?
	public var guests: [String]

	enum CodingKeys: String, CodingKey { case id, kind, name, address, lat, lng, link, guests, checkIn = "check_in", checkOut = "check_out" }

	public var kindLabel: String { ["casa": "Casa", "hotel": "Hotel", "airbnb": "Airbnb"][kind] ?? kind }
}

/// A place found in OpenStreetMap or read from a Google Maps link.
public struct PlaceResult: Codable, Sendable, Hashable, Identifiable {
	public var name: String
	public var detail: String
	public var lat: Double
	public var lng: Double
	public var hours: String?
	public var link: String?
	public var id: String { "\(name)|\(lat)|\(lng)" }

	public init(name: String, detail: String = "", lat: Double, lng: Double, hours: String? = nil, link: String? = nil) {
		self.name = name; self.detail = detail; self.lat = lat; self.lng = lng; self.hours = hours; self.link = link
	}
}

/// A new or changed place. Nil fields are left as they are.
public struct PlaceInput: Encodable, Sendable {
	public var name: String?
	public var category: String?
	public var address: String?
	public var lat: Double?
	public var lng: Double?
	public var hours: String?
	public var note: String?
	public var link: String?

	public init(name: String? = nil, category: String? = nil, address: String? = nil, lat: Double? = nil, lng: Double? = nil, hours: String? = nil, note: String? = nil, link: String? = nil) {
		self.name = name; self.category = category; self.address = address; self.lat = lat; self.lng = lng; self.hours = hours; self.note = note; self.link = link
	}
}

public struct StopInput: Encodable, Sendable {
	public var id: String?
	public var time: String
	public var placeID: String?
	public var label: String
	public var transport: String
	public var note: String

	public init(id: String? = nil, time: String = "", placeID: String? = nil, label: String = "", transport: String = "", note: String = "") {
		self.id = id; self.time = time; self.placeID = placeID; self.label = label; self.transport = transport; self.note = note
	}

	public init(_ s: TripStop) { self.init(id: s.id, time: s.time, placeID: s.placeID, label: s.label, transport: s.transport, note: s.note) }

	enum CodingKeys: String, CodingKey { case id, time, label, transport, note, placeID = "place_id" }
}

public struct StayInput: Encodable, Sendable {
	public var kind: String
	public var name: String
	public var address: String
	public var lat: Double
	public var lng: Double
	public var link: String
	public var checkIn: String
	public var checkOut: String
	public var guests: [String]

	public init(kind: String, name: String, address: String, lat: Double, lng: Double, link: String, checkIn: String, checkOut: String, guests: [String]) {
		self.kind = kind; self.name = name; self.address = address; self.lat = lat; self.lng = lng; self.link = link; self.checkIn = checkIn; self.checkOut = checkOut; self.guests = guests
	}

	enum CodingKeys: String, CodingKey { case kind, name, address, lat, lng, link, guests, checkIn = "check_in", checkOut = "check_out" }
}

extension API {
	public static func roteiro(_ albumID: String) async throws -> Roteiro { try await get("/api/albums/\(albumID)/roteiro") }
	public static func addPlace(_ albumID: String, _ p: PlaceInput) async throws -> TripPlace { try await send("POST", "/api/albums/\(albumID)/roteiro/places", p) }
	public static func updatePlace(_ albumID: String, _ placeID: String, _ p: PlaceInput) async throws -> TripPlace { try await send("PATCH", "/api/albums/\(albumID)/roteiro/places/\(placeID)", p) }
	public static func addPlaceImage(_ albumID: String, _ placeID: String, jpeg: Data) async throws -> TripPlace {
		try await HTTP.json(TripPlace.self, HTTP.request(base, "POST", "/api/albums/\(albumID)/roteiro/places/\(placeID)/images", body: jpeg, contentType: "image/jpeg"))
	}
	public static func deletePlaceImage(_ albumID: String, _ placeID: String, imageID: String) async throws {
		try await call("DELETE", "/api/albums/\(albumID)/roteiro/places/\(placeID)/images/\(imageID)")
	}
	public static func deletePlace(_ albumID: String, _ placeID: String) async throws { try await call("DELETE", "/api/albums/\(albumID)/roteiro/places/\(placeID)") }
	public static func addPlacePhoto(_ albumID: String, _ placeID: String, mediaID: String) async throws {
		try await HTTP.send(HTTP.request(base, "POST", "/api/albums/\(albumID)/roteiro/places/\(placeID)/photos", body: HTTP.body(["media_id": mediaID])))
	}
	public static func removePlacePhoto(_ albumID: String, _ placeID: String, mediaID: String) async throws {
		try await call("DELETE", "/api/albums/\(albumID)/roteiro/places/\(placeID)/photos/\(mediaID)")
	}
	public static func putDay(_ albumID: String, _ day: Day, _ stops: [StopInput]) async throws -> Roteiro {
		try await send("PUT", "/api/albums/\(albumID)/roteiro/days/\(day.iso)", ["stops": stops])
	}
	public static func setVisited(_ albumID: String, _ stopID: String, _ visited: Bool) async throws {
		try await HTTP.send(HTTP.request(base, "POST", "/api/albums/\(albumID)/roteiro/stops/\(stopID)/visited", body: HTTP.body(["visited": visited])))
	}
	public static func addStay(_ albumID: String, _ s: StayInput) async throws -> TripStay { try await send("POST", "/api/albums/\(albumID)/roteiro/stays", s) }
	public static func updateStay(_ albumID: String, _ stayID: String, _ s: StayInput) async throws -> TripStay { try await send("PATCH", "/api/albums/\(albumID)/roteiro/stays/\(stayID)", s) }
	public static func deleteStay(_ albumID: String, _ stayID: String) async throws { try await call("DELETE", "/api/albums/\(albumID)/roteiro/stays/\(stayID)") }

	/// OpenStreetMap places near a point (the trip's map).
	public static func searchPlaces(_ q: String, near lat: Double, _ lng: Double) async throws -> [PlaceResult] {
		try await get("/api/places", query: ["q": q, "lat": String(lat), "lng": String(lng)])
	}
	/// A Google Maps link, or the text Google Maps shares, read for its name and position.
	public static func placeFromLink(_ text: String) async throws -> PlaceResult { try await send("POST", "/api/places/from-link", ["url": text]) }
}
