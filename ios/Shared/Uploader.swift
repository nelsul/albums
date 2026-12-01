import AVFoundation
import AlbumsKit
import CoreTransferable
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import os

/// One photo or video on its way to an album. Saved to disk so uploads survive the app being closed.
struct UploadJob: Codable, Identifiable, Sendable, Equatable {
	enum State: String, Codable, Sendable { case waiting, preparing, uploading, finishing, done, failed }

	let id: UUID
	let albumID: String
	/// The photo library's id of the item (from the picker), so the same photo isn't queued twice.
	let assetID: String?
	var name: String
	var mime: String
	var size: Int64
	var isVideo: Bool
	var takenAt: String?
	var wifiOnly: Bool
	var state: State = .waiting
	var mediaID: String?
	var partSize: Int64 = 0
	var partCount = 0
	var urls: [Int: String] = [:]
	var etags: [Int: String] = [:]
	var attempts: [Int: Int] = [:]
	var error: String?
	var previewSent = false
	/// When it reached the server: finished jobs are forgotten by themselves a day later.
	var doneAt: Date?
	/// When it was picked: the uploads pill counts the batch still going, not older finished ones.
	var createdAt: Date?

	var active: Bool { [.waiting, .preparing, .uploading, .finishing].contains(state) }
}

/// A file the picker handed over: copied into our folder, in its original encoding (HEIC, MOV…), so its
/// EXIF date and GPS reach the server.
struct PickedFile: Transferable, Sendable {
	let url: URL

	static var transferRepresentation: some TransferRepresentation {
		FileRepresentation(importedContentType: .movie) { try PickedFile(url: Uploader.keep($0.file)) }
		FileRepresentation(importedContentType: .image) { try PickedFile(url: Uploader.keep($0.file)) }
	}
}

/// Sends originals to the bucket with the multipart flow of api/API.md, through a background
/// `URLSession`: once a file's parts are queued, iOS keeps sending them with the app suspended or
/// closed. Each 16 MiB part is a file on disk (background uploads need one), and "complete" goes through
/// the same session. The same design as Viagem's iOS uploader, on the Albums API.
final class Uploader: ObservableObject {
	static let shared = Uploader()
	static let sessionID = "com.nelsul.albums.lite.uploads"
	private static let maxAttempts = 8
	/// How many files are prepared (split into parts) ahead of the ones being sent.
	private static let maxActive = 2

	@Published private(set) var jobs: [UploadJob] = []
	/// Bytes in flight per job and part (not saved; from iOS's callbacks). Not published itself: iOS
	/// reports every few KB, and redrawing that often is too much for an iPhone 8. `progressTick` is
	/// bumped at most 4 times a second instead.
	private var inflight: [UUID: [Int: Int64]] = [:]
	@Published private(set) var progressTick = 0
	/// Bumped when a file reaches the server, so the album refreshes.
	@Published private(set) var arrivals = 0
	/// "Só no Wi-Fi", remembered: the next uploads wait for Wi-Fi (iOS holds them, even closed).
	@Published var wifiOnly = UserDefaults.standard.bool(forKey: "wifi-only") {
		didSet { UserDefaults.standard.set(wifiOnly, forKey: "wifi-only") }
	}
	/// Given by the system when it wakes the app for finished background transfers.
	var backgroundCompletion: (() -> Void)?

	private let log = Logger(subsystem: "com.nelsul.albums.lite", category: "upload")
	private let delegate = SessionDelegate()
	private lazy var session: URLSession = {
		let config = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
		config.sessionSendsLaunchEvents = true
		config.isDiscretionary = false
		config.httpMaximumConnectionsPerHost = 3
		return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
	}()
	private var pumping = false
	private var started = false

