import Foundation

/// What the share extension hands to the app, through the App Group's folder: photos and videos
/// (copied files) and links (a Google Maps place, for the Roteiro). The app asks where they go.
nonisolated struct InboxItem: Codable, Identifiable {
	var id: String
	/// A file name in the item's folder, for photos and videos.
	var file: String?
	var isVideo: Bool
	/// The shared text or link (Google Maps shares "Name https://maps.app.goo.gl/…").
	var text: String?
}

nonisolated enum Inbox {
	static var folder: URL? { WidgetStore.folder?.appending(path: "Inbox", directoryHint: .isDirectory) }

	static func items() -> [InboxItem] {
		guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
		return names.sorted().compactMap { name in
			let url = folder.appending(path: name).appending(path: "item.json")
			guard let data = try? Data(contentsOf: url) else { return nil }
			return try? JSONDecoder().decode(InboxItem.self, from: data)
		}
	}

	static func fileURL(_ item: InboxItem) -> URL? {
		guard let file = item.file else { return nil }
		return folder?.appending(path: item.id).appending(path: file)
	}

	static func add(file: URL?, isVideo: Bool, text: String?) throws {
		guard let folder else { throw CocoaError(.fileNoSuchFile) }
		let id = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8))"
		let dir = folder.appending(path: id, directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		var name: String?
		if let file {
			name = file.lastPathComponent
			try FileManager.default.copyItem(at: file, to: dir.appending(path: name!))
		}
		let item = InboxItem(id: id, file: name, isVideo: isVideo, text: text)
		try JSONEncoder().encode(item).write(to: dir.appending(path: "item.json"))
	}

	static func remove(_ item: InboxItem) {
		guard let folder else { return }
		try? FileManager.default.removeItem(at: folder.appending(path: item.id))
	}
}
