import AlbumsKit
import SwiftUI

/// What's on its way to this album: Cotinha's "Enviado" card, then one row per file.
struct UploadsView: View {
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@Environment(\.dismiss) private var dismiss
	let albumID: String

	var body: some View {
		let p = AlbumPalette.of(repo.album(albumID)?.albumKind ?? .trip)
		let mine = uploader.jobs.filter { $0.albumID == albumID }.reversed()
		let total = max(1, mine.reduce(Int64(0)) { $0 + $1.size })
		let done = mine.reduce(Int64(0)) { $0 + uploader.sent($1) }
		let active = mine.filter(\.active).count
		let _ = uploader.progressTick

		ZStack(alignment: .bottom) {
			p.bg.ignoresSafeArea()
			ScrollView {
				VStack(alignment: .leading, spacing: 8) {
					HStack(spacing: 10) {
						Button { dismiss() } label: {
							Image(systemName: "chevron.left").font(.app(size: 18, weight: .semibold)).foregroundStyle(p.text)
								.frame(width: 44, height: 44).background(p.tile, in: Circle())
						}
						.buttonStyle(.plain).accessibilityLabel("Voltar")
						VStack(alignment: .leading, spacing: 0) {
							Text(repo.album(albumID)?.title ?? "").font(Type.small).foregroundStyle(p.muted)
							Text(active > 0 ? "Enviando \(active) \(active == 1 ? "arquivo" : "arquivos")" : mine.isEmpty ? "Nada sendo enviado" : "Tudo enviado")
								.font(.app(size: 22, weight: .heavy)).foregroundStyle(p.text)
						}
					}
					.padding(.top, 6).padding(.bottom, 8)

					if !mine.isEmpty {
						VStack(alignment: .leading, spacing: 0) {
							HStack {
								Text("Enviado").font(.app(size: 13)).foregroundStyle(p.muted)
								Spacer()
								Text("qualidade original").font(.app(size: 13)).foregroundStyle(p.muted)
							}
							HStack(alignment: .lastTextBaseline, spacing: 0) {
								Text(mb(done)).font(.app(size: 30, weight: .heavy)).foregroundStyle(p.accent)
								Text(" de \(mb(total))").font(Type.heading).foregroundStyle(p.muted)
							}
							.padding(.top, 4)
							ProgressBar(fraction: Double(done) / Double(total), fill: p.accent, stripe: p.accentEdge, track: p.surface).padding(.top, 10)
							Text("Continua mesmo se você fechar o app.").font(.app(size: 12)).foregroundStyle(p.muted).padding(.top, 10)
						}
						.padding(16)
						.background(p.tile, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
						.overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(p.line, lineWidth: 1))
					}

					ForEach(Array(mine)) { j in JobRow(job: j, done: uploader.sent(j), palette: p) }

					Button { uploader.wifiOnly.toggle() } label: {
						HStack {
							VStack(alignment: .leading, spacing: 1) {
								Text("Só no Wi-Fi").font(.app(size: 14, weight: .heavy)).foregroundStyle(p.text)
								Text("Os próximos envios esperam o Wi-Fi").font(.app(size: 12)).foregroundStyle(p.muted)
							}
							Spacer()
							Capsule().fill(uploader.wifiOnly ? p.accent : p.line).frame(width: 52, height: 32)
								.overlay(alignment: uploader.wifiOnly ? .trailing : .leading) { Circle().fill(Color(hex: 0xF2F5F9)).frame(width: 26, height: 26).padding(3) }
						}
						.padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 10)
						.background(p.tile, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
					}
					.buttonStyle(.plain)
					.accessibilityAddTraits(uploader.wifiOnly ? [.isButton, .isSelected] : .isButton)
				}
				.padding(.horizontal, 16).padding(.bottom, 120)
				.animation(.easeOut(duration: 0.2), value: uploader.wifiOnly)
			}
			TactileButton(title: "Voltar para o álbum", fill: p.accent, edge: p.accentEdge, ink: p.accentInk) {
				uploader.clearFinished()
				dismiss()
			}
			.padding(16)
		}
	}
}

private struct JobRow: View {
	@EnvironmentObject private var uploader: Uploader
	let job: UploadJob
	let done: Int64
	let palette: AlbumPalette
	/// Asked first: a big video may be halfway there.
	@State private var cancelling = false

	private var cancellable: Bool { job.active || job.state == .failed }

