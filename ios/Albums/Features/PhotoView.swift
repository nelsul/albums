import AlbumsKit
import AVKit
import Combine
import MapKit
import Nuke
import SwiftUI

/// Full screen, like Instagram Reels: one photo or video per screen, swiped up and down. Videos play
/// by themselves and loop, with sound even on silent (and a mute button that's remembered), and
/// controls to pause and seek; a double tap likes, with a moment to undo. Likes, comments, the map,
/// saving and the menu sit on the right, who sent it and the caption at the bottom left. It turns
/// sideways with the phone (the rest of the app stays upright).
///
/// Fast to swipe: pages are built only near the screen, only the video on screen has a player (and
/// only its controls follow its clock), photos are decoded at the screen's size, and the next and
/// previous ones are fetched ahead (the next video too).
struct PhotoView: View {
	let albumID: String
	let items: [Media]
	@State private var current: String?
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@Environment(\.displayScale) private var scale
	@Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
	@Environment(\.dynamicTypeSize) private var typeSize
	@Environment(\.accessibilitySwitchControlEnabled) private var switchControl
	@State private var chrome = true
	@State private var commenting: Media?
	@State private var liking: Media?
	@State private var captioning: Media?
	@State private var caption = ""
	@State private var captionOpen = false
	@State private var deleting: Media?
	@State private var error: String?
	@State private var heart = false
	/// "Curtido · Desfazer" after a double tap.
	@State private var undoLike: Media?
	@State private var mapping: Media?
	@State private var saving: [Media]?
	@State private var person: Person?
	/// The player, the prefetcher and the id indexes, made once for the screen (`@StateObject` builds its
	/// value once; a `@State` default would make a new player every time the album behind redrew).
	@StateObject private var kit = PhotoKit()
	@ObservedObject private var tuning = Tuning.shared
	private var video: VideoModel { kit.video }
	private var prefetcher: ImagePrefetcher { kit.prefetcher }

	init(albumID: String, items: [Media], start: String) {
		self.albumID = albumID
		self.items = items
		_current = State(initialValue: start)
	}

	/// The item with its latest likes and comments from the feed.
	private func live(_ id: String?) -> Media? {
		guard let id else { return nil }
		return kit.feedIndex.find(id, in: repo.feeds[albumID] ?? []) ?? kit.itemsIndex.find(id, in: items)
	}
	/// Photos are decoded at the screen's size in pixels: sharp, and no bigger than shows (less, on a
	/// phone kept light: Perfil › Desempenho).
	private var pixels: CGFloat { tuning.photoPixels(screen: (max(size.width, size.height) * scale).rounded()) }
	@State private var size = CGSize(width: 402, height: 874)
	/// Small screens (the 4.7" iPhone, or sideways): a thinner video bar, and the controls step aside
	/// while a video plays.
	private var compact: Bool { size.height < 700 }

