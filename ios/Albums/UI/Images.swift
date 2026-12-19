import AlbumsKit
import NukeUI
import Nuke
import SwiftUI

/// The cache key without the query: signed URLs change daily, the picture doesn't.
func mediaKey(_ url: String) -> String { url.split(separator: "?", maxSplits: 1).first.map(String.init) ?? url }

/// A picture from the API, decoded at about the size it's shown: ImageIO makes a thumbnail of that
/// size straight from the file, instead of decoding it whole and then shrinking it.
struct RemoteImage: View {
	let url: String
	var pixelSize: CGFloat?
	var contentMode: ContentMode = .fill
	/// Set once the picture is on screen.
	var loaded: Binding<Bool>? = nil
	/// Blurred once by Nuke (and cached), for backdrops: never a live `.blur` recomposed every frame.
	var blur: Int? = nil

	var body: some View {
		LazyImage(request: request) { state in
			if let image = state.image { image.resizable().aspectRatio(contentMode: contentMode) }
		}
		.onCompletion { [loaded] in if case .success = $0 { loaded?.wrappedValue = true } }
		.animation(.easeOut(duration: 0.15), value: url)
	}

	private var request: ImageRequest? {
		guard let u = URL(string: url) else { return nil }
		var r = ImageRequest(url: u, processors: blur.map { [ImageProcessors.GaussianBlur(radius: $0)] } ?? [])
		if let pixelSize { r.thumbnail = ImageRequest.ThumbnailOptions(size: CGSize(width: pixelSize, height: pixelSize), unit: .pixels, contentMode: .aspectFill) }
		r.imageID = mediaKey(url)
		return r
	}
}

/// A cover as a soft backdrop: a tiny version, blurred once and stretched (it's already soft).
struct BlurredCover: View {
	let kind: AlbumKind
	let url: String?

	var body: some View {
		kindGradient(kind)
			.overlay { if let url, !url.isEmpty { RemoteImage(url: url, pixelSize: 72, blur: 5).allowsHitTesting(false) } }
			.clipped()
	}
}

/// The ~24 px placeholder every feed item carries (a data: URI): shown at once, before any download.
/// Decoded once per picture (`PlaceholderCache`), not on every redraw.
struct Placeholder: View {
	let dataURI: String
	var contentMode: ContentMode = .fill

	var body: some View {
		if let image = PlaceholderCache.image(dataURI) {
			Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: contentMode)
		}
	}

	static func decode(_ uri: String) -> UIImage? {
		guard let comma = uri.range(of: "base64,") else { return nil }
		return Data(base64Encoded: String(uri[comma.upperBound...])).flatMap(UIImage.init(data:))
	}
}

/// A photo as Apple Photos shows it: the placeholder, then the thumbnail, then (full screen) the
/// display version, each on top of the last.
struct ProgressiveImage: View {
	let media: Media
	let full: Bool
	var contentMode: ContentMode = .fill
	/// How sharp the full version is decoded: the screen's size full screen, less in a list of photos.
	var fullPixels: CGFloat = 2000
	/// The full version is on screen: the layers under it go (less memory, nothing drawn twice).
	@State private var sharp = false

	var body: some View {
		if full, let aspect = media.aspect {
			layers(.fill).aspectRatio(aspect, contentMode: .fit)
		} else {
			layers(contentMode)
		}
	}

	private func layers(_ mode: ContentMode) -> some View {
		let quick = full ? media.quickURL : media.gridURL
		let hasFull = full && !media.fullURL.isEmpty && media.fullURL != quick
		return Color.clear
			.overlay { if !media.placeholder.isEmpty && !sharp { Placeholder(dataURI: media.placeholder, contentMode: mode) } }
			.overlay { if !quick.isEmpty && !sharp { RemoteImage(url: quick, pixelSize: full ? 480 : 360, contentMode: mode) } }
			.overlay {
				// The full app decodes near the screen's size (the display version is up to 1600 px).
				if hasFull { RemoteImage(url: media.fullURL, pixelSize: fullPixels, contentMode: mode, loaded: $sharp) }
			}
			.changed(of: media.fullURL) { _ in sharp = false }
			.allowsHitTesting(false)
			.clipped()
			.contentShape(Rectangle())
	}
}

/// An album cover: the photo when there is one, else the kind's gradient. The photo is an overlay, so
/// it fills the size it's given and never widens the layout.
struct Cover: View {
	let kind: AlbumKind
	let url: String?
	var pixelSize: CGFloat = 1200

	var body: some View {
		kindGradient(kind)
			.overlay { if let url, !url.isEmpty { RemoteImage(url: url, pixelSize: pixelSize).allowsHitTesting(false) } }
			.clipped()
			// A filled photo spills past the frame; clipping hides it but doesn't stop it taking touches.
			.contentShape(Rectangle())
	}
}

/// A person: their photo, or their initial on a color that's the same for them everywhere (and on
/// Android: `stableHash`).
struct Avatar: View {
	let person: Person
	var size: CGFloat = 32

	private static let colors: [(Color, Color)] = [
		(Ink.sky, Ink.skyInk), (Ink.butter, Ink.butterInk), (Ink.peach, Ink.peachInk), (Ink.mint, Ink.mintInk),
		(Color(hex: 0xC9B6FF), Color(hex: 0x24104A)), (Color(hex: 0xFF9FB8), Color(hex: 0x4A0B20)),
	]

	var body: some View {
		let (bg, ink) = Self.colors[stableHash(person.id) % Self.colors.count]
		Circle().fill(bg)
			.overlay { Text(String(person.name.first ?? "?")).font(.system(size: size * 0.42, weight: .heavy)).foregroundStyle(ink) }
			.overlay { if !person.avatarURL.isEmpty { RemoteImage(url: person.avatarURL, pixelSize: size * 3).clipShape(Circle()) } }
			.frame(width: size, height: size)
			.accessibilityLabel(person.name)
	}
}
