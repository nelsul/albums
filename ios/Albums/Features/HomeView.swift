import AlbumsKit
import SwiftUI

/// The home: the albums in a row of framed cards (the one happening now first), then the feed, the
/// photos and videos of every album newest first, each in its album kind's frame (`FeedPost`). The
/// page's backdrop takes the first album's colors.
struct HomeView: View {
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@ObservedObject private var feed = HomeFeed.shared
	@State private var error: String?
	@State private var creating = false
	@State private var joining = false
	@State private var loaded = false
	@State private var allWaiting = false
	/// "Depois" on the new version's notice: it's back the next time the app opens.
	@State private var updateLater = false
	/// Scrolled: the posts pass under the clock, so a bar covers it (at the top the backdrop shows there).
	@State private var scrolled = false
	/// Where the page's top sits before any scrolling.
	@State private var rest: CGFloat?

	var body: some View {
		let all = repo.albums ?? []
		// The album happening now leads the row.
		let albums = all.filter(repo.happeningNow) + all.filter { !repo.happeningNow($0) }
		ScrollView {
			LazyVStack(alignment: .leading, spacing: 0) {
				header
				if let error, repo.albums != nil {
					Text(error).font(Type.label).foregroundStyle(Ink.error).padding(.horizontal, 20).padding(.top, 12)
				}
				if let update = repo.update, !updateLater {
					UpdateCard(release: update) { withAnimation(.snappy) { updateLater = true } }
						.padding(.horizontal, 20).padding(.top, 16)
				}
				if !repo.waiting.isEmpty { waitingList }
				if !albums.isEmpty {
					row(albums)
					posts
				} else if repo.albums == nil {
					status
				} else {
					EmptyHome(create: { creating = true }, join: { joining = true }).padding(.horizontal, 20).padding(.top, 18)
				}
			}
			// Clear of the tab bar, even minimized.
			.padding(.bottom, 100)
			// Where the page's top is on screen says whether it was scrolled (the scroll view's own
			// report of that is iOS 18).
			.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { y in
				if rest == nil { rest = y }
				let now = y < (rest ?? y) - 8
				if now != scrolled { scrolled = now }
			}
			// On iPad a readable column, not the whole width.
			.frame(maxWidth: 620)
			.frame(maxWidth: .infinity)
		}
		.background(alignment: .top) { backdrop(albums.first) }
		.background(Ink.bg.ignoresSafeArea())
		// Posts scrolling up fade under the clock instead of running into it.
		.overlay(alignment: .top) {
			// The status bar's height plus a fade (a fixed height that ignores the safe area stays that
			// height: 14 pt covered nothing).
			Color.clear.frame(height: 22)
				.background(alignment: .top) {
					LinearGradient(stops: [.init(color: Ink.bg, location: 0), .init(color: Ink.bg, location: 0.7), .init(color: Ink.bg.opacity(0), location: 1)],
						startPoint: .top, endPoint: .bottom)
						.ignoresSafeArea(edges: .top)
				}
				.opacity(scrolled ? 1 : 0)
				.animation(.easeOut(duration: 0.2), value: scrolled)
				.allowsHitTesting(false).accessibilityHidden(true)
		}
		.toolbar(.hidden, for: .navigationBar)
		.refreshable { await load(albums: true) }
		.sheet(isPresented: $creating) { NewAlbumView() }
		.sheet(isPresented: $joining) { JoinSheet().presentationDetents([.medium]) }
		// The albums once per launch (what the last launch saw shows meanwhile; marked done only when it
		// worked, so a load cut short runs again). The feed every time the home shows: coming back from
		// a photo, its likes and what was deleted are there.
		.task { await load(albums: !loaded) }
		// A photo of this phone reached the server: it's in the feed.
		.changed(of: uploader.arrivals) { _ in Task { try? await feed.load() } }
	}

