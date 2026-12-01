import AlbumsKit
import UIKit
import UserNotifications

/// Push notifications for the full app: asks once after sign-in, sends the phone's token to the API,
/// shows pushes while the app is open, and opens the photo or album a push is about.
///
/// The app needs the Push Notifications capability (aps-environment) and the server the APNs key
/// (api/push.go); without them registering just fails quietly and the in-app list still works.
@MainActor
final class Push: NSObject, UNUserNotificationCenterDelegate {
	static let shared = Push()
	/// Where a tapped push leads; the app opens it.
	var open: ((Route) -> Void)?
	private(set) var token: String?

	func start() {
		UNUserNotificationCenter.current().delegate = self
		AppDelegate.onDeviceToken = { data in
			let hex = data.map { String(format: "%02x", $0) }.joined()
			Task { @MainActor in await Push.shared.send(hex) }
		}
	}

	/// After sign-in: ask (only the first time iOS shows the question), then register.
	func ask() async {
		let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
		if granted { UIApplication.shared.registerForRemoteNotifications() }
	}

	private func send(_ hex: String) async {
		token = hex
		#if DEBUG
		let sandbox = true
		#else
		let sandbox = false
		#endif
		try? await API.addDevice(token: hex, app: Bundle.main.bundleIdentifier ?? "com.nelsul.albums", sandbox: sandbox)
	}

	/// On sign-out the phone stops getting this person's pushes.
	func forget() async {
		if let token { try? await API.removeDevice(token: token) }
		token = nil
		try? await UNUserNotificationCenter.current().setBadgeCount(0)
	}

	nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
		[.banner, .list, .sound]
	}

	nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
		let info = response.notification.request.content.userInfo
		let album = info["album_id"] as? String ?? ""
		let media = info["media_id"] as? String ?? ""
		guard !album.isEmpty else { return }
		await MainActor.run {
			Push.shared.open?(media.isEmpty ? .album(album) : .photo(albumID: album, mediaID: media))
		}
	}
}
