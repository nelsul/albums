import AlbumsKit
import SwiftUI

/// Who's in the album, in the album's own look. The owner can remove people; anyone else can leave.
struct MembersView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	let albumID: String
	@State private var members: [Member]?
	@State private var error: String?
	@State private var removing: Member?
	@State private var leaving = false
	@State private var open: Person?

	var body: some View {
		let album = repo.album(albumID)
		let p = AlbumPalette.of(album?.albumKind ?? .trip)
		VStack(spacing: 0) {
			HStack(spacing: 12) {
				GlassIconButton(systemName: "chevron.left", label: "Voltar", tint: p.glass) { dismiss() }
				VStack(alignment: .leading, spacing: 0) {
					Text("Pessoas").font(.system(size: 24, weight: .heavy)).foregroundStyle(p.text)
					if let album { Text(album.title).font(Type.small).foregroundStyle(p.muted).lineLimit(1) }
				}
				Spacer()
			}
			.padding(.horizontal, 16).padding(.vertical, 6)
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(.horizontal, 20).padding(.vertical, 4) }
			ScrollView {
				LazyVStack(spacing: 0) {
					if let members {
						ForEach(members) { m in row(m, album: album, palette: p) }
					} else {
						Text("Carregando…").font(Type.label).foregroundStyle(p.muted).padding(20)
					}
				}
				.padding(.top, 8)
			}
			VStack(spacing: 4) {
				if let album {
					ShareLink(item: "Entra no álbum “\(album.title)” no Albums! Abra o app, toque em Entrar com código e use: \(album.inviteCode)") {
						HStack(spacing: 8) {
							Image(systemName: "person.badge.plus").font(.system(size: 17, weight: .bold))
							Text("Convidar pessoas").font(.system(size: 16, weight: .heavy))
						}
						.foregroundStyle(p.accentInk).frame(maxWidth: .infinity, minHeight: 52)
						.background(p.accent, in: Capsule())
						.background(p.accentEdge, in: Capsule().offset(y: 4))
					}
					.padding(.bottom, 4)
					if !album.isOwner {
						Button("Sair do álbum") { leaving = true }.font(.system(size: 13, weight: .heavy)).foregroundStyle(AppColors.error).touchTarget()
					}
				}
			}
			.padding(16)
		}
		.background(p.bg.ignoresSafeArea())
		.task { await load() }
		.personSheet($open) { repo.path.append(.profile) }
		.confirmationDialog("Remover \(removing?.name ?? "essa pessoa")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
			Button("Remover", role: .destructive) {
				guard let m = removing else { return }
				Task {
					do { try await API.removeMember(albumID, m.id); await load() } catch { self.error = repo.handle(error) }
				}
			}
		} message: {
			Text("Sai do álbum e deixa de ver as fotos. As fotos que enviou continuam. Dá para voltar com o código do convite.")
		}
		.confirmationDialog("Sair de \(album?.title ?? "este álbum")?", isPresented: $leaving, titleVisibility: .visible) {
			Button("Sair", role: .destructive, action: leave)
		} message: {
			Text("Você deixa de ver as fotos. As que enviou continuam no álbum. Dá para voltar com o código do convite.")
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
							.font(.system(size: 16, weight: .heavy)).foregroundStyle(p.text).lineLimit(1)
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
					.font(.system(size: 13, weight: .heavy)).foregroundStyle(p.text)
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
			_ = try? await repo.loadAlbum(albumID)
		} catch { self.error = repo.handle(error) }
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
