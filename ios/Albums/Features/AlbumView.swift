import AlbumsKit
import PhotosUI
import SwiftUI

/// An album in its kind's look. A trip: the cover with parallax, its dates and people as stickers, the
/// days as tickets (today in butter), and the photos three by three. A photo opens by growing out of its
/// tile (the zoom transition) and shrinks back into it.
///
/// The screen doesn't watch the uploader or the saver (they change several times a second): small views
/// inside it do (`UploadPill`, `SaveNoteOverlay`, `Arrivals`).
struct AlbumView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@State private var day: Int?
	/// The app chose the day (today, on a trip that's on): if today has no photos, it shows them all.
	@State private var dayAuto = true
	@State private var showMembers = false
	@State private var deletingAlbum = false
	/// The grid's scroll position, observed only by the cover (for its parallax) and the top bar.
	@State private var scroll = ScrollState()
	@State private var dayPicked = false
	@State private var opened: Media?
	@State private var picking = false
	@State private var pickerItems: [PhotosPickerItem] = []
	@State private var copying = 0
	@State private var error: String?
	/// The last zoom level used, kept between albums and launches.
	@AppStorage("galleryLevel") private var level: GalleryLevel = .three
	@Environment(\.dismiss) private var dismiss
	@Environment(\.accessibilityReduceMotion) private var reduceMotion
	@ObservedObject private var tuning = Tuning.shared
	@Environment(\.dynamicTypeSize) private var typeSize
	@Namespace private var zoom
	/// Where the tapped tile is on screen: the photo grows out of it and shrinks back into it.
	@State private var sourceFrame: CGRect = .zero
	/// Picking several photos to save to the phone; nil when not picking.
	@State private var selection: Set<String>?
	@State private var showUploads = false
	@State private var editing = false
	@State private var pickingCover = false
	@State private var mapping: Media?
	@State private var deleting: Media?
	/// When the album was last loaded: coming back from a photo, the map or the Roteiro doesn't load it
	/// again (it used to fetch every page each time).
	@State private var loadedAt: Date?
	/// The first load runs on its own, so opening a photo halfway doesn't cancel it.
	@State private var loading: Task<Void, Never>?
	/// The list on screen is the one saved on this iPhone (`KeptPhotos.savedFeed`), not yet the server's.
	@State private var fromDisk = false
	@State private var handledArrivals = Uploader.shared.arrivals
	/// Saving many at once asks first (a whole album is gigabytes of originals).
	/// The items to save, while asking how they show in Photos (as new, or on their own day).
	@State private var saving: [Media]?
	/// The album split by trip day once per feed, so switching days is a lookup.
	@State private var byDay = DayIndex()

	private var album: Album? { repo.album(albumID) }
	private var kind: AlbumKind { album?.albumKind ?? .other }
	private var p: Palette { .of(kind) }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private var isTrip: Bool { kind == .trip && start != nil }
	private var all: [Media] { repo.feeds[albumID] ?? [] }

	private func shown(_ all: [Media]) -> [Media] {
		guard let day else { return all }
		return byDay.items(all, day: day, start: start, end: end)
	}

	var body: some View {
		let all = all
		let items = shown(all)
		// An empty day gets a shorter cover, so its note and "Ver todas" show above the bar.
		let _ = scroll.cover = coverHeight(items)
		GalleryGrid(items: items, level: $level, palette: p, headerKey: headerKey(items: items, all: all), header: { header(items: items, all: all) },
			open: { m, frame in sourceFrame = frame; opened = m },
			refresh: { await load(full: true) }, scroll: scroll,
			selection: selection, toggle: { m in
				if selection?.contains(m.id) == true { selection?.remove(m.id) } else { selection?.insert(m.id) }
			}, select: { selection = $0 }, menu: tileMenu)
		.ignoresSafeArea(edges: [.top, .bottom])
		// The zoom transition's source: an invisible view where the tapped tile is.
		.overlay(alignment: .topLeading) {
			Color.clear.frame(width: max(sourceFrame.width, 1), height: max(sourceFrame.height, 1))
				.zoomSource(opened?.id ?? "", in: zoom)
				.offset(x: sourceFrame.minX, y: sourceFrame.minY)
				.ignoresSafeArea()
				.allowsHitTesting(false)
		}
		.background(p.bg.ignoresSafeArea())
		.toolbar(.hidden, for: .navigationBar)
		.toolbar(.hidden, for: .tabBar)
		// Once the cover has scrolled away, a bar in the album's color keeps the photos and the header
		// from running under the clock and the Dynamic Island.
		.overlay(alignment: .top) { TopScrim(edge: scroll.edge, color: p.bg, always: selection != nil) }
		.overlay(alignment: .top) { if let selection { selectionBar(selection, items: items) } }
		.overlay(alignment: .topLeading) { if selection == nil { backButton } }
		.overlay(alignment: .topTrailing) { if selection == nil { menu } }
		.overlay(alignment: .bottom) { SaveNoteOverlay().padding(.bottom, 90) }
		.overlay(alignment: .bottom) { bottomBar(items: items) }
		.background { Arrivals(albumID: albumID, handled: $handledArrivals) }
		.destination(item: $opened) { m in
			PhotoView(albumID: albumID, items: items, start: m.id).zoomed(from: m.id, in: zoom)
		}
		.eraseAlbumDialog(album, isPresented: $deletingAlbum) { error = $0 }
		// No longer a trip (its kind was changed): every photo again, not one day's.
		.changed(of: isTrip) { trip in if !trip { day = nil } }
		.sheet(isPresented: $showUploads) { UploadsView(albumID: albumID) }
		.sheet(isPresented: $editing) { if let album { EditAlbumView(album: album) } }
		.sheet(item: $mapping) { m in ItemMap(media: m).presentationDetents([.medium, .large]) }
		.coverPicker(isPresented: $pickingCover) { jpeg in changeCover { try await API.setCoverPhoto(albumID, jpeg: jpeg) } }
		.navigationDestination(isPresented: $showMembers) { MembersView(albumID: albumID) }
		.photosPicker(isPresented: $picking, selection: $pickerItems, maxSelectionCount: 100, matching: .any(of: [.images, .videos]),
			preferredItemEncoding: .current, photoLibrary: .shared())
		.changed(of: pickerItems) { items in
			guard !items.isEmpty else { return }
			pickerItems = []
			add(items)
		}
		.confirmationDialog("Apagar para todo mundo?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
			Button("Apagar", role: .destructive) { deleteItem() }
		} message: { Text("Some do álbum para todos, com curtidas e comentários.") }
		.saveChoice($saving) { selection = nil }
		.task(id: albumID) {
			// "Adicionar fotos a … no Albums" (Siri, Shortcuts) opens the picker right away.
			if IntentRouter.pickPhotosIn == albumID { IntentRouter.pickPhotosIn = nil; picking = true }
			// Only a trip opens on today's day: the other kinds have no tickets to leave it by.
			if !dayPicked { day = isTrip ? Trips.today(start, end) : nil; dayPicked = true }
			if let loadedAt {
				// Back from a photo, the map or the Roteiro: a light look at what's new, at most once a minute.
				if Date().timeIntervalSince(loadedAt) > 60 { await load(full: false) }
			} else if loading == nil {
				// Not tied to the screen: pushing a photo cancels this `.task`, not the load.
				loading = Task {
					// An album that keeps its photos opens with its list as it last loaded (all there is
					// without the network); the whole list is then asked for again, not just its top.
					if repo.feeds[albumID] == nil, let saved = await KeptPhotos.shared.savedFeed(of: albumID), repo.feeds[albumID] == nil {
						repo.feeds[albumID] = saved
						fromDisk = true
					}
					await load(full: repo.feeds[albumID] == nil || fromDisk)
					loading = nil
				}
			}
		}
	}

	/// Everything the header shows: it's hosted and measured again only when this changes. (The size
	/// menu's level isn't here: the grid hosts the header again for it without measuring, once a pinch
	/// lands.)
	private func headerKey(items: [Media], all: [Media]) -> AnyHashable {
		let a = album
		// The kind too: changed in "Editar álbum", the header dresses as the new one at once.
		return [a?.kind ?? "", a?.place ?? "", a?.title ?? "", a.flatMap(repo.coverOf) ?? "", "\(a?.memberCount ?? 0)", a?.startsOn ?? "", a?.endsOn ?? "",
			"\(day ?? 0)", "\(items.count)", "\(all.count)", error ?? "", "\(repo.feeds[albumID] == nil)",
			"\(Trips.today(start, end) ?? 0)", "\(reduceMotion)\(tuning.effects)\(tuning.maps)", "\(typeSize)", "\(loading != nil)",
			// The days' photo counts (VoiceOver reads them on the tickets).
			"\(byDay.signature(all, start: start, end: end))"] as [String]
	}

	/// Shorter over an empty day or album, so what to do next shows without scrolling.
	private func coverHeight(_ items: [Media]) -> CGFloat { repo.feeds[albumID] != nil && items.isEmpty ? 260 : 400 }

	private func header(items: [Media], all: [Media]) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			hero
			page(items: items, all: all)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background { if p.dotted { PageDots() } }
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	/// Under the cover: the days, the section's title, and what to say when there's nothing to show.
	private func page(items: [Media], all: [Media]) -> some View {
		VStack(alignment: .leading, spacing: 0) {
			if isTrip { tickets(all: all, loading: loading != nil).padding(.top, 18) }
			// While the first load runs, the count waits (it showed the first page's 100, then 1.281).
			sectionHeader(count: loading == nil ? items.count : nil).padding(.top, 22).padding(.bottom, 10)
			if let error {
				Text(error).font(Type.label).foregroundStyle(repo.feeds[albumID] == nil ? Ink.error : p.muted).padding(.horizontal, 20).padding(.bottom, 8)
			}
			if repo.feeds[albumID] != nil && items.isEmpty {
				VStack(spacing: 14) {
					Text(day == nil ? "Nenhuma foto ainda. Toque em + para enviar as suas." : "Nenhuma foto neste dia.")
						.font(Type.text(15, .medium)).foregroundStyle(p.muted).multilineTextAlignment(.center)
					if day != nil, !all.isEmpty {
						Button { withAnimation(.snappy) { day = nil; dayAuto = false } } label: {
							Text("Ver todas (\(all.count))").font(Type.text(15, .bold)).foregroundStyle(p.text).padding(.horizontal, 18).frame(minHeight: 44)
						}
						.buttonStyle(.plain)
						.glass(interactive: true, in: Capsule())
					}
				}
				// Clear of the bar and the + at the bottom.
				.frame(maxWidth: .infinity).padding(.horizontal, 40).padding(.top, 20).padding(.bottom, 130)
			}
		}
	}

	// MARK: Pieces

	/// The cover stretches when pulled down and moves at half speed when scrolled (parallax), unless
	/// the person asked for less motion.
	private var hero: some View {
		ParallaxCover(scroll: scroll, kind: kind, url: album.flatMap(repo.coverOf), still: reduceMotion || !tuning.effects)
			.frame(height: scroll.cover)
			.overlay { CoverDecor(kind: kind) }
			// Into the page's color, or (under a silhouette) only darker, so the silhouette shows.
			.overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, p.fades ? p.bg : .black.opacity(0.5)], startPoint: .top, endPoint: .bottom))
			.overlay(alignment: .bottom) { if p.edge > 0 { CoverEdge(kind: kind, p: p) } }
			.overlay(alignment: .bottomLeading) {
				VStack(alignment: .leading, spacing: 10) {
					HStack(spacing: 8) {
						let range = Trips.range(start, end)
						if !range.isEmpty { KindTag(text: range, kind: kind, p: p) }
						if let album {
							Button { showMembers = true } label: {
								KindTag(text: album.memberCount == 1 ? "1 pessoa ›" : "\(album.memberCount) pessoas ›", kind: kind, p: p, role: .people)
							}
							.buttonStyle(.plain)
							// The sticker is ~29 pt tall: the touch area reaches 44 without moving it.
							.contentShape(Rectangle().inset(by: -8))
							.accessibilityLabel(album.memberCount == 1 ? "1 pessoa no álbum" : "\(album.memberCount) pessoas no álbum")
							.accessibilityHint("Mostra quem está no álbum")
						}
					}
					Text(album?.title ?? "").font(p.display(50))
						.foregroundStyle(LinearGradient(colors: p.titleFill ?? [p.text], startPoint: .top, endPoint: .bottom))
						.lineLimit(2).minimumScaleFactor(0.6)
						.shadow(color: p.glow ?? .clear, radius: p.glow == nil ? 0 : 14)
						.shadow(color: p.glow ?? .clear, radius: p.glow == nil ? 0 : 4)
						// Over a photo that isn't faded into the page, the words need their own shade.
						.shadow(color: .black.opacity(p.fades ? 0 : 0.45), radius: 6, y: 2)
						.accessibilityAddTraits(.isHeader)
				}
				// Right above the cover's themed edge (a tall one, the sun over the hills, only on its low part).
				.padding(.horizontal, 20).padding(.bottom, 4 + min(p.edge, 56))
			}
			.clipped()
	}

	private func tickets(all: [Media], loading: Bool) -> some View {
		let days = Trips.days(start, end)
		let today = Trips.today(start, end)
		// Tickets grow with the text size, up to a point: past it the dates no longer fit.
		let height = min(UIFontMetrics.default.scaledValue(for: 72), 96)
		return ScrollViewReader { proxy in
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 10) {
					ticket(top: "TUDO", big: loading ? "…" : all.count.formatted(), on: day == nil, future: false, height: height - 8) { day = nil }
						.accessibilityLabel("Todos os dias").accessibilityValue(loading ? "Carregando" : (all.count == 1 ? "1 foto" : "\(all.count) fotos"))
						.id(0)
					ForEach(Array(days.enumerated()), id: \.offset) { i, d in
						let n = i + 1
						let count = byDay.count(all, day: n, start: start, end: end)
						ticket(top: n == today ? "HOJE" : d.weekdayShort, big: d.short, on: day == n, future: today.map { n > $0 } ?? false, height: height - 8) { day = n }
							.accessibilityLabel("\(n == today ? "Hoje, dia" : "Dia") \(n), \(d.weekdayName), \(d.spoken)")
							.accessibilityValue(count == 1 ? "1 foto" : "\(count) fotos")
							.id(n)
					}
				}
				.padding(.horizontal, 20).padding(.bottom, 6)
			}
			// A fixed height: a horizontal scroll view's height is flexible, and the grid measures the header.
			.frame(height: height)
			.modifier(FollowDay(day: day, proxy: proxy))
		}
	}

	private func ticket(top: String, big: String, on: Bool, future: Bool, height: CGFloat, action: @escaping () -> Void) -> some View {
		let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
		return Button { withAnimation(.snappy) { dayAuto = false; action() } } label: {
			VStack(spacing: 3) {
				Text(top).font(p.label(11, maxScale: 1.3)).tracking(1.1).opacity(0.8)
				Text(big).font(p.label(big.count > 3 ? 17 : 22, maxScale: 1.3)).monospacedDigit()
			}
			.lineLimit(1)
			.fixedSize()
			.foregroundStyle(on ? p.pickInk : (p.cardInk ?? p.text).opacity(future ? 0.5 : 1))
			.padding(.horizontal, 8)
			.frame(minWidth: 68, minHeight: height)
			.background {
				if on { shape.fill(p.pick) } else if let card = p.card { shape.fill(card.opacity(future ? 0.55 : 1)) } else { shape.fill(.white.opacity(future ? 0.04 : 0.09)) }
			}
			.background {
				// Cards stand on an edge, picked or not (days to come lie flat).
				if on { shape.fill(p.pickEdge).offset(y: 4) } else if let edge = p.cardEdge, !future { shape.fill(edge).offset(y: 4) }
			}
			.overlay { if !on, p.card == nil { shape.strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: future ? [4, 3] : [])) } }
			// The picked card leans, like a note pinned on a board.
			.rotationEffect(.degrees(on && p.card != nil && !reduceMotion ? -3 : 0))
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(on ? .isSelected : [])
	}

	private func sectionHeader(count: Int?) -> some View {
		HStack(alignment: .firstTextBaseline) {
			if let symbol = p.symbol {
				Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(p.pick).accessibilityHidden(true)
			}
			Text(sectionTitle).font(p.face == .grotesque ? Type.heading : p.display(p.face == .serif ? 24 : 22)).foregroundStyle(p.text).lineLimit(1).minimumScaleFactor(0.7)
				.accessibilityAddTraits(.isHeader)
			Spacer()
			if let count {
				Text(count == 1 ? "1 item" : "\(count.formatted()) itens").font(Type.text(14)).foregroundStyle(p.muted).lineLimit(1)
			} else {
				ProgressView().controlSize(.small).tint(p.muted).accessibilityLabel("Carregando")
			}
			sizeMenu {
				Image(systemName: "square.grid.3x3").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text).frame(width: 44, height: 44)
			}
			.accessibilityLabel("Tamanho das fotos")
		}
		.padding(.horizontal, 20)
	}

	private func sizeMenu(@ViewBuilder label: () -> some View) -> some View {
		Menu {
			Picker("Tamanho", selection: $level) {
				ForEach(GalleryLevel.allCases, id: \.self) { Text($0 == .one ? "1 por linha" : "\($0.rawValue) por linha").tag($0) }
			}
		} label: { label() }
	}

	private static let dayTitle: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "pt_BR")
		f.dateFormat = "EEE, d MMM"
		return f
	}()

	private var sectionTitle: String {
		guard let day, let s = start else { return "Todas as fotos" }
		let d = s.adding(days: day - 1)
		let date = Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date()
		let label = Self.dayTitle.string(from: date).replacingOccurrences(of: ".", with: "")
		return label.prefix(1).uppercased() + label.dropFirst()
	}

	private var backButton: some View {
		Button { dismiss() } label: {
			Image(systemName: "chevron.left").font(.system(size: 19, weight: .bold)).foregroundStyle(p.cardInk ?? p.text).frame(width: 44, height: 44)
		}
		.modifier(RoundChrome(p: p))
		.accessibilityLabel("Voltar")
		.padding(.leading, 16).padding(.top, 4)
	}

	/// Choosing photos to save, the map, the photos' size, the people, the uploads; the owner's settings.
	private var menu: some View {
		Menu {
			Button { selection = [] } label: { Label("Selecionar", systemImage: "checkmark.circle") }
			// Every album has its map, not only trips (their bar has it too).
			if tuning.maps { NavigationLink(value: Route.photoMap(albumID)) { Label("Mapa das fotos", systemImage: "map") } }
			sizeMenu { Label("Tamanho das fotos", systemImage: "square.grid.3x3") }
			Button { showUploads = true } label: { Label("Envios", systemImage: "arrow.up.circle") }
			NavigationLink(value: Route.members(albumID)) { Label("Pessoas", systemImage: "person.2") }
			if album?.isOwner == true {
				Divider()
				Button { editing = true } label: { Label("Editar álbum", systemImage: "pencil") }
				Button { pickingCover = true } label: { Label("Escolher foto de capa", systemImage: "photo") }
				if album?.coverURL.isEmpty == false || album?.coverMediaID != nil {
					Button { changeCover { try await API.clearCover(albumID) } } label: { Label("Capa automática", systemImage: "wand.and.stars") }
				}
				Divider()
				Button(role: .destructive) { deletingAlbum = true } label: { Label("Apagar álbum", systemImage: "trash") }
			}
		} label: {
			Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).foregroundStyle(p.cardInk ?? p.text).frame(width: 44, height: 44)
		}
		.modifier(RoundChrome(p: p))
		.accessibilityLabel("Mais opções")
		.padding(.trailing, 16).padding(.top, 4)
	}

	/// Holding a tile: save it, see where it was, start selecting, or delete it (who sent it, or the owner).
	private func tileMenu(_ m: Media) -> UIMenu? {
		var actions: [UIMenuElement] = []
		if m.canSave { actions.append(UIAction(title: "Salvar na galeria", image: UIImage(systemName: "arrow.down.to.line")) { _ in saving = [m] }) }
		if tuning.maps, m.lat != nil, m.lng != nil { actions.append(UIAction(title: "Ver no mapa", image: UIImage(systemName: "mappin.and.ellipse")) { _ in mapping = m }) }
		actions.append(UIAction(title: "Selecionar", image: UIImage(systemName: "checkmark.circle")) { _ in selection = [m.id] })
		if m.uploader.id == repo.me?.id || album?.isOwner == true {
			actions.append(UIMenu(options: .displayInline, children: [
				UIAction(title: "Apagar", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in deleting = m },
			]))
		}
		return UIMenu(children: actions)
	}

	private func changeCover(_ work: @escaping () async throws -> Album) {
		Task {
			do { repo.put(try await work()); repo.covers[albumID] = nil; error = nil } catch { if let msg = repo.handle(error) { self.error = msg } }
		}
	}

	private func deleteItem() {
		guard let m = deleting else { return }
		Task {
			do {
				try await API.deleteMedia(m.id)
				repo.forget(m.id, in: albumID)
				KeptPhotos.shared.remove(m.id, in: albumID)
			} catch { if let msg = repo.handle(error) { self.error = msg } }
		}
	}

	/// Selecting: how many, and all or none, at the top (where back and the menu were).
	private func selectionBar(_ picked: Set<String>, items: [Media]) -> some View {
		let allPicked = !items.isEmpty && items.allSatisfy { picked.contains($0.id) }
		return GlassGroup(spacing: 8) {
			HStack(spacing: 8) {
				Button { selection = nil } label: {
					Text("Cancelar").font(Type.text(16, .semibold, maxScale: 1.3)).foregroundStyle(p.text).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(minHeight: 44)
				}
				.glass(interactive: true, in: Capsule())
				Spacer(minLength: 0)
				// On glass, so it reads over the photos; just the number when the words don't fit.
				ViewThatFits(in: .horizontal) {
					Text(picked.isEmpty ? "Selecione" : (picked.count == 1 ? "1 selecionada" : "\(picked.count.formatted()) selecionadas"))
					Text(picked.isEmpty ? "–" : picked.count.formatted()).minimumScaleFactor(0.5)
				}
				.font(Type.text(16, .bold, maxScale: 1.3)).foregroundStyle(p.text).monospacedDigit().lineLimit(1)
				.padding(.horizontal, 14).frame(minHeight: 44)
				.glass(in: Capsule())
				.accessibilityElement(children: .ignore)
				.accessibilityLabel(picked.count == 1 ? "1 selecionada" : "\(picked.count) selecionadas")
				.accessibilityAddTraits(.isHeader)
				Spacer(minLength: 0)
				Button { selection = allPicked ? [] : Set(items.map(\.id)) } label: {
					Text(allPicked ? "Nenhuma" : "Todas").font(Type.text(16, .semibold, maxScale: 1.3)).foregroundStyle(p.text).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(minHeight: 44)
				}
				.glass(interactive: true, in: Capsule())
				.accessibilityLabel(allPicked ? "Desmarcar todas" : "Selecionar todas")
			}
		}
		.padding(.horizontal, 16).padding(.top, 4)
	}

	@ViewBuilder private func bottomBar(items: [Media]) -> some View {
		if let selection {
			HStack {
				Spacer()
				if selection.isEmpty {
					// Nothing picked yet: a hint on glass (it read faintly over light photos).
					Label("Escolha fotos", systemImage: "hand.tap").font(Type.text(16, .semibold)).foregroundStyle(p.text)
						.padding(.horizontal, 20).frame(minHeight: 52)
						.glass(in: Capsule())
				} else {
					Button {
						let picked = items.filter { selection.contains($0.id) }
						saving = picked
					} label: {
						Label("Salvar \(selection.count.formatted())", systemImage: "arrow.down.to.line")
							.font(Type.text(16, .bold)).foregroundStyle(p.pickInk).lineLimit(1)
							.padding(.horizontal, 20).frame(minHeight: 52)
							.tactile(p.pick, edge: p.pickEdge)
					}
					.buttonStyle(.plain)
				}
				Spacer()
			}
			.padding(.horizontal, 20).padding(.bottom, 12)
		} else {
			normalBar
		}
	}

	/// What's being sent above, the trip's sections on the left, the round add button on the right.
	private var normalBar: some View {
		VStack(alignment: .leading, spacing: 10) {
			UploadPill(albumID: albumID, copying: copying, palette: p) { showUploads = true }
			HStack(alignment: .bottom) {
				if isTrip { tripBar }
				Spacer()
				Button { picking = true } label: {
					Image(systemName: "plus").font(.system(size: 26, weight: .bold)).foregroundStyle(p.accentInk)
						.frame(width: 62, height: 62)
						.tactile(p.accent, edge: p.accentEdge, in: Circle())
				}
				.buttonStyle(.plain)
				// The glow from a plain circle behind (a shadow on the whole button is drawn off screen).
				.background(Circle().fill(p.accentEdge).shadow(color: p.accent.opacity(0.35), radius: 15, y: 10))
				.accessibilityLabel("Adicionar fotos")
			}
		}
		.padding(.horizontal, 20).padding(.bottom, 12)
	}

	/// Fotos · Roteiro · Mapa. At the biggest text sizes, icons with their names for VoiceOver.
	private var tripBar: some View {
		let icons = typeSize.isAccessibilitySize
		func item(_ title: String, _ symbol: String) -> some View {
			Group {
				if icons { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)) } else { Text(title).lineLimit(1).fixedSize() }
			}
			.padding(.horizontal, icons ? 14 : 16).frame(minHeight: 48)
			.accessibilityLabel(title)
		}
		let ink = p.cardInk ?? p.text
		let row = HStack(spacing: 0) {
			item("Fotos", "photo.on.rectangle").font(p.label(15, .bold, maxScale: 1.2)).foregroundStyle(p.card == nil ? p.text : p.pickInk)
				.background(p.card == nil ? Color.white.opacity(0.16) : p.pick, in: Capsule())
				// Where you are (it does nothing): selected, not a button.
				.accessibilityAddTraits(.isSelected)
			NavigationLink(value: Route.roteiro(albumID)) { item("Roteiro", "list.bullet").font(p.label(15, .semibold, maxScale: 1.2)).foregroundStyle(ink.opacity(0.85)) }
			if tuning.maps { NavigationLink(value: Route.photoMap(albumID)) { item("Mapa", "map").font(p.label(15, .semibold, maxScale: 1.2)).foregroundStyle(ink.opacity(0.85)) } }
		}
		.padding(4)
		return Group {
			// A paper bar on its edge where the kind has cards; glass otherwise.
			if let card = p.card { row.tactile(card, edge: p.cardEdge ?? card) } else { GlassGroup(spacing: 0) { row.glass(in: Capsule()) } }
		}
		.accessibilityElement(children: .contain)
	}

	// MARK: Work

	/// The album and its photos: everything (first visit, pull to refresh), or the first page merged in.
	private func load(full: Bool) async {
		do {
			try await repo.loadAlbum(albumID)
			if full || repo.feeds[albumID] == nil {
				try await repo.loadFeed(albumID)
				fromDisk = false
				// The whole album is here: what's kept of photos no longer in it goes.
				if let feed = repo.feeds[albumID] { KeptPhotos.shared.prune(albumID, keeping: Set(feed.map(\.id))) }
			} else {
				// The first page, plus what's still sharpening anywhere in the album (an upload with an
				// older date sits past the first page, and nothing else would ask for it again).
				let pending = (repo.feeds[albumID] ?? []).filter(\.isPending).prefix(50).map(\.id)
				try await repo.refreshFeed(albumID, items: Array(pending))
			}
			loadedAt = Date()
			error = nil
			if let feed = repo.feeds[albumID] { KeptPhotos.shared.saveFeed(feed, of: albumID) }
			// This phone's finished uploads that the album now shows ready: their rows can go.
			if let feed = repo.feeds[albumID] { Uploader.shared.forgetArrived(Set(feed.filter { !$0.isPending }.map(\.id))) }
		} catch {
			// Nothing for work cancelled because the screen went away; with photos already on screen, a
			// quiet note instead of a red error.
			if let msg = repo.handle(error) { self.error = repo.feeds[albumID] == nil ? msg : "Não deu para atualizar. Puxe para tentar de novo." }
		}
		// A trip that's on opens on today, unless today has nothing yet: then all of it.
		if dayAuto, let d = day, !all.isEmpty, byDay.count(all, day: d, start: start, end: end) == 0 { day = nil }
	}

	/// Copies the picked originals (with their EXIF and GPS) to disk, one at a time, and queues them.
	private func add(_ items: [PhotosPickerItem]) {
		copying = items.count
		// A big batch keeps preparing if the person leaves the app (the system shows its progress).
		if items.count > 3 { Preparing.shared.begin(count: items.count) }
		Task {
			var files: [(file: PickedFile, assetID: String?)] = []
			for item in items {
				if let f = try? await item.loadTransferable(type: PickedFile.self) { files.append((f, item.itemIdentifier)) }
				copying -= 1
				Preparing.shared.step()
			}
			copying = 0
			Preparing.shared.end()
			if files.count < items.count { error = "Alguns arquivos não puderam ser lidos." }
			if !files.isEmpty { Uploader.shared.add(albumID, files: files) }
		}
	}
}

