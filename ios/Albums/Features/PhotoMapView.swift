import AlbumsKit
import MapKit
import SwiftUI

/// Where the album's photos were taken, grouped as the map zooms: photos that would sit on top of each
/// other become one pin with the newest photo and a count. Only the pins on screen load a picture (a
/// small one), so a big album opens at once. A tap on a group zooms into it; on one photo, opens it.
struct PhotoMapView: View {
	/// What a tap opened: the photo and the ones taken at its spot, in one value. (With the list in a
	/// state of its own, the photo screen was first built with it still empty: a black page.)
	private struct Opened: Identifiable, Hashable {
		let cover: Media
		let items: [Media]
		var id: String { cover.id }
		static func == (a: Opened, b: Opened) -> Bool { a.id == b.id }
		func hash(into hasher: inout Hasher) { hasher.combine(id) }
	}

	let albumID: String
	@EnvironmentObject private var repo: Repo
	@State private var opened: Opened?
	@State private var day: Int?
	@State private var region: MKCoordinateRegion?
	@State private var camera: MapCameraPosition = .automatic
	@State private var framed = false
	@State private var failed = false
	@Namespace private var zoom

	private var album: Album? { repo.album(albumID) }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private func placed(_ feed: [Media]) -> [Media] {
		feed.filter { $0.lat != nil && $0.lng != nil && (day == nil || dayOf($0) == day) }
	}

	var body: some View {
		let feed = repo.feeds[albumID]
		let placed = placed(feed ?? [])
		Map(position: $camera) {
			// No pins before the first framing: left to itself the map moves to fit them (and a lone group
			// took it to the closest zoom, where the group's middle has no photo: no pins at all).
			ForEach(framed ? PhotoCluster.make(placed, region: region) : []) { c in
				Annotation("", coordinate: c.center, anchor: .bottom) {
					Button { tap(c) } label: { pin(c) }
						.buttonStyle(.plain)
						.matchedTransitionSource(id: c.cover.id, in: zoom)
						.accessibilityLabel(c.items.count == 1 ? "Foto de \(c.cover.uploader.name)" : "\(c.items.count) fotos")
				}
			}
		}
		.mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
		.onMapCameraChange(frequency: .onEnd) { seen in
			// The map reports where it stopped, but a report of an earlier move can come after a newer
			// one was asked for (the pins were then grouped for a place the map wasn't showing, and
			// vanished until it was dragged). While the map is where the app sent it, only a report of
			// that place counts.
			if !camera.positionedByUser, let asked = camera.region, !Self.shows(seen.region, asked) { return }
			region = seen.region
		}
		// The days sit in the map's bottom inset, so Maps keeps its logo and "Legal" visible above them.
		.safeAreaInset(edge: .bottom) { if Trips.days(start, end).count > 1 { days } }
		.overlay {
			if feed == nil {
				if failed {
					Text("Não deu para carregar as fotos.").font(Type.text(15, .semibold)).padding(16).glassEffect(.regular, in: Capsule())
				} else {
					ProgressView().controlSize(.large).padding(20).glassEffect(.regular, in: Circle()).accessibilityLabel("Carregando o mapa")
				}
			} else if placed.isEmpty {
				Text(day == nil ? "Nenhuma foto com localização ainda." : "Nenhuma foto com localização neste dia.")
					.font(Type.text(15, .semibold)).multilineTextAlignment(.center).padding(16).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
					.padding(.horizontal, 24)
			}
		}
		.navigationTitle("Mapa")
		.navigationSubtitle(album?.title ?? "")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
		.navigationDestination(item: $opened) { o in
			PhotoView(albumID: albumID, items: o.items, start: o.cover.id).navigationTransition(.zoom(sourceID: o.cover.id, in: zoom))
		}
		.task {
			if repo.feeds[albumID] == nil {
				do { try await repo.loadFeed(albumID) } catch { failed = repo.handle(error) != nil }
			}
			await frame()
		}
		.onChange(of: day) { _, _ in Task { await frame(animated: true) } }
		// The first photos with a place arrived (the feed comes in pages): frame them now.
		.onChange(of: placed.isEmpty) { _, none in if !none, !camera.positionedByUser { Task { await frame() } } }
	}

