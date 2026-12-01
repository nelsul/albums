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
		ImagePipeline.shared = ImagePipeline(configuration: images)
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
		.animation(.easeInOut(duration: 0.25), value: repo.signedIn)
		.animation(.easeInOut(duration: 0.25), value: repo.needsProfile)
		.task(id: repo.signedIn) { if repo.signedIn && repo.account == nil { await repo.loadAccount() } }
	}
}

/// Screens pushed on the albums tab. `Repo.path` holds them (shared with Lite, each app has its own Route).
enum Route: Hashable {
	case album(String)
	case members(String)
	case profile
	case roteiro(String)
	case photoMap(String)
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
			}
		}
	}
}

/// The system tab bar, in Liquid Glass, that shrinks while scrolling down.
struct MainView: View {
	@EnvironmentObject private var repo: Repo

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
	}
}
