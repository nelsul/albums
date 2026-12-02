import AlbumsKit
import Foundation
import UIKit
import UserNotifications

/// Push notifications, for both apps: asks once (each app shows its own offer first), sends the phone's
/// token to the API, shows pushes while the app is open, keeps the icon's badge on the unread count, and
/// opens the photo or album a push is about.
///
/// The app needs the Push Notifications capability (aps-environment) and the server the APNs key
/// (api/push.go); without them registering just fails quietly and the in-app list still works.
@MainActor
final class Push: NSObject, UNUserNotificationCenterDelegate {
	static let shared = Push()
	/// Where a tapped push leads (album, and photo when there is one); each app opens it its own way.
	var open: ((_ albumID: String, _ mediaID: String?) -> Void)?
	private(set) var token: String?

	func start() {
		UNUserNotificationCenter.current().delegate = self
		AppDelegate.onDeviceToken = { data in
			let hex = data.map { String(format: "%02x", $0) }.joined()
			Task { @MainActor in await Push.shared.send(hex) }
		}
	}

	/// After sign-in: register if the person already said yes. The question itself waits for a moment
	/// with context (the app's offer): asked cold on first launch, most people say no.
	func registerIfAllowed() async {
		let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
		if status == .authorized || status == .provisional || status == .ephemeral { UIApplication.shared.registerForRemoteNotifications() }
	}

	/// iOS hasn't asked yet, and the app hasn't offered: the offer can show.
	func canOffer() async -> Bool {
		guard !UserDefaults.standard.bool(forKey: "pushOffered") else { return false }
		return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
	}

	/// The person chose: the system's question (only the first time iOS shows it), then register.
	func ask() async {
		UserDefaults.standard.set(true, forKey: "pushOffered")
		let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
		if granted { UIApplication.shared.registerForRemoteNotifications() }
	}

	func declineOffer() { UserDefaults.standard.set(true, forKey: "pushOffered") }

	/// The icon's badge follows the unread count: a push sets it, reading the list in the app clears it.
	func badge(_ count: Int) {
		Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
	}

	private func send(_ hex: String) async {
		token = hex
		try? await API.addDevice(token: hex, app: Bundle.main.bundleIdentifier ?? "", sandbox: Push.sandbox)
	}

	/// Whether this build's tokens belong to APNs' sandbox. It follows the signing, not the build
	/// configuration: anything installed from Xcode is signed for development, Release included, and gets
	/// sandbox tokens; TestFlight and the App Store get production ones. Told wrong, the server pushes to
	/// the other host, APNs answers BadDeviceToken and the server forgets the phone.
	static let sandbox: Bool = {
		#if targetEnvironment(simulator)
		return true
		#else
		let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
		return isSandbox(provision: url.flatMap { try? Data(contentsOf: $0) })
		#endif
	}()

	/// Only development and ad-hoc builds carry `embedded.mobileprovision` (TestFlight and the App Store
	/// strip it): a signed envelope around a plist whose entitlements name the `aps-environment`.
	nonisolated static func isSandbox(provision: Data?) -> Bool {
		guard let provision, let start = provision.range(of: Data("<?xml".utf8)),
			let end = provision.range(of: Data("</plist>".utf8), in: start.lowerBound..<provision.endIndex),
			let plist = try? PropertyListSerialization.propertyList(from: provision[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
			let entitlements = plist["Entitlements"] as? [String: Any]
		else { return false }
		return entitlements["aps-environment"] as? String == "development"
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
			Push.shared.open?(album, media.isEmpty ? nil : media)
		}
	}
}
