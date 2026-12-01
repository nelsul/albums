import AlbumsKit
import SwiftUI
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

	/// After sign-in: register if the person already said yes. The question itself waits for a moment
	/// with context (`NotificationOffer`): asked cold on first launch, most people say no.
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

/// Why notifications, before iOS asks: once someone has an album, never on the first screen.
struct NotificationOffer: View {
	let done: () -> Void

	var body: some View {
		ScrollView {
		VStack(spacing: 16) {
			Image(systemName: "bell.badge.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(Ink.butter).padding(.top, 28)
				.accessibilityHidden(true)
			Text("Quer saber quando alguém curtir ou comentar?").font(Type.display(26)).foregroundStyle(Ink.text).multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
			Text("Avisamos de fotos novas, curtidas, comentários e convites dos seus álbuns. Dá para mudar depois nos Ajustes.")
				.font(Type.body).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
				.padding(.bottom, 8)
			Button {
				done()
				Task { await Push.shared.ask() }
			} label: {
				Text("Ativar notificações").font(Type.text(17, .bold)).foregroundStyle(Ink.bg).frame(maxWidth: .infinity, minHeight: 54).background(Ink.text, in: Capsule())
			}
			.buttonStyle(.plain)
			Button("Agora não") { Push.shared.declineOffer(); done() }
				.font(Type.text(16, .semibold)).foregroundStyle(Ink.text).frame(minHeight: 44)
		}
		.padding(.horizontal, 24).padding(.bottom, 12)
		}
		// Medium where it fits; the whole text on a small phone or with big text.
		.presentationDetents([.medium, .large])
		.interactiveDismissDisabled()
	}
}