	var body: some View {
		let media = live(current)
		// UIKit's pages on every iOS (`Pager`): a page that zooms is a scroll view inside them.
		Pager(items: items, current: $current) { m, active in page(m, active: active) }
		.onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
		.background(Color.black)
		.ignoresSafeArea()
		.overlay { if heart { Image(systemName: "heart.fill").font(.system(size: 100)).foregroundStyle(.white).shadow(radius: 10).transition(.scale.combined(with: .opacity)).accessibilityHidden(true) } }
		.overlay(alignment: .top) { if chrome { top(media).transition(.opacity) } }
		.overlay(alignment: .bottom) { if chrome, let media { bottom(media).transition(.opacity) } }
		.overlay(alignment: .top) {
			VStack(spacing: 8) {
				if let m = undoLike { undoPill(m).transition(.move(edge: .top).combined(with: .opacity)) }
				SavingNote()
			}
			.padding(.top, 70)
		}
		.toolbar(.hidden, for: .navigationBar)
		.toolbar(.hidden, for: .tabBar)
		.statusBarHidden(!chrome)
		.task(id: current) {
			captionOpen = false
			prefetchAround()
			// One player for the screen: the video on screen plays, anything else stops it. With videos
			// that don't start by themselves (Perfil › Desempenho), nothing is fetched before the tap.
			if tuning.autoplay, let m = live(current), m.isVideo, let url = URL(string: m.playURL), !m.playURL.isEmpty { video.load(url) } else { video.stop() }
		}
		// On a small screen the controls step aside after a few seconds of video; a tap brings them back.
		.task(id: "\(chrome)\(video.url?.absoluteString ?? "")\(compact)") {
			// Never with VoiceOver or Switch Control (the buttons would vanish mid-way), nor under a sheet.
			guard compact, chrome, video.url != nil, !voiceOver, !switchControl,
				commenting == nil, liking == nil, mapping == nil, person == nil, captioning == nil, deleting == nil, saving == nil else { return }
			try? await Task.sleep(for: .seconds(3))
			if !Task.isCancelled, video.playing, !video.scrubbing { withAnimation(.easeInOut(duration: 0.25)) { chrome = false } }
		}
		.onAppear { Orientation.allowSideways(true) }
		.onDisappear { video.stop(); Orientation.allowSideways(false) }
		.sheet(item: $mapping) { m in ItemMap(media: m).presentationDetents([.medium, .large]) }
		.saveChoice($saving)
		.personSheet($person)
		.sheet(item: $commenting) { m in CommentsSheet(albumID: albumID, media: m).presentationDetents([.medium, .large]) }
		.sheet(item: $liking) { m in LikesSheet(media: m).presentationDetents([.medium]) }
		.alert("Legenda", isPresented: Binding(get: { captioning != nil }, set: { if !$0 { captioning = nil } })) {
			TextField("Escreva uma legenda", text: $caption)
			Button("Salvar") { saveCaption() }
			Button("Cancelar", role: .cancel) {}
		}
		.confirmationDialog("Apagar para todo mundo?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
			Button("Apagar", role: .destructive) { deleteCurrent() }
		} message: { Text("Some do álbum para todos, com curtidas e comentários.") }
		.alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} }
	}

	/// The pictures of the two items before and after, in the versions the pages will ask for, and the
	/// next video's first seconds.
	private func prefetchAround() {
		guard let i = kit.itemsIndex.position(of: current, in: items) else { return }
		let ahead = tuning.photosAhead
		let near = items[max(i - ahead, 0)...min(i + ahead, items.count - 1)]
		var reqs: [ImageRequest] = []
		for m in near {
			for (url, px) in [(m.quickURL, CGFloat(480)), (m.fullURL, pixels)] {
				guard let u = URL(string: url), !url.isEmpty else { continue }
				var r = ImageRequest(url: u)
				r.thumbnail = ImageRequest.ThumbnailOptions(size: CGSize(width: px, height: px), unit: .pixels, contentMode: .aspectFill)
				r.imageID = mediaKey(url)
				reqs.append(r)
			}
		}
		prefetcher.startPrefetching(with: reqs)
		let after = items[min(i + 1, items.count - 1)...min(i + 2, items.count - 1)]
		if tuning.autoplay, let next = after.first(where: { $0.isVideo && !$0.playURL.isEmpty }), let u = URL(string: next.playURL) { video.prewarm(u) }
	}

	private var isOwner: Bool { repo.album(albumID)?.isOwner == true }
	private func isMine(_ m: Media) -> Bool { m.uploader.id == repo.me?.id }

	private func menu(_ m: Media) -> some View {
		Menu {
			if isMine(m) { Button { caption = m.caption; captioning = m } label: { Label("Editar legenda", systemImage: "text.bubble") } }
			if isOwner, !m.isVideo { Button { setCover(m) } label: { Label("Usar como capa", systemImage: "photo.on.rectangle") } }
			Button { liking = m } label: { Label("Quem curtiu", systemImage: "heart.text.square") }
			if isMine(m) || isOwner { Button(role: .destructive) { deleting = m } label: { Label("Apagar", systemImage: "trash") } }
		} label: {
			Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).foregroundStyle(Ink.text).frame(width: 44, height: 44)
		}
		.glass(interactive: true, in: Circle())
		.accessibilityLabel("Mais opções")
	}

	private func saveCaption() {
		guard let m = captioning else { return }
		let text = caption
		Task {
			do { let new = try await API.setCaption(m.id, text); repo.patch(albumID, m.id) { $0.caption = new.caption } } catch { self.error = repo.handle(error) }
		}
	}

	private func setCover(_ m: Media) {
		Task {
			do { repo.put(try await API.setCover(albumID, mediaID: m.id)) } catch { self.error = repo.handle(error) }
		}
	}

	private func deleteCurrent() {
		guard let m = deleting else { return }
		Task {
			do {
				try await API.deleteMedia(m.id)
				repo.forget(m.id, in: albumID)
				KeptPhotos.shared.remove(m.id, in: albumID)
				dismiss()
			} catch { self.error = repo.handle(error) }
		}
	}

	/// A page: the photo or the video, zoomed with a pinch and moved with a finger once zoomed
	/// (`Zoomable`). Zooming hides the buttons, as tapping does.
	private func page(_ m: Media, active: Bool) -> some View {
		Zoomable(active: active, aspect: m.aspect, onZoom: { zoomed in
			if zoomed, chrome { withAnimation(.easeInOut(duration: 0.2)) { chrome = false } }
		}) { zoomed in
			picture(m, active: active, zoomed: zoomed)
		}
	}

	@ViewBuilder private func picture(_ m: Media, active: Bool, zoomed: Bool) -> some View {
		// Zoomed, the whole display version (1600 px), whatever the photo quality chosen.
		let pixels = zoomed ? max(pixels, 1600) : pixels
		ZStack {
			Color.black
			if m.isVideo, active, let url = URL(string: m.playURL), !m.playURL.isEmpty {
				// Only the video on screen has a player; the poster stays under it until it plays.
				ProgressiveImage(media: m, full: true, contentMode: .fit, fullPixels: pixels)
				if video.url == url {
					PlayerLayer(player: video.player)
				} else if !tuning.autoplay {
					Button { video.load(url) } label: {
						Image(systemName: "play.fill").font(.system(size: 30, weight: .bold)).foregroundStyle(Ink.text)
							.frame(width: 76, height: 76).glass(interactive: true, in: Circle())
					}
					.buttonStyle(.plain)
					.accessibilityLabel("Tocar o vídeo")
				}
			} else {
				ProgressiveImage(media: m, full: true, contentMode: .fit, fullPixels: pixels)
					// HDR photos keep their brightness on iOS 26 once the server sends them (albums-full.md §3).
					.highDynamicRange()
					.overlay {
						// The app plays only the optimized MP4, never the original.
						if m.isVideo && m.playURL.isEmpty {
							Label(m.processing == "failed" ? "Não deu para preparar este vídeo" : "Preparando o vídeo…", systemImage: "hourglass")
								.font(Type.label).foregroundStyle(.white)
								.padding(.horizontal, 16).frame(height: 44)
								.glass(in: Capsule())
						}
					}
			}
		}
		.contentShape(Rectangle())
		.onTapGesture(count: 2) { likeOnly(m) }
		.onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() } }
	}

	/// Close, when and which day (and where in the album), the menu. Over a dark fade, so the white
	/// text reads over a bright sky.
	private func top(_ media: Media?) -> some View {
		HStack(spacing: 10) {
			Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).frame(width: 44, height: 44) }
				.glass(interactive: true, in: Circle())
				.accessibilityLabel("Fechar")
			Spacer(minLength: 0)
			if let media {
				VStack(spacing: 1) {
					Text(Labels.moment(media.moment)).font(Type.text(15, .bold)).lineLimit(1).minimumScaleFactor(0.7)
					let where_ = [dayNumber(media).map { "Dia \($0)" }, position(media)].compactMap { $0 }.joined(separator: " · ")
					if !where_.isEmpty { Text(where_).font(Type.text(13, .medium)).foregroundStyle(Ink.text.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit() }
				}
				.foregroundStyle(Ink.text)
				.shadow(color: .black.opacity(0.45), radius: 4)
				.accessibilityElement(children: .combine)
			}
			Spacer(minLength: 0)
			if let media { menu(media) } else { Color.clear.frame(width: 44, height: 44) }
		}
		.padding(.horizontal, 16).padding(.top, 4)
		.background(alignment: .top) {
			LinearGradient(colors: [.black.opacity(0.5), .black.opacity(0.25), .clear], startPoint: .top, endPoint: .bottom)
				.frame(height: 150).ignoresSafeArea(edges: .top).allowsHitTesting(false)
		}
	}

	/// "12 de 1.281": where this one is among what's being swiped.
	private func position(_ m: Media) -> String? {
		guard items.count > 1, let i = kit.itemsIndex.position(of: m.id, in: items) else { return nil }
		return "\((i + 1).formatted()) de \(items.count.formatted())"
	}

	/// Who sent it and the caption at the bottom left; likes, comments, saving on the right, like Reels.
	private func bottom(_ m: Media) -> some View {
		VStack(spacing: 14) {
		HStack(alignment: .bottom, spacing: 12) {
			HStack(alignment: .top, spacing: 6) {
				Button { person = m.uploader } label: { Avatar(person: m.uploader, size: 36).frame(width: 44, height: 44).contentShape(Rectangle()) }
					.buttonStyle(.plain).accessibilityLabel("Ver \(m.uploader.name.isEmpty ? "quem enviou" : m.uploader.name)")
				VStack(alignment: .leading, spacing: 2) {
					Text(m.uploader.name.isEmpty ? "Alguém" : m.uploader.name).font(Type.text(15, .bold))
					if !m.caption.isEmpty {
						// A long caption opens with a tap (and closes with another).
						Text(m.caption).font(Type.text(14)).foregroundStyle(Ink.text.opacity(0.9))
							.lineLimit(captionOpen ? 12 : 3)
							.onTapGesture { withAnimation(.snappy) { captionOpen.toggle() } }
							.accessibilityAddTraits(.isButton)
							.accessibilityHint(captionOpen ? "Mostra menos" : "Mostra a legenda inteira")
						// A long caption says it opens.
						// (Big text fits fewer letters in the three lines.)
						if !captionOpen && (m.caption.count > (typeSize.isAccessibilitySize ? 40 : typeSize > .large ? 80 : 110) || m.caption.filter(\.isNewline).count >= 3) {
							Text("mais").font(Type.text(13, .bold)).foregroundStyle(Ink.text.opacity(0.75))
								.onTapGesture { withAnimation(.snappy) { captionOpen = true } }
								.accessibilityHidden(true)
						}
					}
				}
				.padding(.top, 4)
			}
			.foregroundStyle(Ink.text)
			.shadow(color: .black.opacity(0.5), radius: 6)
			Spacer(minLength: 0)
			VStack(spacing: compact ? 12 : 18) {
				action(m.liked ? "heart.fill" : "heart", tint: m.liked ? Color(hex: 0xFF8A9A) : Ink.text,
					label: m.liked ? "Descurtir" : "Curtir") { toggleLike(m) }
					// The number opens who liked it.
					.overlay(alignment: .bottom) { count("\(m.likeCount)", label: m.likeCount == 1 ? "1 curtida, ver quem curtiu" : "\(m.likeCount) curtidas, ver quem curtiu") { liking = m }.offset(y: 22) }
					.padding(.bottom, 20)
				action("bubble.right", label: "Comentários, \(m.commentCount)") { commenting = m }
					.overlay(alignment: .bottom) { count("\(m.commentCount)", label: nil) { commenting = m }.offset(y: 22) }
					.padding(.bottom, 20)
				if m.isVideo && video.url != nil {
					action(video.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", label: video.muted ? "Ligar o som" : "Tirar o som") { video.toggleMute() }
				}
				if tuning.maps, m.lat != nil, m.lng != nil { action("mappin.and.ellipse", label: "Ver no mapa") { mapping = m } }
				if m.canSave { action("arrow.down.to.line", label: "Salvar original na galeria") { saving = [m] } }
			}
		}
		if m.isVideo && video.url != nil { VideoControls(video: video, clock: video.clock, compact: compact) }
		}
		.padding(.horizontal, 16).padding(.bottom, compact ? 12 : 24)
		.background(alignment: .bottom) {
			LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom).frame(height: 260).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
		}
	}

	private func action(_ symbol: String, tint: Color = Ink.text, label: String, _ run: @escaping () -> Void) -> some View {
		Button(action: run) {
			Image(systemName: symbol).font(.system(size: compact ? 22 : 26, weight: .semibold)).foregroundStyle(tint)
				.frame(width: compact ? 44 : 48, height: compact ? 44 : 48).glass(interactive: true, in: Circle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel(label)
	}

	private func count(_ text: String, label: String?, _ run: @escaping () -> Void) -> some View {
		Button(action: run) {
			Text(text).font(Type.text(13, .bold, maxScale: 1.3)).monospacedDigit().foregroundStyle(Ink.text).frame(minWidth: 44, minHeight: 22)
		}
		.buttonStyle(.plain)
		// 44 pt to touch, reaching down into the room under the number (not up into the button above).
		.contentShape(Rectangle().size(width: 52, height: 44).offset(x: -4, y: 0))
		.accessibilityHidden(label == nil)
		.accessibilityLabel(label ?? "")
	}

	private func undoPill(_ m: Media) -> some View {
		HStack(spacing: 12) {
			Label("Curtido", systemImage: "heart.fill").font(Type.text(15, .semibold, maxScale: 1.3)).foregroundStyle(Ink.text).lineLimit(1).fixedSize()
			Button("Desfazer") {
				if let fresh = live(m.id), fresh.liked { toggleLike(fresh) }
				withAnimation { undoLike = nil }
			}
			.font(Type.text(15, .bold, maxScale: 1.3)).foregroundStyle(Ink.butter).lineLimit(1).fixedSize().frame(minHeight: 44)
		}
		.padding(.horizontal, 18)
		.glass(in: Capsule())
	}

	private func likeOnly(_ m: Media) {
		withAnimation(.spring(duration: 0.3)) { heart = true }
		Task { try? await Task.sleep(for: .milliseconds(650)); withAnimation(.easeOut(duration: 0.2)) { heart = false } }
		guard let fresh = live(m.id), !fresh.liked else { return }
		toggleLike(fresh)
		// A double tap can be an accident: a moment to take it back.
		withAnimation(.snappy) { undoLike = fresh }
		Task {
			try? await Task.sleep(for: .seconds(2.5))
			if undoLike?.id == fresh.id { withAnimation { undoLike = nil } }
		}
	}

	private func dayNumber(_ m: Media) -> Int? {
		guard let a = repo.album(albumID), a.albumKind == .trip else { return nil }
		return Trips.dayNumber(Day(a.startsOn), Day(a.endsOn ?? a.startsOn), moment: m.moment)
	}

	private func toggleLike(_ m: Media) {
		let was = m.liked
		repo.patch(albumID, m.id) { $0.liked = !was; $0.likeCount += was ? -1 : 1 }
		Task {
			do {
				let s = was ? try await API.unlike(m.id) : try await API.like(m.id)
				repo.patch(albumID, m.id) { $0.liked = s.liked; $0.likeCount = s.likeCount }
			} catch {
				repo.patch(albumID, m.id) { $0.liked = was; $0.likeCount += was ? 1 : -1 }
			}
		}
	}
}

/// The saver's note over the photo: "Salvando na galeria…", then what happened. The album's own note
/// is under this screen, so saving from here showed nothing. Only this view follows the saving.
private struct SavingNote: View {
	@ObservedObject private var saver = Saver.shared

	var body: some View {
		ZStack {
			if let status = saver.status {
				SaveNote(text: status).transition(.opacity)
					.accessibilityAddTraits(.updatesFrequently)
			}
		}
		.animation(.easeInOut(duration: 0.2), value: saver.status)
	}
}

/// What a full-screen photo view keeps for its whole life. It passes on the video's changes (which
/// one is loaded, playing, muted): rare ones. The video's clock is followed only by its controls.
final class PhotoKit: ObservableObject {
	let video = VideoModel()
	private var watching: AnyCancellable?

	init() {
		watching = video.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
	}

	/// Remade with the view, a prefetcher cancelled what it was fetching.
	let prefetcher = ImagePrefetcher(destination: .memoryCache)
	/// Positions in the album's feed and in the list being swiped (two lists, two indexes).
	let feedIndex = ItemIndex()
	let itemsIndex = ItemIndex()
}

/// Positions by id in a list of items, built once per list (checked against the item before use, so a
/// changed list is noticed and indexed again).
final class ItemIndex {
	private var key: (count: Int, first: String, last: String) = (-1, "", "")
	private var positions: [String: Int] = [:]

	func position(of id: String?, in list: [Media]) -> Int? {
		guard let id else { return nil }
		if let i = positions[id], i < list.count, list[i].id == id, key == (list.count, list.first?.id ?? "", list.last?.id ?? "") { return i }
		key = (list.count, list.first?.id ?? "", list.last?.id ?? "")
		positions = Dictionary(list.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
		return positions[id]
	}

	func find(_ id: String, in list: [Media]) -> Media? { position(of: id, in: list).map { list[$0] } }
}

/// Where the video on screen is, 10 times a second. Apart from `VideoModel`, so only the controls are
/// drawn again with it, never the page.
final class VideoClock: ObservableObject {
	@Published var time: Double = 0
	@Published fileprivate(set) var duration: Double = 0
}

/// The one player of the screen: loops like Reels, with sound even when the phone is on silent (the
/// playback audio category) unless muted here. It publishes which video is loaded, playing and muted;
/// the time is in `clock`.
@MainActor
final class VideoModel: ObservableObject {
	let player = AVPlayer()
	let clock = VideoClock()
	@Published private(set) var url: URL?
	@Published private(set) var playing = false
	private var time: Double { get { clock.time } set { clock.time = newValue } }
	private var duration: Double { get { clock.duration } set { clock.duration = newValue } }
	/// Remembered between videos and launches.
	@Published private(set) var muted = UserDefaults.standard.bool(forKey: "videoMuted")
	/// While the slider is held, its position wins over the player's.
	var scrubbing = false
	private var observer: Any?
	private var looping: NSObjectProtocol?
	/// The next video, opened ahead so it starts at once.
	private var warm: [URL: AVURLAsset] = [:]
	private static var audioReady = false

	init() {
		player.isMuted = muted
		player.actionAtItemEnd = .none
		observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] t in
			MainActor.assumeIsolated {
				guard let self else { return }
				if !self.scrubbing, self.time != t.seconds { self.time = t.seconds }
				if let d = self.player.currentItem?.duration.seconds, d.isFinite, d != self.duration { self.duration = d }
				let p = self.player.rate != 0
				if p != self.playing { self.playing = p }
			}
		}
	}

	func prewarm(_ url: URL) {
		guard url != self.url, warm[url] == nil else { return }
		let asset = AVURLAsset(url: url)
		warm = [url: asset]
		Task { _ = try? await asset.load(.isPlayable) }
	}

	func load(_ url: URL) {
		guard url != self.url else { return }
		Self.prepareAudio()
		let asset = warm[url] ?? AVURLAsset(url: url)
		warm[url] = nil
		let item = AVPlayerItem(asset: asset)
		player.replaceCurrentItem(with: item)
		// Loops by going back to the start (an AVPlayerLooper copies the item and can fetch it again).
		if let looping { NotificationCenter.default.removeObserver(looping) }
		looping = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
			MainActor.assumeIsolated {
				self?.player.seek(to: .zero)
				self?.player.play()
			}
		}
		self.url = url
		time = 0
		duration = 0
		player.play()
		playing = true
	}

	func stop() {
		player.pause()
		player.replaceCurrentItem(with: nil)
		if let looping { NotificationCenter.default.removeObserver(looping) }
		looping = nil
		url = nil
		playing = false
	}

	func toggle() {
		if player.rate == 0 { player.play() } else { player.pause() }
		playing = player.rate != 0
	}

	func toggleMute() {
		muted.toggle()
		player.isMuted = muted
		UserDefaults.standard.set(muted, forKey: "videoMuted")
	}

	func seek(to seconds: Double) {
		let s = min(max(seconds, 0), max(duration - 0.05, 0))
		time = s
		player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
	}

	func skip(_ by: Double) { seek(to: time + by) }

	/// Sound like a video app, not like a game (the silent switch doesn't mute it): set once, and made
	/// active off the main thread (it's a call to the audio server).
	private static func prepareAudio() {
		guard !audioReady else { return }
		audioReady = true
		Task.detached(priority: .userInitiated) {
			try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
			try? AVAudioSession.sharedInstance().setActive(true)
		}
	}
}

