import AlbumsKit
import Nuke
import SwiftUI

@main
struct AlbumsApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@StateObject private var repo = Repo()
	@StateObject private var uploader = Uploader.shared

	init() {
		// Photos on disk by their path (signed URLs change daily). Newer iPhones get a bigger cache than Lite.
		var images = ImagePipeline.Configuration.withDataCache(name: "com.nelsul.albums.images", sizeLimit: 600 * 1024 * 1024)
		// Keep on disk the small versions as shown (a 5-column tile, a map pin), not only the downloaded
		// file: scrolling back or pinching to a level already seen doesn't download or shrink again.
		images.dataCachePolicy = .storeAll
		// Decoded pictures in memory: a clear ceiling (Nuke's default is 15% of the RAM, up to 768 MB),
		// so a long scroll of full-width photos doesn't get the app closed in the background.
		images.imageCache = ImageCache(costLimit: 320 * 1024 * 1024)
		ImagePipeline.shared = ImagePipeline(configuration: images)
		Push.shared.start()
		#if DEBUG
		// Simulator testing against the local stack: `-devToken tok-ana` signs in as a test person.
		if let token = UserDefaults.standard.string(forKey: "devToken"), !token.isEmpty { TokenStore.shared.save(token) }
		#endif
	}

	var body: some Scene {
		WindowGroup {
			RootView()
				.environmentObject(repo)
				.environmentObject(uploader)
				.preferredColorScheme(.dark)
				.tint(Ink.text)
		}
	}
}

/// The welcome screen, the new-account profile, or the app.
struct RootView: View {
	@EnvironmentObject private var repo: Repo

	var body: some View {
		Group {
			if !repo.signedIn { WelcomeView() } else if repo.needsProfile { NewProfileView() } else { MainView() }
		}
		// albums://album/<id> (the widget) opens the album.
		.onOpenURL { url in
			if url.host() == "album", let id = url.pathComponents.dropFirst().first { repo.path = [.album(id)] }
		}
		.onChange(of: repo.albums) { _, _ in WidgetSync.update(repo) }
		.animation(.easeInOut(duration: 0.25), value: repo.signedIn)
		.animation(.easeInOut(duration: 0.25), value: repo.needsProfile)
		.task(id: repo.signedIn) {
			if repo.signedIn && repo.account == nil { await repo.loadAccount() }
			if repo.signedIn {
				Push.shared.open = { route in repo.path = [route] }
				LiveUpload.shared.start(uploader: Uploader.shared, repo: repo)
				await Push.shared.registerIfAllowed()
			}
		}
	}
}

/// Screens pushed on the albums tab. `Repo.path` holds them (shared with Lite, each app has its own Route).
enum Route: Hashable {
	case album(String)
	case members(String)
	case profile
	case roteiro(String)
	case photoMap(String)
	case photo(albumID: String, mediaID: String)
}

extension View {
	/// The screens any navigation stack of the app can push.
	func appDestinations() -> some View {
		navigationDestination(for: Route.self) { route in
			switch route {
			case .album(let id): AlbumView(albumID: id)
			case .members(let id): MembersView(albumID: id)
			case .profile: ProfileView()
			case .roteiro(let id): RoteiroView(albumID: id)
			case .photoMap(let id): PhotoMapView(albumID: id)
			case .photo(let albumID, let mediaID): PhotoRoute(albumID: albumID, mediaID: mediaID)
			}
		}
	}
}

/// The system tab bar, in Liquid Glass, that shrinks while scrolling down.
struct MainView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.scenePhase) private var phase
	@State private var inbox: [InboxItem] = []
	@State private var offeringPush = false

	var body: some View {
		TabView {
			Tab("Álbuns", systemImage: "rectangle.stack.fill") {
				NavigationStack(path: $repo.path) {
					HomeView().appDestinations()
				}
			}
			Tab("Atividade", systemImage: "bell.fill") {
				NavigationStack { ActivityView() }
			}
			.badge(repo.unread)
			Tab("Amigos", systemImage: "person.2.fill") {
				NavigationStack { FriendsView().appDestinations() }
			}
			.badge(repo.requests.incoming.count)
		}
		.tabBarMinimizeBehavior(.onScrollDown)
		// Things shared into the Albums (the share extension) wait for an album.
		.onChange(of: phase, initial: true) { _, p in
			if p == .active {
				inbox = Inbox.items()
				takeIntent()
			}
		}
		.onAppear { IntentRouter.changed = { takeIntent() } }
		.sheet(isPresented: Binding(get: { !inbox.isEmpty }, set: { if !$0 { inbox = [] } })) {
			InboxSheet(items: inbox) { inbox = [] }
		}
		.sheet(isPresented: $offeringPush) { NotificationOffer { offeringPush = false } }
		// Notifications are offered once the person is in an album (they'd be about it), not cold.
		.task(id: repo.albums?.isEmpty == false) {
			guard repo.albums?.isEmpty == false, inbox.isEmpty, await Push.shared.canOffer() else { return }
			try? await Task.sleep(for: .seconds(2))
			if !Task.isCancelled { offeringPush = true }
		}
	}
}

/// A photo opened from outside the album (a notification): the album's photos, starting at it.
struct PhotoRoute: View {
	let albumID: String
	let mediaID: String
	@EnvironmentObject private var repo: Repo
	@State private var single: Media?
	@State private var failed = false

	var body: some View {
		Group {
			if let feed = repo.feeds[albumID], feed.contains(where: { $0.id == mediaID }) {
				PhotoView(albumID: albumID, items: feed, start: mediaID)
			} else if let single {
				PhotoView(albumID: albumID, items: [single], start: mediaID)
			} else if failed {
				ContentUnavailableView("Essa foto não está mais no álbum", systemImage: "photo")
			} else {
				ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
			}
		}
		.task {
			if repo.feeds[albumID] == nil { try? await repo.loadFeed(albumID) }
			if repo.feeds[albumID]?.contains(where: { $0.id == mediaID }) != true {
				do { single = try await API.media(mediaID) } catch { failed = true }
			}
		}
	}
}

extension MainView {
	/// A Siri or Shortcuts request waiting: go there.
	func takeIntent() {
		if let r = IntentRouter.route { IntentRouter.route = nil; repo.path = [r] }
	}
}
