import MapKit
import SwiftUI

/// A pin on a `MapCanvas`: any SwiftUI drawing, at a place.
struct MapPin: Identifiable {
	let id: String
	let coordinate: CLLocationCoordinate2D
	/// Written under the pin (a place's name); also what VoiceOver has no other words for.
	var title = ""
	let size: CGSize
	/// The pin's bottom middle sits on the place (a photo standing on it), not its middle.
	var bottom = false
	/// Changes when the drawing does: a pin is drawn again only then.
	var stamp = ""
	let content: AnyView

	init(id: String, coordinate: CLLocationCoordinate2D, title: String = "", size: CGSize, bottom: Bool = false, stamp: String = "", @ViewBuilder content: () -> some View) {
		self.id = id
		self.coordinate = coordinate
		self.title = title
		self.size = size
		self.bottom = bottom
		self.stamp = stamp
		self.content = AnyView(content())
	}
}

/// A line on a `MapCanvas`: a route, or a straight stand-in for one.
struct MapLine: Identifiable {
	let id: String
	let polyline: MKPolyline
	var color: UIColor
	var width: CGFloat = 5
	var dotted = false
}

/// Where the map looks. A new `token` moves it: to a region, or (none) around its pins and lines,
/// which it also follows as they change.
struct MapTarget {
	var region: MKCoordinateRegion?
	var animated = false
	var token = 0

	static let fitting = MapTarget()

	mutating func show(_ region: MKCoordinateRegion?, animated: Bool = false) {
		self.region = region
		self.animated = animated
		token += 1
	}
}

/// Apple's map with the app's pins and lines. MapKit's own view (`MKMapView`), not SwiftUI's `Map`:
/// that one draws content only from iOS 17, and this is one map for every system the app runs on, an
/// iPhone 8 on iOS 16 included.
struct MapCanvas: UIViewRepresentable {
	var pins: [MapPin] = []
	var lines: [MapLine] = []
	var target = MapTarget.fitting
	/// Buildings and relief drawn in 3D where the map has them.
	var realistic = false
	var pointsOfInterest: MKPointOfInterestFilter = .excludingAll
	/// Room taken at the map's bottom by what floats over it: Maps' logo and "Legal" move above it.
	var bottomInset: CGFloat = 0
	/// Reports while the map moves, not only where it stops (a pin being placed by dragging the map).
	var continuous = false
	/// Where the map is, and whether a finger took it there.
	var onMove: ((MKCoordinateRegion, Bool) -> Void)?

	func makeCoordinator() -> Coordinator { Coordinator() }

	func makeUIView(context: Context) -> MKMapView {
		let map = MKMapView()
		map.delegate = context.coordinator
		map.register(PinView.self, forAnnotationViewWithReuseIdentifier: PinView.reuse)
		let style = MKStandardMapConfiguration(elevationStyle: realistic ? .realistic : .flat)
		style.pointOfInterestFilter = pointsOfInterest
		map.preferredConfiguration = style
		map.isPitchEnabled = realistic
		map.showsCompass = false
		return map
	}