	nonisolated static let dir: URL = {
		let d = URL.applicationSupportDirectory.appending(path: "Uploads", directoryHint: .isDirectory)
		try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
		var v = d
		var rv = URLResourceValues()
		rv.isExcludedFromBackup = true
		try? v.setResourceValues(rv)
		return d
	}()
	nonisolated static let pickedDir: URL = {
		let d = dir.appending(path: "Picked", directoryHint: .isDirectory)
		try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
		return d
	}()
	private static let stateFile = dir.appending(path: "jobs.json")
	func folder(_ job: UploadJob) -> URL { Self.dir.appending(path: job.id.uuidString, directoryHint: .isDirectory) }
	private func partFile(_ job: UploadJob, _ n: Int) -> URL { folder(job).appending(path: "part-\(n)") }
	/// The ~480 px JPEG shown in the album's tile while the file travels.
	func previewFile(_ job: UploadJob) -> URL { folder(job).appending(path: "preview.jpg") }

	/// That JPEG, decoded once and kept in memory (rows redraw often while sending).
	private let previews = NSCache<NSString, UIImage>()
	func previewImage(_ job: UploadJob) -> UIImage? {
		if let hit = previews.object(forKey: job.id.uuidString as NSString) { return hit }
		guard let image = UIImage(contentsOfFile: previewFile(job).path) else { return nil }
		previews.setObject(image, forKey: job.id.uuidString as NSString)
		return image
	}

	/// The picker's temporary file is gone when its handler returns: move it somewhere ours.
	nonisolated static func keep(_ received: URL) throws -> URL {
		let dest = pickedDir.appending(path: "\(UUID().uuidString)-\(received.lastPathComponent)")
		try FileManager.default.copyItem(at: received, to: dest)
		return dest
	}

	private init() {
		if let data = try? Data(contentsOf: Self.stateFile), let saved = try? JSONDecoder().decode([UploadJob].self, from: data) {
			// Finished a day ago or more (or before `doneAt` existed): nothing left to show.
			let old = Date().addingTimeInterval(-86_400)
			let gone = saved.filter { $0.state == .done && ($0.doneAt ?? .distantPast) < old }
			for job in gone { try? FileManager.default.removeItem(at: Self.dir.appending(path: job.id.uuidString, directoryHint: .isDirectory)) }
			jobs = saved.filter { j in !gone.contains { $0.id == j.id } }
		}
	}

	// MARK: - Public

	/// Re-attaches to transfers iOS kept running and restarts what was interrupted. Call on launch.
	func start() {
		guard !started else { return }
		started = true
		_ = session
		Task { await reconcile() }
	}

	/// Queues picked files for an album. The same library item already on its way is skipped.
	func add(_ albumID: String, files: [(file: PickedFile, assetID: String?)]) {
		// One time for the whole batch: the pill counts it as one.
		let picked = Date()
		for (file, assetID) in files {
			if let assetID, jobs.contains(where: { $0.albumID == albumID && $0.assetID == assetID && $0.state != .failed }) {
				try? FileManager.default.removeItem(at: file.url)
				continue
			}
			let type = UTType(filenameExtension: file.url.pathExtension)
			let isVideo = type?.conforms(to: .movie) ?? false
			let size = (try? FileManager.default.attributesOfItem(atPath: file.url.path)[.size] as? Int64) ?? 0
			let name = file.url.lastPathComponent.split(separator: "-", maxSplits: 5).last.map(String.init) ?? file.url.lastPathComponent
			var job = UploadJob(id: UUID(), albumID: albumID, assetID: assetID, name: name,
				mime: type?.preferredMIMEType ?? (isVideo ? "video/quicktime" : "image/jpeg"), size: size, isVideo: isVideo,
				takenAt: nil, wifiOnly: wifiOnly, createdAt: picked)
			try? FileManager.default.createDirectory(at: folder(job), withIntermediateDirectories: true)
			do {
				try FileManager.default.moveItem(at: file.url, to: folder(job).appending(path: "original"))
			} catch {
				job.state = .failed
				job.error = "Não deu para ler este arquivo. Escolha de novo."
			}
			jobs.append(job)
		}
		save()
		pump()
	}

