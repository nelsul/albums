import AlbumsKit
import SwiftUI

/// What's on its way to an album: how much is sent, one row per file (retry what failed, cancel by
/// holding a row), and "Só no Wi-Fi". Uploads keep going with the app closed.
struct UploadsView: View {
	let albumID: String
	@EnvironmentObject private var repo: Repo
	@EnvironmentObject private var uploader: Uploader
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		let p = Palette.of(repo.album(albumID)?.albumKind ?? .other)
		let mine = Array(uploader.jobs.filter { $0.albumID == albumID }.reversed())
		let total = max(1, mine.reduce(Int64(0)) { $0 + $1.size })
		let done = mine.reduce(Int64(0)) { $0 + uploader.sent($1) }
		let active = mine.filter(\.active).count
		let _ = uploader.progressTick
		NavigationStack {
			List {
				if !mine.isEmpty {
					Section {
						VStack(alignment: .leading, spacing: 8) {
							HStack(alignment: .lastTextBaseline, spacing: 4) {
								Text(size(done)).font(Type.display(30)).foregroundStyle(p.accent)
								Text("de \(size(total))").font(Type.text(17, .semibold)).foregroundStyle(p.muted)
							}
							ProgressView(value: Double(done), total: Double(total)).tint(p.accent)
							if uploader.offline && active > 0 {
								Label("Sem conexão. Os envios continuam sozinhos quando ela voltar.", systemImage: "wifi.slash").font(Type.small).foregroundStyle(p.text)
							} else {
								Text("Continua mesmo se você fechar o app. Vai em qualidade original.").font(Type.small).foregroundStyle(p.muted)
							}
						}
						.padding(.vertical, 6)
					}
				}
				Section {
					if mine.isEmpty { Text("Nada sendo enviado.").foregroundStyle(p.muted) }
					if mine.filter({ $0.state == .failed }).count > 1 {
						Button { uploader.retryFailed(albumID) } label: {
							Label("Tentar todos de novo", systemImage: "arrow.clockwise").font(Type.text(15, .bold)).frame(maxWidth: .infinity, minHeight: 44)
						}
						.tint(p.accent)
					}
					ForEach(mine) { j in row(j, p) }
				}
				Section {
					Toggle(isOn: $uploader.wifiOnly) {
						VStack(alignment: .leading, spacing: 1) {
							Text("Só no Wi-Fi").font(Type.text(15, .bold))
							Text("Os próximos envios esperam o Wi-Fi").font(Type.small).foregroundStyle(p.muted)
						}
					}
					.tint(p.accent)
				}
			}
			.scrollContentBackground(.hidden)
			.background(p.bg.ignoresSafeArea())
			.navigationTitle(active > 0 ? "Enviando \(active)" : mine.isEmpty ? "Envios" : "Tudo enviado")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) { Button("OK") { uploader.clearFinished(); dismiss() } }
			}
		}
	}

	private func row(_ job: UploadJob, _ p: Palette) -> some View {
		let pct = Int(uploader.sent(job) * 100 / max(job.size, 1))
		let label: String = switch job.state {
		case .done: "Pronto"
		case .failed: "Erro"
		case .waiting, .preparing: uploader.offline ? "Sem conexão" : job.wifiOnly ? "Esperando Wi-Fi" : "Na fila"
		default: "\(pct)%"
		}
		return HStack(spacing: 12) {
			Color.white.opacity(0.08)
				.overlay { if let img = uploader.previewImage(job) { Image(uiImage: img).resizable().scaledToFill() } }
				.frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
			VStack(alignment: .leading, spacing: 2) {
				Text(job.name).font(Type.text(14, .bold)).lineLimit(1)
				Text(job.error ?? size(job.size)).font(Type.small).foregroundStyle(job.error != nil ? Ink.error : p.muted).lineLimit(2)
			}
			Spacer(minLength: 0)
			if job.state == .failed {
				Button { uploader.retry(job.id) } label: { Image(systemName: "arrow.clockwise").font(.system(size: 17, weight: .bold)).frame(width: 44, height: 44) }
					.buttonStyle(.borderless).accessibilityLabel("Tentar de novo")
			} else {
				Text(label).font(Type.text(12, .heavy)).monospacedDigit()
					.foregroundStyle(job.state == .done ? Ink.mintInk : p.text)
					.padding(.horizontal, 9).padding(.vertical, 5)
					.background(job.state == .done ? Ink.mint : Color.white.opacity(0.1), in: Capsule())
			}
		}
		.swipeActions { if job.active { Button("Cancelar", role: .destructive) { uploader.cancel(job.id) } } }
	}

	private func size(_ bytes: Int64) -> String {
		ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
	}
}
