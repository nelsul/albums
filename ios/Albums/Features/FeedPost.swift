import AlbumsKit
import SwiftUI

/// One photo or video in the home feed, Instagram style: who sent it and when, the picture in its
/// album's frame wearing the album's tag, then the likes, the comments and what was written about it.
/// The frame and the tag are the album kind's own (`KindFrame`, `KindTag`), so a trip's photo is told
/// from a wedding's while scrolling. Tapping the picture opens it in its album; the tag opens the album.
struct FeedPost: View {
	let media: Media
	let album: Album?
	let like: () -> Void

	private var kind: AlbumKind { album?.albumKind ?? .other }
	/// Tall photos are cut to 4:5 and wide ones to 1.91:1, as feeds do: a panorama or a screenshot
	/// doesn't take a sliver or two screens.
	private var shape: Double { min(max(media.aspect ?? 1, 0.8), 1.91) }

	var body: some View {
		let look = Palette.of(kind)
		VStack(alignment: .leading, spacing: 10) {
			HStack(spacing: 10) {
				Avatar(person: media.uploader, size: 36)
				VStack(alignment: .leading, spacing: 1) {
					Text(media.uploader.name.isEmpty ? "Alguém" : media.uploader.name).font(Type.text(15, .bold)).foregroundStyle(Ink.text).lineLimit(1)
					Text(Labels.moment(media.moment)).font(Type.small).foregroundStyle(Ink.muted).lineLimit(1)
				}
				Spacer(minLength: 0)
			}
			.padding(.horizontal, 20)
			.accessibilityElement(children: .combine)

			ZStack(alignment: .bottomLeading) {
				NavigationLink(value: Route.photo(albumID: media.albumID, mediaID: media.id)) { picture }
					.buttonStyle(.plain)
					.accessibilityLabel("\(media.isVideo ? "Vídeo" : "Foto") de \(media.uploader.name.isEmpty ? "alguém" : media.uploader.name)\(album.map { ", em \($0.title)" } ?? "")")
					.accessibilityHint("Abre no álbum")
				if let album {
					NavigationLink(value: Route.album(album.id)) {
						KindTag(text: album.title, kind: kind, p: look).lineLimit(1).frame(maxWidth: 230, alignment: .leading)
							.frame(minHeight: 44, alignment: .bottomLeading)
					}
					.buttonStyle(.plain)
					.padding(.leading, 18).padding(.bottom, 16)
					.accessibilityLabel("Álbum \(album.title)")
				}
			}
			.padding(.horizontal, 12)

			HStack(spacing: 4) {
				Button(action: like) {
					HStack(spacing: 6) {
						Image(systemName: media.liked ? "heart.fill" : "heart").font(.system(size: 21, weight: .semibold))
							.foregroundStyle(media.liked ? Color(hex: 0xFF5F7A) : Ink.text)
							.bounce(on: media.liked)
						if media.likeCount > 0 { Text("\(media.likeCount)").font(Type.text(15, .semibold)).foregroundStyle(Ink.text).monospacedDigit() }
					}
					.padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44)
				}
				.buttonStyle(.plain)
				.accessibilityLabel(media.liked ? "Descurtir" : "Curtir").accessibilityValue(media.likeCount == 1 ? "1 curtida" : "\(media.likeCount) curtidas")
				NavigationLink(value: Route.photo(albumID: media.albumID, mediaID: media.id)) {
					HStack(spacing: 6) {
						Image(systemName: "bubble.right").font(.system(size: 19, weight: .semibold)).foregroundStyle(Ink.text)
						if media.commentCount > 0 { Text("\(media.commentCount)").font(Type.text(15, .semibold)).foregroundStyle(Ink.text).monospacedDigit() }
					}
					.padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44)
				}
				.buttonStyle(.plain)
				.accessibilityLabel(media.commentCount == 1 ? "1 comentário" : "\(media.commentCount) comentários")
				Spacer(minLength: 0)
			}
			.padding(.horizontal, 12).padding(.top, kind == .trip ? 2 : -4)

			if !media.caption.isEmpty {
				Text(media.caption).font(Type.body).foregroundStyle(Ink.text).lineLimit(3)
					.padding(.horizontal, 20).padding(.top, -6)
			}
		}
	}

	/// The picture, filling its shape, in the album kind's frame.
	private var picture: some View {
		Color.white.opacity(0.06)
			.aspectRatio(shape, contentMode: .fit)
			.overlay {
				// Its own shape, filling the post's (the part past it is cut): `ProgressiveImage` fits its
				// photo's shape, so it's given that shape, bigger than the post where they differ.
				ProgressiveImage(media: media, full: true, fullPixels: Tuning.shared.feedPixels)
					.aspectRatio(media.aspect ?? shape, contentMode: .fill)
			}
			.overlay(alignment: .bottomTrailing) {
				if media.isVideo {
					HStack(spacing: 5) {
						Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
						if let s = media.durationS { Text(Self.clock(s)).font(Type.text(13, .bold)).monospacedDigit() }
					}
					.foregroundStyle(.white)
					.padding(.horizontal, 10).frame(height: 28)
					.background(.black.opacity(0.55), in: Capsule())
					.padding(16)
					.accessibilityHidden(true)
				}
			}
			.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
			.kindFrame(kind, radius: 26)
			.contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
	}

	private static func clock(_ seconds: Double) -> String {
		let s = Int(seconds.rounded())
		return "\(s / 60):\(s % 60 < 10 ? "0" : "")\(s % 60)"
	}
}
