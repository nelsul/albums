import Foundation

/// A calendar day, without time or zone ("2026-11-11" in the API).
public struct Day: Hashable, Comparable, Sendable {
	public var year: Int, month: Int, day: Int

	public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }

	public init?(_ iso: String?) {
		guard let iso, iso.count >= 10 else { return nil }
		let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
		guard p.count == 3, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
		self.init(year: p[0], month: p[1], day: p[2])
	}

	/// The day it is at a moment, in a time zone.
	public init(_ date: Date, in zone: TimeZone) {
		let c = Calendars.gregorian(zone).dateComponents([.year, .month, .day], from: date)
		self.init(year: c.year!, month: c.month!, day: c.day!)
	}

	var date: Date { Calendars.utc.date(from: DateComponents(year: year, month: month, day: day))! }

	public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

	public func adding(days n: Int) -> Day {
		Day(Date(timeInterval: Double(n) * 86_400, since: date), in: TimeZone(identifier: "UTC")!)
	}

	public static func - (a: Day, b: Day) -> Int { Int((a.date.timeIntervalSince(b.date) / 86_400).rounded()) }
	public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

/// Moments from the API: ISO 8601 with an offset, sometimes with microseconds (Postgres).
public enum Moments {
	/// Parses with `Date.ISO8601FormatStyle`, about 170 times faster than `ISO8601DateFormatter` (~0.4 µs
	/// against ~60 µs a moment): the apps parse every photo's moment when they sort, merge and group a
	/// feed of thousands, on the main thread. The old formatter stays as a fallback for odd strings.
	public static func parse(_ s: String?) -> Date? {
		guard var s, !s.isEmpty else { return nil }
		// Both parsers take at most milliseconds the same way everywhere: cut longer fractions.
		if let dot = s.firstIndex(of: "."), let end = s[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
			let frac = s[s.index(after: dot)..<end]
			if frac.count > 3 { s.replaceSubrange(s.index(after: dot)..<end, with: frac.prefix(3)) }
		}
		let fractional = s.contains(".")
		if let d = try? (fractional ? fractionalStyle : wholeStyle).parse(s) { return d }
		return (fractional ? self.fractional : whole).date(from: s)
	}

	private static let wholeStyle = Date.ISO8601FormatStyle()
	private static let fractionalStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

	nonisolated(unsafe) private static let whole: ISO8601DateFormatter = {
		let f = ISO8601DateFormatter()
		f.formatOptions = [.withInternetDateTime]
		return f
	}()

	nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
		let f = ISO8601DateFormatter()
		f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		return f
	}()
}

extension Day {
	/// "11/11": the day and month, how the apps name a trip's days.
	public var short: String { String(format: "%02d/%02d", day, month) }
	/// "SEX": the weekday, short, in Portuguese.
	public var weekdayShort: String { ["DOM", "SEG", "TER", "QUA", "QUI", "SEX", "SÁB"][weekday - 1] }
	/// "terça-feira": the weekday in full, for VoiceOver.
	public var weekdayName: String { ["domingo", "segunda-feira", "terça-feira", "quarta-feira", "quinta-feira", "sexta-feira", "sábado"][weekday - 1] }
	/// "1 de dezembro": the day and month in words, for VoiceOver.
	public var spoken: String { "\(day) de \(Trips.monthNames[month - 1])" }
	var weekday: Int { Calendars.utc.component(.weekday, from: date) }
}

/// Gregorian calendars made once: making one per call costs more than the work done with it.
enum Calendars {
	static let utc: Calendar = gregorian(TimeZone(identifier: "UTC")!)

	static func gregorian(_ zone: TimeZone) -> Calendar {
		if zone == current.timeZone { return current }
		var cal = Calendar(identifier: .gregorian)
		cal.timeZone = zone
		return cal
	}

	nonisolated(unsafe) private static var cached: Calendar?
	private static let lock = NSLock()
	/// The phone's zone, remade when it changes (travel).
	static var current: Calendar {
		lock.lock(); defer { lock.unlock() }
		let zone = TimeZone.current
		if let c = cached, c.timeZone == zone { return c }
		var cal = Calendar(identifier: .gregorian)
		cal.timeZone = zone
		cached = cal
		return cal
	}
}