	/// Sends the map to a region. The pins are grouped for it at once, not when the map reports back.
	private func show(_ target: MKCoordinateRegion, animated: Bool) {
		region = target
		// Already sent there (a day picked as its photos arrive asks twice): the move under way goes on.
		if !camera.positionedByUser, let now = camera.region, now.center.latitude == target.center.latitude, now.center.longitude == target.center.longitude,
			now.span.latitudeDelta == target.span.latitudeDelta, now.span.longitudeDelta == target.span.longitudeDelta { return }
		if animated { withAnimation { camera = .region(target) } } else { camera = .region(target) }
	}

	/// Whether a region the map reports is the one it was sent to: the same middle, and all of it in view.
	private static func shows(_ seen: MKCoordinateRegion, _ asked: MKCoordinateRegion) -> Bool {
		abs(seen.center.latitude - asked.center.latitude) <= asked.span.latitudeDelta * 0.05
			&& abs(seen.center.longitude - asked.center.longitude) <= asked.span.longitudeDelta * 0.05
			&& seen.span.latitudeDelta >= asked.span.latitudeDelta * 0.5 && seen.span.longitudeDelta >= asked.span.longitudeDelta * 0.5
	}

	/// Where the photos are: the main group (a photo far away, a stop on the way, doesn't pull the map
	/// out to the whole country), else where the album is, else around here.
	private func frame(animated: Bool = false) async {
		let spots = placed(repo.feeds[albumID] ?? [])
		if let r = PhotoCluster.focus(spots) {
			framed = true
			show(r, animated: animated)
			return
		}
		// No photo with a place: where the album is, the first time only.
		guard !framed, let place = album?.place, !place.isEmpty else { framed = true; return }
		let search = MKLocalSearch.Request()
		search.naturalLanguageQuery = place
		let hit = try? await MKLocalSearch(request: search).start().mapItems.first
		// Photos that arrived while searching were framed meanwhile: the map stays on them.
		guard !framed else { return }
		framed = true
		if let hit { show(MKCoordinateRegion(center: hit.location.coordinate, latitudinalMeters: 20_000, longitudinalMeters: 20_000), animated: animated) }
	}

	private func pin(_ c: PhotoCluster) -> some View {
		// The grid's small thumbnail (already on disk if the album was opened), shrunk to the pin.
		let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
		return ZStack {
			if c.items.count > 1 {
				shape.fill(.white.opacity(0.85))
					.frame(width: 50, height: 50).rotationEffect(.degrees(8)).offset(x: 3, y: -2)
			}
			Color.gray.opacity(0.3)
				.overlay { if !c.cover.placeholder.isEmpty { Placeholder(dataURI: c.cover.placeholder) } }
				.overlay { RemoteImage(url: c.cover.gridURL, pixelSize: 150) }
				.frame(width: 50, height: 50)
				.clipShape(shape)
				.overlay(shape.stroke(.white, lineWidth: 3))
				// The shadow of the frame's shape, not of the whole picture (drawn off screen).
				.background(shape.fill(.white).shadow(radius: 4, y: 3))
		}
		.overlay(alignment: .topTrailing) {
			if c.items.count > 1 {
				Text(c.items.count > 999 ? "999+" : "\(c.items.count)").font(Type.text(12, .heavy, maxScale: 1.3)).foregroundStyle(Ink.butterInk)
					.padding(.horizontal, 6).frame(minWidth: 24, minHeight: 22)
					.background(Ink.butter, in: Capsule())
					.offset(x: 10, y: -10)
			}
		}
		.frame(width: 56, height: 56)
	}

