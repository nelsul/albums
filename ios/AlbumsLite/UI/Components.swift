import AlbumsKit
import Nuke
import NukeUI
import SwiftUI

// The shared pieces, as on Android (android/lite/.../ui/Components.kt). Made for an iPhone 8: images
// are decoded at the size they're shown, never larger, and nothing blurs live behind scrolling lists.

/// Liquid Glass where the phone has it (iOS 26+), else a material blur with the same tint. The debug
/// launch argument `-classicGlass YES` shows the iOS 16 look on a newer simulator.
struct GlassBackground<S: Shape>: ViewModifier {
	let shape: S
	var tint: Color = AppColors.glass

	static var classic: Bool {
		#if DEBUG
		UserDefaults.standard.bool(forKey: "classicGlass")
		#else
		false
		#endif
	}

	func body(content: Content) -> some View {
		if #available(iOS 26, *), !Self.classic {
			content.glassEffect(.regular.tint(tint.opacity(0.35)), in: shape)
		} else {
			content
				.background(tint, in: shape)
				.background(.ultraThinMaterial, in: shape)
				.overlay(shape.stroke(AppColors.glassLine, lineWidth: 1))
		}
	}
}

extension View {
	func glass<S: Shape>(_ shape: S, tint: Color = AppColors.glass) -> some View { modifier(GlassBackground(shape: shape, tint: tint)) }

	/// A 44 pt touch area at least, whatever the drawing.
	func touchTarget() -> some View { frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
}

/// The white pill of Apple Invites.
struct PillButton: View {
	let title: String
	var enabled = true
	var loading = false
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			ZStack {
				if loading { ProgressView().tint(AppColors.pillInk) } else { Text(title).font(Type.button) }
			}
			.frame(maxWidth: .infinity, minHeight: 50)
			.foregroundStyle(AppColors.pillInk)
			.background(enabled ? AppColors.pill : AppColors.pillOff, in: Capsule())
		}
		.buttonStyle(.plain)
		.disabled(!enabled || loading)
	}
}

/// The quieter pill: a translucent fill and light text.
struct GhostButton: View {
	let title: String
	var color: Color = AppColors.text
	var loading = false
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			ZStack { if loading { ProgressView().tint(color) } else { Text(title).font(Type.button) } }
				.frame(maxWidth: .infinity, minHeight: 50)
				.foregroundStyle(color)
				.background(AppColors.field, in: Capsule())
		}
		.buttonStyle(.plain)
		.disabled(loading)
	}
}

/// A 44 pt round glass button with an SF Symbol.
struct GlassIconButton: View {
	let systemName: String
	let label: String
	var tint: Color = AppColors.glass
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Image(systemName: systemName)
				.font(.app(size: 17, weight: .semibold))
				.foregroundStyle(AppColors.text)
				.frame(width: 44, height: 44)
				.glass(Circle(), tint: tint)
		}
		.buttonStyle(.plain)
		.accessibilityLabel(label)
	}
}

/// The trip's tactile button: a pill sitting on a darker copy of itself 4 pt lower, like a key.
struct TactileButton: View {
	let title: String
	var systemImage: String?
	var fill = TripColors.accent
	var edge = TripColors.accentShadow
	var ink = TripColors.accentInk
	var height: CGFloat = 52
	var enabled = true
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			HStack(spacing: 8) {
				if let systemImage { Image(systemName: systemImage).font(.app(size: 17, weight: .bold)) }
				Text(title).font(.app(size: 16, weight: .heavy))
			}
			.foregroundStyle(ink)
			.frame(maxWidth: .infinity, minHeight: height)
			.background(fill, in: Capsule())
			.background(edge, in: Capsule().offset(y: 4))
		}
		.buttonStyle(PressDownStyle())
		.disabled(!enabled)
		// Dimmed as a whole when off, the same as Android.
		.opacity(enabled ? 1 : 0.55)
		.padding(.bottom, 4)
	}
}

/// The tactile button as a round key with an icon: the album's add button, in the corner. 60 pt.
struct TactileCircle: View {
	let systemImage: String
	let label: String
	var fill = TripColors.accent
	var edge = TripColors.accentShadow
	var ink = TripColors.accentInk
	let action: () -> Void

	var body: some View {
		Button(action: action) {
			Image(systemName: systemImage).font(.system(size: 24, weight: .bold))
				.foregroundStyle(ink)
				.frame(width: 60, height: 60)
				.background(fill, in: Circle())
				.background(edge, in: Circle().offset(y: 4))
		}
		.buttonStyle(PressDownStyle())
		.padding(.bottom, 4)
		.accessibilityLabel(label)
	}
}

/// The key goes down when pressed.
struct PressDownStyle: ButtonStyle {
	func makeBody(configuration: Configuration) -> some View {
		configuration.label.offset(y: configuration.isPressed ? 3 : 0)
	}
}

/// A pastel sticker, slightly tilted, with its pressed edge.
struct Sticker: View {
	let text: String
	let color: StickerColor
	var rotation: Double = -3

	var body: some View {
		Text(text)
			.font(.app(size: 12, weight: .heavy))
			.foregroundStyle(color.ink)
			.padding(.horizontal, 10).padding(.vertical, 5)
			.background(color.fill, in: RoundedRectangle(cornerRadius: 11))
			.background(color.edge, in: RoundedRectangle(cornerRadius: 11).offset(y: 3))
			.rotationEffect(.degrees(rotation))
	}
}

private let avatarColors = [Stickers.butter, Stickers.peach, Stickers.mint, Stickers.lilac, Stickers.sky]

/// A person's photo, or their initial on a pastel picked from their name (the same in Albums and the
/// account service, whose ids differ).
struct Avatar: View {
	let name: String
	let id: String
	let url: String
	let size: CGFloat