	var body: some View {
		let p = palette
		let (label, color): (String, StickerColor) = {
			switch job.state {
			case .done: return ("Pronto", Stickers.mint)
			case .failed: return ("Erro", Stickers.peach)
			case .waiting, .preparing: return (uploader.offline ? "Sem conexão" : job.wifiOnly ? "Esperando Wi-Fi" : "Na fila", StickerColor(fill: p.surface, edge: p.surface, ink: p.soft))
			default: return ("\(Int(done * 100 / max(job.size, 1)))%", StickerColor(fill: p.accent, edge: p.accent, ink: p.accentInk))
			}
		}()
		HStack(spacing: 12) {
			LocalPreview(job: job).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
			VStack(alignment: .leading, spacing: 1) {
				Text(job.name).font(.app(size: 14, weight: .heavy)).foregroundStyle(p.text).lineLimit(1)
				Text(job.error ?? mb(job.size)).font(.app(size: 12)).foregroundStyle(job.error != nil ? Color(hex: 0xFFB38A) : p.muted).lineLimit(2)
			}
			Spacer(minLength: 0)
			if job.state == .failed {
				Button { uploader.retry(job.id) } label: {
					Image(systemName: "arrow.clockwise").font(.app(size: 17, weight: .semibold)).foregroundStyle(p.text)
						.frame(width: 44, height: 44).background(p.surface, in: Circle())
				}
				.buttonStyle(.plain).accessibilityLabel("Tentar de novo")
			} else {
				Text(label).font(.app(size: 12, weight: .heavy)).foregroundStyle(color.ink)
					.padding(.horizontal, 9).padding(.vertical, 5).background(color.fill, in: RoundedRectangle(cornerRadius: 10))
			}
			if cancellable {
				Button { cancelling = true } label: {
					Image(systemName: "xmark").font(.app(size: 15, weight: .semibold)).foregroundStyle(p.muted)
						.frame(width: 44, height: 44).contentShape(Circle())
				}
				.buttonStyle(.plain).accessibilityLabel("Cancelar envio")
			}
		}
		.padding(8)
		.background(p.tile, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
		.contextMenu {
			if cancellable { Button("Cancelar envio", role: .destructive) { cancelling = true } }
		}
		.confirmationDialog("Cancelar o envio?", isPresented: $cancelling, titleVisibility: .visible) {
			Button("Cancelar envio", role: .destructive) { uploader.cancel(job.id) }
			Button("Continuar", role: .cancel) {}
		} message: {
			Text("\(job.isVideo ? "O vídeo" : "A foto") não vai para o álbum. Para mandar depois, escolha de novo.")
		}
	}
}

/// The ~480 px picture the uploader made of a file still on this phone.
struct LocalPreview: View {
	@EnvironmentObject private var uploader: Uploader
	let job: UploadJob

	var body: some View {
		Color(hex: 0x1C2430).overlay {
			if let image = uploader.previewImage(job) {
				Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
			} else if job.isVideo {
				LinearGradient(colors: [Color(hex: 0x26445C), Color(hex: 0x14202C)], startPoint: .topLeading, endPoint: .bottomTrailing)
			}
		}
		.clipped()
	}
}

/// Cotinha's progress bar: solid for what's done, striped for what's moving.
private struct ProgressBar: View {
	let fraction: Double
	let fill: Color
	let stripe: Color
	let track: Color

	var body: some View {
		GeometryReader { g in
			Capsule().fill(track)
				.overlay(alignment: .leading) {
					Capsule().fill(fill)
						.overlay(
							Canvas { ctx, size in
								var x = -size.height
								while x < size.width {
									var path = Path()
									path.move(to: CGPoint(x: x, y: size.height))
									path.addLine(to: CGPoint(x: x + size.height, y: 0))
									ctx.stroke(path, with: .color(stripe), lineWidth: 4)
									x += 12
								}
							}
						)
						.clipShape(Capsule())
						.frame(width: g.size.width * min(1, max(0, fraction)))
				}
		}
		.frame(height: 12)
		.animation(.easeOut(duration: 0.3), value: fraction)
	}
}

func mb(_ bytes: Int64) -> String {
	switch bytes {
	case (1 << 30)...: return String(format: "%.1f GB", Double(bytes) / Double(1 << 30)).replacingOccurrences(of: ".", with: ",")
	case (1 << 20)...: return "\(bytes >> 20) MB"
	default: return "\(max(1, bytes >> 10)) KB"
	}
}
