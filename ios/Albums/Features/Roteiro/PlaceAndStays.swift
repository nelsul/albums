import AlbumsKit
import MapKit
import PhotosUI
import SwiftUI

/// One place of the trip: what it is, links to Google Maps (photos, hours and reviews live there, for
/// free), and its photos: the album's photos taken there plus those anyone added by hand.
struct PlaceView: View {
	let albumID: String
	let placeID: String
	@Binding var roteiro: Roteiro
	let isOwner: Bool
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@Namespace private var zoom
	@State private var choosing = false
	@State private var opened: Media?
	@State private var editingNote = false
	@State private var note = ""
	@State private var error: String?
	@State private var picked: [PhotosPickerItem] = []
	@State private var uploading = 0
	@State private var removing: PlaceImage?
	@State private var deleting = false
	@State private var feedIndex = ItemIndex()

	private var place: TripPlace? { roteiro.place(placeID) }
	private var photos: [Media] {
		let feed = repo.feeds[albumID] ?? []
		return (place?.photos ?? []).compactMap { id in feedIndex.find(id, in: feed) }
	}
	/// The stops at this place (any day): "Fomos!" is marked here too, not only by swiping a stop.
	private var stops: [TripStop] { roteiro.stops.filter { $0.placeID == placeID } }

	var body: some View {
		let photos = photos
		ScrollView {
			if let place {
				VStack(alignment: .leading, spacing: 14) {
					header(place)
					Sticker(text: place.categoryLabel, fill: Ink.peach, edge: Ink.peachEdge, ink: Ink.peachInk)
					Text(place.name).font(Type.display(34)).foregroundStyle(Ink.text)
					if !place.address.isEmpty { Text(place.address).font(Type.text(15)).foregroundStyle(Ink.muted) }
					HStack(spacing: 10) {
						Link(destination: googleURL(place)) {
							Label("Ver no Google Maps", systemImage: "arrow.up.right").font(Type.text(15, .bold)).foregroundStyle(Ink.bg)
								.frame(maxWidth: .infinity, minHeight: 48).background(Ink.text, in: Capsule())
						}
						Link(destination: directionsURL(place)) {
							Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Ink.text)
								.frame(width: 48, height: 48).glassEffect(.regular.interactive(), in: Circle())
						}
						.accessibilityLabel("Como chegar")
					}
					if !place.hours.isEmpty { Label(Hours.portuguese(place.hours), systemImage: "clock").font(Type.text(14)).foregroundStyle(Ink.text) }
					daysRow
					if isOwner, let stop = stops.first {
						Button { visit(stop) } label: {
							Label(stop.visitedAt == nil ? "Fomos!" : "Fomos! · Desmarcar", systemImage: stop.visitedAt == nil ? "checkmark.circle" : "checkmark.circle.fill")
								.font(Type.text(15, .bold)).foregroundStyle(stop.visitedAt == nil ? Ink.text : Ink.mintInk)
								.frame(maxWidth: .infinity, minHeight: 48)
								.background(stop.visitedAt == nil ? Color.white.opacity(0.1) : Ink.mint, in: Capsule())
						}
						.buttonStyle(.plain)
					}
					if !place.note.isEmpty || isOwner {
						Button { if isOwner { note = place.note; editingNote = true } } label: {
							Label(place.note.isEmpty ? "Adicionar anotação" : place.note, systemImage: "text.bubble").font(Type.text(14)).foregroundStyle(Ink.text).multilineTextAlignment(.leading)
						}
						.buttonStyle(.plain).disabled(!isOwner)
					}
					if let error { Text(error).font(Type.label).foregroundStyle(Ink.error) }
					if isOwner {
						// Worked out here, on the main actor: the picker's label closure isn't.
						let title = uploading > 0 ? "Enviando \(uploading)…" : "Adicionar imagens do lugar"
						let font = Type.text(15, .bold), ink = Ink.text
						PhotosPicker(selection: $picked, maxSelectionCount: 12, matching: .images) {
							Label(title, systemImage: "photo.badge.plus")
								.font(font).foregroundStyle(ink)
								.frame(maxWidth: .infinity, minHeight: 48)
								.glassEffect(.regular.interactive(), in: Capsule())
						}
						.disabled(uploading > 0)
						Text("Imagens para ver o lugar antes de ir, como as que você salvou da internet. Ficam só no roteiro, fora da galeria do álbum.")
							.font(Type.small).foregroundStyle(Ink.muted)
					}
					HStack {
						Text("Fotos do lugar").font(Type.heading).accessibilityAddTraits(.isHeader)
						Spacer()
						Button { choosing = true } label: { Label("Adicionar", systemImage: "plus").font(Type.text(14, .bold)).padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle()) }
					}
					.padding(.top, 8)
					LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
						ForEach(photos) { m in
							Button { opened = m } label: { ProgressiveImage(media: m, full: false).aspectRatio(1, contentMode: .fit) }
								.buttonStyle(.plain)
								.matchedTransitionSource(id: m.id, in: zoom)
						}
					}
					if photos.isEmpty {
						Text("As fotos do álbum tiradas aqui aparecem sozinhas. Você também pode escolher fotos do álbum.")
							.font(Type.small).foregroundStyle(Ink.muted)
					}
				}
				.padding(16)
			}
		}
		.background(Palette.of(.trip).bg.ignoresSafeArea())
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
		.toolbar {
			if isOwner {
				ToolbarItem(placement: .topBarTrailing) {
					Menu {
						Button(role: .destructive) { deleting = true } label: { Label("Apagar lugar", systemImage: "trash") }
					} label: { Image(systemName: "ellipsis") }
					.accessibilityLabel("Mais opções")
				}
			}
		}
		.confirmationDialog("Apagar este lugar?", isPresented: $deleting, titleVisibility: .visible) {
			Button("Apagar lugar", role: .destructive) { deletePlace() }
		} message: { Text("Sai do roteiro de todos os dias, com as imagens que foram adicionadas a ele.") }
		.onChange(of: picked) { _, items in if !items.isEmpty { upload(items); picked = [] } }
		.confirmationDialog("Apagar esta imagem?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
			Button("Apagar", role: .destructive) { if let img = removing { removeImage(img) } }
		}
		.sheet(isPresented: $choosing) { AlbumPhotoChooser(albumID: albumID, already: Set(place?.photos ?? [])) { add($0) } }
		.alert("Anotação", isPresented: $editingNote) {
			TextField("Ex.: levar protetor", text: $note)
			Button("Salvar") { saveNote() }
			Button("Cancelar", role: .cancel) {}
		}
		.navigationDestination(item: $opened) { m in
			PhotoView(albumID: albumID, items: photos, start: m.id).navigationTransition(.zoom(sourceID: m.id, in: zoom))
		}
		.task { if repo.feeds[albumID] == nil { try? await repo.loadFeed(albumID) } }
	}

	/// The days the place is on. The owner puts it on days and takes it off them here.
	@ViewBuilder private var daysRow: some View {
		let on = roteiro.days(of: placeID)
		let label = on.isEmpty ? "Sem dia no roteiro" : "No roteiro: \(RoteiroDays.list(on))"
		let tripDays = Trips.days(Day(repo.album(albumID)?.startsOn), Day(repo.album(albumID)?.endsOn ?? repo.album(albumID)?.startsOn))
		if isOwner && !tripDays.isEmpty {
			Menu {
				Section("Em quais dias") {
					PlaceDayToggles(days: tripDays, on: on) { d, add in setDay(d, add) }
				}
			} label: {
				HStack {
					Label(on.isEmpty ? "Colocar num dia" : label, systemImage: on.isEmpty ? "calendar.badge.plus" : "calendar")
						.font(Type.text(15, .bold)).foregroundStyle(Ink.text).lineLimit(2).multilineTextAlignment(.leading)
					Spacer(minLength: 0)
					Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Ink.muted)
				}
				.padding(.horizontal, 18)
				.frame(maxWidth: .infinity, minHeight: 48)
				.glassEffect(.regular.interactive(), in: Capsule())
			}
			.accessibilityLabel("Dias do lugar: \(on.isEmpty ? "nenhum" : RoteiroDays.list(on))")
		} else if !on.isEmpty {
			Label(label, systemImage: "calendar").font(Type.text(14)).foregroundStyle(Ink.text)
		}
	}

	private func setDay(_ d: Day, _ add: Bool) {
		let new = add ? roteiro.adding(place: placeID, to: d) : roteiro.removing(place: placeID, from: d)
		Task {
			do { roteiro = try await API.putDay(albumID, d, new) } catch { self.error = repo.handle(error) }
		}
	}

	/// The owner's pictures of the place as a swipeable strip, else the album's first photo taken there.
	@ViewBuilder private func header(_ place: TripPlace) -> some View {
		if place.images.isEmpty {
			Cover(kind: .trip, url: photos.first?.coverURL, pixelSize: 1200)
				.frame(height: 240).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
		} else {
			TabView {
				ForEach(place.images) { img in
					Cover(kind: .trip, url: img.url, pixelSize: 1200)
						.overlay(alignment: .topTrailing) {
							if isOwner {
								Button { removing = img } label: {
									Image(systemName: "trash").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).frame(width: 44, height: 44)
								}
								.glassEffect(.regular.interactive(), in: Circle())
								.padding(10)
								.accessibilityLabel("Apagar imagem")
							}
						}
				}
			}
			.tabViewStyle(.page(indexDisplayMode: place.images.count > 1 ? .always : .never))
			.frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
		}
	}

	/// Each picked picture, shrunk to 1600 px JPEG, is sent one at a time.
	private func upload(_ items: [PhotosPickerItem]) {
		uploading = items.count
		Task {
			defer { uploading = 0 }
			for item in items {
				do {
					guard let data = try await item.loadTransferable(type: Data.self), let jpeg = await Self.jpeg(data, max: 1600) else { error = "Não deu para ler uma das imagens."; continue }
					let p = try await API.addPlaceImage(albumID, placeID, jpeg: jpeg)
					if let i = roteiro.places.firstIndex(where: { $0.id == p.id }) { roteiro.places[i] = p }
				} catch { self.error = repo.handle(error) }
				uploading -= 1
			}
		}
	}

	private func removeImage(_ img: PlaceImage) {
		Task {
			do {
				try await API.deletePlaceImage(albumID, placeID, imageID: img.id)
				if let i = roteiro.places.firstIndex(where: { $0.id == placeID }) { roteiro.places[i].images.removeAll { $0.id == img.id } }
			} catch { self.error = repo.handle(error) }
		}
	}

	/// `@concurrent`: decoding a HEIC on the main thread froze the screen for each picture.
	@concurrent nonisolated static func jpeg(_ data: Data, max: CGFloat) async -> Data? {
		guard let src = CGImageSourceCreateWithData(data as CFData, nil),
			  let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: max] as CFDictionary)
		else { return nil }
		return UIImage(cgImage: img).jpegData(compressionQuality: 0.82)
	}

	private func googleURL(_ p: TripPlace) -> URL {
		if let u = URL(string: p.link), !p.link.isEmpty { return u }
		var c = URLComponents(string: "https://www.google.com/maps/search/")!
		c.queryItems = [.init(name: "api", value: "1"), .init(name: "query", value: "\(p.name) \(p.lat),\(p.lng)")]
		return c.url!
	}

	private func directionsURL(_ p: TripPlace) -> URL {
		var c = URLComponents(string: "https://www.google.com/maps/dir/")!
		c.queryItems = [.init(name: "api", value: "1"), .init(name: "destination", value: "\(p.lat),\(p.lng)")]
		return c.url!
	}

	private func add(_ ids: [String]) {
		Task {
			do {
				for id in ids { try await API.addPlacePhoto(albumID, placeID, mediaID: id) }
				roteiro = try await API.roteiro(albumID)
			} catch { self.error = repo.handle(error) }
		}
	}

	private func saveNote() {
		Task {
			do {
				let p = try await API.updatePlace(albumID, placeID, PlaceInput(note: note))
				if let i = roteiro.places.firstIndex(where: { $0.id == p.id }) { roteiro.places[i] = p }
			} catch { self.error = repo.handle(error) }
		}
	}

	private func visit(_ s: TripStop) {
		let on = s.visitedAt == nil
		Task {
			do { try await API.setVisited(albumID, s.id, on); roteiro = try await API.roteiro(albumID) } catch { if let msg = repo.handle(error) { self.error = msg } }
		}
	}

	private func deletePlace() {
		Task {
			do { try await API.deletePlace(albumID, placeID); roteiro = try await API.roteiro(albumID); dismiss() } catch { self.error = repo.handle(error) }
		}
	}
}

