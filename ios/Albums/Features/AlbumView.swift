import AlbumsKit
import PhotosUI
import SwiftUI

/// An album in its kind's look. A trip: the cover with parallax, its dates and people as stickers, the
/// days as tickets (today in butter), and the photos three by three. A photo opens by growing out of its
/// tile (the zoom transition) and shrinks back into it.
struct AlbumView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@State private var day: Int?
	@State private var showMembers = false
	/// The grid's scroll position, observed only by the cover (for its parallax).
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
	@ObservedObject private var saver = Saver.shared
	@Namespace private var zoom
	/// Where the tapped tile is on screen: the photo grows out of it and shrinks back into it.
	@State private var sourceFrame: CGRect = .zero
	/// Picking several photos to save to the phone; nil when not picking.
	@State private var selection: Set<String>?
	@State private var showUploads = false
	@State private var editing = false
	@State private var pickingCover = false

	private var album: Album? { repo.album(albumID) }
	private var kind: AlbumKind { album?.albumKind ?? .other }
	private var p: Palette { .of(kind) }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private var isTrip: Bool { kind == .trip && start != nil }
	private var all: [Media] { repo.feeds[albumID] ?? [] }
	/// The album split by trip day once per feed, so switching days is a lookup, not a pass over every
	/// photo's date.
	@State private var byDay = DayIndex()
	private var shown: [Media] {
		guard let day else { return all }
		return byDay.items(all, start: start, end: end)[day] ?? []
	}
	private var sending: (done: Int, total: Int)? {
		let jobs = uploader.jobs.filter { $0.albumID == albumID }
		guard jobs.contains(where: { $0.state != .done }) else { return nil }
		return (jobs.filter { $0.state == .done }.count, jobs.count)
	}

	var body: some View {
		GalleryGrid(items: shown, level: $level, palette: p, headerKey: headerKey, header: { header },
			open: { m, frame in sourceFrame = frame; opened = m },
			refresh: { await load() }, scroll: scroll,
			selection: selection, toggle: { m in
				if selection?.contains(m.id) == true { selection?.remove(m.id) } else { selection?.insert(m.id) }
			})
		.ignoresSafeArea(edges: [.top, .bottom])
		// The zoom transition's source: an invisible view where the tapped tile is.
		.overlay(alignment: .topLeading) {
			Color.clear.frame(width: max(sourceFrame.width, 1), height: max(sourceFrame.height, 1))
				.matchedTransitionSource(id: opened?.id ?? "", in: zoom)
				.offset(x: sourceFrame.minX, y: sourceFrame.minY)
				.ignoresSafeArea()
				.allowsHitTesting(false)
		}
		.background(p.bg.ignoresSafeArea())
		.toolbar(.hidden, for: .navigationBar)
		.toolbar(.hidden, for: .tabBar)
		.overlay(alignment: .topLeading) { backButton }
		.overlay(alignment: .topTrailing) { menu }
		.overlay(alignment: .bottom) { if let message = saver.message { SaveNote(text: message).padding(.bottom, 90) } }
		.overlay(alignment: .bottom) { bottomBar }
		.navigationDestination(item: $opened) { m in
			PhotoView(albumID: albumID, items: shown, start: m.id).navigationTransition(.zoom(sourceID: m.id, in: zoom))
		}
		.sheet(isPresented: $showUploads) { UploadsView(albumID: albumID) }
		.sheet(isPresented: $editing) { if let album { EditAlbumView(album: album) } }
		.coverPicker(isPresented: $pickingCover) { jpeg in changeCover { try await API.setCoverPhoto(albumID, jpeg: jpeg) } }
		.navigationDestination(isPresented: $showMembers) { MembersView(albumID: albumID) }
		.photosPicker(isPresented: $picking, selection: $pickerItems, maxSelectionCount: 100, matching: .any(of: [.images, .videos]),
			preferredItemEncoding: .current, photoLibrary: .shared())
		.onChange(of: pickerItems) { _, items in
			guard !items.isEmpty else { return }
			pickerItems = []
			add(items)
		}
		.task(id: albumID) {
			// "Adicionar fotos a … no Albums" (Siri, Shortcuts) opens the picker right away.
			if IntentRouter.pickPhotosIn == albumID { IntentRouter.pickPhotosIn = nil; picking = true }
			if !dayPicked { day = Trips.today(start, end); dayPicked = true }
			await load()
		}
		.task(id: uploader.arrivals) {
			if uploader.arrivals > 0 { try? await repo.refreshFeed(albumID, items: uploader.jobs.filter { $0.albumID == albumID }.compactMap(\.mediaID)) }
		}
	}

	/// What sits above the photos in the grid. Its size changes with these.
	private var headerKey: AnyHashable {
		[album?.title ?? "", "\(day ?? 0)", "\(shown.count)", error ?? "", "\(repo.feeds[albumID] == nil)", "\(Trips.days(start, end).count)"]
	}

	private var header: some View {
		VStack(alignment: .leading, spacing: 0) {
			hero
			if isTrip { tickets.padding(.top, 18) }
			sectionHeader.padding(.top, 22).padding(.bottom, 10)
			if let error { Text(error).font(Type.label).foregroundStyle(Ink.error).padding(.horizontal, 20).padding(.bottom, 8) }
			if repo.feeds[albumID] != nil && shown.isEmpty {
				Text(day == nil ? "Nenhuma foto ainda. Toque em + para enviar as suas." : "Nenhuma foto neste dia.")
					.font(Type.text(15, .medium)).foregroundStyle(p.muted).multilineTextAlignment(.center)
					.frame(maxWidth: .infinity).padding(.horizontal, 40).padding(.top, 20).padding(.bottom, 30)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}

	// MARK: Pieces

	/// The cover stretches when pulled down and moves at half speed when scrolled (parallax).
	private var hero: some View {
		ParallaxCover(scroll: scroll, kind: kind, url: album.flatMap(repo.coverOf))
			.frame(height: 400)
			.overlay { if p.confetti { Confetti() } }
			.overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, p.bg], startPoint: .top, endPoint: .bottom))
			.overlay(alignment: .bottomLeading) {
				VStack(alignment: .leading, spacing: 10) {
					HStack(spacing: 8) {
						let range = Trips.range(start, end)
						if !range.isEmpty { Sticker(text: range, fill: p.pick, edge: p.pickEdge, ink: p.pickInk) }
						if let album {
							Button { showMembers = true } label: {
								Sticker(text: album.memberCount == 1 ? "1 pessoa ›" : "\(album.memberCount) pessoas ›", fill: Ink.peach, edge: Ink.peachEdge, ink: Ink.peachInk, tilt: 2)
							}
							.buttonStyle(.plain)
						}
					}
					Text(album?.title ?? "").font(p.display(50)).foregroundStyle(p.text).lineLimit(2).minimumScaleFactor(0.6)
						.shadow(color: p.glow ?? .clear, radius: p.glow == nil ? 0 : 14)
						.shadow(color: p.glow ?? .clear, radius: p.glow == nil ? 0 : 4)
				}
				.padding(.horizontal, 20).padding(.bottom, 4)
			}
			.clipped()
	}

	private var tickets: some View {
		let days = Trips.days(start, end)
		let today = Trips.today(start, end)
		return ScrollViewReader { proxy in
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: 10) {
					ticket(top: "TUDO", big: "\(all.count)", on: day == nil, future: false) { day = nil }.id(0)
					ForEach(Array(days.enumerated()), id: \.offset) { i, d in
						let n = i + 1
						ticket(top: n == today ? "HOJE" : d.weekdayShort, big: d.short, on: day == n, future: today.map { n > $0 } ?? false) { day = n }.id(n)
					}
				}
				.padding(.horizontal, 20).padding(.bottom, 6)
			}
			// A fixed height: a horizontal scroll view's height is flexible, and the grid measures the header.
			.frame(height: 72)
			.task(id: day) { withAnimation { proxy.scrollTo(day ?? 0, anchor: UnitPoint(x: 0.3, y: 0.5)) } }
		}
	}

	private func ticket(top: String, big: String, on: Bool, future: Bool, action: @escaping () -> Void) -> some View {
		let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
		return Button { withAnimation(.snappy) { action() } } label: {
			VStack(spacing: 3) {
				Text(top).font(Type.text(10, .heavy)).tracking(1.2).opacity(0.8)
				Text(big).font(Type.text(big.count > 3 ? 17 : 22, .heavy)).monospacedDigit()
			}
			.foregroundStyle(on ? p.pickInk : (future ? p.text.opacity(0.5) : p.text))
			.frame(width: 68, height: 64)
			.background { if on { shape.fill(p.pick) } else { shape.fill(.white.opacity(future ? 0.04 : 0.09)) } }
			.background { if on { shape.fill(p.pickEdge).offset(y: 4) } }
			.overlay { if !on { shape.strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: future ? [4, 3] : [])) } }
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(on ? .isSelected : [])
	}

	private var sectionHeader: some View {
		HStack(alignment: .firstTextBaseline) {
			Text(sectionTitle).font(Type.heading).foregroundStyle(p.text)
			Spacer()
			Text(shown.count == 1 ? "1 item" : "\(shown.count) itens").font(Type.text(14)).foregroundStyle(p.muted)
			Menu {
				Picker("Tamanho", selection: $level) {
					ForEach(GalleryLevel.allCases, id: \.self) { Text($0 == .one ? "1 por linha" : "\($0.rawValue) por linha").tag($0) }
				}
			} label: {
				Image(systemName: "square.grid.3x3").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text).frame(width: 44, height: 44)
			}
			.accessibilityLabel("Tamanho das fotos")
		}
		.padding(.horizontal, 20)
	}

	private var sectionTitle: String {
		guard let day, let s = start else { return "Todas as fotos" }
		let d = s.adding(days: day - 1)
		let date = Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date()
		let f = DateFormatter()
		f.locale = Locale(identifier: "pt_BR")
		f.dateFormat = "EEE, d MMM"
		let label = f.string(from: date).replacingOccurrences(of: ".", with: "")
		return label.prefix(1).uppercased() + label.dropFirst()
	}

	private var backButton: some View {
		Button { dismiss() } label: {
			Image(systemName: "chevron.left").font(.system(size: 19, weight: .bold)).foregroundStyle(p.text).frame(width: 44, height: 44)
		}
		.glassEffect(.regular.interactive(), in: Circle())
		.accessibilityLabel("Voltar")
		.padding(.leading, 16).padding(.top, 4)
	}

	/// What's being sent, on the left; the round add button on the right.
	/// Choosing photos to save (from the menu), the owner's album settings, the uploads.
	private var menu: some View {
		Menu {
			Button { selection = [] } label: { Label("Selecionar para salvar", systemImage: "checkmark.circle") }
			Button { showUploads = true } label: { Label("Envios", systemImage: "arrow.up.circle") }
			NavigationLink(value: Route.members(albumID)) { Label("Pessoas", systemImage: "person.2") }
			if album?.isOwner == true {
				Divider()
				Button { editing = true } label: { Label("Editar álbum", systemImage: "pencil") }
				Button { pickingCover = true } label: { Label("Escolher foto de capa", systemImage: "photo") }
				if album?.coverURL.isEmpty == false || album?.coverMediaID != nil {
					Button { changeCover { try await API.clearCover(albumID) } } label: { Label("Capa automática", systemImage: "wand.and.stars") }
				}
			}
		} label: {
			Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).foregroundStyle(p.text).frame(width: 44, height: 44)
		}
		.glassEffect(.regular.interactive(), in: Circle())
		.accessibilityLabel("Mais opções")
		.padding(.trailing, 16).padding(.top, 4)
	}

	private func changeCover(_ work: @escaping () async throws -> Album) {
		Task {
			do { repo.put(try await work()); repo.covers[albumID] = nil; error = nil } catch { self.error = repo.handle(error) }
		}
	}

	@ViewBuilder private var bottomBar: some View {
		if let selection {
			HStack {
				Button { self.selection = nil } label: {
					Text("Cancelar").font(Type.text(16, .bold)).foregroundStyle(p.text).padding(.horizontal, 20).frame(height: 52)
				}
				.glassEffect(.regular.interactive(), in: Capsule())
				Spacer()
				Button {
					let picked = shown.filter { selection.contains($0.id) }
					Saver.shared.save(picked)
					self.selection = nil
				} label: {
					Label(selection.isEmpty ? "Escolha fotos" : "Salvar \(selection.count)", systemImage: "arrow.down.to.line")
						.font(Type.text(16, .bold)).foregroundStyle(p.pickInk).padding(.horizontal, 20).frame(height: 52)
						.tactile(p.pick, edge: p.pickEdge)
				}
				.buttonStyle(.plain)
				.disabled(selection.isEmpty)
			}
			.padding(.horizontal, 20).padding(.bottom, 12)
		} else {
			normalBar
		}
	}

	private var normalBar: some View {
		HStack(alignment: .bottom) {
			if isTrip && copying == 0 && sending == nil {
				GlassEffectContainer {
					HStack(spacing: 0) {
						Text("Fotos").font(Type.text(15, .bold)).foregroundStyle(p.text).padding(.horizontal, 18).frame(height: 48)
							.background(.white.opacity(0.16), in: Capsule())
						NavigationLink(value: Route.roteiro(albumID)) { Text("Roteiro").font(Type.text(15, .semibold)).foregroundStyle(p.text.opacity(0.85)).padding(.horizontal, 16).frame(height: 48) }
						NavigationLink(value: Route.photoMap(albumID)) { Text("Mapa").font(Type.text(15, .semibold)).foregroundStyle(p.text.opacity(0.85)).padding(.horizontal, 16).frame(height: 48) }
					}
					.padding(4)
					.glassEffect(.regular, in: Capsule())
				}
			}
			if copying > 0 || sending != nil {
				Button { showUploads = true } label: {
				HStack(spacing: 8) {
					ProgressView().tint(p.text).scaleEffect(0.8)
					Text(copying > 0 ? "Preparando \(copying)…" : "Enviando \(sending!.done) de \(sending!.total)")
						.font(Type.text(14, .semibold)).foregroundStyle(p.text).monospacedDigit()
					Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(p.muted)
				}
				.padding(.horizontal, 16).frame(height: 48)
				}
				.buttonStyle(.plain)
				.glassEffect(.regular.interactive(), in: Capsule())
				.accessibilityHint("Mostra os envios")
			}
			Spacer()
			Button { picking = true } label: {
				Image(systemName: "plus").font(.system(size: 26, weight: .bold)).foregroundStyle(p.accentInk)
					.frame(width: 62, height: 62)
					.tactile(p.accent, edge: p.accentEdge, in: Circle())
			}
			.buttonStyle(.plain)
			.shadow(color: p.accent.opacity(0.35), radius: 15, y: 10)
			.accessibilityLabel("Adicionar fotos")
		}
		.padding(.horizontal, 20).padding(.bottom, 12)
	}

	// MARK: Work

	private func load() async {
		do { try await repo.loadAlbum(albumID); try await repo.loadFeed(albumID); error = nil } catch { self.error = repo.handle(error) }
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
			if !files.isEmpty { uploader.add(albumID, files: files) }
		}
	}
}

