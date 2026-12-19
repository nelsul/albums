import AlbumsKit
import PhotosUI
import SwiftUI

/// An album: its cover, the days of the trip as boarding passes, and every photo in a 3-column grid.
/// Inside albums each kind has its own look (trips: Cotinha's style, in blue).
struct AlbumView: View {
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@Environment(\.dismiss) private var dismiss
	let albumID: String
	@State private var selected: Int?
	@State private var picked = false
	@State private var error: String?
	@State private var picking = false
	@State private var pickerItems: [PhotosPickerItem] = []
	@State private var copying = 0
	// The owner's cover: the options, "tap the cover photo" mode, and a photo of its own.
	@State private var coverMenu = false
	@State private var choosingCover = false
	@State private var pickingCover = false
	@State private var coverBusy = false
	// Choosing items to save to Photos, all at once.
	@State private var selecting = false
	@State private var chosen: Set<String> = []
	@ObservedObject private var saver = Saver.shared
	/// The chosen items, while asking how they show in Photos.
	@State private var saving: [Media]?

	var body: some View {
		if let album = repo.album(albumID) {
			content(album)
		} else {
			ZStack {
				AppColors.bg.ignoresSafeArea()
				Text(error ?? "Carregando…").font(Type.label).foregroundStyle(AppColors.muted)
			}
			.task { await loadAlbum() }
		}
	}

