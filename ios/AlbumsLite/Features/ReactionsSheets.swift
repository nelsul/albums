import AlbumsKit
import SwiftUI

/// A photo's comments, oldest first, with a field to write one. Its author, whoever sent the photo and
/// the album's owner can delete a comment. `onCount` tells the screen the new count.
struct CommentsSheet: View {
	@EnvironmentObject private var repo: Repo
	let mediaID: String
	let myID: String?
	let canModerate: Bool
	let palette: AlbumPalette
	let onCount: (Int) -> Void

	@State private var comments: [Comment]?
	@State private var text = ""
	@State private var sending = false
	@State private var error: String?
	@State private var deleting: Comment?
	@State private var person: Person?
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		let p = palette
		VStack(spacing: 0) {
			SheetHeader(title: "Comentários", palette: p) { dismiss() }
			ScrollViewReader { proxy in
				ScrollView {
					LazyVStack(alignment: .leading, spacing: 0) {
						if let comments {
							if comments.isEmpty { hint("Nenhum comentário ainda. Diga o que achou!") }
							ForEach(comments) { c in row(c).id(c.id) }
						} else {
							hint(error == nil ? "Carregando…" : "")
						}
					}
					.padding(.vertical, 6)
				}
				.onChange(of: comments?.count) { _ in
					if let last = comments?.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
				}
			}
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(.horizontal, 16).padding(.vertical, 4) }
			HStack(spacing: 8) {
				TextField("Escreva um comentário", text: $text, axis: .vertical)
					.lineLimit(1...4)
					.font(Type.body).foregroundStyle(p.text)
					.submitLabel(.send).onSubmit(send)
					.padding(.horizontal, 16).padding(.vertical, 12)
					.background(p.bg, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
				let ready = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
				Button(action: send) {
					ZStack {
						if sending { ProgressView().tint(p.accentInk) } else { Image(systemName: "arrow.right").font(.app(size: 18, weight: .bold)) }
					}
					.foregroundStyle(ready ? p.accentInk : p.muted)
					.frame(width: 46, height: 46).background(ready ? p.accent : p.bg, in: Circle())
				}
				.buttonStyle(.plain).disabled(!ready)
				.accessibilityLabel("Enviar")
			}
			.padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10)
		}
		.background(p.surface.ignoresSafeArea())
		.task { await load() }
		.personSheet($person) { repo.path.append(.profile) }
		.confirmationDialog("Apagar comentário?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
			Button("Apagar", role: .destructive) { if let c = deleting { delete(c) } }
		} message: { Text("Ele some para todo mundo.") }
	}

	private func row(_ c: Comment) -> some View {
		HStack(alignment: .top, spacing: 10) {
			Avatar(name: c.author.name, id: c.author.id, url: c.author.avatarURL, size: 36)
				.onTapGesture { person = c.author }
			VStack(alignment: .leading, spacing: 2) {
				HStack(spacing: 0) {
					Text(c.author.name.isEmpty ? "Alguém" : c.author.name).font(.app(size: 13, weight: .heavy)).foregroundStyle(palette.text).lineLimit(1)
					Text(" · \(Labels.ago(c.createdAt))").font(Type.small).foregroundStyle(palette.muted)
				}
				Text(c.body).font(Type.body).foregroundStyle(palette.text).fixedSize(horizontal: false, vertical: true)
			}
			Spacer(minLength: 0)
			if c.author.id == myID || canModerate {
				Button { deleting = c } label: {
					Image(systemName: "trash").font(.app(size: 15)).foregroundStyle(palette.muted).frame(width: 44, height: 44)
				}
				.buttonStyle(.plain).accessibilityLabel("Apagar comentário")
			}
		}
		.padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 6)
	}

	private func hint(_ s: String) -> some View {
		Text(s).font(.app(size: 13)).foregroundStyle(palette.muted).padding(.horizontal, 20).padding(.vertical, 14)
	}

	private func load() async {
		do {
			let list = try await API.comments(mediaID)
			comments = list
			onCount(list.count)
		} catch { self.error = repo.handle(error) }
	}

	private func send() {
		let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !body.isEmpty, !sending else { return }
		sending = true; error = nil
		Task {
			defer { sending = false }
			do {
				let c = try await API.comment(mediaID, body)
				comments = (comments ?? []) + [c]
				onCount(comments?.count ?? 0)
				text = ""
			} catch { self.error = repo.handle(error) }
		}
	}

	private func delete(_ c: Comment) {
		Task {
			do {
				try await API.deleteComment(c.id)
				comments?.removeAll { $0.id == c.id }
				onCount(comments?.count ?? 0)
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// Who liked a photo, most recent first.
struct LikesSheet: View {
	@EnvironmentObject private var repo: Repo
	let mediaID: String
	let palette: AlbumPalette
	@State private var people: [Person]?
	@State private var error: String?
	@State private var person: Person?
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(alignment: .leading, spacing: 0) {
			SheetHeader(title: "Curtidas", palette: palette) { dismiss() }
			ScrollView {
				LazyVStack(alignment: .leading, spacing: 2) {
					if let people {
						if people.isEmpty { Text("Ninguém curtiu ainda.").font(.app(size: 13)).foregroundStyle(palette.muted).padding(20) }
						ForEach(people) { u in
							HStack(spacing: 12) {
								Avatar(name: u.name, id: u.id, url: u.avatarURL, size: 40)
								VStack(alignment: .leading, spacing: 1) {
									Text(u.name.isEmpty ? "Alguém" : u.name).font(.app(size: 16, weight: .bold)).foregroundStyle(palette.text)
									if !u.handle.isEmpty { Text("@\(u.handle)").font(Type.small).foregroundStyle(palette.muted) }
								}
							}
							.padding(.horizontal, 16).padding(.vertical, 8)
							.contentShape(Rectangle())
							.onTapGesture { person = u }
						}
					} else {
						Text(error ?? "Carregando…").font(.app(size: 13)).foregroundStyle(palette.muted).padding(20)
					}
				}
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(palette.surface.ignoresSafeArea())
		.personSheet($person) { repo.path.append(.profile) }
		.task {
			do { people = try await API.likes(mediaID) } catch { self.error = repo.handle(error) }
		}
	}
}

/// A sheet's title with its close button, the same as Android's sheets.
private struct SheetHeader: View {
	let title: String
	let palette: AlbumPalette
	let close: () -> Void

	var body: some View {
		HStack {
			Text(title).font(.app(size: 17, weight: .heavy)).foregroundStyle(palette.text)
			Spacer()
			GlassIconButton(systemName: "xmark", label: "Fechar", tint: palette.glass, action: close)
		}
		.padding(.leading, 20).padding(.trailing, 12).padding(.top, 12).padding(.bottom, 2)
	}
}