/// The video's picture: one AVPlayerLayer, no system controls.
private struct PlayerLayer: UIViewRepresentable {
	let player: AVPlayer

	func makeUIView(context: Context) -> PlayerView {
		let v = PlayerView()
		v.layer.player = player
		v.layer.videoGravity = .resizeAspect
		return v
	}

	func updateUIView(_ v: PlayerView, context: Context) { v.layer.player = player }

	final class PlayerView: UIView {
		override static var layerClass: AnyClass { AVPlayerLayer.self }
		override var layer: AVPlayerLayer { super.layer as! AVPlayerLayer }
	}
}

/// Pause and play, back and forward 10 seconds, and a bar to drag to any moment. Compact (small
/// screens): one row, play and the bar.
private struct VideoControls: View {
	@ObservedObject var video: VideoModel
	@ObservedObject var clock: VideoClock
	var compact = false

	var body: some View {
		Group {
			if compact {
				HStack(spacing: 8) {
					button(video.playing ? "pause.fill" : "play.fill", video.playing ? "Pausar" : "Tocar") { video.toggle() }
					slider
					Text(stamp(clock.time)).monospacedDigit().font(Type.text(12, .semibold, maxScale: 1.3)).foregroundStyle(.white)
				}
				.padding(.horizontal, 8).padding(.vertical, 2)
			} else {
				VStack(spacing: 6) {
					slider
					HStack {
						Text(stamp(clock.time)).monospacedDigit()
						Spacer()
						HStack(spacing: 18) {
							button("gobackward.10", "Voltar 10 segundos") { video.skip(-10) }
							button(video.playing ? "pause.fill" : "play.fill", video.playing ? "Pausar" : "Tocar") { video.toggle() }
							button("goforward.10", "Avançar 10 segundos") { video.skip(10) }
						}
						Spacer()
						Text(stamp(clock.duration)).monospacedDigit()
					}
					.font(Type.text(12, .semibold, maxScale: 1.3)).foregroundStyle(.white)
				}
				.padding(.horizontal, 14).padding(.vertical, 10)
			}
		}
		.glass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
	}

