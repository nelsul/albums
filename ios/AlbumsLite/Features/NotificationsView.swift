import AlbumsKit
import SwiftUI

/// What happened in my albums, newest first: likes and comments on my photos, new photos, people
/// joining, invites and requests to join. Opening it marks everything read; a tap opens the photo, the
/// album, its people (a request) or the home screen (an invite, answered there). The same as Android.
struct NotificationsView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var items: [AppNotification]?
	@State private var next: String?
	@State private var error: String?

	var body: some View {
		VStack(spacing: 0) {
			HStack {
				GlassIconButton(systemName: "chevron.left", label: "Voltar") { dismiss() }
				Spacer()
				Text("Notificações").font(Type.heading).foregroundStyle(AppColors.text)
				Spacer()
				Color.clear.frame(width: 44, height: 44)
			}
			.padding(.horizontal, 16).padding(.vertical, 6)
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error).padding(20) }
			ScrollView {
				LazyVStack(spacing: 0) {
					if let items {
						if items.isEmpty {
							Text("Nada por aqui ainda. Quando alguém curtir, comentar ou enviar fotos nos seus álbuns, aparece aqui.")
								.font(.system(size: 14)).foregroundStyle(AppColors.muted).multilineTextAlignment(.center).padding(24)
						}
						ForEach(items) { n in row(n) }
						if let cursor = next {
							Button("Ver mais") { more(cursor) }.font(Type.label).foregroundStyle(AppColors.muted).frame(maxWidth: .infinity).touchTarget().padding(.vertical, 6)
						}
					} else if error == nil {
						Text("Carregando…").font(Type.label).foregroundStyle(AppColors.muted).padding(24)
					}
				}
				.padding(.bottom, 40)
			}
		}
		.background(AppColors.bg.ignoresSafeArea())
		.task { await load() }
	}

	private func row(_ n: AppNotification) -> some View {
		Button {
			// An invite is answered on the home screen; a request in the album's people.
			switch n.kind {
			case "invite": repo.path = []
			case "request": repo.path.append(contentsOf: [.album(n.albumID), .members(n.albumID)])
			default:
				if let m = n.mediaID, n.kind != "media" { repo.path.append(.photo(albumID: n.albumID, mediaID: m)) } else { repo.path.append(.album(n.albumID)) }
			}
		} label: {
			HStack(spacing: 12) {
				Avatar(name: n.actor.name, id: n.actor.id, url: n.actor.avatarURL, size: 44)
				VStack(alignment: .leading, spacing: 2) {
					Text(n.text).font(.system(size: 14, weight: n.read ? .regular : .semibold)).foregroundStyle(AppColors.text).lineLimit(3)
						.multilineTextAlignment(.leading)
					Text(Labels.ago(n.createdAt)).font(Type.small).foregroundStyle(AppColors.muted)
				}
				Spacer(minLength: 0)
				if !n.thumbURL.isEmpty {
					RemoteImage(url: n.thumbURL, pixelSize: 144).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
				}
			}
			.padding(.horizontal, 16).padding(.vertical, 10)
			.background(n.read ? AppColors.bg : AppColors.field)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	private func load() async {
		do {
			let page = try await API.notifications()
			items = page.items
			next = page.next
			if page.unread > 0 {
				try? await API.readNotifications()
				repo.unread = 0
			}
		} catch { self.error = repo.handle(error) }
	}

	private func more(_ cursor: String) {
		next = nil
		Task {
			guard let page = try? await API.notifications(before: cursor) else { return }
			items = (items ?? []) + page.items
			next = page.next
		}
	}
}
