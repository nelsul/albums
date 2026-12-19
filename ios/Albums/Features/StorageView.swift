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
	/// The album whose kept photos are about to go (its bin was tapped).
	@State private var clearing: Album?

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
				Text("Escolha álbum por álbum. A lixeira apaga só o que está guardado daquele álbum; o álbum continua guardando o que você vir depois.")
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
		.confirmationDialog("Apagar o que está guardado de \(clearing?.title ?? "este álbum")?", isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }), titleVisibility: .visible) {
			Button("Apagar \(Self.size(clearing.flatMap { usage?[$0.id] } ?? 0))", role: .destructive) {
				if let a = clearing { Task { await KeptPhotos.shared.remove { $0 == a.id }; await reload() } }
			}
		} message: { Text("As fotos continuam no álbum, e são baixadas de novo quando você abrir.") }
		.task { await reload() }
	}

	private func row(_ a: Album) -> some View {
		// Read here, not in the binding: the row is drawn again when `changes` moves.
		let _ = changes
		let on = KeptPhotos.shared.keeps(a.id)
		let bytes = usage?[a.id] ?? 0
		return HStack(spacing: 12) {
			Cover(kind: a.albumKind, url: repo.coverOf(a), pixelSize: 132)
				.frame(width: 44, height: 44)
				.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
				.accessibilityHidden(true)
			VStack(alignment: .leading, spacing: 1) {
				Text(a.title).font(Type.text(16, .bold)).foregroundStyle(Ink.text).lineLimit(1)
				Text(bytes > 0 ? Self.size(bytes) : "Nada guardado").font(Type.small).foregroundStyle(Ink.muted)
			}
			.accessibilityElement(children: .combine)
			Spacer(minLength: 4)
			// The bin, in sight (it was a swipe nobody finds), in the color of things that delete.
			if bytes > 0 {
				Button { clearing = a } label: {
					Image(systemName: "trash").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.error)
						.frame(width: 36, height: 36).background(Ink.error.opacity(0.14), in: Circle())
						.frame(width: 44, height: 44).contentShape(Rectangle())
				}
				.buttonStyle(.borderless)
				.accessibilityLabel("Apagar o que está guardado de \(a.title), \(Self.size(bytes))")
			}
			Toggle("Guardar as fotos de \(a.title)", isOn: Binding(get: { on }, set: { now in
				Task { await KeptPhotos.shared.setKeeps(a.id, now); changes += 1; await reload() }
			}))
			.labelsHidden()
		}
		.swipeActions(allowsFullSwipe: false) {
			if bytes > 0 {
				Button(role: .destructive) { clearing = a } label: { Label("Apagar", systemImage: "trash") }
					// The list's tint is the switches' green: a button that deletes is red.
					.tint(Color(hex: 0xE5484D))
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
