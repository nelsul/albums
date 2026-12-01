import Foundation

/// What the home-screen widget shows, written by the app into the App Group the two share
/// (group.com.nelsul.albums). Without that capability the widget has nothing and asks to open the app.
nonisolated struct TripSnapshot: Codable {
	var albumID: String
	var title: String
	/// Today's day of the trip and how many days it has; nil outside the trip.
	var day: Int?
	var days: Int
	var dates: String
	/// The cover, ~600 px JPEG, next to the snapshot in the group's folder.
	var hasPhoto: Bool
	var updated: Date
}

nonisolated enum WidgetStore {
	static let group = "group.com.nelsul.albums"
	static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
	static var snapshotURL: URL? { folder?.appending(path: "trip.json") }
	static var photoURL: URL? { folder?.appending(path: "trip.jpg") }

	static func load() -> TripSnapshot? {
		guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
		return try? JSONDecoder().decode(TripSnapshot.self, from: data)
	}

	static func save(_ s: TripSnapshot?, photo: Data?) {
		guard let url = snapshotURL else { return }
		if let s, let data = try? JSONEncoder().encode(s) { try? data.write(to: url) } else { try? FileManager.default.removeItem(at: url) }
		if let photo, let p = photoURL { try? photo.write(to: p) }
	}
}