	private var slider: some View {
		Slider(value: $clock.time, in: 0...max(clock.duration, 0.1)) { editing in
			video.scrubbing = editing
			if !editing { video.seek(to: clock.time) }
		}
		.tint(.white)
		.accessibilityLabel("Posição do vídeo")
		.accessibilityValue("\(stamp(clock.time)) de \(stamp(clock.duration))")
	}

	private func button(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
		Button(action: run) {
			Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(label)
	}

	private func stamp(_ s: Double) -> String {
		guard s.isFinite, s >= 0 else { return "0:00" }
		return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
	}
}

/// Where a photo or video was taken, on the map, with links to open it in Maps or Google Maps.
struct ItemMap: View {
	let media: Media
	@Environment(\.dismiss) private var dismiss

	private var spot: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: media.lat ?? 0, longitude: media.lng ?? 0) }

	var body: some View {
		NavigationStack {
			MapCanvas(
				pins: [MapPin(id: media.id, coordinate: spot, size: CGSize(width: 64, height: 64), bottom: true) {
					ProgressiveImage(media: media, full: false)
						.frame(width: 56, height: 56)
						.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
						.overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white, lineWidth: 3))
						.shadow(radius: 4, y: 3)
						.accessibilityLabel("Onde foi tirada")
				}],
				target: MapTarget(region: MKCoordinateRegion(center: spot, latitudinalMeters: 800, longitudinalMeters: 800)),
				pointsOfInterest: MKPointOfInterestFilter(including: [.restaurant, .park, .museum, .beach, .nationalPark, .theater, .cafe])
			)
			.ignoresSafeArea(edges: .bottom)
			.navigationTitle("Onde foi")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
				ToolbarItem(placement: .primaryAction) {
					Menu {
						Link(destination: URL(string: "https://maps.apple.com/?ll=\(spot.latitude),\(spot.longitude)&q=\(Labels.moment(media.moment).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")!) {
							Label("Abrir no Mapas", systemImage: "map")
						}
						Link(destination: URL(string: "https://www.google.com/maps/search/?api=1&query=\(spot.latitude),\(spot.longitude)")!) {
							Label("Abrir no Google Maps", systemImage: "arrow.up.right")
						}
					} label: { Image(systemName: "arrow.up.forward.app") }
					.accessibilityLabel("Abrir em outro app")
				}
			}
		}
	}
}