/// Photos that reached the server while the album is open: it takes the new first page (and this
/// phone's uploads where their date puts them). Once a batch is all in, its finished rows go.
private struct Arrivals: View {
	let albumID: String
	@Binding var handled: Int
	@EnvironmentObject private var uploader: Uploader
	@EnvironmentObject private var repo: Repo

	/// This phone's uploads that reached the server but the album doesn't show ready yet.
	private var sharpening: [String] {
		let feed = repo.feeds[albumID] ?? []
		let ready = Set(feed.filter { !$0.isPending }.map(\.id))
		return uploader.jobs.filter { $0.albumID == albumID && $0.state == .done }.compactMap(\.mediaID).filter { !ready.contains($0) }
	}

	var body: some View {
		Color.clear.frame(width: 0, height: 0)
			// Finished here, still being optimized on the server: looked at again every 30 s until the
			// album has it ready (no arrival comes for that; the tile stayed black until reopening).
			.task(id: sharpening.isEmpty) {
				while !Task.isCancelled, !sharpening.isEmpty {
					try? await Task.sleep(for: .seconds(31))
					// Read after the wait: a file that finished meanwhile is asked for now, not next time.
					let waiting = sharpening
					guard !Task.isCancelled, !waiting.isEmpty else { return }
					try? await repo.refreshFeed(albumID, items: waiting)
					if let feed = repo.feeds[albumID] { uploader.forgetArrived(Set(feed.filter { !$0.isPending }.map(\.id))) }
				}
			}
			.task(id: uploader.arrivals) {
				let n = uploader.arrivals
				guard n > handled else { return }
				handled = n
				let mine = uploader.jobs.filter { $0.albumID == albumID }
				// Only the ones that reached the server (a preview or the whole file).
				try? await repo.refreshFeed(albumID, items: mine.filter { $0.state == .done || $0.previewSent }.compactMap(\.mediaID))
				// Finished rows go once the album has them ready (while still sharpening they stay, so
				// their photo keeps being asked for until it's done).
				if let feed = repo.feeds[albumID] {
					uploader.forgetArrived(Set(feed.filter { !$0.isPending }.map(\.id)))
				}
			}
			.accessibilityHidden(true)
	}
}