/// Pick some of the album's photos (the ones not in the place yet).
private struct AlbumPhotoChooser: View {
	let albumID: String
	let already: Set<String>
	let done: ([String]) -> Void
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var picked: Set<String> = []

	var body: some View {
		NavigationStack {
			ScrollView {
				let choices = (repo.feeds[albumID] ?? []).filter { !already.contains($0.id) && !$0.isPending }
				LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 4), spacing: 2) {
					ForEach(choices) { m in
						let on = picked.contains(m.id)
						Button { if on { picked.remove(m.id) } else { picked.insert(m.id) } } label: {
							ProgressiveImage(media: m, full: false).aspectRatio(1, contentMode: .fit)
								.overlay(alignment: .topTrailing) {
									Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundStyle(on ? Ink.butter : .white).padding(5).shadow(radius: 2)
								}
						}
						.buttonStyle(.plain)
						.accessibilityAddTraits(on ? .isSelected : [])
					}
				}
			}
			.navigationTitle("Fotos do álbum")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) { Button("Adicionar \(picked.count)") { done(Array(picked)); dismiss() }.disabled(picked.isEmpty) }
			}
		}
	}
}

/// Where people sleep. Everyone sees it; the owner adds and changes stays.
struct StaysSheet: View {
	let albumID: String
	let roteiro: Roteiro
	let isOwner: Bool
	let near: CLLocationCoordinate2D
	let changed: (Roteiro) -> Void
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var editing: TripStay?
	@State private var creating = false

