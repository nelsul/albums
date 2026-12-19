import ActivityKit
import AlbumsKit
import Nuke
import Combine
import Foundation
import UIKit
import WidgetKit

/// The upload's Live Activity: started when something is being sent, updated at most once a second,
/// ended a little after the last file arrives. Live Activities as used here came in iOS 16.2.
@available(iOS 16.2, *)
@MainActor
final class LiveUpload {
	static let shared = LiveUpload()
	private var activity: Activity<UploadActivityAttributes>?
	private var bag: Set<AnyCancellable> = []
	private var lastUpdate = Date.distantPast
	/// For the album's name (set once the person is in).
	weak var repo: Repo?

	/// Called as the app starts, also when iOS starts it in the background for uploads that finished:
	/// the activity follows them without the app on screen.
	func start(uploader: Uploader) {
		guard bag.isEmpty else { return }
		// The activity of a launch that was closed mid-upload is taken over: it goes on, or ends, with the
		// real numbers, instead of staying on the Lock Screen at its last ones.
		activity = Activity<UploadActivityAttributes>.activities.first
		uploader.$progressTick.combineLatest(uploader.$jobs)
			.receive(on: RunLoop.main)
			.sink { [weak self, weak uploader] _, jobs in
				guard let self, let uploader else { return }
				self.refresh(jobs: jobs, uploader: uploader)
			}
			.store(in: &bag)
	}

	private func refresh(jobs: [UploadJob], uploader: Uploader) {
		let active = jobs.filter(\.active)
		guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
		if active.isEmpty {
			if activity != nil {
				let content = ActivityContent(state: state(jobs, uploader), staleDate: nil)
				let box = ActivityBox(activity!)
				activity = nil
				Task.detached { await box.activity.end(content, dismissalPolicy: .after(.now.addingTimeInterval(8))) }
			}
			return
		}
		// The batch: everything of the albums being sent now.
		let albums = Set(active.map(\.albumID))
		let batch = jobs.filter { albums.contains($0.albumID) }
		let s = state(batch, uploader)
		if activity != nil {
			guard Date().timeIntervalSince(lastUpdate) > 1 else { return }
			lastUpdate = Date()
			let content = ActivityContent(state: s, staleDate: nil)
			let box = ActivityBox(activity!)
			Task.detached { await box.activity.update(content) }
		} else {
			let title = albums.count == 1 ? (repo?.album(albums.first!)?.title ?? "o álbum") : "\(albums.count) álbuns"
			activity = try? Activity.request(attributes: UploadActivityAttributes(albumTitle: title), content: ActivityContent(state: s, staleDate: nil))
			lastUpdate = Date()
		}
	}

	private func state(_ jobs: [UploadJob], _ uploader: Uploader) -> UploadActivityAttributes.ContentState {
		.init(sentFiles: jobs.filter { $0.state == .done }.count, totalFiles: jobs.count,
			sentBytes: jobs.reduce(0) { $0 + uploader.sent($1) }, totalBytes: jobs.reduce(0) { $0 + $1.size },
			waitingWiFi: jobs.contains { $0.wifiOnly && $0.state == .waiting })
	}
}

/// An Activity handed to a background task: ActivityKit's calls are safe from any thread.
@available(iOS 16.2, *)
nonisolated private final class ActivityBox: @unchecked Sendable {
	let activity: Activity<UploadActivityAttributes>
	init(_ a: Activity<UploadActivityAttributes>) { activity = a }
}

/// Keeps the home-screen widget's trip up to date: the album happening now, else the next trip.
@MainActor
enum WidgetSync {
	static func update(_ repo: Repo) {
		let trips = (repo.albums ?? []).filter { $0.albumKind == .trip && Day($0.startsOn) != nil }
		let today = Day(Date(), in: .current)
		let now = trips.first(where: repo.happeningNow)
		let next = trips.filter { (Day($0.startsOn) ?? today) > today }.min { (Day($0.startsOn) ?? today) < (Day($1.startsOn) ?? today) }
		guard let a = now ?? next else {
			WidgetStore.save(nil, photo: nil)
			WidgetCenter.shared.reloadAllTimelines()
			return
		}
		let s = Day(a.startsOn), e = Day(a.endsOn ?? a.startsOn)
		let cover = repo.coverOf(a)
		// The albums list is published often (every album load): only a different trip, day or cover
		// is worth the widget's work.
		let key = [a.id, a.title, "\(Trips.today(s, e) ?? 0)", a.startsOn ?? "", a.endsOn ?? "", cover.map(mediaKey) ?? ""].joined(separator: "|")
		guard key != last else { return }
		last = key
		let snap = TripSnapshot(albumID: a.id, title: a.title, day: Trips.today(s, e), days: Trips.days(s, e).count,
			dates: Trips.range(s, Day(a.endsOn)), hasPhoto: cover != nil, updated: Date())
		Task {
			var photo: Data?
			// Through Nuke (its cache, often already on disk), decoded at the widget's size.
			if let u = cover.flatMap(URL.init(string:)) {
				var req = ImageRequest(url: u)
				req.thumbnail = ImageRequest.ThumbnailOptions(size: CGSize(width: 600, height: 600), unit: .pixels, contentMode: .aspectFill)
				req.imageID = mediaKey(u.absoluteString)
				if let img = try? await ImagePipeline.shared.image(for: req) { photo = await jpeg(img) }
			}
			WidgetStore.save(snap, photo: photo)
			WidgetCenter.shared.reloadAllTimelines()
		}
	}

	private static var last = ""

	@concurrent nonisolated private static func jpeg(_ img: UIImage) async -> Data? { img.jpegData(compressionQuality: 0.8) }
}