/// "Enviando 3 de 40", over the album's bar: the only part of the screen that follows the uploads.
private struct UploadPill: View {
	let albumID: String
	let copying: Int
	let palette: Palette
	let open: () -> Void
	@EnvironmentObject private var uploader: Uploader

	var body: some View {
		let all = uploader.jobs.filter { $0.albumID == albumID }
		let active = all.contains(where: \.active)
		let failed = all.filter { $0.state == .failed }.count
		// The batch still going: what's on its way, and what finished since the oldest of those was picked
		// (older finished rows don't count: "Enviando 2 de 3" for one photo).
		let since = all.filter(\.active).compactMap(\.createdAt).min() ?? .distantPast
		let jobs = all.filter { $0.active || ($0.state == .done && ($0.createdAt ?? .distantPast) >= since) }
		if copying > 0 || active || failed > 0 {
			Button(action: open) {
				HStack(spacing: 8) {
					// Waiting for a connection isn't an error: it says so, and goes on by itself.
					let waiting = copying == 0 && active && uploader.offline
					if waiting { Image(systemName: "wifi.slash").foregroundStyle(palette.text) }
					else if copying > 0 || active { ProgressView().tint(palette.text).scaleEffect(0.8) } else { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Ink.error) }
					Text(copying > 0 ? "Preparando \(copying)…" : waiting ? "Sem conexão · \(jobs.filter { $0.state == .done }.count) de \(jobs.count)" : active ? "Enviando \(jobs.filter { $0.state == .done }.count) de \(jobs.count)" : (failed == 1 ? "1 envio com erro" : "\(failed) envios com erro"))
						.font(Type.text(14, .semibold)).foregroundStyle(palette.text).monospacedDigit().lineLimit(1)
					Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(palette.muted)
				}
				.padding(.horizontal, 16).frame(minHeight: 44)
			}
			.buttonStyle(.plain)
			.glass(interactive: true, in: Capsule())
			.accessibilityHint("Mostra os envios")
		}
	}
}

