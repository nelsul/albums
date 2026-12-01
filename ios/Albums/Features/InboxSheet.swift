import AlbumsKit
import SwiftUI

/// What was shared into the Albums (Compartilhar › Albums), waiting for an album: photos and videos
/// are sent to the album picked; a Google Maps place goes into a trip's Roteiro (owner only).
struct InboxSheet: View {
	let items: [InboxItem]
	let done: () -> Void
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@State private var busy = false
	@State private var error: String?
	@State private var discarding = false

	private var media: [InboxItem] { items.filter { $0.file != nil } }
	private var links: [InboxItem] { items.filter { $0.file == nil && $0.text != nil } }
	/// A place goes to a trip I own; photos to any album.
	private var albums: [Album] {
		(repo.albums ?? []).filter { media.isEmpty ? ($0.albumKind == .trip && $0.isOwner) : true }
	}

	var body: some View {
		NavigationStack {
			List {
				Section {
					Text(summary).font(Type.text(15, .semibold))
				}
				if let error { Text(error).foregroundStyle(Ink.error) }
				Section(media.isEmpty ? "Roteiro de qual viagem?" : "Enviar para qual álbum?") {
					if albums.isEmpty { Text(media.isEmpty ? "Você não é dono de nenhuma viagem." : "Nenhum álbum ainda.").foregroundStyle(Ink.muted) }
					ForEach(albums) { a in
						Button { send(to: a) } label: {
							HStack(spacing: 12) {
								Cover(kind: a.albumKind, url: repo.coverOf(a), pixelSize: 150).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
								VStack(alignment: .leading, spacing: 2) {
									Text(a.title).font(Type.text(16, .bold)).foregroundStyle(Ink.text)
									Text(a.albumKind.label).font(Type.small).foregroundStyle(Ink.muted)
								}
							}
						}
						.disabled(busy)
					}
				}
			}
			.scrollContentBackground(.hidden)
			.background(Ink.bg.ignoresSafeArea())
			.navigationTitle("Compartilhado")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Descartar") { discarding = true }
				}
			}
			.confirmationDialog("Descartar o que foi compartilhado?", isPresented: $discarding, titleVisibility: .visible) {
				Button("Descartar", role: .destructive) { items.forEach(Inbox.remove); done() }
			} message: { Text("As fotos continuam na sua galeria; só não vão para um álbum.") }
			.overlay { if busy { ProgressView().padding(20).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20)) } }
		}
		.task { if repo.albums == nil { try? await repo.loadHome() } }
	}

	private var summary: String {
		var parts: [String] = []
		if !media.isEmpty { parts.append(media.count == 1 ? "1 foto ou vídeo" : "\(media.count) fotos e vídeos") }
		if !links.isEmpty { parts.append(links.count == 1 ? "1 lugar" : "\(links.count) lugares") }
		return parts.joined(separator: " e ")
	}

	private func send(to album: Album) {
		busy = true; error = nil
		Task {
			defer { busy = false }
			var files: [(file: PickedFile, assetID: String?)] = []
			for item in media {
				if let url = Inbox.fileURL(item), let kept = try? Uploader.keep(url) { files.append((PickedFile(url: kept), nil)) }
				Inbox.remove(item)
			}
			if !files.isEmpty { uploader.add(album.id, files: files) }
			var places = 0
			for item in links where album.albumKind == .trip && album.isOwner {
				do {
					let found = try await API.placeFromLink(item.text ?? "")
					_ = try await API.addPlace(album.id, PlaceInput(name: found.name, address: found.detail, lat: found.lat, lng: found.lng, hours: found.hours, link: found.link))
					places += 1
					Inbox.remove(item)
				} catch { self.error = repo.handle(error) }
			}
			if error == nil {
				done()
				repo.path = [.album(album.id)] + (places > 0 ? [.roteiro(album.id)] : [])
			}
		}
	}
}
