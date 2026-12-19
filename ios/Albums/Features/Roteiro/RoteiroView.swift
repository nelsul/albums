import AlbumsKit
import MapKit
import SwiftUI

/// A trip's itinerary, one day at a time: the day's map on top (the stay, the numbered stops, the
/// route between them, the way back dotted) and the day's list below. Before the days, "Lugares":
/// every place of the trip, those on no day yet first, each put on days or taken off them from there.
/// Only the owner changes it and marks "Fomos!"; the others see it. Everything is free: OpenStreetMap
/// places, Apple's map and routes, and links that open Google Maps.
struct RoteiroView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@State private var roteiro: Roteiro?
	@State private var day: Day?
	/// The trip's places (the "Lugares" ticket) instead of a day.
	@State private var showingPlaces = false
	/// A stop going to another day (the swipe's "Mudar de dia" asks which).
	@State private var moving: TripStop?
	@State private var deletingPlace: TripPlace?
	@State private var routes: [MKRoute] = []
	@State private var adding = false
	@State private var stays = false
	@State private var openPlace: TripPlace?
	@State private var error: String?
	@State private var target = MapTarget()
	@State private var height: CGFloat = 667
	@ObservedObject private var tuning = Tuning.shared
	/// Routes already asked for, by their points: going back to a day doesn't ask Apple again.
	@State private var routeCache: [String: [MKRoute]] = [:]
	/// Thumbnails of places whose photo isn't in the loaded album (fetched one by one, not the whole feed).
	@State private var thumbs: [String: String] = [:]
	@State private var feedIndex = ItemIndex()
	@State private var removing: TripStop?

	private var album: Album? { repo.album(albumID) }
	private var isOwner: Bool { album?.isOwner == true }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private var days: [Day] { Trips.days(start, end) }
	private var p: Palette { .of(.trip) }

	private var stops: [TripStop] { showingPlaces ? [] : day.flatMap { roteiro?.stops(on: $0) } ?? [] }
	private var dayStays: (morning: TripStay?, night: TripStay?) {
		guard let roteiro, let day, !showingPlaces else { return (nil, nil) }
		return roteiro.stays(of: repo.me?.id, on: day)
	}
	/// The day's points in order: the morning stay, the stops with places, the night stay. None for
	/// the trip's places: no route, the map frames them all.
	private var points: [CLLocationCoordinate2D] {
		var out: [CLLocationCoordinate2D] = []
		if let s = dayStays.morning { out.append(.init(latitude: s.lat, longitude: s.lng)) }
		for s in stops { if let pl = roteiro?.place(s.placeID) { out.append(.init(latitude: pl.lat, longitude: pl.lng)) } }
		if let s = dayStays.night { out.append(.init(latitude: s.lat, longitude: s.lng)) }
		return out
	}

	var body: some View {
		VStack(spacing: 0) {
			// A share of the screen, not a fixed 340 pt: on a 4.7" iPhone the day's list keeps room. No
			// map with maps turned off (Perfil › Desempenho): the day's list takes the screen.
			if tuning.maps { map.frame(height: min(max(height * 0.38, 200), 340)) }
			list
		}
		.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
		.background(p.bg.ignoresSafeArea())
		.navigationTitle("Roteiro")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
		.toolbar {
			if isOwner && !showingPlaces && stops.count > 1 { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					if let url = googleRoute { Link(destination: url) { Label("Rota do dia no Google Maps", systemImage: "arrow.triangle.turn.up.right.diamond") } }
					Button { stays = true } label: { Label("Hospedagem", systemImage: "house") }
				} label: { Image(systemName: "ellipsis") }
				.accessibilityLabel("Mais opções")
			}
		}
		.overlay(alignment: .bottomTrailing) {
			if isOwner, showingPlaces || day != nil {
				Button { adding = true } label: {
					Image(systemName: "plus").font(.system(size: 26, weight: .bold)).foregroundStyle(p.accentInk)
						.frame(width: 62, height: 62).tactile(p.accent, edge: p.accentEdge, in: Circle())
				}
				.buttonStyle(.plain)
				.accessibilityLabel(showingPlaces ? "Adicionar lugar" : "Adicionar parada")
				.padding(20)
			}
		}
		.sheet(isPresented: $adding) {
			if let roteiro {
				AddStopSheet(albumID: albumID, day: showingPlaces ? nil : day, days: days, roteiro: roteiro, near: center) { new in self.roteiro = new }
			}
		}
		.sheet(isPresented: $stays) {
			if let roteiro { StaysSheet(albumID: albumID, roteiro: roteiro, isOwner: isOwner, near: center) { self.roteiro = $0 } }
		}
		.destination(item: $openPlace) { pl in
			PlaceView(albumID: albumID, placeID: pl.id, roteiro: Binding(get: { roteiro ?? Roteiro() }, set: { roteiro = $0 }), isOwner: isOwner)
		}
		.task {
			if day == nil { day = start.flatMap { s in Trips.today(start, end).map { s.adding(days: $0 - 1) } } ?? days.first }
			// A trip without dates has no days: only its places.
			if day == nil { showingPlaces = true }
			await load()
		}
		.task(id: routeKey) { await route() }
		.refreshable { await load() }
		.confirmationDialog("Tirar esta parada do dia?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
			Button("Tirar do dia", role: .destructive) { if let s = removing { remove(s) } }
		} message: { Text("O lugar continua nos Lugares da viagem.") }
		.confirmationDialog("Mudar para qual dia?", isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } }), titleVisibility: .visible) {
			if let s = moving {
				ForEach(Array(days.enumerated()), id: \.offset) { i, d in
					if d.iso != s.day { Button(RoteiroDays.name(d, i)) { move(s, to: d) } }
				}
			}
		}
		.confirmationDialog("Apagar este lugar?", isPresented: Binding(get: { deletingPlace != nil }, set: { if !$0 { deletingPlace = nil } }), titleVisibility: .visible) {
			Button("Apagar lugar", role: .destructive) { if let pl = deletingPlace { deletePlace(pl) } }
		} message: { Text("Sai do roteiro de todos os dias, com as imagens que foram adicionadas a ele.") }
	}

	// MARK: Map

	private var map: some View {
		MapCanvas(pins: pins, lines: lines, target: target)
			// At the top: at the bottom it covered Maps' "Legal" once the text grew.
			.overlay(alignment: .topTrailing) {
				Text("Lugares © OpenStreetMap").font(Type.text(11, .medium, maxScale: 1.0)).foregroundStyle(.secondary).padding(6)
			}
	}

	/// The stays (a green house), then the trip's places or the day's numbered stops, each with its name.
	private var pins: [MapPin] {
		var out = mapStays.map { s in
			MapPin(id: "stay-\(s.id)", coordinate: .init(latitude: s.lat, longitude: s.lng), title: s.name, size: CGSize(width: 34, height: 34)) {
				Image(systemName: "house.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.mintInk)
					.frame(width: 34, height: 34).background(Ink.mint, in: Circle()).overlay(Circle().stroke(p.bg, lineWidth: 3))
					.accessibilityLabel("Hospedagem: \(s.name)")
			}
		}
		if showingPlaces {
			out += (roteiro?.places ?? []).map { pl in
				let url = thumb(pl)
				return MapPin(id: "place-\(pl.id)", coordinate: .init(latitude: pl.lat, longitude: pl.lng), title: pl.name, size: CGSize(width: 52, height: 52), stamp: url ?? "") {
					Button { openPlace = pl } label: { PlaceThumb(url: url, size: 40) { EmptyView() } }.buttonStyle(.plain).accessibilityLabel(pl.name)
				}
			}
		} else {
			out += numbered.map { item in
				let url = thumb(item.place), visited = item.stop.visitedAt != nil
				return MapPin(id: "stop-\(item.stop.id)", coordinate: .init(latitude: item.place.lat, longitude: item.place.lng), title: item.place.name,
					size: CGSize(width: 62, height: 62), stamp: "\(item.n)|\(visited)|\(url ?? "")") {
					Button { openPlace = item.place } label: {
						PlaceThumb(url: url, size: 44) { pin(item.n, visited: visited).scaleEffect(0.8) }
					}
					.buttonStyle(.plain)
					.accessibilityLabel("Parada \(item.n): \(item.place.name)")
				}
			}
		}
		return out
	}

	/// The streets between the day's points (the way back to the stay dotted), or straight dotted lines
	/// while Apple's routes load or when they fail.
	private var lines: [MapLine] {
		if routes.isEmpty {
			let pts = points
			guard pts.count > 1 else { return [] }
			return [MapLine(id: "straight-\(routeKey)", polyline: MKPolyline(coordinates: pts, count: pts.count), color: UIColor(p.accent).withAlphaComponent(0.7), width: 3, dotted: true)]
		}
		return routes.enumerated().map { i, r in
			MapLine(id: "route-\(routeKey)-\(i)", polyline: r.polyline, color: UIColor(p.accent), dotted: i == routes.count - 1 && dayStays.night != nil && routes.count > 1)
		}
	}

	/// The day's stays (where we wake and where we sleep), or every stay with the trip's places.
	private var mapStays: [TripStay] {
		if showingPlaces { return roteiro?.stays ?? [] }
		let (m, n) = dayStays
		return [m, n].compactMap { $0 }.reduce(into: []) { out, s in if !out.contains(where: { $0.id == s.id }) { out.append(s) } }
	}

	private var numbered: [(n: Int, stop: TripStop, place: TripPlace)] {
		var n = 0
		return stops.compactMap { s in
			guard let pl = roteiro?.place(s.placeID) else { return nil }
			n += 1
			return (n, s, pl)
		}
	}

	private func pin(_ n: Int, visited: Bool) -> some View {
		Text("\(n)").font(Type.text(14, .heavy, maxScale: 1.2)).foregroundStyle(visited ? Ink.mintInk : p.accentInk)
			.frame(width: 30, height: 30).background(visited ? Ink.mint : p.accent, in: Circle())
			.overlay(Circle().stroke(p.bg, lineWidth: 3))
	}

	/// The day's points, and whether the trip's places are in (a day without stops is framed on them,
	/// so it's worked out again once the Roteiro arrives).
	private var routeKey: String {
		points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: "|") + "#\(roteiro?.places.count ?? -1),\(roteiro?.stays.count ?? -1)"
	}

	/// Street routes between consecutive points, from Apple's free directions, all asked at once and
	/// kept per day. Straight dotted lines stand in while they load or if they fail.
	private func route() async {
		let pts = points
		let key = routeKey
		guard pts.count > 1 else {
			routes = []
			// One place: the neighborhood around it, not a street. None: the trip's places and stays (not
			// the whole continent).
			if let one = pts.first {
				target.show(MKCoordinateRegion(center: one, latitudinalMeters: 8000, longitudinalMeters: 8000))
			} else {
				target.show(tripRegion)
			}
			return
		}
		target.show(nil)
		if let hit = routeCache[key] { routes = hit; return }
		routes = []
		let found = await withTaskGroup(of: (Int, RouteBox).self) { group in
			for i in 1..<pts.count {
				let from = pts[i - 1], to = pts[i]
				group.addTask {
					let req = MKDirections.Request()
					req.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
					req.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
					req.transportType = .automobile
					return (i, RouteBox(route: try? await MKDirections(request: req).calculate().routes.first))
				}
			}
			var out: [Int: MKRoute] = [:]
			for await (i, r) in group { if let r = r.route { out[i] = r } }
			return out
		}
		// Every leg or none: a route with a hole would draw a jump.
		guard !Task.isCancelled, found.count == pts.count - 1 else { return }
		let out = (1..<pts.count).compactMap { found[$0] }
		routeCache[key] = out
		routes = out
	}

	/// The day in Google Maps: from the morning stay, through the stops, to the night stay.
	private var googleRoute: URL? {
		let pts = points
		guard pts.count >= 2 else { return nil }
		func s(_ c: CLLocationCoordinate2D) -> String { "\(c.latitude),\(c.longitude)" }
		var c = URLComponents(string: "https://www.google.com/maps/dir/")!
		c.queryItems = [.init(name: "api", value: "1"), .init(name: "origin", value: s(pts.first!)), .init(name: "destination", value: s(pts.last!))]
		if pts.count > 2 { c.queryItems!.append(.init(name: "waypoints", value: pts.dropFirst().dropLast().map(s).joined(separator: "|"))) }
		return c.url
	}

	/// Around all the trip's places and stays, for a day without stops.
	private var tripRegion: MKCoordinateRegion? {
		let all = (roteiro?.places.map { ($0.lat, $0.lng) } ?? []) + (roteiro?.stays.map { ($0.lat, $0.lng) } ?? [])
		guard let lat0 = all.map(\.0).min(), let lat1 = all.map(\.0).max(), let lng0 = all.map(\.1).min(), let lng1 = all.map(\.1).max() else { return nil }
		return MKCoordinateRegion(center: .init(latitude: (lat0 + lat1) / 2, longitude: (lng0 + lng1) / 2),
			span: MKCoordinateSpan(latitudeDelta: max((lat1 - lat0) * 1.4, 0.05), longitudeDelta: max((lng1 - lng0) * 1.4, 0.05)))
	}

	/// Where to look for places: the trip's places and stays, or the middle of Brazil.
	private var center: CLLocationCoordinate2D {
		let all = (roteiro?.places.map { ($0.lat, $0.lng) } ?? []) + (roteiro?.stays.map { ($0.lat, $0.lng) } ?? [])
		guard !all.isEmpty else { return .init(latitude: -15.78, longitude: -47.93) }
		return .init(latitude: all.map(\.0).reduce(0, +) / Double(all.count), longitude: all.map(\.1).reduce(0, +) / Double(all.count))
	}

	// MARK: List

	private var list: some View {
		List {
			Section {
				tickets
				if let error { Text(error).foregroundStyle(Ink.error).listRowBackground(Color.clear) }
			}
			if roteiro == nil && error == nil {
				ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear).accessibilityLabel("Carregando o roteiro")
			} else if showingPlaces {
				placesSection
			} else {
				daySection
			}
		}
		.listStyle(.plain)
		.scrollContentBackground(.hidden)
		// The + floats over the list's end: the last stop scrolls clear of it.
		.safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: isOwner ? 96 : 16).allowsHitTesting(false) }
	}

	/// "Lugares" stays put on the left (the days scroll to today and would hide it), then the days.
	private var tickets: some View {
		HStack(spacing: 8) {
			let count = roteiro?.places.count ?? 0
			Button { withAnimation(.snappy) { showingPlaces = true } } label: {
				ticket(top: "LUGARES", bottom: roteiro == nil ? "–" : "\(count)", on: showingPlaces)
			}
			.buttonStyle(.plain)
			.accessibilityLabel(count == 1 ? "Lugares da viagem, 1 lugar" : "Lugares da viagem, \(count) lugares")
			.accessibilityAddTraits(showingPlaces ? .isSelected : [])
			if !days.isEmpty {
				Capsule().fill(p.text.opacity(0.18)).frame(width: 2, height: 32).accessibilityHidden(true)
				ScrollViewReader { proxy in
					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: 8) {
							ForEach(Array(days.enumerated()), id: \.offset) { i, d in
								let on = !showingPlaces && d == day
								let today = d == Day(Date(), in: .current)
								Button { withAnimation(.snappy) { day = d; showingPlaces = false } } label: {
									ticket(top: today ? "HOJE" : d.weekdayShort, bottom: d.short, on: on)
								}
								.buttonStyle(.plain)
								.accessibilityLabel("\(today ? "Hoje, dia" : "Dia") \(i + 1), \(d.weekdayName), \(d.spoken)")
								.accessibilityAddTraits(on ? .isSelected : [])
								.id(d)
							}
						}
					}
					.task(id: day) { if let day { withAnimation { proxy.scrollTo(day, anchor: UnitPoint(x: 0.3, y: 0.5)) } } }
				}
			}
		}
		.listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
		.listRowBackground(Color.clear)
	}

	private func ticket(top: String, bottom: String, on: Bool) -> some View {
		VStack(spacing: 2) {
			Text(top).font(Type.text(11, .heavy, maxScale: 1.3)).tracking(0.8)
			Text(bottom).font(Type.text(15, .heavy, maxScale: 1.3)).monospacedDigit()
		}
		.lineLimit(1).fixedSize()
		.foregroundStyle(on ? p.pickInk : p.text)
		.padding(.horizontal, 6)
		.frame(minWidth: 60, minHeight: 52)
		.background(on ? p.pick : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
	}

	// MARK: Places

	/// Every place of the trip: those on no day first (still to plan), then by their first day and
	/// their order in it.
	private var tripPlaces: [TripPlace] {
		guard let roteiro else { return [] }
		var order: [String: Int] = [:]
		for (i, s) in roteiro.stops.enumerated() { if let id = s.placeID, order[id] == nil { order[id] = i } }
		let waiting = roteiro.places.filter { order[$0.id] == nil }
		return waiting + roteiro.places.filter { order[$0.id] != nil }.sorted { order[$0.id]! < order[$1.id]! }
	}

	private var placesSection: some View {
		let all = tripPlaces
		let waiting = all.filter { roteiro?.days(of: $0.id).isEmpty ?? true }.count
		return Section {
			ForEach(all) { placeRow($0) }
			if all.isEmpty {
				Text(isOwner ? "Nenhum lugar ainda. Toque em + para guardar lugares e depois colocá-los nos dias." : "Nenhum lugar ainda.")
					.font(Type.body).foregroundStyle(p.muted).listRowBackground(Color.clear)
			}
		} header: {
			VStack(alignment: .leading, spacing: 2) {
				Text("Lugares da viagem").font(Type.heading).foregroundStyle(p.text)
				if !all.isEmpty {
					Text([all.count == 1 ? "1 lugar" : "\(all.count) lugares", waiting == 0 ? "" : waiting == 1 ? "1 sem dia" : "\(waiting) sem dia"]
						.filter { !$0.isEmpty }.joined(separator: " · "))
						.font(Type.small).foregroundStyle(p.muted)
				}
			}
			.textCase(nil)
		}
	}

	private func placeRow(_ pl: TripPlace) -> some View {
		let on = roteiro?.days(of: pl.id) ?? []
		let went = roteiro?.stops.contains { $0.placeID == pl.id && $0.visitedAt != nil } ?? false
		return HStack(spacing: 4) {
			Button { openPlace = pl } label: {
				HStack(spacing: 12) {
					PlaceThumb(url: thumb(pl), size: 54) { EmptyView() }
					VStack(alignment: .leading, spacing: 2) {
						Text(pl.name).font(Type.text(15, .bold)).foregroundStyle(p.text).lineLimit(2)
						Text(([went ? "Fomos!" : "", pl.categoryLabel] + [on.isEmpty ? "Sem dia" : RoteiroDays.list(on)]).filter { !$0.isEmpty }.joined(separator: " · "))
							.font(Type.small).foregroundStyle(went ? Ink.mint : on.isEmpty ? Ink.peach : p.muted).lineLimit(1)
					}
					Spacer(minLength: 0)
				}
				.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			if isOwner && !days.isEmpty {
				Menu { placeMenu(pl, on: on) } label: {
					Image(systemName: on.isEmpty ? "calendar.badge.plus" : "calendar").font(.system(size: 18, weight: .semibold)).foregroundStyle(p.accent)
						.frame(width: 44, height: 44).contentShape(Rectangle())
				}
				.accessibilityLabel("Dias de \(pl.name)")
			}
		}
		.listRowBackground(Color.clear)
		.contextMenu { if isOwner { placeMenu(pl, on: on) } }
	}

	/// The trip's days, ticked where the place is (a tap puts it on the day or takes it off), and delete.
	@ViewBuilder private func placeMenu(_ pl: TripPlace, on: [Day]) -> some View {
		if !days.isEmpty {
			Section("Em quais dias") {
				PlaceDayToggles(days: days, on: on) { d, add in setPlace(pl, on: d, add) }
			}
		}
		Button(role: .destructive) { deletingPlace = pl } label: { Label("Apagar lugar", systemImage: "trash") }
	}

	private var daySection: some View {
			Section {
				if let s = dayStays.morning { stayRow(s, prefix: "Saída") }
				let numbered = numbered
				ForEach(stops) { s in stopRow(s, n: numbered.first { $0.stop.id == s.id }?.n).moveDisabled(!isOwner).deleteDisabled(!isOwner) }
					.onMove(perform: move)
					.onDelete(perform: delete)
				if stops.isEmpty && roteiro != nil {
					Text(isOwner ? "Nada neste dia ainda. Toque em + para adicionar uma parada." : "Nada neste dia ainda.")
						.font(Type.body).foregroundStyle(p.muted).listRowBackground(Color.clear)
				}
				if let s = dayStays.night { stayRow(s, prefix: s.id == dayStays.morning?.id ? "Volta" : "Dormir") }
			} header: {
				if let day {
					VStack(alignment: .leading, spacing: 2) {
						let title = roteiro?.title(of: day) ?? ""
						Text(title.isEmpty ? dayTitle(day) : title).font(Type.heading).foregroundStyle(p.text)
						if !title.isEmpty { Text(dayTitle(day)).font(Type.small).foregroundStyle(p.muted) }
					}
					.textCase(nil)
				}
			}
	}

	private func stayRow(_ s: TripStay, prefix: String) -> some View {
		HStack(spacing: 12) {
			Image(systemName: "house.fill").foregroundStyle(Ink.mint).frame(width: 30)
			Text("\(prefix) · \(s.name)").font(Type.text(14, .semibold)).foregroundStyle(p.text.opacity(0.85))
		}
		.listRowBackground(Color.clear)
	}

	private func stopRow(_ s: TripStop, n: Int?) -> some View {
		let place = roteiro?.place(s.placeID)
		return Button { if let place { openPlace = place } } label: {
			HStack(spacing: 12) {
				if let place {
					PlaceThumb(url: thumb(place), size: 54) { if let n { pin(n, visited: s.visitedAt != nil).scaleEffect(0.8) } }
				} else {
					Image(systemName: "circle.dotted").frame(width: 54)
				}
				VStack(alignment: .leading, spacing: 2) {
					Text(place?.name ?? s.label).font(Type.text(15, .bold)).foregroundStyle(p.text)
					Text(subtitle(s, place)).font(Type.small).foregroundStyle(s.visitedAt != nil ? Ink.mint : p.muted).lineLimit(1)
				}
				Spacer()
				Text(s.time).font(Type.text(14, .bold)).foregroundStyle(p.text)
			}
		}
		.buttonStyle(.plain)
		.listRowBackground(Color.clear)
		.swipeActions(edge: .leading) {
			if isOwner {
				Button(s.visitedAt == nil ? "Fomos!" : "Desmarcar") { visit(s) }.tint(Ink.mint)
			}
		}
		// A full swipe no longer removes a stop by accident: the button asks first.
		.swipeActions(edge: .trailing, allowsFullSwipe: false) {
			if isOwner {
				// Red like the system's delete (the app's white tint made it white on white).
				Button("Tirar", role: .destructive) { removing = s }.tint(.red)
				if days.count > 1 { Button("Mudar de dia") { moving = s }.tint(p.accentEdge) }
			}
		}
		// The same actions without swiping (holding the row).
		.contextMenu {
			if isOwner {
				Button { visit(s) } label: { Label(s.visitedAt == nil ? "Fomos!" : "Desmarcar “Fomos!”", systemImage: "checkmark.circle") }
				if days.count > 1 {
					Menu {
						ForEach(Array(days.enumerated()), id: \.offset) { i, d in
							if d.iso != s.day { Button(RoteiroDays.name(d, i)) { move(s, to: d) } }
						}
					} label: { Label("Mudar de dia", systemImage: "calendar") }
				}
				Button(role: .destructive) { removing = s } label: { Label("Tirar do dia", systemImage: "minus.circle") }
			}
		}
	}

	private func subtitle(_ s: TripStop, _ place: TripPlace?) -> String {
		var parts: [String] = []
		if s.visitedAt != nil { parts.append("Fomos!") }
		if let place { parts.append(place.categoryLabel) }
		if !s.transport.isEmpty { parts.append(s.transportLabel) }
		if let place, !place.photos.isEmpty { parts.append(place.photos.count == 1 ? "1 foto" : "\(place.photos.count) fotos") }
		return parts.joined(separator: " · ")
	}

	private static let dayFormat: DateFormatter = {
		let f = DateFormatter()
		f.locale = Locale(identifier: "pt_BR")
		f.dateFormat = "EEEE, d 'de' MMMM"
		return f
	}()

	private func dayTitle(_ d: Day) -> String {
		let date = Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date()
		let s = Self.dayFormat.string(from: date)
		return s.prefix(1).uppercased() + s.dropFirst()
	}

	// MARK: Work

	private func load() async {
		do { roteiro = try await API.roteiro(albumID); error = nil } catch { if let msg = repo.handle(error) { self.error = msg } }
		// Places without their own pictures show one of their photos: from the album if it's loaded,
		// else just those photos (it used to load the whole album for a few thumbnails).
		let feed = repo.feeds[albumID] ?? []
		let missing = (roteiro?.places ?? []).compactMap { pl -> (String, String)? in
			guard pl.images.isEmpty, thumbs[pl.id] == nil, let first = pl.photos.first, feedIndex.find(first, in: feed) == nil else { return nil }
			return (pl.id, first)
		}
		guard !missing.isEmpty else { return }
		let found = await withTaskGroup(of: (String, String)?.self) { group in
			for (placeID, mediaID) in missing.prefix(30) {
				group.addTask { (try? await API.media(mediaID)).map { (placeID, $0.gridURL) } }
			}
			var out: [String: String] = [:]
			for await hit in group { if let (k, v) = hit { out[k] = v } }
			return out
		}
		thumbs.merge(found) { _, new in new }
	}

	/// A place's picture: the first one the owner added, else the album's first photo taken there.
	private func thumb(_ place: TripPlace) -> String? {
		if let url = place.images.first?.url { return url }
		let feed = repo.feeds[albumID] ?? []
		return place.photos.lazy.compactMap { id in feedIndex.find(id, in: feed)?.gridURL }.first ?? thumbs[place.id]
	}

	private func save(_ new: [TripStop]) {
		guard let day else { return }
		Task {
			do { roteiro = try await API.putDay(albumID, day, new.map(StopInput.init)) } catch { self.error = repo.handle(error); await load() }
		}
	}

	private func move(_ from: IndexSet, _ to: Int) {
		var s = stops
		s.move(fromOffsets: from, toOffset: to)
		if let day { roteiro?.stops = (roteiro?.stops.filter { $0.day != day.iso } ?? []) + s }
		save(s)
	}

	private func remove(_ stop: TripStop) {
		guard let i = stops.firstIndex(where: { $0.id == stop.id }) else { return }
		delete(IndexSet(integer: i))
	}

	private func delete(_ at: IndexSet) {
		var s = stops
		s.remove(atOffsets: at)
		if let day { roteiro?.stops = (roteiro?.stops.filter { $0.day != day.iso } ?? []) + s }
		save(s)
	}

	private func visit(_ s: TripStop) {
		let on = s.visitedAt == nil
		Task {
			do { try await API.setVisited(albumID, s.id, on); await load() } catch { self.error = repo.handle(error) }
		}
	}

	/// The stop goes to another day, by its time, with its "Fomos!"; it leaves this day at once.
	private func move(_ s: TripStop, to d: Day) {
		guard let new = roteiro?.moving(s, to: d) else { return }
		withAnimation { roteiro?.stops.removeAll { $0.id == s.id } }
		Task {
			do { roteiro = try await API.putDay(albumID, d, new) } catch { self.error = repo.handle(error); await load() }
		}
	}

	/// A place put on a day (at its end) or taken off it.
	private func setPlace(_ pl: TripPlace, on d: Day, _ add: Bool) {
		guard let r = roteiro else { return }
		let new = add ? r.adding(place: pl.id, to: d) : r.removing(place: pl.id, from: d)
		Task {
			do { roteiro = try await API.putDay(albumID, d, new) } catch { self.error = repo.handle(error); await load() }
		}
	}

	private func deletePlace(_ pl: TripPlace) {
		withAnimation { roteiro?.places.removeAll { $0.id == pl.id } }
		Task {
			do { try await API.deletePlace(albumID, pl.id) } catch { self.error = repo.handle(error) }
			await load()
		}
	}
}

/// How the Roteiro names a trip's days in menus and lists.
enum RoteiroDays {
	/// "Dia 3 · Seg 16/11" (`index` from 0).
	static func name(_ d: Day, _ index: Int) -> String { "Dia \(index + 1) · \(d.weekdayShort.capitalized) \(d.short)" }

	/// "16/11", "16/11 e 18/11", "15/11, 16/11 e 18/11".
	static func list(_ days: [Day]) -> String {
		let s = days.map(\.short)
		guard s.count > 1 else { return s.first ?? "" }
		return s.dropLast().joined(separator: ", ") + " e " + s.last!
	}
}

/// The trip's days in a menu, ticked where a place is: a tap puts it on that day or takes it off.
struct PlaceDayToggles: View {
	let days: [Day]
	let on: [Day]
	let set: (Day, Bool) -> Void

	var body: some View {
		ForEach(Array(days.enumerated()), id: \.offset) { i, d in
			Toggle(RoteiroDays.name(d, i), isOn: Binding(get: { on.contains(d) }, set: { set(d, $0) }))
		}
	}
}

/// A route handed back from a directions request (MapKit's routes aren't marked Sendable; each is only
/// read on the main thread once it's back).
nonisolated private struct RouteBox: @unchecked Sendable { let route: MKRoute? }

/// A place's small picture with its stop number in the corner; a pin icon when it has no picture.
struct PlaceThumb<Badge: View>: View {
	let url: String?
	let size: CGFloat
	@ViewBuilder let badge: () -> Badge

	var body: some View {
		RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(Color.white.opacity(0.1))
			.overlay {
				if let url, !url.isEmpty {
					RemoteImage(url: url, pixelSize: size * 3).allowsHitTesting(false)
				} else {
					Image(systemName: "mappin").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white.opacity(0.7))
				}
			}
			.frame(width: size, height: size)
			.clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
			.overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).stroke(.white, lineWidth: 2.5))
			.overlay(alignment: .topLeading) { badge().offset(x: -10, y: -10) }
			.shadow(color: .black.opacity(0.3), radius: 4, y: 2)
			.padding(.top, 6).padding(.leading, 6)
	}
}