/// The cover, stretching when pulled down and moving at half speed when scrolled. Only this view
/// watches the scroll position.
private struct ParallaxCover: View {
	@ObservedObject var scroll: ScrollState
	let kind: AlbumKind
	let url: String?

	var body: some View {
		let y = scroll.y
		Cover(kind: kind, url: url, pixelSize: 1600)
			.scaleEffect(y < 0 ? 1 - y / 400 : 1, anchor: .bottom)
			.offset(y: y > 0 ? y * 0.5 : 0)
	}
}

/// An album's photos grouped by trip day, kept until the feed changes.
final class DayIndex {
	private var key = ""
	private var groups: [Int: [Media]] = [:]

	func items(_ all: [Media], start: Day?, end: Day?) -> [Int: [Media]] {
		let k = "\(all.count)|\(all.first?.id ?? "")|\(all.last?.id ?? "")|\(start?.iso ?? "")|\(end?.iso ?? "")|\(all.reduce(0) { $0 &+ $1.likeCount &+ $1.commentCount })"
		if k != key {
			key = k
			groups = Dictionary(grouping: all) { Trips.dayNumber(start, end, moment: $0.moment) ?? 0 }
		}
		return groups
	}
}

/// How saving to the phone is going, over the bottom of the album.
struct SaveNote: View {
	let text: String
	var body: some View {
		Text(text).font(Type.text(14, .semibold)).foregroundStyle(Ink.text)
			.padding(.horizontal, 16).frame(height: 40)
			.glassEffect(.regular, in: Capsule())
	}
}

