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
		ImagePipeline.shared = ImagePipeline(configuration: .withDataCache(name: "com.nelsul.albums.images", sizeLimit: 600 * 1024 * 1024))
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
}

/// The system tab bar, in Liquid Glass, that shrinks while scrolling down.
struct MainView: View {
	@EnvironmentObject private var repo: Repo

	var body: some View {
		TabView {
			Tab("Álbuns", systemImage: "rectangle.stack.fill") {
				NavigationStack(path: $repo.path) {
					HomeView()
						.navigationDestination(for: Route.self) { route in
							switch route {
							case .album(let id): AlbumView(albumID: id)
							}
						}
				}
			}
			Tab("Atividade", systemImage: "bell.fill") {
				NavigationStack { ActivityView() }
			}
			.badge(repo.unread)
		}
		.tabBarMinimizeBehavior(.onScrollDown)
	}
}
