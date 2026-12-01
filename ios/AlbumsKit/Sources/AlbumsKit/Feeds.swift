import Foundation

/// An album's feed as the apps keep it: newest moment first, then by id, the order the API sends.
public enum Feeds {
	static func moment(_ m: Media) -> Date { Moments.parse(m.moment) ?? .distantPast }

	/// Does `a` come before `b` in the feed?
	public static func before(_ a: Media, _ b: Media) -> Bool { before((moment(a), a.id), (moment(b), b.id)) }

	static func before(_ a: (Date, String), _ b: (Date, String)) -> Bool { a.0 != b.0 ? a.0 > b.0 : a.1 > b.1 }

	/// Sorts in feed order, reading each moment once (a comparator that parses both sides on every
	/// comparison costs a second for a few thousand photos).
	public static func sorted(_ items: [Media]) -> [Media] {
		items.map { ((moment($0), $0.id), $0) }.sorted { before($0.0, $1.0) }.map(\.1)
	}

	/// Puts a fresh first page over a loaded feed: the page wins for everything from its newest item down
	/// to its oldest (new items appear, deleted ones go), and what's older than the page stays as loaded.
	public static func mergeTop(_ old: [Media], _ page: [Media]) -> [Media] {
		guard let oldest = page.last else { return old }
		let ids = Set(page.map(\.id))
		let floor = (moment(oldest), oldest.id)
		let older = old.filter { !ids.contains($0.id) && before(floor, (moment($0), $0.id)) }
		let top = isSorted(page) ? page : sorted(page)
		// Both halves are in order and everything in `older` comes after the page: no sort needed.
		return isSorted(older) ? top + older : sorted(top + older)
	}

	/// Puts one item where it belongs (replacing the one with its id), by binary search.
	public static func inserting(_ m: Media, into feed: [Media]) -> [Media] {
		var feed = feed
		feed.removeAll { $0.id == m.id }
		let key = (moment(m), m.id)
		var lo = 0, hi = feed.count
		while lo < hi {
			let mid = (lo + hi) / 2
			if before((moment(feed[mid]), feed[mid].id), key) { lo = mid + 1 } else { hi = mid }
		}
		feed.insert(m, at: lo)
		return feed
	}

	static func isSorted(_ items: [Media]) -> Bool {
		guard items.count > 1 else { return true }
		var prev = (moment(items[0]), items[0].id)
		for m in items.dropFirst() {
			let k = (moment(m), m.id)
			if !before(prev, k) { return false }
			prev = k
		}
		return true
	}

	/// Where each day of a trip sits in a feed (in feed order, so every day is one stretch): the day
	/// number (from 1) to its range of indices. Items outside the trip, or without a moment, aren't in any.
	public static func dayRanges(_ feed: [Media], start: Day?, end: Day?, zone: TimeZone = .current) -> [Int: Range<Int>] {
		guard let start, let end else { return [:] }
		let cal = Calendars.gregorian(zone)
		var out: [Int: Range<Int>] = [:]
		for (i, m) in feed.enumerated() {
			guard let d = Moments.parse(m.moment) else { continue }
			let c = cal.dateComponents([.year, .month, .day], from: d)
			let day = Day(year: c.year!, month: c.month!, day: c.day!)
			guard day >= start, day <= end else { continue }
			let n = day - start + 1
			if let r = out[n] { out[n] = r.lowerBound..<(i + 1) } else { out[n] = i..<(i + 1) }
		}
		return out
	}
}
