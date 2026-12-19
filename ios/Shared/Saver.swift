import AlbumsKit
import Foundation
import Photos
import SwiftUI

/// Saves originals, as they were sent (HEIC, 4K video), to the phone's Photos, one at a time. Only "add
/// photos" access is asked for. The links are signed, so no token is sent. People pick first (`SaveQuestion`,
/// `.saveChoice`) how they show in Photos: as new (dated now, so on top) or on the day they were taken.
/// Android does the same; there the date inside the file is rewritten, here Photos takes its own date.
@MainActor
final class Saver: ObservableObject {
	static let shared = Saver()

	@Published private(set) var total = 0
	@Published private(set) var done = 0
	@Published private(set) var failed = 0
	/// What happened, for a few seconds after it ends.
	@Published private(set) var message: String?

	private var queue: [(url: String, name: String, isVideo: Bool, asNew: Bool, takenAt: Date?)] = []
	/// Published, so "Salvando…" shows as soon as the saving starts, not only when an item ends.
	@Published private var running = false

	var active: Bool { running }
	var status: String? {
		if running { return total == 1 ? "Salvando na galeria…" : "Salvando \(min(done + failed + 1, total)) de \(total) na galeria…" }
		return message
	}

	/// Queues the ones that can be saved; returns how many. As new, oldest first: each is dated when it's
	/// saved, so the newest ends on top, as in the album.
	@discardableResult
	func save(_ items: [Media], asNew: Bool) -> Int {
		var ready = items.filter(\.canSave)
		if asNew { ready.sort { (Moments.parse($0.moment) ?? .distantPast) < (Moments.parse($1.moment) ?? .distantPast) } }
		guard !ready.isEmpty else {
			show("Ainda não dá para salvar: o original está chegando.")
			return 0
		}
		if !running { total = 0; done = 0; failed = 0 }
		total += ready.count
		queue += ready.map { ($0.url, $0.saveName, $0.isVideo, asNew, Moments.parse($0.takenAt)) }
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
				try await Self.saveOne(url: item.url, name: item.name, isVideo: item.isVideo, date: item.asNew ? Date() : item.takenAt)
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

	/// Downloads to a file (a 4K video never sits in memory) under its own name, which Photos keeps. With a
	/// `date`, that's the one Photos files it under; without, Photos reads it from the file.
	/// `@concurrent`: the move and the Photos change run off the main thread.
	@concurrent nonisolated private static func saveOne(url: String, name: String, isVideo: Bool, date: Date?) async throws {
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
			let request = PHAssetCreationRequest.forAsset()
			request.addResource(with: isVideo ? .video : .photo, fileURL: file, options: options)
			if let date { request.creationDate = date }
		}
	}
}

/// Asks before saving: as new or with the original date, then saves. `items` set shows the question.
struct SaveChoice: ViewModifier {
	@Binding var items: [Media]?
	var onSave: () -> Void

	func body(content: Content) -> some View {
		let list = items ?? []
		let q = SaveQuestion(list)
		content.confirmationDialog(q.title, isPresented: Binding(get: { items != nil }, set: { if !$0 { items = nil } }), titleVisibility: .visible) {
			Button(q.asNew) { Saver.shared.save(list, asNew: true); onSave() }
			Button(q.original) { Saver.shared.save(list, asNew: false); onSave() }
			Button("Cancelar", role: .cancel) {}
		} message: {
			Text(q.message)
		}
	}
}

extension View {
	/// The question before saving originals to Photos (see `SaveChoice`).
	func saveChoice(_ items: Binding<[Media]?>, onSave: @escaping () -> Void = {}) -> some View {
		modifier(SaveChoice(items: items, onSave: onSave))
	}
}