	func updateUIView(_ map: MKMapView, context: Context) {
		let c = context.coordinator
		c.onMove = onMove
		c.continuous = continuous
		if map.layoutMargins.bottom != bottomInset + 8 { map.layoutMargins.bottom = bottomInset + 8 }
		var changed = false

		// Pins: the ones gone leave, new ones arrive, and one that stays moves or is drawn again.
		let wanted = Dictionary(pins.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		let gone = c.pins.filter { wanted[$0.key] == nil }
		if !gone.isEmpty {
			map.removeAnnotations(Array(gone.values))
			for id in gone.keys { c.pins[id] = nil }
			changed = true
		}
		var arrived: [PinAnnotation] = []
		for pin in pins {
			if let now = c.pins[pin.id] {
				let moved = now.coordinate.latitude != pin.coordinate.latitude || now.coordinate.longitude != pin.coordinate.longitude
				let redrawn = now.pin.stamp != pin.stamp || now.pin.size != pin.size || now.pin.title != pin.title
				now.pin = pin
				if moved { now.coordinate = pin.coordinate; changed = true }
				if redrawn { (map.view(for: now) as? PinView)?.show(pin, named: !now.nameless) }
			} else if c.pins[pin.id] == nil {
				let a = PinAnnotation(pin)
				c.pins[pin.id] = a
				arrived.append(a)
			}
		}
		if !arrived.isEmpty { map.addAnnotations(arrived); changed = true }

		// Lines, by id: a route that stays isn't taken off and put back.
		let wantedLines = Set(lines.map(\.id))
		for (id, old) in c.lines where !wantedLines.contains(id) {
			map.removeOverlay(old.polyline)
			c.lines[id] = nil
			changed = true
		}
		for line in lines where c.lines[line.id] == nil {
			c.lines[line.id] = line
			map.addOverlay(line.polyline, level: .aboveRoads)
			changed = true
		}

		// Names that would sit on top of each other: only the first keeps its own.
		if changed { Task { c.declutter(map) } }

		// A new target moves the map; around its content, it also follows the content.
		let asked = target.token != c.token
		guard asked || (target.region == nil && changed) else {
			if c.token == nil { c.token = target.token; c.ready = true }
			return
		}
		let first = c.token == nil
		c.token = target.token
		let target = target
		let move = {
			c.sent = true
			c.ready = true
			if let r = target.region {
				map.setRegion(map.regionThatFits(r), animated: target.animated)
			} else if let rect = c.content(of: map) {
				map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 56, left: 64, bottom: 64, right: 64), animated: !first)
			}
		}
		// Before its first layout the map has no size to fit a region into.
		if map.bounds.isEmpty { Task { move() } } else { move() }
	}

	static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) { coordinator.onMove = nil }

	final class Coordinator: NSObject, MKMapViewDelegate {
		var pins: [String: PinAnnotation] = [:]
		var lines: [String: MapLine] = [:]
		var token: Int?
		var onMove: ((MKCoordinateRegion, Bool) -> Void)?
		var continuous = false
		/// The app just sent the map somewhere: the next stop it reports is that one, not a finger's.
		var sent = false
		/// The map was sent to its first place (or has none to go to): what it reports before that is
		/// only its own first layout.
		var ready = false
		/// A finger is moving the map (or let go of it and it's still gliding).
		private var finger = false

		/// Around every pin and line, never closer than a few blocks.
		func content(of map: MKMapView) -> MKMapRect? {
			var rect = MKMapRect.null
			for a in pins.values { rect = rect.union(MKMapRect(origin: MKMapPoint(a.coordinate), size: MKMapSize(width: 0, height: 0))) }
			for l in lines.values { rect = rect.union(l.polyline.boundingMapRect) }
			guard !rect.isNull else { return nil }
			let least = MKMapPointsPerMeterAtLatitude(MKMapPoint(x: rect.midX, y: rect.midY).coordinate.latitude) * 1200
			if rect.width < least || rect.height < least {
				rect = rect.insetBy(dx: -max(least - rect.width, 0) / 2, dy: -max(least - rect.height, 0) / 2)
			}
			return rect
		}

		func mapView(_ map: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
			guard let a = annotation as? PinAnnotation else { return nil }
			let v = map.dequeueReusableAnnotationView(withIdentifier: PinView.reuse, for: a)
			(v as? PinView)?.show(a.pin, named: !a.nameless)
			return v
		}

		/// A pin's name is written under it only where it covers no other pin and no other name (the
		/// map does this for its own labels; these are the app's).
		func declutter(_ map: MKMapView) {
			let all = pins.values.sorted { $0.pin.id < $1.pin.id }
			guard all.contains(where: { !$0.pin.title.isEmpty }) else { return }
			let spots = all.map { a -> (PinAnnotation, CGRect) in
				let pt = map.convert(a.coordinate, toPointTo: map), s = a.pin.size
				return (a, CGRect(x: pt.x - s.width / 2, y: pt.y - (a.pin.bottom ? s.height : s.height / 2), width: s.width, height: s.height))
			}
			var taken: [CGRect] = []
			for (a, frame) in spots where !a.pin.title.isEmpty {
				let width = min(CGFloat(a.pin.title.count) * 6.6 + 8, 128)
				let name = CGRect(x: frame.midX - width / 2, y: frame.maxY, width: width, height: 18)
				let hide = taken.contains { $0.intersects(name) } || spots.contains { $0.0 !== a && $0.1.intersects(name) }
				if !hide { taken.append(name) }
				if a.nameless != hide {
					a.nameless = hide
					(map.view(for: a) as? PinView)?.show(a.pin, named: !hide)
				}
			}
		}

		func mapView(_ map: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
			guard let p = overlay as? MKPolyline, let line = lines.values.first(where: { $0.polyline === p }) else { return MKOverlayRenderer(overlay: overlay) }
			let r = MKPolylineRenderer(polyline: p)
			r.strokeColor = line.color
			r.lineWidth = line.width
			r.lineCap = .round
			r.lineJoin = .round
			if line.dotted { r.lineDashPattern = [2, 8] }
			return r
		}

		func mapView(_ map: MKMapView, regionWillChangeAnimated animated: Bool) {
			// The map's own gestures live on its first subview: one of them under way means a finger.
			finger = map.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .changed || $0.state == .ended } ?? false
		}

		func mapViewDidChangeVisibleRegion(_ map: MKMapView) {
			if continuous, ready { onMove?(map.region, finger || !sent) }
		}

		func mapView(_ map: MKMapView, regionDidChangeAnimated animated: Bool) {
			let byUser = finger || !sent
			sent = false
			declutter(map)
			if ready { onMove?(map.region, byUser) }
		}
	}
}