/// A round button's backing: the kind's paper on its edge where it has cards, glass otherwise.
private struct RoundChrome: ViewModifier {
	let p: Palette

	func body(content: Content) -> some View {
		if let card = p.card {
			content.background(card, in: Circle()).background((p.cardEdge ?? card), in: Circle().offset(y: 3))
		} else {
			content.glass(interactive: true, in: Circle())
		}
	}
}

/// The saver's note over the album: only this view follows the saving.
private struct SaveNoteOverlay: View {
	@ObservedObject private var saver = Saver.shared
	var body: some View {
		if let message = saver.message { SaveNote(text: message) }
	}
}

/// A bar in the album's color under the status bar, once the cover has scrolled away.
private struct TopScrim: View {
	@ObservedObject var edge: ScrollEdge
	let color: Color
	/// Selecting: always there, and deeper (the bar's buttons sit on it).
	var always = false

	var body: some View {
		// The status bar's height plus a fade below it (a fixed height on a view that ignores the safe
		// area stays that height: 64 pt barely covered the clock).
		Color.clear.frame(height: always ? 60 : 28)
			.background(alignment: .top) {
				LinearGradient(stops: [.init(color: color, location: 0), .init(color: color, location: 0.68), .init(color: color.opacity(0), location: 1)],
					startPoint: .top, endPoint: .bottom)
					.ignoresSafeArea(edges: .top)
			}
			.opacity(edge.past || always ? 1 : 0)
			.animation(.easeOut(duration: 0.2), value: edge.past || always)
			.allowsHitTesting(false)
			.accessibilityHidden(true)
	}
}