	/// The albums, side by side in their kinds' frames.
	private func row(_ albums: [Album]) -> some View {
		ScrollView(.horizontal, showsIndicators: false) {
			LazyHStack(spacing: 14) {
				ForEach(albums) { a in
					NavigationLink(value: Route.album(a.id)) { SmallCard(album: a, cover: repo.coverOf(a), height: 150).frame(width: 150) }.buttonStyle(.plain)
				}
			}
			// Room for what the frames hang outside the card (a star on top, the paper's edge below).
			.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 10)
		}
		.padding(.top, 12)
		.accessibilityLabel("Álbuns")
	}

	/// The feed: every album's photos and videos, newest first, more as the end comes near.
	@ViewBuilder private var posts: some View {
		if let items = feed.items {
			if items.isEmpty {
				Text("As fotos e os vídeos dos seus álbuns aparecem aqui, dos mais novos aos mais antigos.")
					.font(Type.body).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
					.frame(maxWidth: .infinity).padding(.horizontal, 32).padding(.top, 48)
			}
			ForEach(items) { m in
				FeedPost(media: m, album: repo.album(m.albumID)) { toggleLike(m) }
					.padding(.top, 24)
					.onAppear { if m.id == items[max(0, items.count - 6)].id { Task { await feed.more() } } }
			}
			if feed.hasMore {
				ProgressView().tint(Ink.text).frame(maxWidth: .infinity).padding(.top, 28).accessibilityLabel("Carregando mais fotos")
			}
		} else if error == nil {
			ProgressView().tint(Ink.text).controlSize(.large).frame(maxWidth: .infinity).padding(.top, 60)
				.accessibilityLabel("Carregando as fotos")
		}
	}

	/// Loading the first time, or why it didn't load, with a way to try again.
	@ViewBuilder private var status: some View {
		if let error {
			VStack(spacing: 14) {
				Image(systemName: "wifi.exclamationmark").font(.system(size: 34, weight: .semibold)).foregroundStyle(Ink.muted)
				Text(error).font(Type.body).foregroundStyle(Ink.text).multilineTextAlignment(.center)
				Button { Task { await load(albums: true) } } label: {
					Text("Tentar de novo").font(Type.text(16, .bold)).foregroundStyle(Ink.bg).padding(.horizontal, 22).frame(minHeight: 48).background(Ink.text, in: Capsule())
				}
				.buttonStyle(.plain)
			}
			.frame(maxWidth: .infinity).padding(.horizontal, 32).padding(.top, 60)
		} else {
			ProgressView().tint(Ink.text).controlSize(.large).frame(maxWidth: .infinity).padding(.top, 80)
				.accessibilityLabel("Carregando os álbuns")
		}
	}

	/// Invites and requests: two at most, then "Ver todos" (a long list pushed the albums off screen).
	private var waitingList: some View {
		let list = allWaiting ? repo.waiting : Array(repo.waiting.prefix(2))
		return VStack(alignment: .leading, spacing: 0) {
			HStack(alignment: .firstTextBaseline) {
				Text("Convites e pedidos").font(Type.heading).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
				Spacer()
				if repo.waiting.count > 2 {
					Button(allWaiting ? "Ver menos" : "Ver todos (\(repo.waiting.count))") { withAnimation(.snappy) { allWaiting.toggle() } }
						.font(Type.text(14, .semibold)).foregroundStyle(Ink.text).frame(minHeight: 44)
				}
			}
			.padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 6)
			VStack(spacing: 12) { ForEach(list, id: \.albumID) { WaitingCard(preview: $0) } }.padding(.horizontal, 20)
		}
	}

	private var header: some View {
		HStack(spacing: 10) {
			Text("Início").font(Type.title).foregroundStyle(Ink.text)
				// Never broken mid-word at the biggest text sizes: it shrinks instead.
				.lineLimit(1).minimumScaleFactor(0.5)
				.accessibilityAddTraits(.isHeader)
			Spacer()
			Menu {
				Button { creating = true } label: { Label("Novo álbum", systemImage: "plus.rectangle.on.rectangle") }
				Button { joining = true } label: { Label("Entrar com código", systemImage: "ticket") }
			} label: {
				Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.text).frame(width: 44, height: 44)
			}
			.glass(interactive: true, in: Circle())
			.accessibilityLabel("Novo álbum ou entrar com código")
			if let me = repo.me {
				NavigationLink(value: Route.profile) {
					Avatar(person: Person(id: me.id, name: me.name, handle: me.handle, avatarURL: repo.account?.avatarURL ?? me.avatarURL), size: 44)
						.overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 2))
				}
				.accessibilityLabel("Perfil")
			}
		}
		.padding(.horizontal, 20).padding(.top, 8)
	}

	/// The first album's cover behind the page's top: a small version blurred once (and cached), not a
	/// live blur recomposed on every frame. Darker at the top, so the white title reads over a light cover.
	private func backdrop(_ first: Album?) -> some View {
		BlurredCover(kind: first?.albumKind ?? .other, url: first.flatMap(repo.coverOf))
			.frame(height: 420)
			.overlay(LinearGradient(stops: [.init(color: Ink.bg.opacity(0.55), location: 0), .init(color: Ink.bg.opacity(0.3), location: 0.3), .init(color: Ink.bg, location: 1)],
				startPoint: .top, endPoint: .bottom))
			.ignoresSafeArea()
			// It stays behind while the page scrolls: gone once the posts pass over it.
			.opacity(scrolled ? 0 : 1)
			.animation(.easeOut(duration: 0.25), value: scrolled)
			.allowsHitTesting(false)
			.accessibilityHidden(true)
	}

	private func load(albums: Bool) async {
		await feed.restore()
		// Side by side: the feed doesn't wait for the albums (their names and frames come with them).
		async let photos: Void = loadFeed()
		async let update: Void = repo.checkUpdate()
		if albums {
			do { try await repo.loadHome(); error = nil; loaded = true } catch { if let msg = repo.handle(error) { self.error = msg } }
		}
		await photos
		await update
	}

	private func loadFeed() async {
		do { try await feed.load() } catch {
			// With photos on screen (the last ones seen) a lost connection needs no words here.
			if feed.items == nil, let msg = repo.handle(error) { self.error = msg }
		}
	}

	private func toggleLike(_ m: Media) {
		let was = m.liked
		func set(_ liked: Bool, _ count: Int) {
			feed.patch(m.id) { $0.liked = liked; $0.likeCount = count }
			repo.patch(m.albumID, m.id) { $0.liked = liked; $0.likeCount = count }
		}
		set(!was, m.likeCount + (was ? -1 : 1))
		Task {
			do {
				let s = was ? try await API.unlike(m.id) : try await API.like(m.id)
				set(s.liked, s.likeCount)
			} catch {
				set(was, m.likeCount)
			}
		}
	}
}

