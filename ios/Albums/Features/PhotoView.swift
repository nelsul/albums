import AlbumsKit
import AVKit
import MapKit
import Nuke
import SwiftUI

/// Full screen, like Instagram Reels: one photo or video per screen, swiped up and down. Videos play
/// by themselves and loop, with sound even on silent, and controls to pause and seek; a double tap
/// likes. Likes, comments, the map, saving and the menu sit
/// on the right, who sent it and the caption at the bottom left.
///
/// Fast to swipe: pages are built only near the screen, only the video on screen has a player, photos
/// are decoded at the screen's size, and the next and previous ones are fetched ahead.
struct PhotoView: View {
	let albumID: String
	let items: [Media]
	@State private var current: String?
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@Environment(\.displayScale) private var scale
	@State private var chrome = true
	@State private var commenting: Media?
	@State private var liking: Media?
	@State private var captioning: Media?
	@State private var caption = ""
	@State private var deleting: Media?
	@State private var error: String?
	@State private var heart = false
	@StateObject private var video = VideoModel()
	@State private var mapping: Media?
	@State private var person: Person?
	private let prefetcher = ImagePrefetcher(destination: .memoryCache)

	init(albumID: String, items: [Media], start: String) {
		self.albumID = albumID
		self.items = items
		_current = State(initialValue: start)
	}

	private var media: Media? { live(current) }
	/// The item with its latest likes and comments from the feed.
	private func live(_ id: String?) -> Media? {
		guard let id else { return nil }
		return repo.feeds[albumID]?.first { $0.id == id } ?? items.first { $0.id == id }
	}
	/// Photos are decoded at the screen's width in pixels: sharp, and no bigger than shows.
	private var pixels: CGFloat { (width * scale).rounded() }
	@State private var width: CGFloat = 402

