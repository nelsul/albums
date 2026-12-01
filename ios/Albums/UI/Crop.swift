import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Picking a profile photo: the photo picker, then the circle framer (pinch to zoom, drag to place), then
/// a 512 px JPEG. Used by the profile and the album cover. The same as Lite's, in the full app's look.
struct AvatarPicker: ViewModifier {
	@Binding var isPresented: Bool
	/// Width / height of the frame; nil for the profile circle (a 512 px square).
	var aspect: CGFloat?
	let onPicked: (Data) -> Void
	@State private var item: PhotosPickerItem?
	@State private var cropping: CropImage?

	struct CropImage: Identifiable { let id = UUID(); let image: UIImage }

	func body(content: Content) -> some View {
		content
			.photosPicker(isPresented: $isPresented, selection: $item, matching: .images, preferredItemEncoding: .compatible)
			.onChange(of: item) { _, picked in
				guard let picked else { return }
				item = nil
				Task {
					// Decoded at 2048 px at most: a 48 MP photo would not fit an iPhone 8's memory otherwise.
					guard let data = try? await picked.loadTransferable(type: Data.self), let image = downsample(data, maxPixels: 2048) else { return }
					cropping = CropImage(image: image)
				}
			}
			.fullScreenCover(item: $cropping) { c in
				AvatarCropView(image: c.image, aspect: aspect) { jpeg in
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

	/// An album cover: framed 4:3 (fits the album's hero and the home's cards), 1600 px wide at most.
	func coverPicker(isPresented: Binding<Bool>, onPicked: @escaping (Data) -> Void) -> some View {
		modifier(AvatarPicker(isPresented: isPresented, aspect: 4.0 / 3.0, onPicked: onPicked))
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
	var aspect: CGFloat?
	let done: (Data?) -> Void

	@State private var scale: CGFloat = 1
	@State private var offset: CGSize = .zero
	@GestureState private var pinch: CGFloat = 1
	@GestureState private var drag: CGSize = .zero

	@State private var width: CGFloat = 402
	/// The frame: a 300 pt circle, or a rectangle of `aspect` as wide as the screen allows.
	private var frameW: CGFloat { aspect == nil ? 300 : min(width - 32, 480) }
	private var frameH: CGFloat { aspect.map { frameW / $0 } ?? frameW }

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
			// Dim everything but the frame: a full-screen shape with a hole, filled even-odd.
			FrameHole(size: CGSize(width: frameW, height: frameH), round: aspect == nil).fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
				.ignoresSafeArea()
				.allowsHitTesting(false)
			Group {
				if aspect == nil { Circle().stroke(Color.white.opacity(0.8), lineWidth: 1.5) }
				else { RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.8), lineWidth: 1.5) }
			}
			.frame(width: frameW, height: frameH).allowsHitTesting(false)
			VStack {
				Text(aspect == nil ? "Ajuste sua foto" : "Ajuste a capa").font(Type.display(22)).foregroundStyle(.white).padding(.top, 16)
				Text("Arraste e use dois dedos para aproximar").font(Type.text(13)).foregroundStyle(.white.opacity(0.7))
				Spacer()
				HStack(spacing: 12) {
					Button { done(nil) } label: {
						Text("Cancelar").font(Type.text(17, .bold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 54)
					}
					.glassEffect(.regular.interactive(), in: Capsule())
					Button { done(render(scale: s, offset: o)) } label: {
						Text("Usar foto").font(Type.text(17, .bold)).foregroundStyle(Ink.bg).frame(maxWidth: .infinity, minHeight: 54).background(Ink.text, in: Capsule())
					}
					.buttonStyle(.plain)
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
		.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
	}

	/// The image's size at scale 1: just big enough to cover the frame.
	private var baseSize: CGSize {
		let w = image.size.width, h = image.size.height
		let k = max(frameW / w, frameH / h)
		return CGSize(width: w * k, height: h * k)
	}

	private func clampScale(_ s: CGFloat) -> CGFloat { min(max(s, 1), 5) }

	/// The frame always stays inside the photo.
	private func clampOffset(_ o: CGSize, scale: CGFloat) -> CGSize {
		let maxX = (baseSize.width * scale - frameW) / 2, maxY = (baseSize.height * scale - frameH) / 2
		return CGSize(width: min(max(o.width, -maxX), maxX), height: min(max(o.height, -maxY), maxY))
	}

	/// What's inside the frame, as JPEG: a 512 px square (profile), or 1600 px wide at most (cover).
	private func render(scale: CGFloat, offset: CGSize) -> Data? {
		let shown = CGSize(width: baseSize.width * scale, height: baseSize.height * scale)
		let k = image.size.width / shown.width // image points per screen point
		let cropInShown = CGRect(x: shown.width / 2 - offset.width - frameW / 2, y: shown.height / 2 - offset.height - frameH / 2, width: frameW, height: frameH)
		let rect = CGRect(x: cropInShown.minX * k, y: cropInShown.minY * k, width: frameW * k, height: frameH * k)
		let outW: CGFloat = aspect == nil ? 512 : min(1600, rect.width * image.scale)
		let out = CGSize(width: outW, height: outW * frameH / frameW)
		let format = UIGraphicsImageRendererFormat()
		format.scale = 1
		return UIGraphicsImageRenderer(size: out, format: format).jpegData(withCompressionQuality: aspect == nil ? 0.88 : 0.86) { _ in
			let s = out.width / rect.width
			image.draw(in: CGRect(x: -rect.minX * s, y: -rect.minY * s, width: image.size.width * s, height: image.size.height * s))
		}
	}
}

/// The whole rectangle with a centered hole, round or a rounded rectangle (filled even-odd: the hole stays clear).
nonisolated struct FrameHole: Shape {
	let size: CGSize
	let round: Bool

	func path(in r: CGRect) -> Path {
		var p = Path(r)
		let hole = CGRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height)
		if round { p.addEllipse(in: hole) } else { p.addRoundedRect(in: hole, cornerSize: CGSize(width: 24, height: 24), style: .continuous) }
		return p
	}
}