/// No albums yet: the two ways in, big (the first launch matters most).
private struct EmptyHome: View {
	let create: () -> Void
	let join: () -> Void

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Seu primeiro álbum").font(Type.display(28)).foregroundStyle(Ink.text).accessibilityAddTraits(.isHeader)
			Text("Crie um álbum para a próxima viagem, casamento ou rolê, ou entre no de alguém com o código que te mandaram.")
				.font(Type.body).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
			Button(action: create) {
				Label("Criar álbum", systemImage: "plus").font(Type.text(17, .bold)).foregroundStyle(Ink.bg)
					.frame(maxWidth: .infinity, minHeight: 52).background(Ink.text, in: Capsule())
			}
			.buttonStyle(.plain)
			Button(action: join) {
				Label("Entrar com código", systemImage: "ticket").font(Type.text(17, .semibold)).foregroundStyle(Ink.text)
					.frame(maxWidth: .infinity, minHeight: 52)
			}
			.buttonStyle(.plain)
			.glass(interactive: true, in: Capsule())
		}
		.padding(22)
		.background(kindGradient(.trip).opacity(0.35), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
		.glass(in: RoundedRectangle(cornerRadius: 32, style: .continuous))
	}
}

/// An album in the home's row: its cover in its kind's frame, its name in its kind's letters.
private struct SmallCard: View {
	let album: Album
	let cover: String?
	var height: CGFloat = 190
	private var look: Palette { .of(album.albumKind) }

	var body: some View {
		Cover(kind: album.albumKind, url: cover, pixelSize: 600)
			.frame(height: height)
			.overlay(alignment: .bottomLeading) {
				VStack(alignment: .leading, spacing: 2) {
					Text(album.title).font(look.face == .grotesque ? Type.text(15, .heavy) : look.display(16))
						.foregroundStyle(LinearGradient(colors: look.titleFill ?? [Ink.text], startPoint: .top, endPoint: .bottom))
						.shadow(color: look.glow ?? .clear, radius: look.glow == nil ? 0 : 5)
						.lineLimit(2).minimumScaleFactor(0.85)
					Text(album.albumKind.label).font(look.label(12, .semibold)).foregroundStyle(album.albumKind == .other ? Ink.text.opacity(0.85) : look.pick).lineLimit(1)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.horizontal, 12).padding(.vertical, 10)
				.glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
				.padding(album.albumKind == .other ? 8 : 11)
			}
			.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
			.kindFrame(album.albumKind, radius: 26, small: true)
			.accessibilityElement(children: .combine)
	}
}

/// A newer build of the app. It comes through TestFlight, which doesn't always say so, so the app
/// does: the button opens the app's page there.
private struct UpdateCard: View {
	let release: AppRelease
	let later: () -> Void
	@Environment(\.openURL) private var openURL

	var body: some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(spacing: 12) {
				Image(systemName: "arrow.down.circle.fill").font(.system(size: 26)).foregroundStyle(Ink.text)
					.frame(width: 48, height: 48).background(Color.white.opacity(0.1), in: Circle())
					.accessibilityHidden(true)
				VStack(alignment: .leading, spacing: 3) {
					Text("Tem versão nova do Albums").font(Type.text(17, .bold)).foregroundStyle(Ink.text).lineLimit(2)
					Text("Atualize para a \(release.version) pelo TestFlight.").font(Type.small).foregroundStyle(Ink.muted)
				}
			}
			HStack(spacing: 10) {
				button("Depois", filled: false, action: later)
				button("Abrir TestFlight", filled: true, action: open)
			}
		}
		.padding(14)
		.glass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
	}

	/// TestFlight's own address first (it opens the app's page there, no browser in between); the web
	/// one, which the server sends, when the phone doesn't take it.
	private func open() {
		guard let web = URL(string: release.url) else { return }
		var parts = URLComponents(url: web, resolvingAgainstBaseURL: false)
		parts?.scheme = "itms-beta"
		guard web.host == "beta.itunes.apple.com", let direct = parts?.url else { openURL(web); return }
		openURL(direct) { taken in if !taken { openURL(web) } }
	}

	private func button(_ title: String, filled: Bool, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title).font(Type.text(16, .bold)).foregroundStyle(filled ? Ink.bg : Ink.text)
				.lineLimit(1).minimumScaleFactor(0.8)
				.frame(maxWidth: .infinity, minHeight: 48)
				.background(filled ? Ink.text : Color.white.opacity(0.1), in: Capsule())
		}
		.buttonStyle(.plain)
	}
}
