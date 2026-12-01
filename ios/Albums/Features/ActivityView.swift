import AlbumsKit
import SwiftUI

/// What happened in my albums: new photos, likes, comments, invites, friend requests. What's new stays
/// highlighted while the tab is open, and counts as read once it's left.
struct ActivityView: View {
	/// The tab is the one showing: leaving it marks what's new as read (opening a notification doesn't).
	var active = true
	@EnvironmentObject private var repo: Repo
	@State private var items: [AppNotification]?
	@State private var error: String?
	@State private var person: Person?

	var body: some View {
		List {
			if let error { Text(error).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			if items == nil && error == nil {
				ProgressView().frame(maxWidth: .infinity).padding(.top, 40).listRowBackground(Color.clear).accessibilityLabel("Carregando")
			}
			if let items, items.isEmpty {
				Text("Nada por aqui ainda.").font(Type.body).foregroundStyle(Ink.muted).listRowBackground(Color.clear)
			}
			ForEach(items ?? []) { n in
				Group {
					if n.albumID.isEmpty {
						// Not about an album (a friend request): the person's card.
						Button { person = n.actor } label: { row(n) }.buttonStyle(.plain)
					} else {
						NavigationLink(value: n.mediaID.map { Route.photo(albumID: n.albumID, mediaID: $0) } ?? Route.album(n.albumID)) { row(n) }
					}
				}
				.listRowBackground(n.read ? Color.clear : Color.white.opacity(0.06))
				.accessibilityValue(n.read ? "" : "Nova")
			}
		}
		.listStyle(.plain)
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Atividade")
		.appDestinations()
		.personSheet($person)
		.refreshable { await load() }
		.task { await load() }
		.onChange(of: active) { _, now in if !now { markRead() } }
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
					.accessibilityHidden(true)
			}
		}
		.padding(.vertical, 4)
		.contentShape(Rectangle())
	}

	private func load() async {
		do {
			items = try await API.notifications().items
			error = nil
		} catch { if let msg = repo.handle(error) { self.error = msg } }
	}

	/// Read once the person leaves the tab (not the moment it opens, nor when one is opened).
	private func markRead() {
		guard repo.unread > 0 || items?.contains(where: { !$0.read }) == true else { return }
		repo.unread = 0
		Task {
			try? await API.readNotifications()
			if let list = items { items = list.map { var n = $0; n.read = true; return n } }
		}
	}
}