/// Days, dates and their Portuguese labels for albums with a start and an end (trips first of all).
public enum Trips {
	static let months = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
	static let monthNames = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]

	/// Every day of the trip, first to last. Empty without both dates; capped at a year.
	public static func days(_ start: Day?, _ end: Day?) -> [Day] {
		guard let start, let end, end >= start else { return [] }
		return (0...min(end - start, 365)).map { start.adding(days: $0) }
	}

	/// Which day of the trip (from 1) a moment falls on, in a time zone; nil outside the trip.
	public static func dayNumber(_ start: Day?, _ end: Day?, moment: String?, zone: TimeZone = .current) -> Int? {
		guard let start, let end, let date = Moments.parse(moment) else { return nil }
		let day = Day(date, in: zone)
		guard day >= start, day <= end else { return nil }
		return day - start + 1
	}

	/// Today's day of the trip, or nil when it isn't happening.
	public static func today(_ start: Day?, _ end: Day?, today: Day = Day(Date(), in: .current)) -> Int? {
		guard let start, let end, today >= start, today <= end else { return nil }
		return today - start + 1
	}

	/// "3–10 fev", "28 jan – 4 fev", "12 jan": short and in Portuguese.
	public static func range(_ start: Day?, _ end: Day?) -> String {
		guard let start else { return "" }
		guard let end, end != start else { return "\(start.day) \(months[start.month - 1])" }
		if start.month == end.month && start.year == end.year { return "\(start.day)–\(end.day) \(months[end.month - 1])" }
		return "\(start.day) \(months[start.month - 1]) – \(end.day) \(months[end.month - 1])"
	}

	/// An album's days on its tag: `range`, with the year once it isn't this one ("21 out 2023"): an
	/// album of years ago doesn't read as this year's.
	public static func dated(_ start: Day?, _ end: Day?, today: Day = Day(Date(), in: .current)) -> String {
		guard let start else { return "" }
		let year = (end ?? start).year
		return year == today.year ? range(start, end) : "\(range(start, end)) \(year)"
	}
}

/// Labels for moments, in Portuguese and the phone's time zone.
public enum Labels {
	static let weekdays = ["Dom", "Seg", "Ter", "Qua", "Qui", "Sex", "Sáb"]

	/// "Qua, 5 fev · 11:42", and with its year once that isn't this one: "Sáb, 21 out 2023 · 20:10"
	/// (a feed runs across years, and "21 out" alone reads as this year's). `dayOnly` leaves the hour
	/// out, for a date whose hour isn't known.
	public static func moment(_ iso: String, dayOnly: Bool = false, now: Date = Date(), zone: TimeZone = .current) -> String {
		guard let d = Moments.parse(iso) else { return "" }
		let cal = Calendars.gregorian(zone)
		let c = cal.dateComponents([.weekday, .day, .month, .year, .hour, .minute], from: d)
		let year = c.year! == cal.component(.year, from: now) ? "" : " \(c.year!)"
		let day = "\(weekdays[c.weekday! - 1]), \(c.day!) \(Trips.months[c.month! - 1])\(year)"
		return dayOnly ? day : "\(day) · \(two(c.hour!)):\(two(c.minute!))"
	}

	static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

	/// "agora", "5 min", "3 h", "2 d", else "5 fev": how long ago, for comments.
	public static func ago(_ iso: String, now: Date = Date(), zone: TimeZone = .current) -> String {
		guard let d = Moments.parse(iso) else { return "" }
		let s = now.timeIntervalSince(d)
		switch s {
		case ..<60: return "agora"
		case ..<3600: return "\(Int(s / 60)) min"
		case ..<86_400: return "\(Int(s / 3600)) h"
		case ..<(7 * 86_400): return "\(Int(s / 86_400)) d"
		default:
			let day = Day(d, in: zone)
			return "\(day.day) \(Trips.months[day.month - 1])"
		}
	}
}