	private func content(_ album: Album) -> some View {
		let p = AlbumPalette.of(album.albumKind)
		let start = Day(album.startsOn), end = Day(album.endsOn ?? album.startsOn)
		let days = Trips.days(start, end)
		let feed = repo.feeds[albumID]
		let inDay = { (moment: String?) in selected == nil || Trips.dayNumber(start, end, moment: moment) == selected }
		let byID = Dictionary((feed ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		// This phone's own files show from their local picture until the album has them sharp: while
		// sending, and after, until the server's versions are ready.
		let mine = uploader.jobs.filter { j in j.albumID == albumID && (j.state != .done || j.mediaID.flatMap { byID[$0] }?.isPending != false) }
			.filter { inDay($0.takenAt) }
		let localIDs = Set(mine.compactMap(\.mediaID))
		let items = (feed ?? []).filter { inDay($0.moment) && !localIDs.contains($0.id) }
		let sending = uploader.jobs.filter { $0.albumID == albumID && $0.active }.count
		let failed = uploader.jobs.filter { $0.albumID == albumID && $0.state == .failed }.count
		// Files on their way or being processed sharpen by themselves: look again every few seconds, lightly
		// (the first page and this phone's own files). Older items still processing (a big import) sharpen
		// the next time the album opens, not with a request every 4 s over mobile data.
		let ownPending = mine.compactMap(\.mediaID)
		let waiting = (feed ?? []).prefix(100).contains { $0.isPending && $0.processing != "failed" } || sending > 0 || !ownPending.isEmpty
		_ = uploader.progressTick

		return ZStack(alignment: .bottom) {
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					Hero(album: album, cover: repo.coverOf(album), palette: p, back: { dismiss() }, people: { repo.path.append(.members(albumID)) },
					changeCover: album.isOwner ? { coverMenu = true } : nil, edit: album.isOwner ? { repo.path.append(.editAlbum(albumID)) } : nil, coverBusy: coverBusy)
					VStack(alignment: .leading, spacing: 0) {
						if days.count > 1 { DayTickets(count: days.count, selected: $selected, palette: p).padding(.top, 14) }
						HStack(spacing: 0) {
							let n = items.count + mine.count
							if selecting {
								Text(chosen.isEmpty ? "Escolha o que baixar" : "\(chosen.count) \(chosen.count == 1 ? "escolhido" : "escolhidos")")
									.font(.app(size: 17, weight: .heavy)).foregroundStyle(p.text)
								Spacer()
								let all = Set(items.filter(\.canSave).map(\.id))
								headerAction(!all.isEmpty && chosen.isSuperset(of: all) ? "Nenhuma" : "Todas", p) {
									chosen = chosen.isSuperset(of: all) ? chosen.subtracting(all) : chosen.union(all)
								}
								headerAction("Cancelar", p) { selecting = false; chosen = [] }
							} else {
								if let symbol = p.symbol { Image(systemName: symbol).font(.app(size: 15, weight: .bold)).foregroundStyle(p.pick).padding(.trailing, 6).accessibilityHidden(true) }
								Text(selected.map { "Dia \($0)" } ?? "Todas as fotos").font(p.face == .system ? .app(size: 17, weight: .heavy) : p.display(18)).foregroundStyle(p.text)
								Spacer()
								if feed != nil { Text("\(n) \(n == 1 ? "item" : "itens")").font(Type.small).foregroundStyle(p.muted) }
								if items.contains(where: \.canSave) { headerAction("Selecionar", p) { selecting = true } }
							}
						}
						.padding(.top, 8).padding(.bottom, 2)
						LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
							if !selecting {
								AddTile(palette: p) { picking = true }
								ForEach(mine) { j in
									LocalTile(job: j, sent: uploader.sent(j)).onTapGesture { repo.path.append(.uploads(albumID)) }
								}
							}
							ForEach(items) { m in
								let picked = chosen.contains(m.id)
								Tile(media: m, palette: p)
									.opacity(selecting && !m.canSave ? 0.4 : 1)
									.overlay {
										if (choosingCover && m.id == album.coverMediaID) || (selecting && picked) {
											RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(p.pick, lineWidth: 3)
										}
									}
									.overlay(alignment: .topTrailing) {
										// Choosing: a ring that fills with a check.
										if selecting && m.canSave {
											ZStack {
												Circle().fill(picked ? p.pick : Color(argb: 0x59000000))
												Circle().strokeBorder(.white, lineWidth: 2)
												if picked { Image(systemName: "checkmark").font(.app(size: 11, weight: .heavy)).foregroundStyle(p.pickInk) }
											}
											.frame(width: 24, height: 24).padding(6)
										}
									}
									.accessibilityAddTraits(selecting && picked ? .isSelected : [])
									.onTapGesture {
										if selecting {
											if m.canSave { if picked { chosen.remove(m.id) } else { chosen.insert(m.id) } }
										} else if choosingCover {
											choosingCover = false
											changeCover { try await API.setCover(albumID, mediaID: m.id) }
										} else {
											repo.path.append(.photo(albumID: albumID, mediaID: m.id))
										}
									}
							}
						}
						if feed != nil && items.isEmpty && mine.isEmpty {
							Text(selected != nil ? "Nenhuma foto deste dia ainda." : "Nenhuma foto ainda. Toque em Foto para enviar as suas.")
								.font(.app(size: 12)).foregroundStyle(p.muted).padding(8)
						}
					}
					.padding(.horizontal, 16)
					// Printed paper behind the days and the title only (a canvas as tall as the whole grid would
					// cost an iPhone 8 a lot).
					.background(alignment: .top) { if p.dotted { PageDots().frame(height: 130) } }
				}
				.padding(.bottom, 130)
			}
			.ignoresSafeArea(edges: .top)

			// Behind the status bar, a soft shade: what scrolls under it never mixes with the clock. A
			// zero-height line at the top of the safe area, whose background runs up under the bar.
			VStack(spacing: 0) {
				Color.clear.frame(height: 0)
					.background(LinearGradient(colors: [p.bg.opacity(0.85), p.bg.opacity(0.4)], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: .top))
				Spacer()
			}
			.allowsHitTesting(false)

			if choosingCover {
				VStack {
					HStack {
						Text("Toque na foto que vai ser a capa").font(Type.label).foregroundStyle(p.text)
						Spacer()
						Button("Cancelar") { choosingCover = false }.font(.app(size: 13, weight: .heavy)).foregroundStyle(p.link).touchTarget()
					}
					.padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
					.glass(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: Color(argb: 0xF00E141E))
					.padding(12)
					Spacer()
				}
			}

			if !choosingCover { VStack(spacing: 10) {
				if let error { Text(error).font(Type.label).foregroundStyle(Color(hex: 0xFF9C9C)) }
				if let status = saver.status { SaveStatus(text: status, busy: saver.active, tint: p.glass) }
				if !selecting && (copying > 0 || sending > 0 || failed > 0) {
					Button { repo.path.append(.uploads(albumID)) } label: {
						Text(copying > 0 ? "Preparando \(copying) \(copying == 1 ? "arquivo" : "arquivos")…"
							: failed > 0 ? "\(failed) com erro · ver envios"
							: uploader.offline ? "Sem conexão · \(sending) \(sending == 1 ? "arquivo espera" : "arquivos esperam")"
							: "Enviando \(sending) \(sending == 1 ? "arquivo" : "arquivos")…")
							.font(Type.label).foregroundStyle(failed > 0 && copying == 0 ? Color(hex: 0xFFB38A) : p.text)
							.padding(.horizontal, 14).frame(minHeight: 44)
							.glass(Capsule(), tint: p.glass)
					}
					.buttonStyle(.plain)
				}
				if selecting {
					TactileButton(title: chosen.isEmpty ? "Toque nas fotos" : "Baixar \(chosen.count) \(chosen.count == 1 ? "item" : "itens")",
						systemImage: "arrow.down.to.line", fill: p.pick, edge: p.pickEdge, ink: p.pickInk, enabled: !chosen.isEmpty) {
						guard !chosen.isEmpty else { return }
						saving = items.filter { chosen.contains($0.id) }
					}
				} else {
					// Room for the round add button, so a pill above never sits under it.
					Color.clear.frame(height: 56)
				}
			}
			.padding(16) }

			// Adding photos: a round key in the corner, out of the way of the grid.
			if !choosingCover && !selecting {
				HStack {
					Spacer()
					TactileCircle(systemImage: "plus", label: selected.map { "Adicionar fotos ao dia \($0)" } ?? "Adicionar fotos",
						fill: p.accent, edge: p.accentEdge, ink: p.accentInk) { picking = true }
				}
				.padding(16)
			}
		}
		.saveChoice($saving) { selecting = false; chosen = [] }
		.confirmationDialog("Capa do álbum", isPresented: $coverMenu, titleVisibility: .visible) {
			Button("Escolher uma foto do álbum") { choosingCover = true }
			Button("Enviar outra foto") { pickingCover = true }
			if !album.coverURL.isEmpty {
				Button("Automática (a foto mais nova)") { changeCover { try await API.clearCover(albumID) } }
			}
		} message: { Text("Todo mundo do álbum vê a capa.") }
		.coverPicker(isPresented: $pickingCover) { jpeg in changeCover { try await API.setCoverPhoto(albumID, jpeg: jpeg) } }
		.background(p.bg.ignoresSafeArea())
		.photosPicker(isPresented: $picking, selection: $pickerItems, maxSelectionCount: 50, matching: .any(of: [.images, .videos]),
			preferredItemEncoding: .current, photoLibrary: .shared())
		.onChange(of: pickerItems) { items in
			guard !items.isEmpty else { return }
			pickerItems = []
			add(items)
		}
		.task(id: albumID) {
			if !picked { selected = Trips.today(start, end); picked = true }
			await loadFeed()
		}
		.task(id: uploader.arrivals) {
			if uploader.arrivals > 0 { try? await repo.refreshFeed(albumID, items: uploader.jobs.filter { $0.albumID == albumID }.compactMap(\.mediaID)) }
		}
		.task(id: waiting) {
			while waiting && !Task.isCancelled {
				try? await Task.sleep(nanoseconds: 4_000_000_000)
				try? await repo.refreshFeed(albumID, items: ownPending)
			}
		}
		.refreshable { await loadFeed() }
	}

	/// Copies the picked files (originals, with their EXIF and GPS) and queues them, then shows the uploads.
	private func add(_ items: [PhotosPickerItem]) {
		copying = items.count
		Task {
			var files: [(file: PickedFile, assetID: String?)] = []
			for item in items {
				// One at a time: a 4K video is copied to disk, never held in memory.
				if let f = try? await item.loadTransferable(type: PickedFile.self) { files.append((f, item.itemIdentifier)) }
				copying -= 1
			}
			copying = 0
			if files.count < items.count { error = "Alguns arquivos não puderam ser lidos." }
			guard !files.isEmpty else { return }
			uploader.add(albumID, files: files)
			repo.path.append(.uploads(albumID))
		}
	}

	/// A small word-button in the grid's header, 44 pt tall to tap.
	private func headerAction(_ text: String, _ p: AlbumPalette, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(text).font(.app(size: 13, weight: .heavy)).foregroundStyle(p.link).padding(.horizontal, 10).frame(height: 44).contentShape(Rectangle())
		}
		.buttonStyle(.plain)
	}

	private func changeCover(_ call: @escaping () async throws -> Album) {
		coverBusy = true; error = nil
		Task {
			defer { coverBusy = false }
			do { repo.put(try await call()) } catch { self.error = repo.handle(error) }
		}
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
	let people: () -> Void
	/// The owner changes the cover (nil for everyone else).
	var changeCover: (() -> Void)?
	/// The owner edits the name, kind, dates and place (nil for everyone else).
	var edit: (() -> Void)?
	var coverBusy = false

	var body: some View {
		let start = Day(album.startsOn), end = Day(album.endsOn)
		ZStack(alignment: .bottomLeading) {
			Cover(kind: album.albumKind, url: cover)
				.frame(height: 270)
				.overlay { CoverDecor(kind: album.albumKind) }
				// Into the page's color, or (under a silhouette) only darker, so the silhouette shows.
				.overlay(LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: (palette.fades ? palette.bg : .black).opacity(palette.fades ? 0.8 : 0.35), location: 0.75),
					.init(color: palette.fades ? palette.bg : .black.opacity(0.55), location: 1)], startPoint: .top, endPoint: .bottom))
				.overlay(alignment: .bottom) { if palette.edge > 0 { CoverEdge(kind: album.albumKind, p: palette) } }
				.clipped()
			VStack(alignment: .leading, spacing: 4) {
				HStack(spacing: 8) {
					let range = Trips.range(start, end)
					if !range.isEmpty { KindTag(text: range, kind: album.albumKind, p: palette) }
					// Who's in: a tap opens the list (44 pt tall to tap; the tag stays small).
					Button(action: people) {
						KindTag(text: "\(album.memberCount) \(album.memberCount == 1 ? "pessoa" : "pessoas") ›", kind: album.albumKind, p: palette, role: .people).touchTarget()
					}
					.buttonStyle(.plain)
					.accessibilityLabel("Ver pessoas")
				}
				.padding(.bottom, 4)
				Text(album.title).font(palette.display(34))
					.foregroundStyle(LinearGradient(colors: palette.titleFill ?? [palette.text], startPoint: .top, endPoint: .bottom))
					.shadow(color: palette.glow ?? .clear, radius: palette.glow == nil ? 0 : 10)
					// Over a photo that isn't faded into the page, the words need their own shade.
					.shadow(color: .black.opacity(palette.fades ? 0 : 0.45), radius: 5, y: 2)
					.lineLimit(2)
				if !album.place.isEmpty { Text(album.place).font(.app(size: 13)).foregroundStyle(palette.soft).shadow(color: .black.opacity(palette.fades ? 0 : 0.45), radius: 4) }
			}
			.padding(.horizontal, 16)
			// Right above the cover's themed edge (a tall one, the sun over the hills, only on its low part).
			.padding(.bottom, min(palette.edge, 44))
		}
		.overlay(alignment: .top) {
			HStack {
				GlassIconButton(systemName: "chevron.left", label: "Voltar", tint: palette.glass, action: back)
				Spacer()
				if let edit { GlassIconButton(systemName: "pencil", label: "Editar álbum", tint: palette.glass, action: edit) }
				if let changeCover {
					Button(action: changeCover) {
						ZStack {
							if coverBusy { ProgressView().tint(palette.text) } else { Image(systemName: "photo").font(.app(size: 16, weight: .semibold)).foregroundStyle(palette.text) }
						}
						.frame(width: 44, height: 44).glass(Circle(), tint: palette.glass)
					}
					.buttonStyle(.plain).disabled(coverBusy).accessibilityLabel("Mudar a capa")
				}
				ShareLink(item: inviteText) {
					HStack(spacing: 6) {
						Image(systemName: "person.badge.plus").font(.app(size: 15, weight: .semibold))
						Text("Convidar").font(.app(size: 13, weight: .heavy))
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
				.padding(.horizontal, 16)
				.padding(.bottom, 4)
			}
			// Edge to edge, like the home filters: the row runs under the grid's side padding.
			.padding(.horizontal, -16)
			// The chosen day (today, when the trip is on) is in sight, with the one before it showing. It's
			// set when the album opens, after this row first appears.
			.onAppear { show(selected, proxy, animated: false) }
			.onChange(of: selected) { show($0, proxy, animated: true) }
		}
	}

	private func show(_ day: Int?, _ proxy: ScrollViewProxy, animated: Bool) {
		let target = max((day ?? 0) - 1, 0)
		// Just inside the 16 pt margin, as on Android.
		let anchor = UnitPoint(x: 0.04, y: 0.5)
		if animated { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(target, anchor: anchor) } } else { proxy.scrollTo(target, anchor: anchor) }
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
				Text(top).font(palette.label(10)).kerning(0.8).opacity(0.75)
				if !big.isEmpty { Text(big).font(palette.label(20)) }
			}
			.foregroundStyle(on ? palette.pickInk : (palette.card?.ink ?? palette.text))
			.frame(width: big.isEmpty ? 64 : 58, height: 58)
			.background(on ? palette.pick : (palette.card?.fill ?? palette.surface), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
			// The notches of a boarding pass: two holes in the background color.
			.overlay(HStack { Circle().frame(width: 10, height: 10).offset(x: -5); Spacer(); Circle().frame(width: 10, height: 10).offset(x: 5) }
				.foregroundStyle(palette.bg))
			.background(on ? palette.pickEdge : (palette.card?.edge ?? palette.ticketEdge), in: RoundedRectangle(cornerRadius: 16, style: .continuous).offset(y: 4))
			// The picked card leans, like a note pinned on a board.
			.rotationEffect(.degrees(on && palette.card != nil ? -3 : 0))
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
					palette.tile
					if media.isVideo { LinearGradient(colors: [Color(hex: 0x26445C), Color(hex: 0x14202C)], startPoint: .topLeading, endPoint: .bottomTrailing) }
					ProgressiveImage(media: media, full: false)
				}
				// Round corners where the kind has them (a trip's photos are stickers on the page).
				.clipShape(RoundedRectangle(cornerRadius: palette.tileRadius, style: .continuous))
			}
			.overlay(alignment: .bottomTrailing) {
				if media.isVideo {
					HStack(spacing: 3) {
						Image(systemName: "play.fill").font(.app(size: 9))
						if let d = media.durationS { Text(duration(d)).font(.app(size: 11, weight: .medium)) }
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
					.font(.app(size: 11, weight: .medium)).foregroundStyle(.white)
					.padding(.horizontal, 5).padding(.vertical, 2)
					.background(Color(argb: 0x8C000000), in: RoundedRectangle(cornerRadius: 8)).padding(5)
				}
			}
			.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
			.contentShape(Rectangle())
	}
}