	var body: some View {
		ScrollView(.vertical) {
			LazyVStack(spacing: 0) {
				ForEach(items) { m in
					page(m, active: m.id == current)
						.containerRelativeFrame([.horizontal, .vertical])
						.id(m.id)
				}
			}
			.scrollTargetLayout()
		}
		.scrollTargetBehavior(.paging)
		.scrollPosition(id: $current)
		.scrollIndicators(.hidden)
		.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
		.background(Color.black)
		.ignoresSafeArea()
		.overlay { if heart { Image(systemName: "heart.fill").font(.system(size: 100)).foregroundStyle(.white).shadow(radius: 10).transition(.scale.combined(with: .opacity)) } }
		.overlay(alignment: .top) { if chrome { top.transition(.opacity) } }
		.overlay(alignment: .bottom) { if chrome, let media { bottom(media).transition(.opacity) } }
		.toolbar(.hidden, for: .navigationBar)
		.toolbar(.hidden, for: .tabBar)
		.statusBarHidden(!chrome)
		.task(id: current) {
			prefetchAround()
			// One player for the screen: the video on screen plays, anything else stops it.
			if let m = media, m.isVideo, let url = URL(string: m.playURL), !m.playURL.isEmpty { video.load(url) } else { video.stop() }
		}
		.onDisappear { video.stop() }
		.sheet(item: $mapping) { m in ItemMap(media: m).presentationDetents([.medium, .large]) }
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

	/// The pictures of the two items before and after, in the versions the pages will ask for.
	private func prefetchAround() {
		guard let i = items.firstIndex(where: { $0.id == current }) else { return }
		let near = items[max(i - 2, 0)...min(i + 2, items.count - 1)]
		var reqs: [ImageRequest] = []
		for m in near {
			for (url, px) in [(m.quickURL, CGFloat(480)), (m.fullURL, pixels)] {
				guard let u = URL(string: url), !url.isEmpty else { continue }
				var r = ImageRequest(url: u, processors: [.resize(size: CGSize(width: px, height: px), unit: .pixels, contentMode: .aspectFill)])
				r.imageID = mediaKey(url)
				reqs.append(r)
			}
		}
		prefetcher.startPrefetching(with: reqs)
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
		.glassEffect(.regular.interactive(), in: Circle())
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
				dismiss()
			} catch { self.error = repo.handle(error) }
		}
	}

	@ViewBuilder private func page(_ m: Media, active: Bool) -> some View {
		ZStack {
			Color.black
			if m.isVideo, active, let url = URL(string: m.playURL), !m.playURL.isEmpty {
				// Only the video on screen has a player; the poster stays under it until it plays.
				ProgressiveImage(media: m, full: true, contentMode: .fit, fullPixels: pixels)
				if video.url == url { PlayerLayer(player: video.player) }
			} else {
				ProgressiveImage(media: m, full: true, contentMode: .fit, fullPixels: pixels)
					// HDR photos keep their brightness on iOS 26 once the server sends them (albums-full.md §3).
					.allowedDynamicRange(.high)
					.overlay {
						// The app plays only the optimized MP4, never the original.
						if m.isVideo && m.playURL.isEmpty {
							Label(m.processing == "failed" ? "Não deu para preparar este vídeo" : "Preparando o vídeo…", systemImage: "hourglass")
								.font(Type.label).foregroundStyle(.white)
								.padding(.horizontal, 16).frame(height: 44)
								.glassEffect(.regular, in: Capsule())
						}
					}
			}
		}
		.contentShape(Rectangle())
		.onTapGesture(count: 2) { likeOnly(m) }
		.onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() } }
	}

	private var top: some View {
		HStack(spacing: 10) {
			Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).frame(width: 44, height: 44) }
				.glassEffect(.regular.interactive(), in: Circle())
				.accessibilityLabel("Fechar")
			Spacer()
			if let media {
				VStack(spacing: 1) {
					Text(Labels.moment(media.moment)).font(Type.text(15, .bold))
					if let n = dayNumber(media) { Text("Dia \(n)").font(Type.text(13, .medium)).foregroundStyle(Ink.text.opacity(0.75)) }
				}
				.foregroundStyle(Ink.text)
			}
			Spacer()
			if let media { menu(media) } else { Color.clear.frame(width: 44, height: 44) }
		}
		.padding(.horizontal, 16).padding(.top, 4)
	}

	/// Who sent it and the caption at the bottom left; likes, comments, saving on the right, like Reels.
	private func bottom(_ m: Media) -> some View {
		VStack(spacing: 14) {
		HStack(alignment: .bottom, spacing: 12) {
			HStack(alignment: .top, spacing: 10) {
				Button { person = m.uploader } label: { Avatar(person: m.uploader, size: 36) }.buttonStyle(.plain).accessibilityLabel("Ver \(m.uploader.name)")
				VStack(alignment: .leading, spacing: 2) {
					Text(m.uploader.name.isEmpty ? "Alguém" : m.uploader.name).font(Type.text(15, .bold))
					if !m.caption.isEmpty { Text(m.caption).font(Type.text(14)).foregroundStyle(Ink.text.opacity(0.9)).lineLimit(3) }
				}
			}
			.foregroundStyle(Ink.text)
			.shadow(color: .black.opacity(0.5), radius: 6)
			Spacer(minLength: 0)
			VStack(spacing: 18) {
				action(m.liked ? "heart.fill" : "heart", "\(m.likeCount)", tint: m.liked ? Color(hex: 0xFF8A9A) : Ink.text,
					label: m.liked ? "Descurtir, \(m.likeCount) curtidas" : "Curtir, \(m.likeCount) curtidas") { toggleLike(m) }
				action("bubble.right", "\(m.commentCount)", label: "Comentários, \(m.commentCount)") { commenting = m }
				if m.lat != nil, m.lng != nil { action("mappin.and.ellipse", nil, label: "Ver no mapa") { mapping = m } }
				if m.canSave { action("arrow.down.to.line", nil, label: "Salvar original na galeria") { _ = Saver.shared.save([m]) } }
			}
		}
		if m.isVideo && video.url != nil { VideoControls(video: video) }
		}
		.padding(.horizontal, 16).padding(.bottom, 24)
		.background(alignment: .bottom) {
			LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom).frame(height: 220).allowsHitTesting(false)
		}
	}

	private func action(_ symbol: String, _ count: String?, tint: Color = Ink.text, label: String, _ run: @escaping () -> Void) -> some View {
		Button(action: run) {
			VStack(spacing: 4) {
				Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).foregroundStyle(tint)
					.frame(width: 48, height: 48).glassEffect(.regular.interactive(), in: Circle())
				if let count { Text(count).font(Type.text(13, .bold)).monospacedDigit().foregroundStyle(Ink.text) }
			}
		}
		.buttonStyle(.plain)
		.accessibilityLabel(label)
	}

	private func likeOnly(_ m: Media) {
		withAnimation(.spring(duration: 0.3)) { heart = true }
		Task { try? await Task.sleep(for: .milliseconds(650)); withAnimation(.easeOut(duration: 0.2)) { heart = false } }
		if let fresh = live(m.id), !fresh.liked { toggleLike(fresh) }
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

/// The one player of the screen: loops like Reels, with sound even when the phone is on silent (the
/// playback audio category), and publishes where it is for the controls.
@MainActor
final class VideoModel: ObservableObject {
	let player = AVQueuePlayer()
	@Published private(set) var url: URL?
	@Published private(set) var playing = false
	@Published var time: Double = 0
	@Published private(set) var duration: Double = 0
	/// While the slider is held, its position wins over the player's.
	var scrubbing = false
	private var looper: AVPlayerLooper?
	private var observer: Any?

	init() {
		observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] t in
			MainActor.assumeIsolated {
				guard let self else { return }
				if !self.scrubbing { self.time = t.seconds }
				if let d = self.player.currentItem?.duration.seconds, d.isFinite { self.duration = d }
				self.playing = self.player.rate != 0
			}
		}
	}

	func load(_ url: URL) {
		guard url != self.url else { return }
		// Sound like a video app, not like a game: the silent switch doesn't mute it.
		try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
		try? AVAudioSession.sharedInstance().setActive(true)
		player.removeAllItems()
		looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
		self.url = url
		time = 0
		duration = 0
		player.play()
		playing = true
	}

	func stop() {
		player.pause()
		looper = nil
		player.removeAllItems()
		url = nil
		playing = false
	}

	func toggle() {
		if player.rate == 0 { player.play() } else { player.pause() }
		playing = player.rate != 0
	}

	func seek(to seconds: Double) {
		let s = min(max(seconds, 0), max(duration - 0.05, 0))
		time = s
		player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
	}

	func skip(_ by: Double) { seek(to: time + by) }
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