	var body: some View {
		let key = name.trimmingCharacters(in: .whitespaces).lowercased()
		let c = avatarColors[stableHash(key.isEmpty ? id : key) % avatarColors.count]
		ZStack {
			c.fill
			Text(name.first.map { String($0).uppercased() } ?? "?")
				.font(.system(size: size * 0.4, weight: .heavy))
				.foregroundStyle(c.ink)
			if !url.isEmpty { RemoteImage(url: url, pixelSize: size * 3) }
		}
		.frame(width: size, height: size)
		.clipShape(Circle())
	}
}

/// The cache key of a signed URL: the path without its query, which changes daily.
func mediaKey(_ url: String) -> String { url.split(separator: "?", maxSplits: 1).first.map(String.init) ?? url }

/// A remote picture, decoded at `pixelSize` (its longest side, in pixels) and cached by its path.
struct RemoteImage: View {
	let url: String
	var pixelSize: CGFloat?
	var contentMode: ContentMode = .fill

	var body: some View {
		LazyImage(request: request) { state in
			if let image = state.image {
				image.resizable().aspectRatio(contentMode: contentMode)
			}
		}
		.animation(.easeOut(duration: 0.15), value: url)
	}

	private var request: ImageRequest? {
		guard let u = URL(string: url) else { return nil }
		var processors: [any ImageProcessing] = []
		if let pixelSize { processors.append(.resize(size: CGSize(width: pixelSize, height: pixelSize), unit: .pixels, contentMode: .aspectFill)) }
		var r = ImageRequest(url: u, processors: processors)
		r.imageID = mediaKey(url)
		return r
	}
}

/// A cover: the photo when there is one, else the kind's gradient. The photo is an overlay, so it
/// fills the size it's given and never widens the layout (a `.fill` image in a ZStack would).
struct Cover: View {
	let kind: AlbumKind
	let url: String?
	var pixelSize: CGFloat = 900

	var body: some View {
		kindGradient(kind)
			.overlay { if let url, !url.isEmpty { RemoteImage(url: url, pixelSize: pixelSize).allowsHitTesting(false) } }
			.clipped()
			// A filled photo spills past the frame; clipping hides it but doesn't stop it taking touches
			// (a tall cover took the taps meant for the filters and buttons above it).
			.contentShape(Rectangle())
	}
}

/// The soft, color-filled backdrop of Apple Invites screens: a 24 px decode of the cover stretched over
/// the screen (no live blur: cheap on an iPhone 8), under a dark scrim.
struct Backdrop: View {
	let kind: AlbumKind
	let url: String?

	var body: some View {
		kindGradient(kind)
			// Enlarging a 24 px picture with smooth interpolation already looks blurred.
			.overlay { if let url, !url.isEmpty { RemoteImage(url: url, pixelSize: 24).allowsHitTesting(false) } }
			.overlay(LinearGradient(colors: [Color(argb: 0x590B0B0F), Color(argb: 0xE60B0B0F)], startPoint: .top, endPoint: .bottom))
			.clipped()
			.ignoresSafeArea()
	}
}

/// The ~24 px placeholder from the API (a data: URI), stretched smoothly. No `.blur`: a filter on every
/// grid tile costs the GPU on each scrolled frame, and the enlargement is blurry enough.
struct Placeholder: View {
	let dataURI: String
	var contentMode: ContentMode = .fill

	var body: some View {
		if let image = Self.decode(dataURI) {
			Image(uiImage: image).resizable().interpolation(.high).aspectRatio(contentMode: contentMode)
		}
	}

	static func decode(_ uri: String) -> UIImage? {
		guard let comma = uri.range(of: "base64,") else { return nil }
		return Data(base64Encoded: String(uri[comma.upperBound...])).flatMap(UIImage.init(data:))
	}
}

/// A photo the way Apple Photos shows it: the tiny placeholder at once, then the quick version
/// (thumbnail or the uploader's preview), then, full screen, the sharp one on top.
struct ProgressiveImage: View {
	let media: Media
	let full: Bool
	var contentMode: ContentMode = .fill

	var body: some View {
		if full, let aspect = media.aspect {
			// Full screen with the shape known: every layer fills the same box, so a lower one never sticks
			// out around the sharp one, and the screen around a wide or tall photo stays black.
			layers(.fill).aspectRatio(aspect, contentMode: .fit)
		} else {
			layers(contentMode)
		}
	}

	private func layers(_ mode: ContentMode) -> some View {
		let quick = full ? media.quickURL : media.gridURL
		return Color.clear
			.overlay { if !media.placeholder.isEmpty { Placeholder(dataURI: media.placeholder, contentMode: mode) } }
			.overlay { if !quick.isEmpty { RemoteImage(url: quick, pixelSize: full ? 480 : 240, contentMode: mode) } }
			.overlay {
				// 1600 px is the display version's own size: never decode an original at full size.
				if full, !media.fullURL.isEmpty, media.fullURL != quick { RemoteImage(url: media.fullURL, pixelSize: 1600, contentMode: mode) }
			}
			.allowsHitTesting(false)
			.clipped()
			.contentShape(Rectangle())
	}
}

/// How saving to Photos is going: a small glass pill above the bottom controls.
struct SaveStatus: View {
	let text: String
	let busy: Bool
	var tint: Color = AppColors.glass

	var body: some View {
		HStack(spacing: 8) {
			if busy { ProgressView().tint(.white).scaleEffect(0.8) } else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.white) }
			Text(text).font(Type.label).foregroundStyle(.white)
		}
		.padding(.horizontal, 14).frame(height: 36)
		.glass(Capsule(), tint: tint)
		.accessibilityElement(children: .combine)
	}
}
