import AlbumsKit
import SwiftUI

/// Who's in the album. The owner approves requests to join, takes invites back, removes people,
/// invites friends and can delete the album; anyone else can leave. Everyone can share the code.
struct MembersView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var members: [Member]?
	@State private var waiting: AlbumWaiting?
	@State private var inviting = false
	@State private var removing: Member?
	@State private var leaving = false
	@State private var deleting = false
	@State private var error: String?
	@State private var open: Person?

	private var album: Album? { repo.album(albumID) }
	private var isOwner: Bool { album?.isOwner == true }
	private var p: Palette { .of(album?.albumKind ?? .other) }

	var body: some View {
		List {
			if let error { Text(error).font(Type.label).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			if let requests = waiting?.requests, !requests.isEmpty {
				Section("Pedidos para entrar") {
					ForEach(requests) { w in
						row(w.person, note: "Pediu pelo código") {
							Button("Recusar") { act { try await API.decline(albumID, w.id) } }.buttonStyle(.bordered)
							Button("Aprovar") { act { try await API.approve(albumID, w.id) } }.buttonStyle(.borderedProminent).tint(Ink.mint).foregroundStyle(Ink.mintInk)
						}
					}
				}
			}
			Section("No álbum") {
				if members == nil { ProgressView().listRowBackground(Color.clear) }
				ForEach(members ?? []) { m in
					row(m.person, note: m.id == repo.me?.id ? "Você" : nil) {
						if m.role == "owner" { Sticker(text: "Dono", tilt: 3) }
					}
					.swipeActions {
						if isOwner && m.role != "owner" { Button("Remover", role: .destructive) { removing = m } }
					}
				}
			}
			if let invited = waiting?.invited, !invited.isEmpty {
				Section("Convidados") {
					ForEach(invited) { w in
						row(w.person, note: "Ainda não respondeu") {
							Button("Cancelar") { act { try await API.cancelInvite(albumID, w.id) } }.buttonStyle(.bordered)
						}
					}
				}
			}
			Section {
				if let album {
					ShareLink(item: "Entra no álbum “\(album.title)” no Albums! Abra o app, toque em + › Entrar com código e use: \(album.inviteCode)") {
						Label("Compartilhar código · \(album.inviteCode)", systemImage: "square.and.arrow.up")
					}
					if isOwner {
						Button(role: .destructive) { deleting = true } label: { Label("Excluir álbum", systemImage: "trash") }
					} else {
						Button(role: .destructive) { leaving = true } label: { Label("Sair do álbum", systemImage: "rectangle.portrait.and.arrow.right") }
					}
				}
			} footer: {
				if !isOwner { Text("Quem entrar com o código espera o dono aprovar.") }
			}
		}
		.scrollContentBackground(.hidden)
		.background(p.bg.ignoresSafeArea())
		.navigationTitle("Pessoas")
		.toolbar(.hidden, for: .tabBar)
		.toolbar {
			if isOwner {
				ToolbarItem(placement: .topBarTrailing) {
					Button { inviting = true } label: { Label("Convidar amigos", systemImage: "person.badge.plus") }
				}
			}
		}
		.sheet(isPresented: $inviting) {
			InviteFriendsSheet(albumID: albumID, inAlbum: Set((members ?? []).map(\.handle)), invited: Set((waiting?.invited ?? []).map(\.handle))) { Task { await load() } }
				.presentationDetents([.medium, .large])
		}
		.confirmationDialog("Remover \(removing?.name ?? "essa pessoa")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
			Button("Remover", role: .destructive) { if let m = removing { act { try await API.removeMember(albumID, m.id) } } }
		} message: { Text("Sai do álbum e deixa de ver as fotos. As fotos que enviou continuam.") }
		.confirmationDialog("Sair de \(album?.title ?? "este álbum")?", isPresented: $leaving, titleVisibility: .visible) {
			Button("Sair", role: .destructive) { leave() }
		} message: { Text("Você deixa de ver as fotos. As que enviou continuam no álbum. Para voltar, o dono precisa aprovar.") }
		.confirmationDialog("Excluir \(album?.title ?? "este álbum")?", isPresented: $deleting, titleVisibility: .visible) {
			Button("Excluir", role: .destructive) { deleteAlbum() }
		} message: { Text("Todas as fotos e vídeos, curtidas e comentários são apagados para todo mundo que está no álbum. Não dá para desfazer.") }
		.task { await load() }
		.refreshable { await load() }
		.personSheet($open)
	}

	private func row<Trailing: View>(_ person: Person, note: String?, @ViewBuilder trailing: () -> Trailing) -> some View {
		HStack(spacing: 12) {
			Button { open = person } label: { Avatar(person: person, size: 44) }.buttonStyle(.borderless).accessibilityLabel("Ver \(person.name)")
			VStack(alignment: .leading, spacing: 1) {
				Text(person.name.isEmpty ? "Alguém" : person.name).font(Type.text(16, .bold)).lineLimit(1)
				if !person.handle.isEmpty { Text("@\(person.handle)").font(Type.small).foregroundStyle(Ink.muted).lineLimit(1) }
				if let note { Text(note).font(Type.small).foregroundStyle(Ink.muted) }
			}
			Spacer(minLength: 4)
			HStack(spacing: 6) { trailing() }.font(Type.text(14, .semibold)).fixedSize()
		}
		.listRowBackground(Color.white.opacity(0.05))
	}

	private func load() async {
		do {
			members = try await API.members(albumID)
			let a = try await repo.loadAlbum(albumID)
			if a.isOwner { waiting = try await API.albumWaiting(albumID) }
			error = nil
		} catch { self.error = repo.handle(error) }
	}

	private func act(_ work: @escaping () async throws -> Void) {
		Task {
			do { try await work(); await load() } catch { self.error = repo.handle(error) }
		}
	}

	private func leave() {
		guard let me = repo.me?.id else { return }
		Task {
			do { try await API.removeMember(albumID, me); repo.dropAlbum(albumID); repo.path = [] } catch { self.error = repo.handle(error) }
		}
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
}

/// The owner's friends, to invite. Each answers in their own app.
struct InviteFriendsSheet: View {
	let albumID: String
	let inAlbum: Set<String>
	let invited: Set<String>
	let onInvited: () -> Void
	@EnvironmentObject private var repo: Repo
	@State private var sent: Set<String> = []
	@State private var busy: String?
	@State private var error: String?

	var body: some View {
		NavigationStack {
			List {
				if let error { Text(error).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
				if repo.friends?.isEmpty == true {
					Text("Você ainda não tem amigos no Albums. Adicione pelo @ em Amigos.").font(Type.body).foregroundStyle(Ink.muted).listRowBackground(Color.clear)
				}
				ForEach(repo.friends ?? []) { f in
					HStack(spacing: 12) {
						Avatar(person: f, size: 44)
						VStack(alignment: .leading, spacing: 1) {
							Text(f.name).font(Type.text(16, .bold))
							Text("@\(f.handle)").font(Type.small).foregroundStyle(Ink.muted)
						}
						Spacer()
						if inAlbum.contains(f.handle) {
							Text("No álbum").font(Type.label).foregroundStyle(Ink.muted)
						} else if invited.contains(f.handle) || sent.contains(f.id) {
							Text("Convidado").font(Type.label).foregroundStyle(Ink.muted)
						} else {
							Button(busy == f.id ? "…" : "Convidar") { invite(f) }.buttonStyle(.borderedProminent).disabled(busy != nil)
						}
					}
					.listRowBackground(Color.clear)
				}
			}
			.listStyle(.plain)
			.scrollContentBackground(.hidden)
			.navigationTitle("Convidar amigos")
			.navigationBarTitleDisplayMode(.inline)
		}
		.task { do { try await repo.loadPeople() } catch { if repo.friends == nil { self.error = repo.handle(error) } } }
	}

	private func invite(_ f: Person) {
		busy = f.id
		Task {
			defer { busy = nil }
			do { try await API.inviteFriend(albumID, accountID: f.id); sent.insert(f.id); onInvited() } catch { self.error = repo.handle(error) }
		}
	}
}
