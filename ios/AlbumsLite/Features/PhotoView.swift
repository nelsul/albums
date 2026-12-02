import AVKit
import AlbumsKit
import SwiftUI

/// One photo or video at a time, full screen; swipe for the next. Double tap likes.
struct PhotoView: View {
	@EnvironmentObject private var repo: Repo
	@ObservedObject private var saver = Saver.shared
	@Environment(\.dismiss) private var dismiss
	let albumID: String
	let mediaID: String

	@State private var currentID: String?
	@State private var confirmDelete = false
	@State private var saving: [Media]?
	@State private var error: String?
	@State private var commentsFor: String?
	@State private var likesFor: String?
	@State private var playing: URL?
	@State private var pop = false
	@State private var captionOpen = false
	@State private var person: Person?

	var body: some View {
		let items = repo.feeds[albumID] ?? []
		let album = repo.album(albumID)
		let p = AlbumPalette.of(album?.albumKind ?? .trip)
		let id = currentID ?? mediaID
		let current = items.first { $0.id == id } ?? items.first

		ZStack {
			Color.black.ignoresSafeArea()
			if let current {
				TabView(selection: Binding(get: { current.id }, set: { currentID = $0; captionOpen = false })) {
					ForEach(items) { m in
						page(m).tag(m.id)
					}
				}
				.tabViewStyle(.page(indexDisplayMode: .never))
				.ignoresSafeArea()

				Image(systemName: "heart.fill")
					.font(.system(size: 100)).foregroundStyle(AppColors.heart)
					.scaleEffect(pop ? 1 : 0.6).opacity(pop ? 1 : 0)
					.allowsHitTesting(false)

				VStack {
					topBar(index: items.firstIndex(of: current) ?? 0, count: items.count, palette: p)
					Spacer()
					if let status = saver.status { SaveStatus(text: status, busy: saver.active, tint: p.glass) }
					card(current, album: album, palette: p)
				}
			}
		}
		// Opened from a notification, the album may not be loaded yet: load it; go back only if it's empty.
		.task {
			if repo.feeds[albumID] == nil {
				_ = try? await repo.loadAlbum(albumID)
				if (try? await repo.loadFeed(albumID)) == nil { dismiss() }
			} else if items.isEmpty { dismiss() }
		}
		.sheet(item: Binding(get: { commentsFor.map(Sheet.init) }, set: { commentsFor = $0?.id })) { s in
			CommentsSheet(mediaID: s.id, myID: repo.me?.id, canModerate: canModerate(current, album), palette: p) { n in
				repo.patch(albumID, s.id) { $0.commentCount = n }
			}
			.presentationDetents([.medium, .large])
		}
		.sheet(item: Binding(get: { likesFor.map(Sheet.init) }, set: { likesFor = $0?.id })) { s in
			LikesSheet(mediaID: s.id, palette: p).presentationDetents([.medium])
		}
		.personSheet($person) { repo.path.append(.profile) }
		.fullScreenCover(item: Binding(get: { playing.map(Sheet.init) }, set: { playing = $0.flatMap { URL(string: $0.id) } })) { s in
			VideoScreen(url: URL(string: s.id)!)
		}
		.saveChoice($saving)
		.confirmationDialog(current?.isVideo == true ? "Apagar este vídeo?" : "Apagar esta foto?", isPresented: $confirmDelete, titleVisibility: .visible) {
			Button("Apagar", role: .destructive) { if let current { delete(current, remaining: items.count) } }
		} message: {
			Text("Ela some do álbum para todo mundo. Não dá para desfazer.")
		}
	}

	private struct Sheet: Identifiable { let id: String; init(_ id: String) { self.id = id }; init(_ url: URL) { id = url.absoluteString } }

