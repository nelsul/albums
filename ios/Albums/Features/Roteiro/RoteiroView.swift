import AlbumsKit
import MapKit
import SwiftUI

/// A trip's itinerary, one day at a time: the day's map on top (the stay, the numbered stops, the
/// route between them, the way back dotted) and the day's list below. Only the owner changes it and
/// marks "Fomos!"; the others see it. Everything is free: OpenStreetMap places, Apple's map and
/// routes, and links that open Google Maps.
struct RoteiroView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@State private var roteiro: Roteiro?
	@State private var day: Day?
	@State private var routes: [MKRoute] = []
	@State private var adding = false
	@State private var stays = false
	@State private var openPlace: TripPlace?
	@State private var error: String?
	@State private var camera: MapCameraPosition = .automatic

	private var album: Album? { repo.album(albumID) }
	private var isOwner: Bool { album?.isOwner == true }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private var days: [Day] { Trips.days(start, end) }
	private var p: Palette { .of(.trip) }

	private var stops: [TripStop] { day.flatMap { roteiro?.stops(on: $0) } ?? [] }
	private var dayStays: (morning: TripStay?, night: TripStay?) {
		guard let roteiro, let day else { return (nil, nil) }
		return roteiro.stays(of: repo.me?.id, on: day)
	}
	/// The day's points in order: the morning stay, the stops with places, the night stay.
	private var points: [CLLocationCoordinate2D] {
		var out: [CLLocationCoordinate2D] = []
		if let s = dayStays.morning { out.append(.init(latitude: s.lat, longitude: s.lng)) }
		for s in stops { if let pl = roteiro?.place(s.placeID) { out.append(.init(latitude: pl.lat, longitude: pl.lng)) } }
		if let s = dayStays.night { out.append(.init(latitude: s.lat, longitude: s.lng)) }
		return out
	}

	var body: some View {
		VStack(spacing: 0) {
			map.frame(height: 340)
			list
		}
		.background(p.bg.ignoresSafeArea())
		.navigationTitle("Roteiro")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
		.toolbar {
			if isOwner && stops.count > 1 { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
			ToolbarItem(placement: .topBarTrailing) {
				Menu {
					if let url = googleRoute { Link(destination: url) { Label("Rota do dia no Google Maps", systemImage: "arrow.triangle.turn.up.right.diamond") } }
					Button { stays = true } label: { Label("Hospedagem", systemImage: "house") }
				} label: { Image(systemName: "ellipsis") }
				.accessibilityLabel("Mais opções")
			}
		}
		.overlay(alignment: .bottomTrailing) {
			if isOwner, day != nil {
				Button { adding = true } label: {
					Image(systemName: "plus").font(.system(size: 26, weight: .bold)).foregroundStyle(p.accentInk)
						.frame(width: 62, height: 62).tactile(p.accent, edge: p.accentEdge, in: Circle())
				}
				.buttonStyle(.plain)
				.accessibilityLabel("Adicionar parada")
				.padding(20)
			}
		}
		.sheet(isPresented: $adding) {
			if let day, let roteiro {
				AddStopSheet(albumID: albumID, day: day, roteiro: roteiro, near: center) { new in self.roteiro = new }
			}
		}
		.sheet(isPresented: $stays) {
			if let roteiro { StaysSheet(albumID: albumID, roteiro: roteiro, isOwner: isOwner, near: center) { self.roteiro = $0 } }
		}
		.navigationDestination(item: $openPlace) { pl in
			PlaceView(albumID: albumID, placeID: pl.id, roteiro: Binding(get: { roteiro ?? Roteiro() }, set: { roteiro = $0 }), isOwner: isOwner)
		}
		.task {
			if day == nil { day = start.flatMap { s in Trips.today(start, end).map { s.adding(days: $0 - 1) } } ?? days.first }
			await load()
		}
		.task(id: routeKey) { await route() }
		.refreshable { await load() }
	}

	// MARK: Map

	private var map: some View {
		Map(position: $camera) {
			ForEach(Array(routes.enumerated()), id: \.offset) { i, r in
				MapPolyline(r.polyline).stroke(p.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, dash: i == routes.count - 1 && dayStays.night != nil && routes.count > 1 ? [2, 8] : []))
			}
			if routes.isEmpty, points.count > 1 {
				MapPolyline(coordinates: points).stroke(p.accent.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 8]))
			}
			if let s = dayStays.morning ?? dayStays.night {
				Annotation(s.name, coordinate: .init(latitude: s.lat, longitude: s.lng)) {
					Image(systemName: "house.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.mintInk)
						.frame(width: 34, height: 34).background(Ink.mint, in: Circle()).overlay(Circle().stroke(p.bg, lineWidth: 3))
				}
			}
			if let s = dayStays.night, s.id != dayStays.morning?.id {
				Annotation(s.name, coordinate: .init(latitude: s.lat, longitude: s.lng)) {
					Image(systemName: "house.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.mintInk)
						.frame(width: 34, height: 34).background(Ink.mint, in: Circle()).overlay(Circle().stroke(p.bg, lineWidth: 3))
				}
			}
			ForEach(Array(numbered.enumerated()), id: \.offset) { _, item in
				Annotation(item.place.name, coordinate: .init(latitude: item.place.lat, longitude: item.place.lng)) {
					PlaceThumb(url: thumb(item.place), size: 44) { pin(item.n, visited: item.stop.visitedAt != nil).scaleEffect(0.8) }
				}
			}
		}
		.mapStyle(.standard(pointsOfInterest: .excludingAll))
		.overlay(alignment: .bottomTrailing) {
			Text("Lugares © OpenStreetMap").font(Type.text(10, .medium)).foregroundStyle(.secondary).padding(6)
		}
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
		Text("\(n)").font(Type.text(14, .heavy)).foregroundStyle(visited ? Ink.mintInk : p.accentInk)
			.frame(width: 30, height: 30).background(visited ? Ink.mint : p.accent, in: Circle())
			.overlay(Circle().stroke(p.bg, lineWidth: 3))
	}

	private var routeKey: String { points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: "|") }

	/// Street routes between consecutive points, from Apple's free directions. Straight dotted lines
	/// stand in while they load or if they fail.
	private func route() async {
		routes = []
		let pts = points
		guard pts.count > 1 else {
			if let one = pts.first { camera = .region(MKCoordinateRegion(center: one, latitudinalMeters: 3000, longitudinalMeters: 3000)) } else { camera = .automatic }
			return
		}
		camera = .automatic
		var out: [MKRoute] = []
		for i in 1..<pts.count {
			let req = MKDirections.Request()
			req.source = MKMapItem(location: CLLocation(latitude: pts[i - 1].latitude, longitude: pts[i - 1].longitude), address: nil)
			req.destination = MKMapItem(location: CLLocation(latitude: pts[i].latitude, longitude: pts[i].longitude), address: nil)
			req.transportType = .automobile
			guard let r = try? await MKDirections(request: req).calculate().routes.first else { return }
			out.append(r)
		}
		if !Task.isCancelled { routes = out }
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
			daySection
		}
		.listStyle(.plain)
		.scrollContentBackground(.hidden)
	}

	private var tickets: some View {
			ScrollViewReader { proxy in
				ScrollView(.horizontal, showsIndicators: false) {
					HStack(spacing: 8) {
						ForEach(Array(days.enumerated()), id: \.offset) { i, d in
							let on = d == day
							Button { withAnimation(.snappy) { day = d } } label: {
								VStack(spacing: 2) {
									Text(d == Day(Date(), in: .current) ? "HOJE" : d.weekdayShort).font(Type.text(9, .heavy)).tracking(1)
									Text(d.short).font(Type.text(15, .heavy)).monospacedDigit()
								}
								.foregroundStyle(on ? p.pickInk : p.text)
								.frame(width: 60, height: 52)
								.background(on ? p.pick : .white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
							}
							.buttonStyle(.plain)
							.accessibilityAddTraits(on ? .isSelected : [])
							.id(d)
						}
					}
				}
				.task(id: day) { if let day { withAnimation { proxy.scrollTo(day, anchor: UnitPoint(x: 0.3, y: 0.5)) } } }
			}
				.listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
				.listRowBackground(Color.clear)
	}

	private var daySection: some View {
			Section {
				if let s = dayStays.morning { stayRow(s, prefix: "Saída") }
				ForEach(stops) { s in stopRow(s).moveDisabled(!isOwner).deleteDisabled(!isOwner) }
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

	private func stopRow(_ s: TripStop) -> some View {
		let place = roteiro?.place(s.placeID)
		let n = numbered.first { $0.stop.id == s.id }?.n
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
	}

	private func subtitle(_ s: TripStop, _ place: TripPlace?) -> String {
		var parts: [String] = []
		if s.visitedAt != nil { parts.append("Fomos!") }
		if let place { parts.append(place.categoryLabel) }
		if !s.transport.isEmpty { parts.append(s.transport) }
		if let place, !place.photos.isEmpty { parts.append(place.photos.count == 1 ? "1 foto" : "\(place.photos.count) fotos") }
		return parts.joined(separator: " · ")
	}

	private func dayTitle(_ d: Day) -> String {
		let date = Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: 12)) ?? Date()
		let f = DateFormatter()
		f.locale = Locale(identifier: "pt_BR")
		f.dateFormat = "EEEE, d 'de' MMMM"
		let s = f.string(from: date)
		return s.prefix(1).uppercased() + s.dropFirst()
	}

	// MARK: Work

	private func load() async {
		do { roteiro = try await API.roteiro(albumID); error = nil } catch { self.error = repo.handle(error) }
		// The album's photos give places without their own pictures a thumbnail.
		if repo.feeds[albumID] == nil { try? await repo.loadFeed(albumID) }
	}

	/// A place's picture: the first one the owner added, else the album's first photo taken there.
	private func thumb(_ place: TripPlace) -> String? {
		if let url = place.images.first?.url { return url }
		let feed = repo.feeds[albumID] ?? []
		return place.photos.lazy.compactMap { id in feed.first { $0.id == id }?.gridURL }.first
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
}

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
