import AlbumsKit
import SwiftUI

/// Perfil › Armazenamento: whether the photos seen stay on this iPhone, album by album, how much room
/// they take, and removing them (`KeptPhotos`). The cache the rest goes to is shown too.
struct StorageView: View {
	@EnvironmentObject private var repo: Repo
	/// Bytes kept per album; nil until counted.
	@State private var usage: [String: Int]?
	@State private var cache = 0
	@State private var keepAll = KeptPhotos.shared.keepByDefault
	/// Bumped when a choice changes: the rows read `KeptPhotos` again.
	@State private var changes = 0
	@State private var clearingAll = false

	private var total: Int { usage?.values.reduce(0, +) ?? 0 }

	var body: some View {
		List {
			Section {
				Toggle("Guardar as fotos que eu vejo", isOn: Binding(get: { keepAll }, set: { on in
					keepAll = on
					Task { await KeptPhotos.shared.setKeepByDefault(on); changes += 1; await reload() }
				}))
			} footer: {
				Text("As fotos que aparecem na tela ficam neste iPhone e abrem na hora da próxima vez, mesmo sem internet. Dos vídeos, só a miniatura. Desligar apaga daqui o que estava guardado; no álbum, nada muda.")
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				ForEach(repo.albums ?? []) { row($0) }
			} header: {
				Text(total == 0 ? "Álbuns" : "Álbuns · \(Self.size(total)) neste iPhone")
			} footer: {
				Text("Escolha álbum por álbum. Deslize um álbum para a esquerda para apagar só o que está guardado dele.")
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				Button("Apagar tudo o que está guardado", role: .destructive) { clearingAll = true }.disabled(total == 0)
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				LabeledContent("Cache temporário", value: cache == 0 ? "Vazio" : Self.size(cache))
				Button("Limpar o cache") {
					KeptPhotos.shared.temporary?.removeAll()
					Task { await reload() }
				}
				.disabled(cache == 0)
			} footer: {
				Text("O resto do que o app baixa (capas, fotos de álbuns que não guardam) passa um tempo aqui. O iPhone esvazia sozinho quando precisa de espaço.")
			}
			.listRowBackground(Color.white.opacity(0.05))
		}
		// The app's tint is white: a switch that's on would be white on white.
		.tint(Ink.mint)
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Armazenamento")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
		.confirmationDialog("Apagar \(Self.size(total)) deste iPhone?", isPresented: $clearingAll, titleVisibility: .visible) {
			Button("Apagar", role: .destructive) { Task { await KeptPhotos.shared.remove(); await reload() } }
		} message: { Text("As fotos continuam nos álbuns, e são baixadas de novo quando você abrir.") }
		.task { await reload() }
	}

	private func row(_ a: Album) -> some View {
		// Read here, not in the binding: the row is drawn again when `changes` moves.
		let _ = changes
		let on = KeptPhotos.shared.keeps(a.id)
		let bytes = usage?[a.id] ?? 0
		return Toggle(isOn: Binding(get: { on }, set: { now in
			Task { await KeptPhotos.shared.setKeeps(a.id, now); changes += 1; await reload() }
		})) {
			HStack(spacing: 12) {
				Cover(kind: a.albumKind, url: repo.coverOf(a), pixelSize: 132)
					.frame(width: 44, height: 44)
					.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
					.accessibilityHidden(true)
				VStack(alignment: .leading, spacing: 1) {
					Text(a.title).font(Type.text(16, .bold)).foregroundStyle(Ink.text).lineLimit(1)
					Text(bytes > 0 ? Self.size(bytes) : "Nada guardado").font(Type.small).foregroundStyle(Ink.muted)
				}
			}
		}
		.swipeActions(allowsFullSwipe: false) {
			if bytes > 0 {
				Button("Apagar", role: .destructive) { Task { await KeptPhotos.shared.remove { $0 == a.id }; await reload() } }
			}
		}
	}

	private func reload() async {
		let kept = await KeptPhotos.shared.usage()
		let temporary = await Task.detached(priority: .utility) { () -> Int in
			guard let c = KeptPhotos.shared.temporary else { return 0 }
			// What was just written or removed is on disk before it's counted.
			c.flush()
			return c.totalSize
		}.value
		usage = kept
		cache = temporary
	}

	/// "54,3 MB", as Ajustes writes it.
	static func size(_ bytes: Int) -> String {
		Int64(bytes).formatted(ByteCountFormatStyle(style: .file, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false, locale: Locale(identifier: "pt_BR")))
	}
}