/// Pause and play, back and forward 10 seconds, and a bar to drag to any moment.
private struct VideoControls: View {
	@ObservedObject var video: VideoModel

	var body: some View {
		VStack(spacing: 6) {
			Slider(value: Binding(get: { video.time }, set: { video.time = $0 }), in: 0...max(video.duration, 0.1)) { editing in
				video.scrubbing = editing
				if !editing { video.seek(to: video.time) }
			}
			.tint(.white)
			.accessibilityLabel("Posição do vídeo")
			HStack {
				Text(clock(video.time)).monospacedDigit()
				Spacer()
				HStack(spacing: 18) {
					button("gobackward.10", "Voltar 10 segundos") { video.skip(-10) }
					button(video.playing ? "pause.fill" : "play.fill", video.playing ? "Pausar" : "Tocar") { video.toggle() }
					button("goforward.10", "Avançar 10 segundos") { video.skip(10) }
				}
				Spacer()
				Text(clock(video.duration)).monospacedDigit()
			}
			.font(Type.text(12, .semibold)).foregroundStyle(.white)
		}
		.padding(.horizontal, 14).padding(.vertical, 10)
		.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
	}

	private func button(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
		Button(action: run) {
			Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(label)
	}

	private func clock(_ s: Double) -> String {
		guard s.isFinite, s >= 0 else { return "0:00" }
		return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
	}
}

/// Where a photo or video was taken, on the map, with links to open it in Maps or Google Maps.
private struct ItemMap: View {
	let media: Media
	@Environment(\.dismiss) private var dismiss

	private var spot: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: media.lat ?? 0, longitude: media.lng ?? 0) }

	var body: some View {
		NavigationStack {
			Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 800, longitudinalMeters: 800))) {
				Annotation("", coordinate: spot, anchor: .bottom) {
					ProgressiveImage(media: media, full: false)
						.frame(width: 56, height: 56)
						.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
						.overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white, lineWidth: 3))
						.shadow(radius: 4, y: 3)
				}
			}
			.mapStyle(.standard(pointsOfInterest: .including([.restaurant, .park, .museum, .beach, .nationalPark, .theater, .cafe])))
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
