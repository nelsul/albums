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
	}

	@ViewBuilder private func page(_ m: Media) -> some View {
		if m.isVideo, !m.isPending, let url = URL(string: m.playURL) {
			VideoPlayer(player: AVPlayer(url: url)).ignoresSafeArea()
		} else {
			ProgressiveImage(media: m, full: true, contentMode: .fit)
				.frame(maxWidth: .infinity, maxHeight: .infinity)
				// HDR photos keep their brightness on iOS 26 once the server sends them (albums-full.md §3).
				.allowedDynamicRange(.high)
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
			Color.clear.frame(width: 44, height: 44)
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
					Label { Text("\(m.commentCount)").monospacedDigit() } icon: { Image(systemName: "bubble.left") }
						.font(Type.text(16, .bold)).foregroundStyle(Ink.text)
						.padding(.horizontal, 18).frame(height: 56)
						.glassEffect(.regular, in: Capsule())
						.accessibilityLabel("\(m.commentCount) comentários")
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