/// The cover, stretching when pulled down and moving at half speed when scrolled. Only this view
/// watches the scroll position.
private struct ParallaxCover: View {
	@ObservedObject var scroll: ScrollState
	let kind: AlbumKind
	let url: String?
	/// Reduce Motion: no stretch, no parallax.
	var still = false

	var body: some View {
		let y = still ? 0 : scroll.y
		Cover(kind: kind, url: url, pixelSize: 1600)
			.scaleEffect(y < 0 ? 1 - y / 400 : 1, anchor: .bottom)
			.offset(y: y > 0 ? y * 0.5 : 0)
	}
}

/// Where each trip day sits in the album's feed (in feed order every day is one stretch), kept until
/// the list of photos changes. Likes and comments don't regroup anything.
final class DayIndex {
	private var key = 0
	private var ranges: [Int: Range<Int>] = [:]

	private func update(_ all: [Media], start: Day?, end: Day?) {
		var h = Hasher()
		h.combine(start?.iso)
		h.combine(end?.iso)
		h.combine(all.count)
		for m in all { h.combine(m.id) }
		let k = h.finalize()
		if k != key {
			key = k
			ranges = Feeds.dayRanges(all, start: start, end: end)
		}
	}

	func items(_ all: [Media], day: Int, start: Day?, end: Day?) -> [Media] {
		update(all, start: start, end: end)
		return ranges[day].map { Array(all[$0]) } ?? []
	}