	var body: some View {
		NavigationStack {
			List {
				if roteiro.stays.isEmpty { Text("Nenhuma hospedagem ainda.").foregroundStyle(Ink.muted) }
				ForEach(roteiro.stays) { s in
					let row = HStack(spacing: 12) {
						Image(systemName: "house.fill").foregroundStyle(Ink.mint)
						VStack(alignment: .leading, spacing: 2) {
							Text(s.name).font(Type.text(16, .bold)).foregroundStyle(Ink.text)
							Text([s.kindLabel, nights(s)].filter { !$0.isEmpty }.joined(separator: " · ")).font(Type.small).foregroundStyle(Ink.muted)
						}
					}
					// The others read it in full colors (a disabled row looked broken); the owner taps to change it.
					if isOwner {
						Button { editing = s } label: { row }
					} else if let url = URL(string: s.link), !s.link.isEmpty {
						Link(destination: url) { row }
					} else {
						row
					}
				}
			}
			.navigationTitle("Hospedagens")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
				if isOwner { ToolbarItem(placement: .primaryAction) { Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("Adicionar hospedagem") } }
			}
			.sheet(isPresented: $creating) { StayEditor(albumID: albumID, stay: nil, near: near) { changed($0) } }
			.sheet(item: $editing) { s in StayEditor(albumID: albumID, stay: s, near: near) { changed($0) } }
		}
	}

	private func nights(_ s: TripStay) -> String {
		let f = { (iso: String?) -> String in Trips.range(Day(iso), nil) }
		switch (s.checkIn, s.checkOut) {
		case (let i?, let o?): return "\(f(i)) → \(f(o))"
		case (let i?, nil): return "desde \(f(i))"
		case (nil, let o?): return "até \(f(o))"
		default: return ""
		}
	}
}

