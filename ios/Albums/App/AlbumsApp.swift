import AlbumsKit
import Nuke
import SwiftUI

@main
struct AlbumsApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@StateObject private var repo = Repo()
	@StateObject private var uploader = Uploader.shared

	/// How many pictures download at once (and how many connections the bucket gets).
	private static let picturesAtATime = 16

	init() {
		// Photos on disk by their path (signed URLs change daily): kept for good in the albums that keep
		// theirs, else in a cache bigger than Lite's (`KeptPhotos`).
		var images = ImagePipeline.Configuration()
		images.dataCache = KeptPhotos.shared
		// Only the downloaded files go on disk. Tiles and full screens are decoded from them at their
		// size by ImageIO (a thumbnail, cheap), and the grid's levels share three sizes kept in memory:
		// storing every decoded size too wrote a JPEG copy per size (full screen ones bigger than the file).
		images.dataCachePolicy = .storeOriginalData
		// Decoded pictures in memory: a clear ceiling (Nuke's default is 15% of the RAM, up to 768 MB),
		// so a long scroll of full-width photos doesn't get the app closed in the background.
		images.imageCache = ImageCache(costLimit: 320 * 1024 * 1024)
		// 16 pictures at a time instead of Nuke's 6. A tile is one request that takes about half a second
		// to start answering (the bucket speaks HTTP/1.1: one request per connection), so the grid filled
		// at about 11 tiles a second whatever the connection (docs/research/grid-performance.md).
		let session = URLSessionConfiguration.default
		session.urlCache = nil
		session.httpMaximumConnectionsPerHost = Self.picturesAtATime
		images.dataLoader = DataLoader(configuration: session)
		images.dataLoadingQueue.maxConcurrentOperationCount = Self.picturesAtATime
		ImagePipeline.shared = ImagePipeline(configuration: images)
		Push.shared.start()
		LiveUpload.shared.start(uploader: Uploader.shared)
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
		// Photos kept of an album the person left (or of another account's) go: at launch, from the
		// albums the last launch saw, and whenever the list changes.
		.onChange(of: repo.albums?.map(\.id), initial: true) { _, ids in
			if repo.signedIn, let ids { KeptPhotos.shared.pruneAlbums(keeping: Set(ids)) }
		}
		.animation(.easeInOut(duration: 0.25), value: repo.signedIn)
		.animation(.easeInOut(duration: 0.25), value: repo.needsProfile)
		.task(id: repo.signedIn) {
			// Signed out (or the session ended): the next person doesn't open on this one's photos.
			if !repo.signedIn { HomeFeed.shared.clear() }
			if repo.signedIn && repo.account == nil { await repo.loadAccount() }
			if repo.signedIn {
				Push.shared.open = { album, media in repo.path = [media.map { .photo(albumID: album, mediaID: $0) } ?? .album(album)] }
				LiveUpload.shared.repo = repo
				await Push.shared.registerIfAllowed()
			}
		}
	}
}

/// Screens pushed on the home tab. `Repo.path` holds them (shared with Lite, each app has its own Route).
enum Route: Hashable {
	case album(String)
	case members(String)
	case profile
	case storage
	case roteiro(String)
	case photoMap(String)
	case photo(albumID: String, mediaID: String)
}

extension View {
	/// The screens any navigation stack of the app can push.
	func appDestinations() -> some View {
		navigationDestination(for: Route.self) { route in
			switch route {
			// One identity per album: opening another album where one is (a widget, a push, Siri) starts
			// fresh instead of keeping the first one's day and load state.
			case .album(let id): AlbumView(albumID: id).id(id)
			case .members(let id): MembersView(albumID: id)
			case .profile: ProfileView()
			case .storage: StorageView()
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
	@State private var tab = 0

	var body: some View {
		TabView(selection: $tab) {
			Tab("Início", systemImage: "house.fill", value: 0) {
				NavigationStack(path: $repo.path) {
					HomeView().appDestinations()
				}
			}
			Tab("Atividade", systemImage: "bell.fill", value: 1) {
				NavigationStack { ActivityView(active: tab == 1) }
			}
			.badge(repo.unread)
			Tab("Amigos", systemImage: "person.2.fill", value: 2) {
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
