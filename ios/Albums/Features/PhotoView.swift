import AlbumsKit
import AVKit
import SwiftUI

/// Full screen, swiping between the album's photos and videos. Glass controls over the photo: close,
/// when and where, who sent it with the caption, likes, comments and saving the original.
struct PhotoView: View {
	let albumID: String
	let items: [Media]
	@State var current: String
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var chrome = true
	@State private var commenting: Media?
	@State private var liking: Media?
	@State private var captioning: Media?
	@State private var caption = ""
	@State private var deleting: Media?
	@State private var error: String?

	init(albumID: String, items: [Media], start: String) {
		self.albumID = albumID
		self.items = items
		_current = State(initialValue: start)
	}

	private var media: Media? { repo.feeds[albumID]?.first { $0.id == current } ?? items.first { $0.id == current } }

	var body: some View {
		TabView(selection: $current) {
			ForEach(items) { m in
				page(m).tag(m.id)
			}
		}
		.tabViewStyle(.page(indexDisplayMode: .never))
		.background(Color.black.ignoresSafeArea())
		.ignoresSafeArea()
		.onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { chrome.toggle() } }
		.overlay(alignment: .top) { if chrome { top.transition(.opacity) } }
		.overlay(alignment: .bottom) { if chrome, let media { bottom(media).transition(.opacity) } }
		.toolbar(.hidden, for: .navigationBar)
		.toolbar(.hidden, for: .tabBar)
		.statusBarHidden(!chrome)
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

	@ViewBuilder private func page(_ m: Media) -> some View {
		if m.isVideo, !m.isPending, let url = URL(string: m.playURL) {
			VideoPlayer(player: AVPlayer(url: url)).ignoresSafeArea()
		} else {
			ProgressiveImage(media: m, full: true, contentMode: .fit)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				// HDR photos keep their brightness on iOS 26 once the server sends them (albums-full.md §3).
				.allowedDynamicRange(.high)
				.overlay {
					// The app plays only the optimized MP4, never the original.
					if m.isVideo {
						Label(m.processing == "failed" ? "Não deu para preparar este vídeo" : "Preparando o vídeo…", systemImage: "hourglass")
							.font(Type.label).foregroundStyle(.white)
							.padding(.horizontal, 16).frame(height: 44)
							.glassEffect(.regular, in: Capsule())
					}
				}
		}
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

	private func bottom(_ m: Media) -> some View {
		VStack(alignment: .leading, spacing: 14) {
			HStack(spacing: 10) {
				Avatar(person: m.uploader, size: 36)
				VStack(alignment: .leading, spacing: 1) {
					Text(m.uploader.name.isEmpty ? "Alguém" : m.uploader.name).font(Type.text(15, .bold))
					if !m.caption.isEmpty { Text(m.caption).font(Type.text(14)).foregroundStyle(Ink.text.opacity(0.85)).lineLimit(3) }
				}
			}
			.foregroundStyle(Ink.text)
			GlassEffectContainer(spacing: 10) {
				HStack(spacing: 10) {
					Button { toggleLike(m) } label: {
						Label { Text("\(m.likeCount)").monospacedDigit() } icon: { Image(systemName: m.liked ? "heart.fill" : "heart") }
							.font(Type.text(16, .bold)).foregroundStyle(m.liked ? Color(hex: 0xFF8A9A) : Ink.text)
							.padding(.horizontal, 18).frame(height: 56)
					}
					.glassEffect(.regular.interactive(), in: Capsule())
					.accessibilityLabel(m.liked ? "Descurtir, \(m.likeCount) curtidas" : "Curtir, \(m.likeCount) curtidas")
					Button { commenting = m } label: {
						Label { Text("\(m.commentCount)").monospacedDigit() } icon: { Image(systemName: "bubble.left") }
							.font(Type.text(16, .bold)).foregroundStyle(Ink.text)
							.padding(.horizontal, 18).frame(height: 56)
					}
					.glassEffect(.regular.interactive(), in: Capsule())
					.accessibilityLabel("Comentários, \(m.commentCount)")
					Spacer()
					if m.canSave {
						Button { _ = Saver.shared.save([m]) } label: { Image(systemName: "arrow.down.to.line").font(.system(size: 19, weight: .bold)).frame(width: 56, height: 56) }
							.glassEffect(.regular.interactive(), in: Circle())
							.foregroundStyle(Ink.text)
							.accessibilityLabel("Salvar original na galeria")
					}
				}
			}
		}
		.padding(.horizontal, 16).padding(.bottom, 8)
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
