import AlbumsKit
import SwiftUI

/// What happened in my albums: new photos, likes, comments, invites. Opening the tab marks them read.
struct ActivityView: View {
	@EnvironmentObject private var repo: Repo
	@State private var items: [AppNotification]?
	@State private var error: String?

	var body: some View {
		List {
			if let error { Text(error).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			if let items, items.isEmpty {
				Text("Nada por aqui ainda.").font(Type.body).foregroundStyle(Ink.muted).listRowBackground(Color.clear)
			}
			ForEach(items ?? []) { n in
				NavigationLink(value: Route.album(n.albumID)) { row(n) }
					.disabled(n.albumID.isEmpty)
					.listRowBackground(n.read ? Color.clear : Color.white.opacity(0.06))
			}
		}
		.listStyle(.plain)
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Atividade")
		.navigationDestination(for: Route.self) { route in
			switch route {
			case .album(let id): AlbumView(albumID: id)
			}
		}
		.refreshable { await load() }
		.task { await load() }
	}

	private func row(_ n: AppNotification) -> some View {
		HStack(spacing: 12) {
			Avatar(person: n.actor, size: 44)
			VStack(alignment: .leading, spacing: 2) {
				Text(n.text).font(Type.text(15, n.read ? .regular : .semibold)).foregroundStyle(Ink.text).lineLimit(3)
				Text(Labels.ago(n.createdAt)).font(Type.small).foregroundStyle(Ink.muted)
			}
			Spacer(minLength: 0)
			if !n.thumbURL.isEmpty {
				RemoteImage(url: n.thumbURL, pixelSize: 150).frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
			}
		}
		.padding(.vertical, 4)
		.contentShape(Rectangle())
	}

	private func load() async {
		do {
			items = try await API.notifications().items
			error = nil
			if repo.unread > 0 { try? await API.readNotifications(); repo.unread = 0 }
		} catch { self.error = repo.handle(error) }
	}
}