final class PinAnnotation: NSObject, MKAnnotation {
	/// `dynamic`: the map follows a pin that moves (groups of photos shift as the map zooms).
	@objc dynamic var coordinate: CLLocationCoordinate2D
	var pin: MapPin
	/// Its name would cover another pin or name: not written.
	var nameless = false
	var title: String? { pin.title.isEmpty ? nil : pin.title }

	init(_ pin: MapPin) {
		self.pin = pin
		coordinate = pin.coordinate
	}
}

/// A pin's SwiftUI drawing inside the map's own annotation view.
final class PinView: MKAnnotationView {
	static let reuse = "pin"
	private var host: UIHostingController<AnyView>?

	func show(_ pin: MapPin, named: Bool = true) {
		// Never hidden or grouped by the map: the app groups what it wants grouped.
		displayPriority = .required
		collisionMode = .none
		canShowCallout = false
		bounds = CGRect(origin: .zero, size: pin.size)
		centerOffset = pin.bottom ? CGPoint(x: 0, y: -pin.size.height / 2) : .zero
		let drawing = AnyView(
			pin.content
				.frame(width: pin.size.width, height: pin.size.height)
				.overlay(alignment: .bottom) {
					if named, !pin.title.isEmpty {
						// The name under the pin, readable over streets and parks alike.
						Text(pin.title).font(Type.text(11, .semibold, maxScale: 1.2)).foregroundStyle(.white).lineLimit(1)
							.shadow(color: .black, radius: 1.5).shadow(color: .black.opacity(0.8), radius: 2)
							.frame(width: 128).offset(y: 16).allowsHitTesting(false).accessibilityHidden(true)
					}
				}
				// A hosted view near the screen's edge would step out of the safe area's way.
				.ignoresSafeArea())
		if let host {
			host.rootView = drawing
		} else {
			let h = UIHostingController(rootView: drawing)
			h.view.backgroundColor = .clear
			h.view.frame = bounds
			h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			addSubview(h.view)
			host = h
		}
	}
}
