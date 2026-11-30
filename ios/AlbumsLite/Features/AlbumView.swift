import AlbumsKit
import SwiftUI

/// An album: its cover, the days of the trip as boarding passes, and every photo in a 3-column grid.
/// Inside albums each kind has its own look (trips: Cotinha's style, in blue).
struct AlbumView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	let albumID: String
	@State private var selected: Int?
	@State private var picked = false
	@State private var error: String?

	var body: some View {
		if let album = repo.album(albumID) {
			content(album)
		} else {
			ZStack {
				TripColors.bg.ignoresSafeArea()
				Text(error ?? "Carregando…").font(Type.label).foregroundStyle(TripColors.muted)
			}
			.task { await loadAlbum() }
		}
	}

	private func content(_ album: Album) -> some View {
		let p = AlbumPalette.of(album.albumKind)
		let start = Day(album.startsOn), end = Day(album.endsOn ?? album.startsOn)
		let days = Trips.days(start, end)
		let feed = repo.feeds[albumID]
		let items = (feed ?? []).filter { selected == nil || Trips.dayNumber(start, end, moment: $0.moment) == selected }
		// Files on their way or being processed sharpen by themselves: look again every few seconds.
		let waiting = (feed ?? []).contains { $0.isPending && $0.processing != "failed" }

		return ScrollView {
			VStack(alignment: .leading, spacing: 0) {
				Hero(album: album, cover: repo.covers[albumID], palette: p, back: { dismiss() })
				VStack(alignment: .leading, spacing: 0) {
					if days.count > 1 { DayTickets(count: days.count, selected: $selected, palette: p).padding(.top, 14) }
					HStack(alignment: .lastTextBaseline) {
						Text(selected.map { "Dia \($0)" } ?? "Todas as fotos").font(.system(size: 17, weight: .heavy)).foregroundStyle(p.text)
						Spacer()
						if feed != nil { Text("\(items.count) \(items.count == 1 ? "item" : "itens")").font(Type.small).foregroundStyle(p.muted) }
					}
					.padding(.top, 14).padding(.bottom, 6)
					LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
						ForEach(items) { m in
							Tile(media: m, palette: p).onTapGesture { repo.path.append(.photo(albumID: albumID, mediaID: m.id)) }
						}
					}
					if feed != nil && items.isEmpty {
						Text(selected != nil ? "Nenhuma foto deste dia ainda." : "Nenhuma foto ainda.")
							.font(.system(size: 12)).foregroundStyle(p.muted).padding(8)
					}
				}
				.padding(.horizontal, 16)
			}
			.padding(.bottom, 40)
		}
		.background(p.bg.ignoresSafeArea())
		.ignoresSafeArea(edges: .top)
		.task(id: albumID) {
			if !picked { selected = Trips.today(start, end); picked = true }
			await loadFeed()
		}
		.task(id: waiting) {
			while waiting && !Task.isCancelled {
				try? await Task.sleep(nanoseconds: 4_000_000_000)
				try? await repo.loadFeed(albumID)
			}
		}
		.refreshable { await loadFeed() }
	}

	private func loadAlbum() async {
		do { try await repo.loadAlbum(albumID) } catch { self.error = repo.handle(error) }
	}

	private func loadFeed() async {
		async let a: Void = { _ = try? await repo.loadAlbum(albumID) }()
		do { try await repo.loadFeed(albumID) } catch { if repo.feeds[albumID] == nil { self.error = repo.handle(error) } }
		await a
	}
}

private struct Hero: View {
	let album: Album
	let cover: String?
	let palette: AlbumPalette
	let back: () -> Void

	var body: some View {
		let start = Day(album.startsOn), end = Day(album.endsOn)
		ZStack(alignment: .bottomLeading) {
			Cover(kind: album.albumKind, url: cover)
				.frame(height: 270)
				.overlay(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: palette.bg.opacity(0.8), location: 0.75), .init(color: palette.bg, location: 1)],
					startPoint: .top, endPoint: .bottom))
			VStack(alignment: .leading, spacing: 4) {
				HStack(spacing: 6) {
					let range = Trips.range(start, end)
					if !range.isEmpty { Sticker(text: range, color: Stickers.butter, rotation: -3) }
					Sticker(text: "\(album.memberCount) \(album.memberCount == 1 ? "pessoa" : "pessoas")", color: Stickers.peach, rotation: 2)
				}
				.padding(.bottom, 4)
				Text(album.title).font(Type.display).foregroundStyle(palette.text).lineLimit(2)
				if !album.place.isEmpty { Text(album.place).font(.system(size: 13)).foregroundStyle(TripColors.soft) }
			}
			.padding(.horizontal, 16)
		}
		.overlay(alignment: .top) {
			HStack {
				GlassIconButton(systemName: "chevron.left", label: "Voltar", tint: palette.glass, action: back)
				Spacer()
				ShareLink(item: inviteText) {
					HStack(spacing: 6) {
						Image(systemName: "person.badge.plus").font(.system(size: 15, weight: .semibold))
						Text("Convidar").font(.system(size: 13, weight: .heavy))
					}
					.foregroundStyle(palette.text)
					.padding(.horizontal, 14).frame(height: 44)
					.glass(Capsule(), tint: palette.glass)
				}
			}
			.padding(.horizontal, 16)
			.padding(.top, safeTop + 6)
		}
	}

	private var inviteText: String {
		"Entra no álbum “\(album.title)” no Albums! Abra o app, toque em Entrar com código e use: \(album.inviteCode)"
	}

	private var safeTop: CGFloat {
		(UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 20
	}
}

