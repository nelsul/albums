import AlbumsKit
import AppIntents
import Foundation

/// An album, for Shortcuts and Siri.
struct AlbumEntity: AppEntity {
	static let typeDisplayRepresentation: TypeDisplayRepresentation = "Álbum"
	static let defaultQuery = AlbumQuery()

	let id: String
	let title: String
	let kind: String

	var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(kind)") }
}

struct AlbumQuery: EntityStringQuery {
	func entities(for identifiers: [String]) async throws -> [AlbumEntity] {
		try await all().filter { identifiers.contains($0.id) }
	}

	func suggestedEntities() async throws -> [AlbumEntity] { try await all() }

	func entities(matching string: String) async throws -> [AlbumEntity] {
		let q = string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
		return try await all().filter { $0.title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(q) }
	}

	private func all() async throws -> [AlbumEntity] {
		try await API.albums().map { AlbumEntity(id: $0.id, title: $0.title, kind: $0.albumKind.label) }
	}
}

/// Where an intent asks the app to go; the app picks it up when it comes to the front.
@MainActor
enum IntentRouter {
	static var route: Route?
	/// Open the photo picker in this album when it shows.
	static var pickPhotosIn: String?
	static var changed: (() -> Void)?
}

struct OpenAlbumIntent: AppIntent {
	static let title: LocalizedStringResource = "Abrir álbum"
	static let description = IntentDescription("Abre um álbum do Albums.")
	static let supportedModes: IntentModes = .foreground

	@Parameter(title: "Álbum") var album: AlbumEntity

	@MainActor
	func perform() async throws -> some IntentResult {
		IntentRouter.route = .album(album.id)
		IntentRouter.changed?()
		return .result()
	}
}

struct AddPhotosIntent: AppIntent {
	static let title: LocalizedStringResource = "Adicionar fotos ao álbum"
	static let description = IntentDescription("Abre o álbum e a escolha de fotos e vídeos para enviar.")
	static let supportedModes: IntentModes = .foreground

	@Parameter(title: "Álbum") var album: AlbumEntity

	@MainActor
	func perform() async throws -> some IntentResult {
		IntentRouter.pickPhotosIn = album.id
		IntentRouter.route = .album(album.id)
		IntentRouter.changed?()
		return .result()
	}
}

struct AlbumsShortcuts: AppShortcutsProvider {
	static var appShortcuts: [AppShortcut] {
		AppShortcut(intent: AddPhotosIntent(), phrases: [
			"Adicionar fotos ao \(.applicationName)",
			"Adicionar fotos a \(\.$album) no \(.applicationName)",
			"Enviar fotos para \(\.$album) no \(.applicationName)",
		], shortTitle: "Adicionar fotos", systemImageName: "photo.badge.plus")
		AppShortcut(intent: OpenAlbumIntent(), phrases: [
			"Abrir \(\.$album) no \(.applicationName)",
			"Abrir álbum no \(.applicationName)",
		], shortTitle: "Abrir álbum", systemImageName: "rectangle.stack")
	}
}
