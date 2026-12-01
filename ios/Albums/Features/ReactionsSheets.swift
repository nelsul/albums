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
	@State private var deleting: Comment?
	@FocusState private var typing: Bool
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		NavigationStack {
			List {
				if comments == nil && error == nil {
					ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear).accessibilityLabel("Carregando os comentários")
				}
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
					.accessibilityElement(children: .combine)
					// Asks first: a full swipe used to delete at once.
					.swipeActions(allowsFullSwipe: false) { Button("Apagar", role: .destructive) { deleting = c } }
					.contextMenu { Button(role: .destructive) { deleting = c } label: { Label("Apagar comentário", systemImage: "trash") } }
				}
				if let error { Text(error).font(Type.label).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			}
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.navigationTitle("Comentários")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
			.safeAreaInset(edge: .bottom) { composer }
			.confirmationDialog("Apagar este comentário?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
				Button("Apagar", role: .destructive) { if let c = deleting { delete(c) } }
			}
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
		do { comments = try await API.comments(media.id) } catch { if let msg = repo.handle(error) { self.error = msg } }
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
	@Environment(\.dismiss) private var dismiss
	@State private var people: [Person]?
	@State private var error: String?
	@State private var open: Person?

	var body: some View {
		NavigationStack {
			List(people ?? []) { p in
				Button { open = p } label: {
					HStack(spacing: 12) {
						Avatar(person: p, size: 40)
						VStack(alignment: .leading, spacing: 1) {
							Text(p.name.isEmpty ? "Alguém" : p.name).font(Type.text(15, .bold))
							if !p.handle.isEmpty { Text("@\(p.handle)").font(Type.small).foregroundStyle(Ink.muted) }
						}
						Spacer(minLength: 0)
					}
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.listRowBackground(Color.clear)
			}
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.overlay {
				// A failure says so: it used to look like nobody had liked it.
				if let error {
					VStack(spacing: 12) {
						Text(error).font(Type.body).foregroundStyle(Ink.text).multilineTextAlignment(.center)
						Button("Tentar de novo") { Task { await load() } }.buttonStyle(.bordered).controlSize(.large)
					}
					.padding(24)
				} else if people == nil {
					ProgressView().accessibilityLabel("Carregando")
				} else if people?.isEmpty == true {
					Text("Ninguém curtiu ainda.").font(Type.body).foregroundStyle(Ink.muted)
				}
			}
			.navigationTitle("Curtidas")
			.personSheet($open)
			.navigationBarTitleDisplayMode(.inline)
			.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
		}
		.task { await load() }
	}

	private func load() async {
		error = nil
		do { people = try await API.likes(media.id) } catch { if let msg = repo.handle(error) { self.error = msg } }
	}
}
