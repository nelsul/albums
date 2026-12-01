import AlbumsKit
import SwiftUI

/// A photo's comments: the list, newest last, and a field at the bottom. Swipe one away to delete it
/// (its author, whoever sent the photo, or the album's owner; anyone else gets the API's message).
struct CommentsSheet: View {
	let albumID: String
	let media: Media
	@EnvironmentObject private var repo: Repo
	@State private var comments: [Comment]?
	@State private var draft = ""
	@State private var sending = false
	@State private var error: String?
	@FocusState private var typing: Bool

	var body: some View {
		NavigationStack {
			List {
				if let comments, comments.isEmpty {
					Text("Ninguém comentou ainda.").font(Type.body).foregroundStyle(Ink.muted).listRowBackground(Color.clear)
				}
				ForEach(comments ?? []) { c in
					HStack(alignment: .top, spacing: 10) {
						Avatar(person: c.author, size: 34)
						VStack(alignment: .leading, spacing: 2) {
							HStack(spacing: 6) {
								Text(c.author.name.isEmpty ? "Alguém" : c.author.name).font(Type.text(14, .bold))
								Text(Labels.ago(c.createdAt)).font(Type.small).foregroundStyle(Ink.muted)
							}
							Text(c.body).font(Type.text(15)).fixedSize(horizontal: false, vertical: true)
						}
					}
					.listRowBackground(Color.clear)
					.swipeActions { Button("Apagar", role: .destructive) { delete(c) } }
				}
				if let error { Text(error).font(Type.label).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			}
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.navigationTitle("Comentários")
			.navigationBarTitleDisplayMode(.inline)
			.safeAreaInset(edge: .bottom) { composer }
		}
		.task { await load() }
	}

	private var composer: some View {
		HStack(spacing: 8) {
			TextField("Comentar…", text: $draft, axis: .vertical)
				.lineLimit(1...4).focused($typing)
				.font(Type.text(16)).padding(.horizontal, 16).padding(.vertical, 12)
				.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
			Button(action: send) {
				Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(Ink.bg)
					.frame(width: 44, height: 44).background(Ink.text, in: Circle())
			}
			.disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
			.accessibilityLabel("Enviar comentário")
		}
		.padding(.horizontal, 12).padding(.vertical, 8)
	}

	private func load() async {
		do { comments = try await API.comments(media.id) } catch { self.error = repo.handle(error) }
	}

	private func send() {
		let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !text.isEmpty else { return }
		sending = true
		Task {
			defer { sending = false }
			do {
				let c = try await API.comment(media.id, text)
				comments = (comments ?? []) + [c]
				draft = ""
				repo.patch(albumID, media.id) { $0.commentCount += 1 }
			} catch { self.error = repo.handle(error) }
		}
	}

	private func delete(_ c: Comment) {
		Task {
			do {
				try await API.deleteComment(c.id)
				comments?.removeAll { $0.id == c.id }
				repo.patch(albumID, media.id) { $0.commentCount = max(0, $0.commentCount - 1) }
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// Who liked a photo.
struct LikesSheet: View {
	let media: Media
	@EnvironmentObject private var repo: Repo
	@State private var people: [Person]?
	@State private var open: Person?

	var body: some View {
		NavigationStack {
			List(people ?? []) { p in
				Button { open = p } label: {
				HStack(spacing: 12) {
					Avatar(person: p, size: 40)
					VStack(alignment: .leading, spacing: 1) {
						Text(p.name).font(Type.text(15, .bold))
						if !p.handle.isEmpty { Text("@\(p.handle)").font(Type.small).foregroundStyle(Ink.muted) }
					}
				}
				}
				.buttonStyle(.plain)
				.listRowBackground(Color.clear)
			}
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.overlay { if people?.isEmpty == true { Text("Ninguém curtiu ainda.").font(Type.body).foregroundStyle(Ink.muted) } }
			.navigationTitle("Curtidas")
			.personSheet($open)
			.navigationBarTitleDisplayMode(.inline)
		}
		.task { people = (try? await API.likes(media.id)) ?? [] }
	}
}