	func retry(_ id: UUID) {
		guard let job = jobs.first(where: { $0.id == id }) else { return }
		let hasParts = (1...max(job.partCount, 1)).contains { FileManager.default.fileExists(atPath: partFile(job, $0).path) }
		update(id) { $0.error = nil; $0.attempts = [:] }
		if job.mediaID != nil, job.partCount > 0, hasParts || job.etags.count == job.partCount {
			update(id) { $0.state = .uploading }
			Task { await resumeParts(id) }
		} else if FileManager.default.fileExists(atPath: folder(job).appending(path: "original").path) {
			update(id) { $0.state = .waiting; $0.mediaID = nil; $0.etags = [:]; $0.urls = [:]; $0.partCount = 0 }
			pump()
		} else {
			fail(id, "O arquivo não está mais no iPhone. Escolha de novo.")
		}
	}

	/// Stops an upload and forgets it (the server cancels unfinished uploads by itself after 3 days).
	func cancel(_ id: UUID) {
		guard let job = jobs.first(where: { $0.id == id }) else { return }
		jobs.removeAll { $0.id == id }
		inflight[id] = nil
		save()
		session.getAllTasks { tasks in
			for t in tasks where t.taskDescription?.hasPrefix(id.uuidString) == true { t.cancel() }
		}
		try? FileManager.default.removeItem(at: folder(job))
		if let mediaID = job.mediaID, job.state != .done { Task { try? await API.deleteMedia(mediaID) } }
		pump()
	}

	/// The album was deleted: stop and forget its uploads (the server already dropped them).
	func dropAlbum(_ albumID: String) {
		let gone = jobs.filter { $0.albumID == albumID }
		guard !gone.isEmpty else { return }
		let ids = Set(gone.map(\.id.uuidString))
		jobs.removeAll { $0.albumID == albumID }
		for job in gone { inflight[job.id] = nil; try? FileManager.default.removeItem(at: folder(job)) }
		save()
		session.getAllTasks { tasks in
			for t in tasks where ids.contains(where: { t.taskDescription?.hasPrefix($0) == true }) { t.cancel() }
		}
		pump()
	}

	func clearFinished() {
		for job in jobs where job.state == .done { try? FileManager.default.removeItem(at: folder(job)) }
		jobs.removeAll { $0.state == .done }
		save()
	}

	/// Finished uploads whose photo the album now has from the server (even if still being optimized):
	/// their row and preview can go.
	func forgetArrived(_ mediaIDs: Set<String>) {
		let gone = jobs.filter { $0.state == .done && $0.mediaID.map(mediaIDs.contains) == true }
		guard !gone.isEmpty else { return }
		for job in gone { previews.removeObject(forKey: job.id.uuidString as NSString); try? FileManager.default.removeItem(at: folder(job)) }
		let ids = Set(gone.map(\.id))
		jobs.removeAll { ids.contains($0.id) }
		save()
	}

	/// Bytes sent so far for a job (finished parts + parts in flight).
	func sent(_ job: UploadJob) -> Int64 {
		if job.state == .done || job.state == .finishing { return job.size }
		let finished = job.etags.keys.reduce(Int64(0)) { $0 + partBytes(job, $1) }
		return min(job.size, finished + (inflight[job.id]?.values.reduce(0, +) ?? 0))
	}

	// MARK: - Preparing

	private func pump() {
		guard !pumping else { return }
		pumping = true
		Task {
			defer { pumping = false }
			while true {
				let active = jobs.filter { $0.state == .preparing || $0.state == .uploading }.count
				guard active < Self.maxActive, let next = jobs.first(where: { $0.state == .waiting }) else { break }
				await prepare(next.id)
			}
		}
	}

	private func update(_ id: UUID, _ change: (inout UploadJob) -> Void) {
		guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
		change(&jobs[i])
		save()
	}

