import AlbumsKit
import SwiftUI

/// Who's in the album, in the album's own look. The owner approves who asks to join (with the code),
/// invites friends, removes people and can delete the album; anyone else can leave. Anyone can share the code. As Android.
struct MembersView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	let albumID: String
	@State private var members: [Member]?
	@State private var error: String?
	@State private var removing: Member?
	@State private var leaving = false
	@State private var deleting = false
	@State private var open: Person?
	@State private var waiting = AlbumWaiting()
	@State private var inviting = false
	@State private var answering = false

	var body: some View {
		let album = repo.album(albumID)
		let p = AlbumPalette.of(album?.albumKind ?? .trip)
		VStack(spacing: 0) {
			HStack(spacing: 12) {
				GlassIconButton(systemName: "chevron.left", label: "Voltar", tint: p.glass) { dismiss() }
				VStack(alignment: .leading, spacing: 0) {
					Text("Pessoas").font(.app(size: 24, weight: .heavy)).foregroundStyle(p.text)
					if let album { Text(album.title).font(Type.small).foregroundStyle(p.muted).lineLimit(1) }
				}
				Spacer()
			}
			.padding(.horizontal, 16).padding(.vertical, 6)
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(.horizontal, 20).padding(.vertical, 4) }
			ScrollView {
				LazyVStack(spacing: 0) {
					if !waiting.requests.isEmpty {
						section("Pedidos para entrar", p)
						ForEach(waiting.requests) { w in
							waitingRow(w, note: "Pediu pelo código", palette: p) {
								smallAction("Recusar", fill: p.surface, ink: p.text) { act { try await API.decline(albumID, w.id) } }
								smallAction("Aprovar", fill: p.ok, ink: p.okInk) { act { try await API.approve(albumID, w.id) } }
							}
						}
					}
					if !waiting.requests.isEmpty || !waiting.invited.isEmpty { section("No álbum", p) }
					if let members {
						ForEach(members) { m in row(m, album: album, palette: p) }
						if !waiting.invited.isEmpty {
							section("Convidados", p)
							ForEach(waiting.invited) { w in
								waitingRow(w, note: "Ainda não respondeu", palette: p) {
									smallAction("Cancelar", fill: p.surface, ink: p.text) { act { try await API.cancelInvite(albumID, w.id) } }
								}
							}
						}
					} else {
						Text("Carregando…").font(Type.label).foregroundStyle(p.muted).padding(20)
					}
				}
				.padding(.top, 8)
			}
			VStack(spacing: 4) {
				if let album {
					let shareText = "Entra no álbum “\(album.title)” no Albums! Abra o app, toque em Entrar com código e use: \(album.inviteCode)"
					if album.isOwner {
						Button { inviting = true } label: { accentLabel("Convidar amigos", p) }.buttonStyle(.plain).padding(.bottom, 4)
						ShareLink(item: shareText) {
							Text("Compartilhar código · \(album.inviteCode)").font(.app(size: 13, weight: .heavy)).foregroundStyle(p.text).touchTarget()
						}
					} else {
						ShareLink(item: shareText) { accentLabel("Compartilhar código", p) }.padding(.bottom, 4)
						let owner = members?.first { $0.role == "owner" }?.name ?? ""
						Text("Quem entrar com o código espera \(owner.isEmpty ? "o dono" : owner) aprovar.").font(Type.small).foregroundStyle(p.muted)
					}
					if album.isOwner {
						Button("Excluir álbum") { deleting = true }.font(.app(size: 13, weight: .heavy)).foregroundStyle(AppColors.error).touchTarget()
					} else {
						Button("Sair do álbum") { leaving = true }.font(.app(size: 13, weight: .heavy)).foregroundStyle(AppColors.error).touchTarget()
					}
				}
			}
			.padding(16)
		}
		.background(p.bg.ignoresSafeArea())
		.task { await load() }
		.personSheet($open) { repo.path.append(.profile) }
		.sheet(isPresented: $inviting) {
			InviteFriendsSheet(albumID: albumID, palette: p, inAlbum: Set((members ?? []).map(\.handle)), invited: Set(waiting.invited.map(\.handle))) {
				Task { await load() }
			}
		}
		.confirmationDialog("Remover \(removing?.name ?? "essa pessoa")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
			Button("Remover", role: .destructive) {
				guard let m = removing else { return }
				Task {
					do { try await API.removeMember(albumID, m.id); await load() } catch { self.error = repo.handle(error) }
				}
			}
		} message: {
			Text("Sai do álbum e deixa de ver as fotos. As fotos que enviou continuam. Para voltar, precisa de um convite seu ou da sua aprovação.")
		}
		.confirmationDialog("Sair de \(album?.title ?? "este álbum")?", isPresented: $leaving, titleVisibility: .visible) {
			Button("Sair", role: .destructive, action: leave)
		} message: {
			Text("Você deixa de ver as fotos. As que enviou continuam no álbum. Para voltar, quem criou o álbum precisa aprovar.")
		}
		.confirmationDialog("Excluir \(album?.title ?? "este álbum")?", isPresented: $deleting, titleVisibility: .visible) {
			Button("Excluir", role: .destructive, action: deleteAlbum)
		} message: {
			Text("Todas as fotos e vídeos, curtidas e comentários são apagados para todo mundo que está no álbum. Não dá para desfazer.")
		}
	}

	private func row(_ m: Member, album: Album?, palette p: AlbumPalette) -> some View {
		let isMe = m.id == repo.me?.id
		return HStack(spacing: 12) {
			Button { open = m.person } label: {
				HStack(spacing: 12) {
					Avatar(name: m.name, id: m.id, url: m.avatarURL, size: 46)
					VStack(alignment: .leading, spacing: 1) {
						Text(isMe ? "\(m.name.isEmpty ? "Você" : m.name) (você)" : (m.name.isEmpty ? "Alguém" : m.name))
							.font(.app(size: 16, weight: .heavy)).foregroundStyle(p.text).lineLimit(1)
						if !m.handle.isEmpty { Text("@\(m.handle)").font(Type.small).foregroundStyle(p.muted).lineLimit(1) }
					}
					Spacer(minLength: 0)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			if m.role == "owner" {
				Sticker(text: "Dono", color: Stickers.butter, rotation: 3)
			} else if album?.isOwner == true && !isMe {
				Button("Remover") { removing = m }
					.font(.app(size: 13, weight: .heavy)).foregroundStyle(p.text)
					.padding(.horizontal, 14).frame(height: 44).background(p.surface, in: Capsule())
					.buttonStyle(.plain)
			}
		}
		.padding(.horizontal, 16).padding(.vertical, 8)
	}

	private func load() async {
		do {
			if repo.me == nil { repo.me = try? await API.me() }
			members = try await API.members(albumID)
			let a = try? await repo.loadAlbum(albumID)
			if a?.isOwner == true { waiting = try await API.albumWaiting(albumID) }
		} catch { self.error = repo.handle(error) }
	}

	/// Approving, declining or taking an invite back; then everything again.
	private func act(_ action: @escaping () async throws -> Void) {
		guard !answering else { return }
		answering = true; error = nil
		Task {
			defer { answering = false }
			do { try await action(); await load() } catch { self.error = repo.handle(error) }
		}
	}

	private func section(_ text: String, _ p: AlbumPalette) -> some View {
		Text(text).font(.app(size: 15, weight: .bold)).foregroundStyle(p.muted)
			.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 16).padding(.top, 14).padding(.bottom, 4)
	}

	/// Someone asking to join, or invited and not answering yet, with the owner's buttons.
	private func waitingRow<A: View>(_ w: Waiting, note: String, palette p: AlbumPalette, @ViewBuilder actions: () -> A) -> some View {
		HStack(spacing: 12) {
			Button { open = w.person } label: {
				HStack(spacing: 12) {
					Avatar(name: w.name, id: w.id, url: w.avatarURL, size: 46)
					VStack(alignment: .leading, spacing: 1) {
						Text(w.name.isEmpty ? "Alguém" : w.name).font(.app(size: 16, weight: .heavy)).foregroundStyle(p.text).lineLimit(1)
						if !w.handle.isEmpty { Text("@\(w.handle)").font(Type.small).foregroundStyle(p.muted).lineLimit(1) }
						// On its own line, so the buttons beside it never cut it.
						Text(note).font(.app(size: 12)).foregroundStyle(p.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
					}
					Spacer(minLength: 0)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			HStack(spacing: 6) { actions() }
		}
		.padding(.horizontal, 16).padding(.vertical, 8)
	}

	private func smallAction(_ title: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
		// One line, at its full width: with large text the name beside it gives way, never the word.
		Button(action: action) { Text(title).lineLimit(1).fixedSize() }
			.font(.app(size: 13, weight: .heavy)).foregroundStyle(ink)
			.padding(.horizontal, 12).frame(height: 44).background(fill, in: Capsule())
			.buttonStyle(.plain).disabled(answering)
	}

	private func accentLabel(_ title: String, _ p: AlbumPalette) -> some View {
		HStack(spacing: 8) {
			Image(systemName: "person.badge.plus").font(.app(size: 17, weight: .bold))
			Text(title).font(.app(size: 16, weight: .heavy))
		}
		.foregroundStyle(p.accentInk).frame(maxWidth: .infinity, minHeight: 52)
		.background(p.accent, in: Capsule())
		.background(p.accentEdge, in: Capsule().offset(y: 4))
	}

	private func deleteAlbum() {
		Task {
			do {
				try await API.deleteAlbum(albumID)
				Uploader.shared.dropAlbum(albumID)
				repo.dropAlbum(albumID)
				repo.path = []
			} catch { self.error = repo.handle(error) }
		}
	}

	private func leave() {
		guard let myID = repo.me?.id else { return }
		Task {
			do {
				try await API.removeMember(albumID, myID)
				repo.dropAlbum(albumID)
				repo.path = []
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// The owner's friends, to invite to the album. Each answers yes or no in their own app; friends already
/// in or already invited say so. Friends come from the account service, matched to the album by @.
struct InviteFriendsSheet: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	let albumID: String
	let palette: AlbumPalette
	let inAlbum: Set<String>
	let invited: Set<String>
	let onInvited: () -> Void
	@State private var busy: String?
	@State private var sent: Set<String> = []
	@State private var error: String?

	var body: some View {
		let p = palette
		VStack(alignment: .leading, spacing: 0) {
			HStack {
				VStack(alignment: .leading, spacing: 2) {
					Text("Convidar amigos").font(.app(size: 22, weight: .heavy)).foregroundStyle(p.text)
					Text("Cada um aceita o convite no app.").font(Type.small).foregroundStyle(p.muted)
				}
				Spacer()
				GlassIconButton(systemName: "xmark", label: "Fechar", tint: p.glass) { dismiss() }
			}
			.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 4)
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(.horizontal, 20).padding(.vertical, 4) }
			ScrollView {
				LazyVStack(spacing: 0) {
					if let friends = repo.friends {
						if friends.isEmpty {
							Text("Você ainda não tem amigos no Albums. Adicione pelo @ no seu perfil, ou compartilhe o código do álbum.")
								.font(.app(size: 14)).foregroundStyle(p.muted).padding(20)
						}
						ForEach(friends) { f in row(f, p) }
					} else {
						Text("Carregando…").font(Type.label).foregroundStyle(p.muted).padding(20)
					}
				}
				.padding(.vertical, 8)
			}
		}
		.background(p.bg.ignoresSafeArea())
		.task {
			do { try await repo.loadPeople() } catch { if repo.friends == nil { self.error = repo.handle(error) } }
		}
	}

	private func row(_ f: Person, _ p: AlbumPalette) -> some View {
		HStack(spacing: 12) {
			Avatar(name: f.name, id: f.id, url: f.avatarURL, size: 44)
			VStack(alignment: .leading, spacing: 1) {
				Text(f.name.isEmpty ? "Alguém" : f.name).font(.app(size: 16, weight: .bold)).foregroundStyle(p.text).lineLimit(1)
				if !f.handle.isEmpty { Text("@\(f.handle)").font(Type.small).foregroundStyle(p.muted).lineLimit(1) }
			}
			Spacer(minLength: 0)
			if inAlbum.contains(f.handle) {
				Text("No álbum").font(Type.label).foregroundStyle(p.muted)
			} else if invited.contains(f.handle) || sent.contains(f.handle) {
				Text("Convidado").font(Type.label).foregroundStyle(p.muted)
			} else {
				Button(busy == f.id ? "…" : "Convidar") { invite(f) }
					.font(.app(size: 13, weight: .heavy)).foregroundStyle(p.accentInk)
					.padding(.horizontal, 16).frame(height: 44).background(p.accent, in: Capsule())
					.buttonStyle(.plain).disabled(busy != nil)
					.accessibilityLabel("Convidar \(f.name)")
			}
		}
		.padding(.horizontal, 16).padding(.vertical, 6)
	}

	private func invite(_ f: Person) {
		busy = f.id; error = nil
		Task {
			defer { busy = nil }
			do { try await API.inviteFriend(albumID, accountID: f.id); sent.insert(f.handle); onInvited() } catch { self.error = repo.handle(error) }
		}
	}
}