	private func page(_ m: Media) -> some View {
		ZStack {
			// Low-res first, sharp on top: the placeholder, the quick version, then the display version.
			ProgressiveImage(media: m, full: true, contentMode: .fit)
			if m.isVideo, let url = URL(string: m.playURL), !m.playURL.isEmpty {
				Button { playing = url } label: {
					Image(systemName: "play.fill").font(.system(size: 32)).foregroundStyle(.white)
						.frame(width: 84, height: 84).glass(Circle(), tint: AppColors.glass)
				}
				.buttonStyle(.plain)
				.accessibilityLabel("Assistir")
			} else if m.isVideo {
				// Only the optimized MP4 plays, never the original.
				Text(m.processing == "failed" ? "Não deu para preparar este vídeo" : "Preparando o vídeo…")
					.font(Type.label).foregroundStyle(.white)
					.padding(.horizontal, 16).frame(height: 44).glass(Capsule(), tint: AppColors.glass)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.contentShape(Rectangle())
		.onTapGesture(count: 2) { like(m, only: true); heartPop() }
	}

	private func topBar(index: Int, count: Int, palette: AlbumPalette) -> some View {
		HStack {
			GlassIconButton(systemName: "xmark", label: "Fechar", tint: palette.glass) { dismiss() }
			Spacer()
			Text("\(index + 1) de \(count)").font(.app(size: 13, weight: .heavy)).foregroundStyle(.white)
				.padding(.horizontal, 12).frame(height: 32).glass(Capsule(), tint: palette.glass)
			Spacer()
			Color.clear.frame(width: 44, height: 44)
		}
		.padding(.horizontal, 12).padding(.top, 6)
	}

	private func card(_ m: Media, album: Album?, palette p: AlbumPalette) -> some View {
		let day = Trips.dayNumber(Day(album?.startsOn), Day(album?.endsOn ?? album?.startsOn), moment: m.moment)
		return VStack(alignment: .leading, spacing: 0) {
			HStack(spacing: 10) {
				Button { person = m.uploader } label: {
					HStack(spacing: 10) {
						Avatar(name: m.uploader.name, id: m.uploader.id, url: m.uploader.avatarURL, size: 40)
						VStack(alignment: .leading, spacing: 1) {
							Text(m.uploader.name.isEmpty ? "Alguém" : m.uploader.name).font(.app(size: 17, weight: .heavy)).foregroundStyle(p.text)
							Text(Labels.moment(m.moment)).font(Type.small).foregroundStyle(p.soft)
						}
					}
					.contentShape(Rectangle())
				}
				.buttonStyle(.plain)
				.accessibilityLabel("Ver \(m.uploader.name)")
				Spacer()
				if let day { Sticker(text: "Dia \(day)", color: Stickers.peach, rotation: 3) }
			}
			if !m.caption.isEmpty {
				Text(m.caption).font(Type.body).foregroundStyle(p.text).lineLimit(captionOpen ? 12 : 2)
					.padding(.top, 10)
					.onTapGesture { captionOpen = true }
			}
			if let error { Text(error).font(Type.label).foregroundStyle(Color(hex: 0xFF9C9C)).padding(.top, 8) }
			HStack(spacing: 8) {
				HStack(spacing: 0) {
					Button { like(m) } label: {
						Image(systemName: m.liked ? "heart.fill" : "heart").font(.app(size: 20, weight: .semibold))
							.foregroundStyle(m.liked ? AppColors.heart : p.text).frame(width: 44, height: 44)
					}
					.accessibilityLabel(m.liked ? "Descurtir" : "Curtir")
					if m.likeCount > 0 {
						Button { likesFor = m.id } label: {
							Text("\(m.likeCount)").font(.app(size: 13, weight: .heavy)).foregroundStyle(p.text).padding(.trailing, 14).frame(height: 44)
						}
						.accessibilityLabel("Ver quem curtiu")
					}
				}
				.background(p.surface, in: Capsule())
				Button { commentsFor = m.id } label: {
					HStack(spacing: 6) {
						Image(systemName: "bubble.left").font(.app(size: 18, weight: .semibold))
						if m.commentCount > 0 { Text("\(m.commentCount)").font(.app(size: 13, weight: .heavy)) }
					}
					.foregroundStyle(p.text).padding(.horizontal, 13).frame(height: 44)
					.background(p.surface, in: Capsule())
				}
				.accessibilityLabel("Comentários")
				Spacer()
				// Anyone can save the original (full quality, as sent) to their Photos.
				if m.canSave {
					Button { saving = [m] } label: {
						Image(systemName: "arrow.down.to.line").font(.app(size: 17, weight: .semibold)).foregroundStyle(p.text)
							.frame(width: 44, height: 44).background(p.surface, in: Circle())
					}
					.disabled(saver.active)
					.accessibilityLabel("Salvar na galeria")
				}
				// The owner can make this photo the album's cover.
				if album?.isOwner == true {
					let isCover = album?.coverMediaID == m.id
					Button {
						Task {
							do { repo.put(try await API.setCover(albumID, mediaID: m.id)); error = nil } catch { self.error = repo.handle(error) }
						}
					} label: {
						Image(systemName: isCover ? "photo.fill" : "photo").font(.app(size: 17, weight: .semibold)).foregroundStyle(isCover ? p.accentInk : p.text)
							.frame(width: 44, height: 44).background(isCover ? p.accent : p.surface, in: Circle())
					}
					.disabled(isCover)
					.accessibilityLabel(isCover ? "É a capa" : "Usar como capa")
				}
				if canModerate(m, album) {
					Button { confirmDelete = true } label: {
						Image(systemName: "trash").font(.app(size: 17, weight: .semibold)).foregroundStyle(p.text)
							.frame(width: 44, height: 44).background(p.surface, in: Circle())
					}
					.accessibilityLabel("Apagar")
				}
			}
			.buttonStyle(.plain)
			.padding(.top, 10)
		}
		.padding(14)
		.glass(RoundedRectangle(cornerRadius: 26, style: .continuous), tint: p.glass)
		.padding(10)
	}

	private func canModerate(_ m: Media?, _ album: Album?) -> Bool {
		guard let m else { return false }
		return m.uploader.id == repo.me?.id || album?.isOwner == true
	}

	/// Likes show at once and are sent behind; if sending fails, they go back.
	private func like(_ m: Media, only: Bool? = nil) {
		let like = only ?? !m.liked
		guard like != m.liked else { return }
		repo.patch(albumID, m.id) { $0.liked = like; $0.likeCount = max(0, $0.likeCount + (like ? 1 : -1)) }
		Task {
			do {
				let st = like ? try await API.like(m.id) : try await API.unlike(m.id)
				repo.patch(albumID, m.id) { $0.liked = st.liked; $0.likeCount = st.likeCount }
			} catch {
				repo.patch(albumID, m.id) { $0.liked = m.liked; $0.likeCount = m.likeCount }
				self.error = repo.handle(error)
			}
		}
	}

	private func heartPop() {
		withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { pop = true }
		Task {
			try? await Task.sleep(nanoseconds: 650_000_000)
			withAnimation(.easeOut(duration: 0.25)) { pop = false }
		}
	}

	private func delete(_ m: Media, remaining: Int) {
		Task {
			do {
				try await API.deleteMedia(m.id)
				repo.forget(m.id, in: albumID)
				if remaining <= 1 { dismiss() }
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// The system player, from the light 720p version when it's ready.
private struct VideoScreen: View {
	let url: URL
	@Environment(\.dismiss) private var dismiss
	@State private var player: AVPlayer?

	var body: some View {
		ZStack(alignment: .topLeading) {
			Color.black.ignoresSafeArea()
			if let player { VideoPlayer(player: player).ignoresSafeArea() }
			GlassIconButton(systemName: "xmark", label: "Fechar", tint: AppColors.glass) { dismiss() }.padding(12)
		}
		.onAppear {
			let p = AVPlayer(url: url)
			player = p
			p.play()
		}
		.onDisappear { player?.pause() }
	}
}