	func count(_ all: [Media], day: Int, start: Day?, end: Day?) -> Int {
		update(all, start: start, end: end)
		return ranges[day]?.count ?? 0
	}

	/// Changes when the photos or their days change (for the header's key).
	func signature(_ all: [Media], start: Day?, end: Day?) -> Int {
		update(all, start: start, end: end)
		return key
	}
}

/// How saving to the phone is going, over the bottom of the album.
struct SaveNote: View {
	let text: String
	var body: some View {
		Text(text).font(Type.text(14, .semibold)).foregroundStyle(Ink.text)
			.padding(.horizontal, 16).frame(height: 40)
			.glass(in: Capsule())
	}
}

/// Deletes an album for everyone and forgets it on this iPhone: its uploads under way, its photos in
/// the feed, what was kept of it. Back to the home screen.
@MainActor func eraseAlbum(_ id: String, repo: Repo) async throws {
	try await API.deleteAlbum(id)
	Uploader.shared.dropAlbum(id)
	repo.dropAlbum(id)
	HomeFeed.shared.forget(album: id)
	await KeptPhotos.shared.remove { $0 == id }
	repo.path = []
}

extension View {
	/// "Apagar o álbum?", saying what goes and for whom, then the deletion. Only the owner is offered it.
	func eraseAlbumDialog(_ album: Album?, isPresented: Binding<Bool>, failed: @escaping (String?) -> Void) -> some View {
		modifier(EraseAlbumDialog(album: album, isPresented: isPresented, failed: failed))
	}
}

