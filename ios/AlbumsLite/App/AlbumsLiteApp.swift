import AlbumsKit
import Nuke
import SwiftUI

@main
struct AlbumsLiteApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@StateObject private var repo = Repo()
	@StateObject private var uploader = Uploader.shared

	init() {
		// Photos on disk by their path (signed URLs change daily), up to 300 MB; in memory, Nuke's
		// default share of the device's RAM (small on an iPhone 8's 2 GB).
		var images = ImagePipeline.Configuration.withDataCache(name: "com.nelsul.albums.images", sizeLimit: 300 * 1024 * 1024)
		// Also keep the shrunk versions as shown: an iPhone 8 doesn't decode a 480 px thumbnail again
		// for each tile it has already shown.
		images.dataCachePolicy = .storeAll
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
		}
	}
}

/// The welcome screen, or the app once signed in.
struct RootView: View {
	@EnvironmentObject private var repo: Repo
	/// The app's fonts read the text size when drawn (Font.app): a new size in Settings draws every
	/// screen again. The navigation path lives in Repo, so the screens stay where they were.
	@Environment(\.dynamicTypeSize) private var textSize

	var body: some View {
		Group {
			if !repo.signedIn { WelcomeView() } else if repo.needsProfile { NewProfileView() } else { MainView() }
		}
		.id(textSize)
		.animation(.easeInOut(duration: 0.25), value: repo.signedIn)
		.animation(.easeInOut(duration: 0.25), value: repo.needsProfile)
		.task(id: repo.signedIn) {
			// A new account that closed the app halfway comes back to finish its profile.
			if repo.signedIn && repo.account == nil { await repo.loadAccount() }
			if repo.signedIn {
				// A tapped push opens the album, and the photo over it when there is one.
				Push.shared.open = { album, media in repo.path = [.album(album)] + (media.map { [.photo(albumID: album, mediaID: $0)] } ?? []) }
				await Push.shared.registerIfAllowed()
			}
		}
	}
}

enum Route: Hashable {
	case album(String)
	case photo(albumID: String, mediaID: String)
	case newAlbum
	case editAlbum(String)
	case uploads(String)
	case profile
	case friends
	case members(String)
	case notifications
}

/// Every screen after the welcome one, in one navigation stack with the app's own headers.
struct MainView: View {
	@EnvironmentObject private var repo: Repo
	@State private var offeringPush = false

	var body: some View {
		NavigationStack(path: $repo.path) {
			HomeView()
				.toolbar(.hidden, for: .navigationBar)
				.navigationDestination(for: Route.self) { route in
					Group {
						switch route {
						case .album(let id): AlbumView(albumID: id)
						case .photo(let albumID, let mediaID): PhotoView(albumID: albumID, mediaID: mediaID)
						case .newAlbum: AlbumFormView()
						case .editAlbum(let albumID): AlbumFormView(albumID: albumID)
						case .uploads(let albumID): UploadsView(albumID: albumID)
						case .profile: ProfileView()
						case .friends: FriendsView()
						case .members(let albumID): MembersView(albumID: albumID)
						case .notifications: NotificationsView()
						}
					}
					.toolbar(.hidden, for: .navigationBar)
				}
		}
		.sheet(isPresented: $offeringPush) { NotificationOffer { offeringPush = false } }
		// Notifications are offered once the person is in an album (they'd be about it), not cold.
		.task(id: repo.albums?.isEmpty == false) {
			guard repo.albums?.isEmpty == false, await Push.shared.canOffer() else { return }
			try? await Task.sleep(nanoseconds: 2_000_000_000)
			if !Task.isCancelled { offeringPush = true }
		}
	}
}

/// With the navigation bar hidden, UIKit turns off the swipe from the left edge to go back. Keep it.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
	override open func viewDidLoad() {
		super.viewDidLoad()
		interactivePopGestureRecognizer?.delegate = self
	}

	public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
		viewControllers.count > 1
	}
}