/// Cotinha's dashed "Foto" square: the first tile of the grid.
private struct AddTile: View {
	let palette: AlbumPalette
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Color.clear.aspectRatio(1, contentMode: .fit)
				.overlay {
					VStack(spacing: 2) {
						Image(systemName: "camera").font(.app(size: 20, weight: .semibold))
						Text("Foto").font(.app(size: 13, weight: .heavy))
					}
					.foregroundStyle(palette.link)
				}
				.overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.dashed, style: StrokeStyle(lineWidth: 2, dash: [8, 6])))
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel("Adicionar fotos")
	}
}

/// A file still on this phone, on its way: the local picture, dimmed, with the progress around it.
private struct LocalTile: View {
	let job: UploadJob
	let sent: Int64

	var body: some View {
		let progress = job.state == .done || job.state == .finishing ? 1 : Double(sent) / Double(max(job.size, 1))
		Color.clear.aspectRatio(1, contentMode: .fit)
			.overlay { LocalPreview(job: job) }
			.overlay(Color.black.opacity(0.4))
			.overlay {
				if job.state == .failed {
					Image(systemName: "arrow.clockwise").font(.app(size: 22, weight: .bold)).foregroundStyle(Color(hex: 0xFFB38A))
				} else {
					ZStack {
						Circle().stroke(Color.white.opacity(0.25), lineWidth: 3)
						Circle().trim(from: 0, to: max(0.02, progress)).stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
					}
					.frame(width: 30, height: 30)
					.animation(.easeOut(duration: 0.3), value: progress)
				}
			}
			.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
			.contentShape(Rectangle())
			.accessibilityLabel(job.state == .failed ? "Envio com erro" : "Enviando")
	}
}

func duration(_ seconds: Double) -> String {
	let s = Int(seconds)
	return String(format: "%d:%02d", s / 60, s % 60)
}