private struct EraseAlbumDialog: ViewModifier {
	let album: Album?
	@Binding var isPresented: Bool
	let failed: (String?) -> Void
	@EnvironmentObject private var repo: Repo

	func body(content: Content) -> some View {
		let people = album?.memberCount ?? 1
		content.confirmationDialog("Apagar \(album?.title ?? "este álbum")?", isPresented: $isPresented, titleVisibility: .visible) {
			Button("Apagar álbum", role: .destructive) {
				guard let id = album?.id else { return }
				Task { do { try await eraseAlbum(id, repo: repo) } catch { failed(repo.handle(error)) } }
			}
		} message: {
			Text("Todas as fotos e vídeos, curtidas, comentários e o roteiro são apagados\(people > 1 ? " para as \(people) pessoas do álbum" : ""). Não dá para desfazer.")
		}
	}
}

/// The owner changes the album's kind, name, place and dates, or deletes it. Changing the kind keeps
/// everything: a trip turned into a night out keeps its Roteiro, places and dates on the server, and
/// they're back when it's a trip again.
struct EditAlbumView: View {
	let album: Album
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var kind = AlbumKind.other
	@State private var deleting = false
	@State private var title = ""
	@State private var place = ""
	@State private var start = Date()
	@State private var end = Date()
	@State private var hasDates = true
	@State private var busy = false
	@State private var error: String?
	@State private var newCode: String?
	@State private var confirmingCode = false