	private func fail(_ id: UUID, _ message: String) {
		log.error("upload \(id) failed: \(message, privacy: .public)")
		update(id) { $0.state = .failed; $0.error = message }
		inflight[id] = nil
		pump()
	}

	/// Starts the upload on the server, sends a preview, splits the original into parts and queues them.
	private func prepare(_ id: UUID) async {
		update(id) { $0.state = .preparing; $0.error = nil }
		guard let job = jobs.first(where: { $0.id == id }) else { return }
		let original = folder(job).appending(path: "original")
		guard FileManager.default.fileExists(atPath: original.path) else { return fail(id, "O arquivo não está mais no iPhone. Escolha de novo.") }

		// A small picture first: the tile here, and the preview everyone sees while the original travels.
		let jpeg = await Self.previewJPEG(original, isVideo: job.isVideo)
		if let jpeg { try? jpeg.write(to: previewFile(job)) }
		let taken = await Self.takenAt(original, isVideo: job.isVideo)
		update(id) { $0.takenAt = taken }

		let started: API.Started
		do {
			started = try await API.startUpload(job.albumID, filename: job.name, contentType: job.mime, size: job.size, takenAt: taken)
		} catch {
			if (error as? APIError)?.isUnauthorized == true { return fail(id, "Sua sessão expirou. Entre de novo e toque em “Tentar de novo”.") }
			return fail(id, (error as? APIError)?.message ?? "Conexão instável. Toque em “Tentar de novo”.")
		}
		update(id) { $0.mediaID = started.media.id; $0.partSize = started.partSize; $0.partCount = started.partCount }
		if let jpeg, (try? await API.sendPreview(started.media.id, jpeg: jpeg)) != nil {
			update(id) { $0.previewSent = true }
			arrivals += 1
		}
		do {
			try await Self.split(original, partSize: started.partSize, partCount: started.partCount, into: folder(job))
		} catch {
			return fail(id, "Sem espaço no iPhone para preparar o envio.")
		}
		update(id) { $0.state = .uploading }
		await resumeParts(id)
	}

