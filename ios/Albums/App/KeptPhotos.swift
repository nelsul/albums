import AlbumsKit
import Foundation
import Nuke
import os

/// The pictures kept on this iPhone for good. What the app downloads to show (a tile's thumbnail, a
/// photo's full-screen version) used to sit only in a cache: the system may empty it, and past 600 MB
/// the oldest go. In an album that keeps its photos, those same files go to a folder that only the
/// person empties (Perfil › Armazenamento), so a photo seen once opens at once from then on, with no
/// network. Videos aren't kept, only their thumbnail. The album's list of photos is kept with them, so
/// the album itself opens without the network.
///
/// It's the picture pipeline's disk cache: Nuke asks it for a file by its key (the picture's address
/// without the query) and hands it what it downloads. A kept file is found first; everything else goes
/// to `temporary`, the cache as it was.
nonisolated final class KeptPhotos: DataCaching, Sendable {
	static let shared = KeptPhotos()

	/// The cache as it was: pictures of albums that don't keep theirs, covers, avatars, posters.
	let temporary: DataCache?

	private struct State {
		var keepByDefault: Bool
		/// Albums the person chose one by one: kept or not, whatever the default says.
		var choices: [String: Bool]
		/// Handed over by Nuke and not on disk yet, by file path: found if asked for meanwhile.
		var writing: [String: Data] = [:]
	}
	private let state: OSAllocatedUnfairLock<State>
	/// Every write and removal, one after the other: a removal never runs before a write asked earlier.
	private let disk = DispatchQueue(label: "com.nelsul.albums.kept", qos: .utility)
	private let root: URL

	private static let defaultKey = "keepPhotos", choicesKey = "keepPhotosByAlbum"

	private init() {
		let cache = try? DataCache(name: "com.nelsul.albums.images")
		cache?.sizeLimit = 600 * 1024 * 1024
		temporary = cache
		let d = UserDefaults.standard
		state = OSAllocatedUnfairLock(initialState: State(
			keepByDefault: d.object(forKey: Self.defaultKey) as? Bool ?? true,
			choices: d.dictionary(forKey: Self.choicesKey) as? [String: Bool] ?? [:]))
		// Not in the backups: every file can be downloaded again.
		var dir = URL.applicationSupportDirectory.appending(path: "Kept", directoryHint: .isDirectory)
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		var values = URLResourceValues()
		values.isExcludedFromBackup = true
		try? dir.setResourceValues(values)
		root = dir
	}

	// MARK: Which albums keep their photos

	/// New albums, and those the person never chose for, follow this.
	var keepByDefault: Bool { state.withLock { $0.keepByDefault } }

	func keeps(_ albumID: String) -> Bool { state.withLock { $0.choices[albumID] ?? $0.keepByDefault } }

	/// Turning it off removes what's kept of every album that followed it.
	func setKeepByDefault(_ on: Bool) async {
		let choices = state.withLock { s in s.keepByDefault = on; return s.choices }
		UserDefaults.standard.set(on, forKey: Self.defaultKey)
		if !on { await remove { !(choices[$0] ?? false) } }
	}

	/// Turning it off removes what's kept of the album.
	func setKeeps(_ albumID: String, _ on: Bool) async {
		let choices = state.withLock { s in
			// The same as the default is no choice: the album goes back to following it.
			if on == s.keepByDefault { s.choices[albumID] = nil } else { s.choices[albumID] = on }
			return s.choices
		}
		UserDefaults.standard.set(choices, forKey: Self.choicesKey)
		if !on { await remove { $0 == albumID } }
	}

	// MARK: What's kept

	/// Bytes on disk per album.
	func usage() async -> [String: Int] {
		await withCheckedContinuation { done in
			disk.async {
				var out: [String: Int] = [:]
				let fm = FileManager.default
				for album in (try? fm.contentsOfDirectory(at: self.root, includingPropertiesForKeys: nil)) ?? [] {
					let files = (try? fm.contentsOfDirectory(at: album, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])) ?? []
					let bytes = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
					if bytes > 0 { out[album.lastPathComponent] = bytes }
				}
				done.resume(returning: out)
			}
		}
	}

	/// Removes what's kept of the albums `which` picks (all of them by default). Their choices stay.
	func remove(_ which: @escaping @Sendable (String) -> Bool = { _ in true }) async {
		await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
			disk.async {
				let fm = FileManager.default
				for album in (try? fm.contentsOfDirectory(at: self.root, includingPropertiesForKeys: nil)) ?? [] where which(album.lastPathComponent) {
					try? fm.removeItem(at: album)
				}
				done.resume()
			}
		}
	}

	/// A photo deleted from its album leaves this iPhone too.
	func remove(_ mediaID: String, in albumID: String) {
		disk.async {
			for name in Self.kept { try? FileManager.default.removeItem(at: self.root.appending(path: albumID).appending(path: "\(mediaID)-\(name)")) }
		}
	}

	/// After an album's whole feed loaded: what's kept of photos no longer in it goes.
	func prune(_ albumID: String, keeping ids: Set<String>) {
		disk.async {
			let fm = FileManager.default
			for file in (try? fm.contentsOfDirectory(at: self.root.appending(path: albumID), includingPropertiesForKeys: nil)) ?? [] {
				let name = file.lastPathComponent
				guard let dash = name.lastIndex(of: "-") else { continue }
				if !ids.contains(String(name[..<dash])) { try? fm.removeItem(at: file) }
			}
		}
	}

	/// After the albums loaded: what's kept of albums the person is no longer in goes.
	func pruneAlbums(keeping ids: Set<String>) {
		Task { await remove { !ids.contains($0) } }
	}

	// MARK: The album's list of photos

	/// The album's list as it last loaded, in its folder (so it's removed with what's kept): the album
	/// opens with it at once, before the server answers, and it's all there is without the network.
	/// Only for an album that keeps its photos. Packed: the addresses repeat a lot.
	func saveFeed(_ items: [Media], of albumID: String) {
		guard keeps(albumID) else { return }
		disk.async {
			guard self.keeps(albumID), let json = try? JSONEncoder().encode(items),
				let packed = try? (json as NSData).compressed(using: .zlib) else { return }
			let dir = self.root.appending(path: albumID)
			try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
			try? packed.write(to: dir.appending(path: Self.feedFile), options: .atomic)
		}
	}

	func savedFeed(of albumID: String) async -> [Media]? {
		guard keeps(albumID) else { return nil }
		return await withCheckedContinuation { done in
			disk.async {
				let file = self.root.appending(path: albumID).appending(path: Self.feedFile)
				let json = (try? Data(contentsOf: file)).flatMap { try? ($0 as NSData).decompressed(using: .zlib) as Data }
				done.resume(returning: json.flatMap { try? JSONDecoder().decode([Media].self, from: $0) })
			}
		}
	}

	/// No "-" in the name: `prune` takes it for no photo's file and leaves it.
	private static let feedFile = "feed"

	// MARK: Nuke's disk cache

	/// Where a picture is kept: its album's folder, named by the photo. The address is
	/// `…/derived/<album>/<photo>/<file>` (the server's `derivedBase`). Only the thumbnail and a photo's
	/// full-screen version are kept: not a video's poster or the video, not the preview sent while a
	/// photo uploads. An address that isn't shaped like that isn't kept: it goes to the cache, as before.
	private static let kept: Set<String> = ["thumb.webp", "display.webp"]

	private func spot(_ key: String) -> (album: String, file: URL)? {
		guard let mark = key.range(of: "/derived/") else { return nil }
		let parts = key[mark.upperBound...].split(separator: "/", omittingEmptySubsequences: false)
		guard parts.count == 3, !parts[0].isEmpty, !parts[1].isEmpty, Self.kept.contains(String(parts[2])) else { return nil }
		let album = String(parts[0])
		return (album, root.appending(path: album).appending(path: "\(parts[1])-\(parts[2])"))
	}

	func cachedData(for key: String) -> Data? {
		guard let spot = spot(key) else { return temporary?.cachedData(for: key) }
		if let waiting = state.withLock({ $0.writing[spot.file.path] }) { return waiting }
		if let data = try? Data(contentsOf: spot.file, options: .mappedIfSafe) { return data }
		guard let data = temporary?.cachedData(for: key) else { return nil }
		// Downloaded before the album kept its photos: seen again, it moves in.
		if keeps(spot.album) {
			write(data, to: spot)
			temporary?.removeData(for: key)
		}
		return data
	}

	func containsData(for key: String) -> Bool {
		if let spot = spot(key) {
			if state.withLock({ $0.writing[spot.file.path] != nil }) || FileManager.default.fileExists(atPath: spot.file.path) { return true }
		}
		return temporary?.containsData(for: key) ?? false
	}

	func storeData(_ data: Data, for key: String) {
		if let spot = spot(key), keeps(spot.album) { write(data, to: spot) } else { temporary?.storeData(data, for: key) }
	}

	func removeData(for key: String) {
		if let spot = spot(key) { disk.async { try? FileManager.default.removeItem(at: spot.file) } }
		temporary?.removeData(for: key)
	}

	/// "Empty the caches" empties the cache. What's kept goes only from Armazenamento (`remove`).
	func removeAll() { temporary?.removeAll() }

	private func write(_ data: Data, to spot: (album: String, file: URL)) {
		let path = spot.file.path
		state.withLock { $0.writing[path] = data }
		disk.async {
			// Still kept? The album may have been turned off since.
			if self.keeps(spot.album) {
				try? FileManager.default.createDirectory(at: spot.file.deletingLastPathComponent(), withIntermediateDirectories: true)
				try? data.write(to: spot.file, options: .atomic)
			}
			self.state.withLock { $0.writing[path] = nil }
		}
	}
}