	var body: some View {
		NavigationStack {
			Form {
				Section {
					KindPicker(kind: $kind).listRowInsets(EdgeInsets())
				} header: { Text("Tipo") } footer: {
					if album.albumKind == .trip && kind != .trip {
						Text("O roteiro, os lugares e as datas da viagem ficam guardados: voltam se o álbum voltar a ser Viagem.")
					} else if kind != album.albumKind {
						Text("Muda só o visual do álbum. As fotos, as pessoas e tudo o mais continuam.")
					}
				}
				Section {
					TextField("Nome do álbum", text: $title)
					TextField("Lugar (opcional)", text: $place)
				}
				Section {
					// A trip always has its days (they become the album's tickets).
					// (The app's tint is white: a switch that's on would be white on white.)
					if kind != .trip { Toggle("Tem data", isOn: $hasDates).tint(Ink.mint) }
					if hasDates || kind == .trip {
						DatePicker(kind == .trip ? "Ida" : "Dia", selection: $start, displayedComponents: .date)
						if kind == .trip { DatePicker("Volta", selection: $end, in: start..., displayedComponents: .date) }
					}
				}
				Section {
					Button("Gerar novo código de convite") { confirmingCode = true }.disabled(busy)
					if let newCode { Text("Novo código: \(newCode)").font(Type.text(15, .bold)) }
				} footer: {
					Text("O código e os links compartilhados antes param de funcionar. Quem já está no álbum continua.")
				}
				if let error { Text(error).foregroundStyle(Ink.error) }
				Section {
					Button("Apagar álbum", role: .destructive) { deleting = true }.disabled(busy)
				} footer: {
					Text("Apaga o álbum para todo mundo, com as fotos, os vídeos e o roteiro.")
				}
			}
			.environment(\.locale, Locale(identifier: "pt_BR"))
			.scrollContentBackground(.hidden)
			.background(Ink.bg.ignoresSafeArea())
			.eraseAlbumDialog(album, isPresented: $deleting) { error = $0 }
			.navigationTitle("Editar álbum")
			.navigationBarTitleDisplayMode(.inline)
			.confirmationDialog("Gerar um novo código?", isPresented: $confirmingCode, titleVisibility: .visible) {
				Button("Gerar novo código", role: .destructive) { newInviteCode() }
			} message: { Text("O código e os links compartilhados antes param de funcionar.") }
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) {
					Button("Salvar", action: save).disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
				}
			}
		}
		.onAppear {
			kind = album.albumKind
			title = album.title
			place = album.place
			let s = Day(album.startsOn), e = Day(album.endsOn ?? album.startsOn)
			hasDates = s != nil
			if let s { start = date(s) }
			if let e { end = date(e) }
		}
	}

	private func date(_ d: Day) -> Date { Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date() }

	private func save() {
		busy = true; error = nil
		let dated = hasDates || kind == .trip
		let s = dated ? Day(start, in: .current).iso : nil
		// Not a trip: one day. If that day wasn't touched, the end the album had stays (a trip's return,
		// kept for when it's a trip again).
		let e = !dated ? nil : kind == .trip ? Day(max(end, start), in: .current).iso : (s == album.startsOn ? album.endsOn ?? s : s)
		Task {
			defer { busy = false }
			do {
				repo.put(try await API.updateAlbum(album.id, title: title.trimmingCharacters(in: .whitespaces), place: place.trimmingCharacters(in: .whitespaces), startsOn: s, endsOn: e,
					kind: kind == album.albumKind ? nil : kind))
				dismiss()
			} catch { self.error = repo.handle(error) }
		}
	}

	private func newInviteCode() {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				let code = try await API.newInviteCode(album.id)
				newCode = code
				_ = try? await repo.loadAlbum(album.id)
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// Keeps the picked day's ticket in view: placed at once when the strip appears (the header is hosted
/// again after a zoom level change brings it back: it used to slide in from the first day), scrolled
/// there when the day changes.
private struct FollowDay: ViewModifier {
	let day: Int?
	let proxy: ScrollViewProxy
	@State private var placed = false

	func body(content: Content) -> some View {
		content.task(id: day) {
			let anchor = UnitPoint(x: 0.3, y: 0.5)
			if placed {
				withAnimation { proxy.scrollTo(day ?? 0, anchor: anchor) }
			} else {
				proxy.scrollTo(day ?? 0, anchor: anchor)
				placed = true
			}
		}
	}
}
