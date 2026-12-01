import BackgroundTasks
import Foundation

/// Preparing picked photos (copying the originals out of the photo picker) keeps going when the
/// person leaves the app: an iOS 26 continued-processing task, with the system's own progress. The
/// sending itself already goes on in the background URLSession.
@MainActor
final class Preparing {
	static let shared = Preparing()
	private var task: BGContinuedProcessingTask?
	private var total = 0
	private var done = 0

	func begin(count: Int) {
		total = count
		done = 0
		// One identifier per batch (Info.plist allows com.nelsul.albums.prepare.*).
		let id = "com.nelsul.albums.prepare.\(UUID().uuidString)"
		let ok = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { t in
			MainActor.assumeIsolated {
				guard let t = t as? BGContinuedProcessingTask else { return }
				Preparing.shared.attach(t)
			}
		}
		guard ok else { return }
		let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Preparando fotos para o Albums", subtitle: "0 de \(count)")
		request.strategy = .queue
		try? BGTaskScheduler.shared.submit(request)
	}

	func step() {
		done += 1
		guard let task else { return }
		task.progress.completedUnitCount = Int64(done)
		task.updateTitle("Preparando fotos para o Albums", subtitle: "\(done) de \(total)")
	}

	func end() {
		task?.setTaskCompleted(success: true)
		task = nil
	}

	private func attach(_ t: BGContinuedProcessingTask) {
		task = t
		t.progress.totalUnitCount = Int64(total)
		t.progress.completedUnitCount = Int64(done)
		t.expirationHandler = {
			// The copy goes on while the app runs; the system only stops reporting it.
			Task { @MainActor in Preparing.shared.task = nil }
		}
		if done >= total { end() }
	}
}