	private func tap(_ c: PhotoCluster) {
		let lats = c.items.compactMap(\.lat), lngs = c.items.compactMap(\.lng)
		let spread = max((lats.max()! - lats.min()!), (lngs.max()! - lngs.min()!))
		// One photo, or several taken at the same spot: open them. Otherwise zoom into the group.
		if c.items.count == 1 || spread < 0.0002 {
			opened = Opened(cover: c.cover, items: c.items)
		} else {
			let center = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2, longitude: (lngs.max()! + lngs.min()!) / 2)
			show(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: spread * 1.6 + 0.002, longitudeDelta: spread * 1.6 + 0.002)), animated: true)
		}
	}

	private func dayOf(_ m: Media) -> Int? { Trips.dayNumber(start, end, moment: m.moment) }

	private var days: some View {
		ScrollView(.horizontal, showsIndicators: false) {
			GlassEffectContainer(spacing: 6) {
				HStack(spacing: 6) {
					chip("Tudo", nil)
					ForEach(Array(Trips.days(start, end).indices), id: \.self) { i in chip("Dia \(i + 1)", i + 1) }
				}
			}
			.padding(.horizontal, 16)
		}
		.padding(.bottom, 8)
	}

	private func chip(_ t: String, _ d: Int?) -> some View {
		Button { withAnimation { day = d } } label: {
			Text(t).font(Type.text(14, day == d ? .bold : .semibold, maxScale: 1.4)).foregroundStyle(day == d ? Ink.butterInk : Ink.text)
				.padding(.horizontal, 14).frame(minHeight: 40)
				.background { if day == d { Capsule().fill(Ink.butter) } }
				.glassEffect(day == d ? .identity : .regular.interactive(), in: Capsule())
				.frame(minHeight: 44)
				.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(day == d ? .isSelected : [])
	}
}

/// Photos close together on screen, as one pin. The map is cut into cells about 80 points wide at the
/// current zoom; each cell with photos is a group, shown at its photos' middle with the newest on top.
/// Only photos on screen (and a screen around it) are grouped: thousands of pins far away aren't made.
struct PhotoCluster: Identifiable {
	let items: [Media]
	let center: CLLocationCoordinate2D
	var cover: Media { items[0] }
	/// The newest photo of the group: stays the same while zooming, so pins move instead of being remade.
	var id: String { items[0].id }

	static func make(_ media: [Media], region: MKCoordinateRegion?) -> [PhotoCluster] {
		guard !media.isEmpty else { return [] }
		// Before the first camera change, size the cells from the photos' own spread.
		let span: MKCoordinateSpan = region?.span ?? {
			let lats = media.compactMap(\.lat), lngs = media.compactMap(\.lng)
			return MKCoordinateSpan(latitudeDelta: max(lats.max()! - lats.min()!, 0.01) * 1.3, longitudeDelta: max(lngs.max()! - lngs.min()!, 0.01) * 1.3)
		}()
		let visible = media.filter { m in
			guard let region, let lat = m.lat, let lng = m.lng else { return true }
			return abs(lat - region.center.latitude) <= region.span.latitudeDelta * 1.5 && abs(lng - region.center.longitude) <= region.span.longitudeDelta * 1.5
		}
		// Cells of about a pin and a half: pins of neighboring groups no longer stack.
		let cellLat = max(span.latitudeDelta / 7, 0.00005), cellLng = max(span.longitudeDelta / 4, 0.00005)
		var cells: [String: [Media]] = [:]
		var order: [String] = []
		for m in visible { // newest first already
			guard let lat = m.lat, let lng = m.lng else { continue }
			let key = "\(Int((lat / cellLat).rounded(.down)))|\(Int((lng / cellLng).rounded(.down)))"
			if cells[key] == nil { order.append(key) }
			cells[key, default: []].append(m)
		}
		return order.map { key in
			let items = cells[key]!
			let lat = items.compactMap(\.lat).reduce(0, +) / Double(items.count)
			let lng = items.compactMap(\.lng).reduce(0, +) / Double(items.count)
			return PhotoCluster(items: items, center: .init(latitude: lat, longitude: lng))
		}
	}

	/// The region of the main group of photos: those within ~60 km of the middle one (the median), if
	/// that's most of them; else all of them.
	static func focus(_ media: [Media]) -> MKCoordinateRegion? {
		let points = media.compactMap { m in m.lat.flatMap { lat in m.lng.map { (lat, $0) } } }
		guard !points.isEmpty else { return nil }
		let mLat = points.map(\.0).sorted()[points.count / 2], mLng = points.map(\.1).sorted()[points.count / 2]
		let near = points.filter { abs($0.0 - mLat) < 0.55 && abs($0.1 - mLng) < 0.55 }
		let use = near.count * 2 >= points.count ? near : points
		let lats = use.map(\.0), lngs = use.map(\.1)
		let center = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2, longitude: (lngs.max()! + lngs.min()!) / 2)
		return MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: max((lats.max()! - lats.min()!) * 1.4, 0.01), longitudeDelta: max((lngs.max()! - lngs.min()!) * 1.4, 0.01)))
	}
}