	/// A ~480 px JPEG of the photo or the video's first frame, upright, under 512 KB.
	/// `@concurrent`: with approachable concurrency a plain `nonisolated async` function runs on its
	/// caller's actor, so this decode (100–200 ms for a 48 MP HEIC) would block the main thread.
	@concurrent nonisolated static func previewJPEG(_ url: URL, isVideo: Bool) async -> Data? {
		let image: CGImage?
		if isVideo {
			let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
			gen.appliesPreferredTrackTransform = true
			gen.maximumSize = CGSize(width: 480, height: 480)
			image = try? await gen.image(at: .zero).image
		} else {
			let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
				kCGImageSourceThumbnailMaxPixelSize: 480]
			image = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, opts as CFDictionary) }
		}
		return image.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.72) }
	}

	/// When it was taken: EXIF (with its offset, else the phone's zone) for photos, the creation date for videos.
	@concurrent nonisolated static func takenAt(_ url: URL, isVideo: Bool) async -> String? {
		let date: Date?
		if isVideo {
			date = try? await AVURLAsset(url: url).load(.creationDate)?.load(.dateValue)
		} else {
			let props = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
			let exif = props?[kCGImagePropertyExifDictionary] as? [CFString: Any]
			date = exifDate(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, offset: exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String)
		}
		return date.map { ISO8601DateFormatter().string(from: $0) }
	}

	/// EXIF times are local times: with OffsetTimeOriginal when there is one, else the phone's zone.
	nonisolated static func exifDate(_ local: String?, offset: String?) -> Date? {
		guard let local else { return nil }
		let f = DateFormatter()
		f.locale = Locale(identifier: "en_US_POSIX")
		f.dateFormat = "yyyy:MM:dd HH:mm:ss"
		f.timeZone = offset.flatMap(timeZone(offset:)) ?? .current
		return f.date(from: local)
	}

	nonisolated static func timeZone(offset s: String) -> TimeZone? {
		let p = s.split(separator: ":")
		guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
		return TimeZone(secondsFromGMT: h * 3600 + (h < 0 || s.hasPrefix("-") ? -m : m) * 60)
	}

	/// Background uploads need a file per request, so the original is cut into `part-N` files. Off the
	/// main thread (`@concurrent`): a 2 GB video is about a second of reading and writing.
	@concurrent nonisolated private static func split(_ original: URL, partSize: Int64, partCount: Int, into dir: URL) async throws {
		if partCount == 1 {
			try FileManager.default.copyItem(at: original, to: dir.appending(path: "part-1"))
			return
		}
		let input = try FileHandle(forReadingFrom: original)
		defer { try? input.close() }
		for n in 1...partCount {
			// One part at a time: 16 MB of memory at most, fine on an iPhone 8.
			try autoreleasepool {
				let data = try input.read(upToCount: Int(partSize)) ?? Data()
				try data.write(to: dir.appending(path: "part-\(n)"))
			}
			await Task.yield()
		}
	}

	// MARK: - Sending

	/// Queues every part that isn't sent or already in flight (fetching fresh links when needed).
	fileprivate func resumeParts(_ id: UUID) async {
		guard let job = jobs.first(where: { $0.id == id }), let mediaID = job.mediaID else { return }
		let running = await runningParts(id)
		let missing = (1...max(job.partCount, 1)).filter { job.etags[$0] == nil && !running.contains($0) }
		if missing.isEmpty {
			if job.etags.count == job.partCount { finish(id) }
			return
		}
		let need = missing.filter { job.urls[$0] == nil }
		do {
			for start in stride(from: 0, to: need.count, by: 100) {
				let urls = try await API.partURLs(mediaID, parts: Array(need[start..<min(start + 100, need.count)]))
				update(id) { j in for (n, u) in urls { j.urls[n] = u } }
			}
		} catch {
			if (error as? APIError)?.status == 409 { return finish(id) } // the server already has it
			return fail(id, (error as? APIError)?.message ?? "Conexão instável. Toque em “Tentar de novo”.")
		}
		for n in missing { queuePart(id, n) }
	}

	private func queuePart(_ id: UUID, _ n: Int, delay: TimeInterval = 0) {
		guard let job = jobs.first(where: { $0.id == id }), let raw = job.urls[n], let url = URL(string: raw) else { return }
		var req = URLRequest(url: url)
		req.httpMethod = "PUT"
		// "Só no Wi-Fi": iOS holds the part, even with the app closed, until the phone is on Wi-Fi.
		req.allowsCellularAccess = !job.wifiOnly
		req.allowsExpensiveNetworkAccess = !job.wifiOnly
		let task = session.uploadTask(with: req, fromFile: partFile(job, n))
		task.taskDescription = "\(id.uuidString)|\(n)"
		if delay > 0 { task.earliestBeginDate = Date().addingTimeInterval(delay) }
		task.countOfBytesClientExpectsToSend = partBytes(job, n)
		task.resume()
	}

	/// "Complete" also goes through the background session (a small JSON file), so a file can be finished
	/// while the app sleeps.
	private func finish(_ id: UUID, delay: TimeInterval = 0) {
		guard let job = jobs.first(where: { $0.id == id }), let mediaID = job.mediaID else { return }
		update(id) { $0.state = .finishing }
		let file = folder(job).appending(path: "complete.json")
		do {
			try API.completeBody(etags: job.etags.sorted { $0.key < $1.key }.map(\.value)).write(to: file)
		} catch {
			return fail(id, "Sem espaço no iPhone.")
		}
		let task = session.uploadTask(with: API.completeRequest(mediaID), fromFile: file)
		task.taskDescription = "\(id.uuidString)|complete"
		if delay > 0 { task.earliestBeginDate = Date().addingTimeInterval(delay) }
		task.resume()
	}

	private func runningParts(_ id: UUID) async -> Set<Int> {
		let tasks = await session.allTasks
		return Set(tasks.compactMap { t -> Int? in
			guard t.state == .running || t.state == .suspended, let d = t.taskDescription else { return nil }
			let p = d.split(separator: "|")
			return p.count == 2 && p[0] == id.uuidString ? Int(p[1]) : nil
		})
	}

	private func partBytes(_ job: UploadJob, _ n: Int) -> Int64 {
		guard job.partCount > 0 else { return 0 }
		return n < job.partCount ? job.partSize : job.size - job.partSize * Int64(job.partCount - 1)
	}

	/// After a relaunch: anything that was midway gets picked up again.
	private func reconcile() async {
		let live = Set(await session.allTasks.compactMap(\.taskDescription))
		for job in jobs {
			switch job.state {
			case .preparing: update(job.id) { $0.state = .waiting; $0.mediaID = nil; $0.urls = [:]; $0.etags = [:] }
			case .uploading: await resumeParts(job.id)
			case .finishing where !live.contains("\(job.id.uuidString)|complete"): finish(job.id)
			default: break
			}
		}
		pump()
	}

	// MARK: - Callbacks from the background session

	/// Bytes sent per part, a batch at most 4 times a second (the delegate holds the rest back).
	fileprivate func progress(_ sent: [String: Int64]) {
		for (desc, bytes) in sent {
			// A batch can arrive after its part finished: a finished part counts once, from its etag.
			guard let (id, n) = parse(desc), let n, let job = jobs.first(where: { $0.id == id }), job.state == .uploading, job.etags[n] == nil else { continue }
			inflight[id, default: [:]][n] = bytes
		}
		progressTick += 1
	}

	fileprivate func completed(_ desc: String?, status: Int, etag: String?, failed: Bool) {
		guard let (id, part) = parse(desc), let job = jobs.first(where: { $0.id == id }) else { return }
		inflight[id]?[part ?? 0] = nil
		guard let n = part else { return completedFinish(job, status: status, failed: failed) }

		if !failed, (200..<300).contains(status), let etag {
			try? FileManager.default.removeItem(at: partFile(job, n))
			update(id) { $0.etags[n] = etag; $0.attempts[n] = nil }
			if let j = jobs.first(where: { $0.id == id }), j.etags.count == j.partCount, j.state == .uploading { finish(id) }
			return
		}
		// A failed part: try again with backoff. A 403 usually means the link expired.
		let attempt = (job.attempts[n] ?? 0) + 1
		if attempt >= Self.maxAttempts { return fail(id, "Conexão instável. Toque em “Tentar de novo”.") }
		update(id) { j in
			j.attempts[n] = attempt
			if status == 403 || status == 400 { j.urls[n] = nil }
		}
		let delay = min(60, pow(2, Double(attempt)))
		if status == 403 || status == 400 {
			Task {
				try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
				await resumeParts(id)
			}
		} else {
			queuePart(id, n, delay: delay)
		}
	}

	private func completedFinish(_ job: UploadJob, status: Int, failed: Bool) {
		// 409: the server already finished it (an earlier "complete" got through).
		if !failed, (200..<300).contains(status) || status == 409 {
			for f in (try? FileManager.default.contentsOfDirectory(at: folder(job), includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent != "preview.jpg" {
				try? FileManager.default.removeItem(at: f)
			}
			update(job.id) { $0.state = .done; $0.urls = [:]; $0.attempts = [:]; $0.error = nil; $0.doneAt = Date() }
			inflight[job.id] = nil
			arrivals += 1
			pump()
			return
		}
		if status == 401 { return fail(job.id, "Sua sessão expirou. Entre de novo e toque em “Tentar de novo”.") }
		if status == 400 {
			// The parts didn't add up (the file changed, or a part was lost): start over from the original.
			update(job.id) { $0.mediaID = nil; $0.etags = [:]; $0.urls = [:]; $0.partCount = 0; $0.state = .waiting }
			return pump()
		}
		let attempt = (job.attempts[0] ?? 0) + 1
		if attempt >= Self.maxAttempts || (400..<500).contains(status) {
			return fail(job.id, "O servidor não aceitou o arquivo (\(status)).")
		}
		update(job.id) { $0.attempts[0] = attempt }
		finish(job.id, delay: min(60, pow(2, Double(attempt))))
	}

	fileprivate func eventsFinished() {
		backgroundCompletion?()
		backgroundCompletion = nil
	}

	private func parse(_ desc: String?) -> (UUID, Int?)? {
		guard let p = desc?.split(separator: "|"), p.count == 2, let id = UUID(uuidString: String(p[0])) else { return nil }
		return (id, p[1] == "complete" ? nil : Int(p[1]))
	}

	/// Saves the queue once per turn of the main loop (a file's updates come in bursts), writing off the
	/// main thread. Finished jobs are forgotten as they arrive, so the file stays small.
	private func save() {
		guard !saveQueued else { return }
		saveQueued = true
		Task { [self] in
			saveQueued = false
			guard let data = try? JSONEncoder().encode(jobs) else { return }
			let file = Self.stateFile, log = log
			Self.writer.async {
				do { try data.write(to: file, options: .atomic) }
				catch { log.error("could not save uploads: \(error.localizedDescription, privacy: .public)") }
			}
		}
	}
	private var saveQueued = false
	private static let writer = DispatchQueue(label: "com.nelsul.albums.uploads.save", qos: .utility)
}

/// Receives the background session's events (on its own queue) and hands them to the uploader.
private final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
	/// Progress waits here and goes to the main thread at most 4 times a second, in one batch (iOS reports
	/// every few KB: a hop per report would wake the main thread hundreds of times a second).
	private let lock = NSLock()
	nonisolated(unsafe) private var pending: [String: Int64] = [:]
	nonisolated(unsafe) private var lastHop = Date.distantPast

	nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData _: Int64, totalBytesSent: Int64, totalBytesExpectedToSend _: Int64) {
		guard let desc = task.taskDescription else { return }
		lock.lock()
		pending[desc] = totalBytesSent
		let now = Date()
		var batch: [String: Int64]?
		if now.timeIntervalSince(lastHop) > 0.25 { batch = pending; pending = [:]; lastHop = now }
		lock.unlock()
		if let batch { Task { @MainActor in Uploader.shared.progress(batch) } }
	}

	nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		let desc = task.taskDescription
		let http = task.response as? HTTPURLResponse
		let status = http?.statusCode ?? 0
		let etag = http?.value(forHTTPHeaderField: "ETag")
		if (error as? URLError)?.code == .cancelled { return }
		Task { @MainActor in Uploader.shared.completed(desc, status: status, etag: etag, failed: error != nil) }
	}

	nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
		Task { @MainActor in
			// Let the completion callbacks above run first.
			try? await Task.sleep(nanoseconds: 300_000_000)
			Uploader.shared.eventsFinished()
		}
	}
}

/// Wakes the uploader when iOS relaunches the app for finished background transfers.
final class AppDelegate: NSObject, UIApplicationDelegate {
	func application(_ application: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
		Uploader.shared.start()
		return true
	}

	func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
		guard identifier == Uploader.sessionID else { return completionHandler() }
		Uploader.shared.backgroundCompletion = completionHandler
		Uploader.shared.start()
	}

	/// Which way the screen may turn on an iPhone: upright, except while a screen allows sideways (the
	/// full app's photos). An iPad turns freely.
	static var orientations: UIInterfaceOrientationMask = .portrait

	func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
		UIDevice.current.userInterfaceIdiom == .pad ? .all : AppDelegate.orientations
	}

	/// Push notifications: the app that wants them sets this (the full app); Lite doesn't yet.
	static var onDeviceToken: ((Data) -> Void)?

	func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
		AppDelegate.onDeviceToken?(deviceToken)
	}

	func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}
