import AlbumsKit
import MapKit
import SwiftUI

/// Where the album's photos were taken: each photo with a position (from the original's GPS) is a pin
/// with its thumbnail, colored by trip day. Pins close together merge as the map zooms out.
struct PhotoMapView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@State private var opened: Media?
	@State private var day: Int?
	@Namespace private var zoom

	private var album: Album? { repo.album(albumID) }
	private var start: Day? { Day(album?.startsOn) }
	private var end: Day? { Day(album?.endsOn ?? album?.startsOn) }
	private var placed: [Media] {
		(repo.feeds[albumID] ?? []).filter { $0.lat != nil && $0.lng != nil && (day == nil || dayOf($0) == day) }
	}

	var body: some View {
		Map(initialPosition: .automatic) {
			ForEach(placed) { m in
				Annotation("", coordinate: CLLocationCoordinate2D(latitude: m.lat!, longitude: m.lng!), anchor: .bottom) {
					Button { opened = m } label: {
						ProgressiveImage(media: m, full: false)
							.frame(width: 46, height: 46)
							.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
							.overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(dayOf(m) == Trips.today(start, end) ? Ink.butter : .white, lineWidth: 3))
							.shadow(radius: 4, y: 3)
					}
					.buttonStyle(.plain)
					.matchedTransitionSource(id: m.id, in: zoom)
					.accessibilityLabel("Foto de \(m.uploader.name)")
				}
			}
		}
		.mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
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
			PhotoView(albumID: albumID, items: placed, start: m.id).navigationTransition(.zoom(sourceID: m.id, in: zoom))
		}
		.task { if repo.feeds[albumID] == nil { try? await repo.loadFeed(albumID) } }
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
