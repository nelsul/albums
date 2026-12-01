import AlbumsKit
import MapKit
import SwiftUI

/// Where the album's photos were taken, grouped as the map zooms: photos that would sit on top of each
/// other become one pin with the newest photo and a count. Only the pins on screen load a picture (a
/// small one), so a big album opens at once. A tap on a group zooms into it; on one photo, opens it.
struct PhotoMapView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@State private var opened: Media?
	@State private var openList: [Media] = []
	@State private var day: Int?
	@State private var region: MKCoordinateRegion?
	@State private var camera: MapCameraPosition = .automatic
	@Namespace private var zoom

	private var album: Album? { repo.album(albumID) }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private var placed: [Media] {
		(repo.feeds[albumID] ?? []).filter { $0.lat != nil && $0.lng != nil && (day == nil || dayOf($0) == day) }
	}
	private var clusters: [PhotoCluster] { PhotoCluster.make(placed, region: region) }

	var body: some View {
		Map(position: $camera) {
			ForEach(clusters) { c in
				Annotation("", coordinate: c.center, anchor: .bottom) {
					Button { tap(c) } label: { pin(c) }
						.buttonStyle(.plain)
						.matchedTransitionSource(id: c.cover.id, in: zoom)
						.accessibilityLabel(c.items.count == 1 ? "Foto de \(c.cover.uploader.name)" : "\(c.items.count) fotos")
				}
			}
		}
		.mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
		.onMapCameraChange(frequency: .onEnd) { region = $0.region }
		.overlay(alignment: .bottom) { days }
		.overlay {
			if repo.feeds[albumID] != nil && placed.isEmpty {
				Text(day == nil ? "Nenhuma foto com localização ainda." : "Nenhuma foto com localização neste dia.")
					.font(Type.text(15, .semibold)).padding(16).glassEffect(.regular, in: Capsule())
			}
		}
		.navigationTitle(album?.title ?? "Mapa")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
		.navigationDestination(item: $opened) { m in
			PhotoView(albumID: albumID, items: openList, start: m.id).navigationTransition(.zoom(sourceID: m.id, in: zoom))
		}
		.task { if repo.feeds[albumID] == nil { try? await repo.loadFeed(albumID) } }
		.onChange(of: day) { _, _ in withAnimation { camera = .automatic } }
	}

	private func pin(_ c: PhotoCluster) -> some View {
		// The grid's small thumbnail (already on disk if the album was opened), shrunk to the pin.
		ZStack {
			if c.items.count > 1 {
				RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.85))
					.frame(width: 50, height: 50).rotationEffect(.degrees(8)).offset(x: 3, y: -2)
			}
			Color.gray.opacity(0.3)
				.overlay { if !c.cover.placeholder.isEmpty { Placeholder(dataURI: c.cover.placeholder) } }
				.overlay { RemoteImage(url: c.cover.gridURL, pixelSize: 150) }
				.frame(width: 50, height: 50)
				.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
				.overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white, lineWidth: 3))
		}
		.overlay(alignment: .topTrailing) {
			if c.items.count > 1 {
				Text(c.items.count > 999 ? "999+" : "\(c.items.count)").font(Type.text(12, .heavy)).foregroundStyle(Ink.butterInk)
					.padding(.horizontal, 6).frame(minWidth: 24, minHeight: 22)
					.background(Ink.butter, in: Capsule())
					.offset(x: 10, y: -10)
			}
		}
		.shadow(radius: 4, y: 3)
		.frame(width: 56, height: 56)
	}

	private func tap(_ c: PhotoCluster) {
		let lats = c.items.compactMap(\.lat), lngs = c.items.compactMap(\.lng)
		let spread = max((lats.max()! - lats.min()!), (lngs.max()! - lngs.min()!))
		// One photo, or several taken at the same spot: open them. Otherwise zoom into the group.
		if c.items.count == 1 || spread < 0.0002 {
			openList = c.items
			opened = c.cover
		} else {
			let center = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2, longitude: (lngs.max()! + lngs.min()!) / 2)
			withAnimation { camera = .region(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: spread * 1.6 + 0.002, longitudeDelta: spread * 1.6 + 0.002))) }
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
		.padding(.bottom, 12)
	}

	private func chip(_ t: String, _ d: Int?) -> some View {
		Button { withAnimation { day = d } } label: {
			Text(t).font(Type.text(14, day == d ? .bold : .semibold)).foregroundStyle(day == d ? Ink.butterInk : Ink.text)
				.padding(.horizontal, 14).frame(height: 40)
		}
		.buttonStyle(.plain)
		.background { if day == d { Capsule().fill(Ink.butter) } }
		.glassEffect(day == d ? .identity : .regular.interactive(), in: Capsule())
		.accessibilityAddTraits(day == d ? .isSelected : [])
	}
}

/// Photos close together on screen, as one pin. The map is cut into cells about 80 points wide at the
/// current zoom; each cell with photos is a group, shown at its photos' middle with the newest on top.
struct PhotoCluster: Identifiable {
	let id: String
	let items: [Media]
	let center: CLLocationCoordinate2D
	var cover: Media { items[0] }

	static func make(_ media: [Media], region: MKCoordinateRegion?) -> [PhotoCluster] {
		guard !media.isEmpty else { return [] }
		// Before the first camera change, size the cells from the photos' own spread.
		let span: MKCoordinateSpan = region?.span ?? {
			let lats = media.compactMap(\.lat), lngs = media.compactMap(\.lng)
			return MKCoordinateSpan(latitudeDelta: max(lats.max()! - lats.min()!, 0.01) * 1.3, longitudeDelta: max(lngs.max()! - lngs.min()!, 0.01) * 1.3)
		}()
		let cellLat = max(span.latitudeDelta / 9, 0.00005), cellLng = max(span.longitudeDelta / 5, 0.00005)
		var cells: [String: [Media]] = [:]
		var order: [String] = []
		for m in media { // newest first already
			guard let lat = m.lat, let lng = m.lng else { continue }
			let key = "\(Int((lat / cellLat).rounded(.down)))|\(Int((lng / cellLng).rounded(.down)))"
			if cells[key] == nil { order.append(key) }
			cells[key, default: []].append(m)
		}
		return order.map { key in
			let items = cells[key]!
			let lat = items.compactMap(\.lat).reduce(0, +) / Double(items.count)
			let lng = items.compactMap(\.lng).reduce(0, +) / Double(items.count)
			return PhotoCluster(id: key + "|" + items[0].id, items: items, center: .init(latitude: lat, longitude: lng))
		}
	}
}
