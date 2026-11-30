import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Picking a profile photo: the photo picker, then the circle framer (pinch to zoom, drag to place), then
/// a 512 px JPEG. Used by the new-account screen and the profile.
struct AvatarPicker: ViewModifier {
	@Binding var isPresented: Bool
	let onPicked: (Data) -> Void
	@State private var item: PhotosPickerItem?
	@State private var cropping: CropImage?

	struct CropImage: Identifiable { let id = UUID(); let image: UIImage }

	func body(content: Content) -> some View {
		content
			.photosPicker(isPresented: $isPresented, selection: $item, matching: .images, preferredItemEncoding: .compatible)
			.onChange(of: item) { picked in
				guard let picked else { return }
				item = nil
				Task {
					// Decoded at 2048 px at most: a 48 MP photo would not fit an iPhone 8's memory otherwise.
					guard let data = try? await picked.loadTransferable(type: Data.self), let image = downsample(data, maxPixels: 2048) else { return }
					cropping = CropImage(image: image)
				}
			}
			.fullScreenCover(item: $cropping) { c in
				AvatarCropView(image: c.image) { jpeg in
					cropping = nil
					if let jpeg { onPicked(jpeg) }
				}
			}
	}
}

extension View {
	func avatarPicker(isPresented: Binding<Bool>, onPicked: @escaping (Data) -> Void) -> some View {
		modifier(AvatarPicker(isPresented: isPresented, onPicked: onPicked))
	}
}

/// An image decoded at most `maxPixels` on its longest side, upright (EXIF rotation applied).
func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
	guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
	let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
		kCGImageSourceThumbnailMaxPixelSize: maxPixels]
	return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) }
}

/// The circle framer: the photo fills the circle at least; pinch and drag to choose what's in it.
struct AvatarCropView: View {
	let image: UIImage
	let done: (Data?) -> Void

	@State private var scale: CGFloat = 1
	@State private var offset: CGSize = .zero
	@GestureState private var pinch: CGFloat = 1
	@GestureState private var drag: CGSize = .zero

	private let side: CGFloat = 300

	var body: some View {
		let base = baseSize
		let s = clampScale(scale * pinch)
		let o = clampOffset(CGSize(width: offset.width + drag.width, height: offset.height + drag.height), scale: s)
		ZStack {
			// The photo is an overlay: zoomed in, it's bigger than the screen and must not move the buttons.
			Color.black.ignoresSafeArea()
				.overlay {
					Image(uiImage: image)
						.resizable()
						.frame(width: base.width * s, height: base.height * s)
						.offset(o)
				}
				.clipped()
			// Dim everything but the circle: a full-screen shape with a round hole, filled even-odd.
			CircleHole(diameter: side).fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
				.ignoresSafeArea()
				.allowsHitTesting(false)
			Circle().stroke(Color.white.opacity(0.8), lineWidth: 1.5).frame(width: side, height: side).allowsHitTesting(false)
			VStack {
				Text("Ajuste sua foto").font(.system(size: 17, weight: .heavy)).foregroundStyle(.white).padding(.top, 16)
				Text("Arraste e use dois dedos para aproximar").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
				Spacer()
				HStack(spacing: 12) {
					GhostButton(title: "Cancelar") { done(nil) }
					PillButton(title: "Usar foto") { done(render(scale: s, offset: o)) }
				}
				.padding(16)
			}
		}
		.contentShape(Rectangle())
		.gesture(
			SimultaneousGesture(
				MagnificationGesture().updating($pinch) { v, st, _ in st = v }.onEnded { v in
					scale = clampScale(scale * v)
					offset = clampOffset(offset, scale: scale)
				},
				DragGesture().updating($drag) { v, st, _ in st = v.translation }.onEnded { v in
					offset = clampOffset(CGSize(width: offset.width + v.translation.width, height: offset.height + v.translation.height), scale: scale)
				}
			)
		)
		.statusBarHidden()
	}

	/// The image's size at scale 1: just big enough to cover the circle.
	private var baseSize: CGSize {
		let w = image.size.width, h = image.size.height
		let k = side / min(w, h)
		return CGSize(width: w * k, height: h * k)
	}

	private func clampScale(_ s: CGFloat) -> CGFloat { min(max(s, 1), 5) }

	/// The circle always stays inside the photo.
	private func clampOffset(_ o: CGSize, scale: CGFloat) -> CGSize {
		let maxX = (baseSize.width * scale - side) / 2, maxY = (baseSize.height * scale - side) / 2
		return CGSize(width: min(max(o.width, -maxX), maxX), height: min(max(o.height, -maxY), maxY))
	}

	/// What's inside the circle, as a 512 px square JPEG.
	private func render(scale: CGFloat, offset: CGSize) -> Data? {
		let shown = CGSize(width: baseSize.width * scale, height: baseSize.height * scale)
		let k = image.size.width / shown.width // image points per screen point
		let cropInShown = CGRect(x: shown.width / 2 - offset.width - side / 2, y: shown.height / 2 - offset.height - side / 2, width: side, height: side)
		let rect = CGRect(x: cropInShown.minX * k, y: cropInShown.minY * k, width: side * k, height: side * k)
		let out = CGSize(width: 512, height: 512)
		let format = UIGraphicsImageRendererFormat()
		format.scale = 1
		let jpeg = UIGraphicsImageRenderer(size: out, format: format).jpegData(withCompressionQuality: 0.88) { _ in
			let s = out.width / rect.width
			image.draw(in: CGRect(x: -rect.minX * s, y: -rect.minY * s, width: image.size.width * s, height: image.size.height * s))
		}
		return jpeg
	}
}

/// The whole rectangle with a centered round hole (filled even-odd, the hole stays clear).
nonisolated struct CircleHole: Shape {
	let diameter: CGFloat

	func path(in r: CGRect) -> Path {
		var p = Path(r)
		p.addEllipse(in: CGRect(x: r.midX - diameter / 2, y: r.midY - diameter / 2, width: diameter, height: diameter))
		return p
	}
}
