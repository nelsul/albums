import Nuke
import SwiftUI

/// How heavy the app lets itself be on this iPhone (Perfil › Desempenho). An iPhone 8 has 2 GB of
/// memory and the newest ones 12: what the app decodes, keeps in memory and animates follows the phone,
/// and the person changes each piece. Read from here everywhere, never a number written in a screen.
final class Tuning: ObservableObject {
	static let shared = Tuning()

	/// Three steps of the same thing: how sharp, how much in memory.
	enum Level: String, CaseIterable, Identifiable {
		case low, medium, high
		var id: String { rawValue }
	}

	/// The three choices at the top of the screen: each sets the pieces below it.
	enum Preset: String, CaseIterable, Identifiable {
		case light, balanced, full
		var id: String { rawValue }

		var quality: Level { self == .light ? .low : self == .balanced ? .medium : .high }
		var memory: Level { quality }
		var effects: Bool { self != .light }
	}

	/// Little memory (the iPhone 8 has 2 GB, the 8 Plus and the X 3 GB): the app starts light there.
	static let modest = ProcessInfo.processInfo.physicalMemory < 3_500_000_000
	static var standard: Preset { modest ? .light : .full }

	/// How sharp photos are decoded full screen and in the home's feed.
	@Published var quality: Level { didSet { store(quality.rawValue, "quality") } }
	/// How many decoded pictures stay in memory, and how many download at once.
	@Published var memory: Level { didSet { store(memory.rawValue, "memory"); if memory != oldValue { applyImages() } } }
	/// A live blur behind the glass (before iOS 26) and the cover moving with the scroll.
	@Published var effects: Bool { didSet { store(effects, "effects") } }
	/// Videos start by themselves full screen; off, with a tap.
	@Published var autoplay: Bool { didSet { store(autoplay, "autoplay") } }
	/// The photo map, the Roteiro's map and "where this was taken".
	@Published var maps: Bool { didSet { store(maps, "maps") } }

	private init() {
		let d = UserDefaults.standard
		let preset = Self.standard
		quality = d.string(forKey: Self.key("quality")).flatMap(Level.init) ?? preset.quality
		memory = d.string(forKey: Self.key("memory")).flatMap(Level.init) ?? preset.memory
		effects = d.object(forKey: Self.key("effects")) as? Bool ?? preset.effects
		autoplay = d.object(forKey: Self.key("autoplay")) as? Bool ?? true
		maps = d.object(forKey: Self.key("maps")) as? Bool ?? true
	}

	private static func key(_ name: String) -> String { "tuning.\(name)" }
	private func store(_ value: Any, _ name: String) { UserDefaults.standard.set(value, forKey: Self.key(name)) }

	/// The preset the pieces add up to, if any.
	var preset: Preset? { Preset.allCases.first { $0.quality == quality && $0.memory == memory && $0.effects == effects } }

	func use(_ p: Preset) {
		quality = p.quality
		memory = p.memory
		effects = p.effects
	}

	/// What this iPhone starts with.
	func reset() {
		use(Self.standard)
		autoplay = true
		maps = true
	}

	// MARK: What the pieces mean

	/// The longest side, in pixels, a full-screen photo is decoded at: never more than the screen shows
	/// (the display version is 1600 px at most).
	func photoPixels(screen: CGFloat) -> CGFloat {
		switch quality {
		case .low: min(screen, 1000)
		case .medium: min(screen, 1600)
		case .high: screen
		}
	}

	/// The same for a photo in the home's feed (as wide as the screen, not as tall).
	var feedPixels: CGFloat {
		switch quality {
		case .low: 750
		case .medium: 1100
		case .high: 1400
		}
	}

	/// Decoded pictures kept in memory.
	var memoryBytes: Int {
		switch memory {
		case .low: 48 << 20
		case .medium: 128 << 20
		case .high: 320 << 20
		}
	}

	/// How many pictures download at once (and how many connections the bucket gets).
	var picturesAtATime: Int {
		switch memory {
		case .low: 6
		case .medium: 10
		case .high: 16
		}
	}

	/// Photos fetched ahead on each side of the one on screen, full screen.
	var photosAhead: Int { memory == .low ? 1 : 2 }

	/// The picture pipeline, set up for the memory chosen. Run at launch and when the choice changes.
	func applyImages() {
		// Photos on disk by their path (signed URLs change daily): kept for good in the albums that keep
		// theirs, else in a cache (`KeptPhotos`).
		var images = ImagePipeline.Configuration()
		images.dataCache = KeptPhotos.shared
		// Only the downloaded files go on disk. Tiles and full screens are decoded from them at their
		// size by ImageIO (a thumbnail, cheap), and the grid's levels share three sizes kept in memory:
		// storing every decoded size too wrote a JPEG copy per size (full screen ones bigger than the file).
		images.dataCachePolicy = .storeOriginalData
		// Decoded pictures in memory: a clear ceiling (Nuke's default is 15% of the RAM, up to 768 MB),
		// so a long scroll of full-width photos doesn't get the app closed in the background.
		images.imageCache = ImageCache(costLimit: memoryBytes)
		// Up to 16 pictures at a time instead of Nuke's 6. A tile is one request that takes about half a
		// second to start answering (the bucket speaks HTTP/1.1: one request per connection), so the grid
		// filled at about 11 tiles a second whatever the connection (docs/research/grid-performance.md).
		let session = URLSessionConfiguration.default
		session.urlCache = nil
		session.httpMaximumConnectionsPerHost = picturesAtATime
		images.dataLoader = DataLoader(configuration: session)
		images.dataLoadingQueue.maxConcurrentOperationCount = picturesAtATime
		ImagePipeline.shared = ImagePipeline(configuration: images)
	}
}