/// The owner changes the album's name, place and dates.
struct EditAlbumView: View {
	let album: Album
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var title = ""
	@State private var place = ""
	@State private var start = Date()
	@State private var end = Date()
	@State private var hasDates = true
	@State private var busy = false
	@State private var error: String?
	@State private var newCode: String?

	var body: some View {
		NavigationStack {
			Form {
				Section {
					TextField("Nome do álbum", text: $title)
					TextField("Lugar (opcional)", text: $place)
				}
				Section {
					Toggle("Tem datas", isOn: $hasDates)
					if hasDates {
						DatePicker(album.albumKind == .trip ? "Ida" : "Dia", selection: $start, displayedComponents: .date)
						if album.albumKind == .trip { DatePicker("Volta", selection: $end, in: start..., displayedComponents: .date) }
					}
				}
				Section {
					Button("Gerar novo código de convite") { newInviteCode() }.disabled(busy)
					if let newCode { Text("Novo código: \(newCode)").font(Type.text(15, .bold)) }
				} footer: {
					Text("O código e os links compartilhados antes param de funcionar. Quem já está no álbum continua.")
				}
				if let error { Text(error).foregroundStyle(Ink.error) }
			}
			.environment(\.locale, Locale(identifier: "pt_BR"))
			.scrollContentBackground(.hidden)
			.background(Ink.bg.ignoresSafeArea())
			.navigationTitle("Editar álbum")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) {
					Button("Salvar", action: save).disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
				}
			}
		}
		.onAppear {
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
		let s = hasDates ? Day(start, in: .current).iso : nil
		let e = hasDates ? (album.albumKind == .trip ? Day(max(end, start), in: .current).iso : s) : nil
		Task {
			defer { busy = false }
			do {
				repo.put(try await API.updateAlbum(album.id, title: title.trimmingCharacters(in: .whitespaces), place: place.trimmingCharacters(in: .whitespaces), startsOn: s, endsOn: e))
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