/// The days of the trip as boarding passes: "Tudo", then DIA 1, DIA 2…
private struct DayTickets: View {
	let count: Int
	@Binding var selected: Int?
	let palette: AlbumPalette

	var body: some View {
		ScrollViewReader { proxy in
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 8) {
					Ticket(top: "TUDO", big: "", on: selected == nil, palette: palette) { selected = nil }.id(0)
					ForEach(1...count, id: \.self) { n in
						Ticket(top: "DIA", big: "\(n)", on: selected == n, palette: palette) { selected = n }.id(n)
					}
				}
				.padding(.bottom, 4)
			}
			.onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
		}
	}
}

private struct Ticket: View {
	let top: String
	let big: String
	let on: Bool
	let palette: AlbumPalette
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			VStack(spacing: 0) {
				Text(top).font(.system(size: 10, weight: .heavy)).kerning(0.8).opacity(0.75)
				if !big.isEmpty { Text(big).font(.system(size: 20, weight: .heavy)) }
			}
			.foregroundStyle(on ? palette.accentInk : palette.text)
			.frame(width: big.isEmpty ? 64 : 58, height: 58)
			.background(on ? palette.accent : palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
			// The notches of a boarding pass: two holes in the background color.
			.overlay(HStack { Circle().frame(width: 10, height: 10).offset(x: -5); Spacer(); Circle().frame(width: 10, height: 10).offset(x: 5) }
				.foregroundStyle(palette.bg))
			.background(on ? palette.accentEdge : palette.ticketEdge, in: RoundedRectangle(cornerRadius: 16, style: .continuous).offset(y: 4))
		}
		.buttonStyle(PressDownStyle())
		.padding(.bottom, 4)
	}
}

private struct Tile: View {
	let media: Media
	let palette: AlbumPalette

	var body: some View {
		Color.clear
			.aspectRatio(1, contentMode: .fit)
			.overlay {
				ZStack {
					TripColors.surface
					if media.isVideo { LinearGradient(colors: [Color(hex: 0x26445C), Color(hex: 0x14202C)], startPoint: .topLeading, endPoint: .bottomTrailing) }
					ProgressiveImage(media: media, full: false)
				}
			}
			.overlay(alignment: .bottomTrailing) {
				if media.isVideo {
					HStack(spacing: 3) {
						Image(systemName: "play.fill").font(.system(size: 9))
						if let d = media.durationS { Text(duration(d)).font(.system(size: 11, weight: .medium)) }
					}
					.foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2)
					.background(Color(argb: 0x8C000000), in: RoundedRectangle(cornerRadius: 8)).padding(5)
				}
			}
			.overlay(alignment: .bottomLeading) {
				// Likes and comments, small, so the photo stays the star.
				if media.likeCount > 0 || media.commentCount > 0 {
					HStack(spacing: 2) {
						if media.likeCount > 0 {
							Image(systemName: media.liked ? "heart.fill" : "heart").foregroundStyle(media.liked ? AppColors.heart : .white)
							Text("\(media.likeCount)")
						}
						if media.commentCount > 0 {
							Image(systemName: "bubble.left").padding(.leading, media.likeCount > 0 ? 3 : 0)
							Text("\(media.commentCount)")
						}
					}
					.font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
					.padding(.horizontal, 5).padding(.vertical, 2)
					.background(Color(argb: 0x8C000000), in: RoundedRectangle(cornerRadius: 8)).padding(5)
				}
			}
			.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
			.contentShape(Rectangle())
	}
}

func duration(_ seconds: Double) -> String {
	let s = Int(seconds)
	return String(format: "%d:%02d", s / 60, s % 60)
}
