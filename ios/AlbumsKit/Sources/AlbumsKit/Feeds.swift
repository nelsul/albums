import Foundation

/// An album's feed as the apps keep it: newest moment first, then by id, the order the API sends.
public enum Feeds {
	static func moment(_ m: Media) -> Date { Moments.parse(m.moment) ?? .distantPast }

	/// Does `a` come before `b` in the feed?
	public static func before(_ a: Media, _ b: Media) -> Bool {
		let ma = moment(a), mb = moment(b)
		return ma != mb ? ma > mb : a.id > b.id
	}

	/// Puts a fresh first page over a loaded feed: the page wins for everything from its newest item down
	/// to its oldest (new items appear, deleted ones go), and what's older than the page stays as loaded.
	public static func mergeTop(_ old: [Media], _ page: [Media]) -> [Media] {
		guard let oldest = page.last else { return old }
		let ids = Set(page.map(\.id))
		let older = old.filter { before(oldest, $0) && !ids.contains($0.id) }
		return (page + older).sorted(by: before)
	}
}
