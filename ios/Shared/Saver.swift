import AlbumsKit
import Foundation
import Photos

/// Saves originals, as they were sent (HEIC, 4K video), to the phone's Photos, one at a time. Only "add
/// photos" access is asked for. The links are signed, so no token is sent. The same as Android, which uses
/// the system's download manager.
@MainActor
final class Saver: ObservableObject {
	static let shared = Saver()

	@Published private(set) var total = 0
	@Published private(set) var done = 0
	@Published private(set) var failed = 0
	/// What happened, for a few seconds after it ends.
	@Published private(set) var message: String?

	private var queue: [(url: String, name: String, isVideo: Bool)] = []
	private var running = false

	var active: Bool { running }
	var status: String? {
		if running { return total == 1 ? "Salvando na galeria…" : "Salvando \(min(done + failed + 1, total)) de \(total) na galeria…" }
		return message
	}

	/// Queues the ones that can be saved; returns how many.
	@discardableResult
	func save(_ items: [Media]) -> Int {
		let ready = items.filter(\.canSave)
		guard !ready.isEmpty else {
			show("Ainda não dá para salvar: o original está chegando.")
			return 0
		}
		if !running { total = 0; done = 0; failed = 0 }
		total += ready.count
		queue += ready.map { ($0.url, $0.saveName, $0.isVideo) }
		message = nil
		if !running { Task { await run() } }
		return ready.count
	}

	private func run() async {
		running = true
		let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
		guard access == .authorized || access == .limited else {
			failed += queue.count
			queue = []
			running = false
			let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Albums"
			show("Sem acesso às Fotos. Em Ajustes › \(app) › Fotos, escolha Adicionar Apenas.")
			return
		}
		while !queue.isEmpty {
			let item = queue.removeFirst()
			do {
				try await Self.saveOne(url: item.url, name: item.name, isVideo: item.isVideo)
				done += 1
			} catch {
				failed += 1
			}
		}
		running = false
		if failed == 0 {
			show(done == 1 ? "Salvo na galeria" : "\(done) itens salvos na galeria")
		} else {
			show(done == 0 ? "Não deu para salvar. Tente de novo." : "\(done) salvos, \(failed) com erro")
		}
	}

	private func show(_ text: String) {
		message = text
		Task {
			try? await Task.sleep(nanoseconds: 3_500_000_000)
			if message == text && !running { message = nil }
		}
	}

	/// Downloads to a file (a 4K video never sits in memory) under its own name, which Photos keeps.
	/// `@concurrent`: the move and the Photos change run off the main thread.
	@concurrent nonisolated private static func saveOne(url: String, name: String, isVideo: Bool) async throws {
		guard let u = URL(string: url) else { throw URLError(.badURL) }
		let (tmp, response) = try await URLSession.shared.download(from: u)
		guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
		let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: dir) }
		let file = dir.appendingPathComponent(name)
		try FileManager.default.moveItem(at: tmp, to: file)
		try await PHPhotoLibrary.shared().performChanges {
			let options = PHAssetResourceCreationOptions()
			options.originalFilename = name
			PHAssetCreationRequest.forAsset().addResource(with: isVideo ? .video : .photo, fileURL: file, options: options)
		}
	}
}