/// A house, hotel or Airbnb: where it is, the nights, and who sleeps there.
private struct StayEditor: View {
	let albumID: String
	let stay: TripStay?
	let near: CLLocationCoordinate2D
	let changed: (Roteiro) -> Void
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var kind = "airbnb"
	@State private var name = ""
	@State private var spot: PlaceResult?
	@State private var hasIn = true
	@State private var checkIn = Date()
	@State private var hasOut = true
	@State private var checkOut = Date()
	@State private var guests: Set<String> = []
	@State private var members: [Member] = []
	@State private var finding = false
	@State private var busy = false
	@State private var error: String?
	@State private var confirmingDelete = false

	var body: some View {
		NavigationStack {
			Form {
				Picker("Tipo", selection: $kind) { Text("Casa").tag("casa"); Text("Hotel").tag("hotel"); Text("Airbnb").tag("airbnb") }
					.pickerStyle(.segmented)
				Section("Onde") {
					Button { finding = true } label: {
						VStack(alignment: .leading, spacing: 2) {
							Text(spot?.name ?? "Escolher o lugar").foregroundStyle(Ink.text)
							if let d = spot?.detail, !d.isEmpty { Text(d).font(Type.small).foregroundStyle(Ink.muted) }
						}
					}
					TextField("Nome (ex.: Airbnb da Lagoa)", text: $name)
				}
				Section("Noites") {
					Toggle("Entrada", isOn: $hasIn)
					if hasIn { DatePicker("Dia da entrada", selection: $checkIn, displayedComponents: .date) }
					Toggle("Saída", isOn: $hasOut)
					if hasOut { DatePicker("Dia da saída", selection: $checkOut, in: (hasIn ? checkIn : .distantPast)..., displayedComponents: .date) }
				}
				Section {
					ForEach(members) { m in
						Button { if guests.contains(m.id) { guests.remove(m.id) } else { guests.insert(m.id) } } label: {
							HStack {
								Avatar(person: m.person, size: 32)
								Text(m.name).foregroundStyle(Ink.text)
								Spacer()
								if guests.contains(m.id) { Image(systemName: "checkmark").foregroundStyle(Ink.mint) }
							}
						}
					}
				} header: { Text("Quem fica aqui") } footer: { Text("O roteiro de cada um começa e termina onde ele dorme. Ninguém marcado: vale para todos.") }
				if let error { Text(error).foregroundStyle(Ink.error) }
				if stay != nil { Button("Apagar hospedagem", role: .destructive) { confirmingDelete = true } }
			}
			.environment(\.locale, Locale(identifier: "pt_BR"))
			.tint(Ink.mint)
			// Short: between Cancelar and Salvar on a 4.7" iPhone "Nova hospedagem" was cut.
			.navigationTitle("Hospedagem")
			.confirmationDialog("Apagar esta hospedagem?", isPresented: $confirmingDelete, titleVisibility: .visible) {
				Button("Apagar hospedagem", role: .destructive, action: delete)
			} message: { Text("Sai do roteiro de todo mundo.") }
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) { Button("Salvar", action: save).disabled(busy || spot == nil || name.trimmingCharacters(in: .whitespaces).isEmpty) }
			}
			.sheet(isPresented: $finding) {
				NavigationStack {
					PlacePicker(near: near) { r in spot = r; if name.isEmpty { name = r.name }; finding = false }
						.navigationTitle("Onde fica").navigationBarTitleDisplayMode(.inline)
						.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { finding = false } } }
				}
			}
		}
		.task {
			members = (try? await API.members(albumID)) ?? []
			if let s = stay {
				kind = s.kind; name = s.name
				spot = PlaceResult(name: s.name, detail: s.address, lat: s.lat, lng: s.lng, link: s.link)
				guests = Set(s.guests)
				if let d = Day(s.checkIn) { checkIn = date(d) } else { hasIn = false }
				if let d = Day(s.checkOut) { checkOut = date(d) } else { hasOut = false }
			} else if let a = repo.album(albumID) {
				if let d = Day(a.startsOn) { checkIn = date(d) }
				if let d = Day(a.endsOn) { checkOut = date(d) }
			}
		}
	}

	private func date(_ d: Day) -> Date { Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date() }

	private func save() {
		guard let spot else { return }
		busy = true; error = nil
		let input = StayInput(kind: kind, name: name.trimmingCharacters(in: .whitespaces), address: spot.detail, lat: spot.lat, lng: spot.lng, link: spot.link ?? "",
			checkIn: hasIn ? Day(checkIn, in: .current).iso : "", checkOut: hasOut ? Day(checkOut, in: .current).iso : "", guests: Array(guests))
		Task {
			defer { busy = false }
			do {
				if let stay { _ = try await API.updateStay(albumID, stay.id, input) } else { _ = try await API.addStay(albumID, input) }
				changed(try await API.roteiro(albumID))
				dismiss()
			} catch { self.error = repo.handle(error) }
		}
	}

	private func delete() {
		guard let stay else { return }
		Task {
			do { try await API.deleteStay(albumID, stay.id); changed(try await API.roteiro(albumID)); dismiss() } catch { self.error = repo.handle(error) }
		}
	}
}
