import AlbumsKit
import SwiftUI

/// A new album of any kind, or the owner editing one (`albumID`): the kind, name, dates and where, in the look
/// the album will have inside (trips in blue, Christmas in pine green and red, the other kinds in the app's
/// colors). Dates are optional. The same as Android's AlbumFormScreen.
struct AlbumFormView: View {
	var albumID: String?
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var kind: AlbumKind = .trip
	@State private var title = ""
	@State private var place = ""
	@State private var start: Date?
	@State private var end: Date?
	@State private var loaded = false
	@State private var picking: Which?
	@State private var busy = false
	@State private var error: String?
	@FocusState private var focus: Field?

	private enum Which: Identifiable { case start, end; var id: Self { self } }
	private enum Field { case title, place }

	private var editing: Album? { albumID.flatMap { id in repo.albums?.first { $0.id == id } } }
	private var p: AlbumPalette { .of(kind) }
	private var trip: Bool { kind == .trip }
	private var canSave: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty && !busy && (albumID == nil || editing != nil) }

	var body: some View {
		VStack(spacing: 0) {
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					HStack(spacing: 12) {
						Button { dismiss() } label: {
							Image(systemName: "xmark").font(.app(size: 17, weight: .semibold)).foregroundStyle(p.text)
								.frame(width: 44, height: 44).background(p.surface, in: Circle())
						}
						.buttonStyle(.plain).accessibilityLabel("Cancelar")
						Text(albumID != nil ? "Editar álbum" : "Novo álbum").font(Type.title).foregroundStyle(p.text)
					}
					.padding(.top, 6)

					// The kind sets the album's look, so it comes first: all of them in sight, in rows of three (a
					// short last row keeps the cards' width).
					Text("Tipo").font(Type.small).foregroundStyle(p.muted).padding(.top, 18).padding(.bottom, 8).padding(.leading, 4)
					LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
						ForEach(AlbumKind.allCases, id: \.self) { k in
							KindCard(kind: k, on: k == kind, palette: p) { kind = k }
						}
					}
					.padding(.bottom, 20)

					VStack(spacing: 0) {
						field(trip ? "Nome da viagem" : "Nome do álbum", text: $title, hint: Self.hint(kind), big: true, max: 80).focused($focus, equals: .title)
						Divider().overlay(p.line)
						HStack(spacing: 0) {
							dateCell(trip ? "Ida" : "Começa", start) { focus = nil; picking = .start }
							Rectangle().fill(p.line).frame(width: 1, height: 64)
							dateCell(trip ? "Volta" : "Termina", end) { focus = nil; picking = .end }
						}
						Divider().overlay(p.line)
						field(trip ? "Para onde? (opcional)" : "Onde? (opcional)", text: $place, hint: Self.placeHint(kind), max: 120).focused($focus, equals: .place)
					}
					.background(p.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
					.overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(p.line, lineWidth: 1))

					HStack(alignment: .center, spacing: 0) {
						Text(trip ? "Com as datas, cada dia da viagem vira um cartão e as fotos se organizam sozinhas." : "As datas são opcionais.")
							.font(.app(size: 12)).foregroundStyle(p.muted)
						Spacer(minLength: 8)
						if start != nil {
							Button("Sem datas") { start = nil; end = nil }
								.font(.app(size: 13, weight: .heavy)).foregroundStyle(p.link).buttonStyle(.plain).touchTarget()
						}
					}
					.padding(.top, 10).padding(.leading, 4)
					if let error { Text(error).font(Type.label).foregroundStyle(Color(hex: 0xFF9C9C)).padding(.top, 12).padding(.leading, 4) }
				}
				.padding(.horizontal, 16)
			}
			// Below the fields, not over them: with the keyboard open, the fields scroll above the button.
			TactileButton(title: busy ? (albumID != nil ? "Salvando…" : "Criando…") : (albumID != nil ? "Salvar" : trip ? "Criar viagem" : "Criar álbum"),
				fill: p.accent, edge: p.accentEdge, ink: p.accentInk, action: save)
				.opacity(canSave ? 1 : 0.55)
				.disabled(!canSave)
				.padding(16)
		}
		.background(p.bg.ignoresSafeArea())
		.onAppear {
			guard !loaded else { return }
			loaded = true
			if let a = editing {
				kind = a.albumKind; title = a.title; place = a.place
				start = Self.date(a.startsOn); end = Self.date(a.endsOn ?? a.startsOn)
			} else {
				focus = .title
			}
		}
		.sheet(item: $picking) { which in
			DaySheet(title: which == .start ? (trip ? "Ida" : "Começa") : (trip ? "Volta" : "Termina"), date: which == .start ? start : end ?? start,
				from: which == .end ? start : nil, palette: p) { d in
				if which == .start {
					start = d
					if let e = end, e < d { end = d }
				} else {
					end = d
				}
				picking = nil
			}
			.presentationDetents([.height(470)])
		}
	}

	private func field(_ label: String, text: Binding<String>, hint: String, big: Bool = false, max: Int) -> some View {
		VStack(alignment: .leading, spacing: 4) {
			Text(label).font(Type.small).foregroundStyle(p.muted)
			TextField("", text: text, prompt: Text(hint).foregroundColor(p.muted.opacity(0.6)))
				.font(big ? .app(size: 17, weight: .heavy) : Type.body).foregroundStyle(p.text).tint(p.accent)
				.textInputAutocapitalization(.sentences).submitLabel(.next)
				.onChange(of: text.wrappedValue) { v in if v.count > max { text.wrappedValue = String(v.prefix(max)) } }
		}
		.padding(.horizontal, 16).padding(.vertical, 10)
	}

	private func dateCell(_ label: String, _ date: Date?, tap: @escaping () -> Void) -> some View {
		Button(action: tap) {
			VStack(alignment: .leading, spacing: 4) {
				Text(label).font(Type.small).foregroundStyle(p.muted)
				Text(date.map(Self.label) ?? "Escolher").font(.app(size: 15, weight: .semibold))
					.foregroundStyle(date == nil ? p.accentText : p.text)
			}
			.frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).padding(.horizontal, 16)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel("Escolher a data: \(label.lowercased())")
	}

	static func label(_ d: Date) -> String {
		let day = Day(d, in: .current)
		return "\(Trips.range(day, nil)) \(day.year)"
	}

	/// An album's day ("2027-01-12") as a date on this phone's calendar.
	private static func date(_ iso: String?) -> Date? {
		guard let d = Day(iso) else { return nil }
		return Calendar.current.date(from: DateComponents(year: d.year, month: d.month, day: d.day))
	}

	private static func hint(_ k: AlbumKind) -> String {
		switch k {
		case .trip: "Ex.: Patagônia"
		case .wedding: "Ex.: Casamento da Ana e do Bruno"
		case .birthday: "Ex.: 30 da Carla"
		case .dayOut: "Ex.: Piquenique no parque"
		case .nightOut: "Ex.: Show de sexta"
		case .christmas: "Ex.: Amigo oculto da família"
		case .other: "Ex.: Formatura"
		}
	}

	private static func placeHint(_ k: AlbumKind) -> String {
		switch k {
		case .trip: "Ex.: Calafate, Chaltén e Ushuaia"
		case .wedding: "Ex.: Fazenda Santa Clara"
		case .birthday: "Ex.: Casa da Carla"
		case .dayOut: "Ex.: Parque Barigui"
		case .nightOut: "Ex.: Ópera de Arame"
		case .christmas: "Ex.: Casa da vó"
		case .other: "Ex.: Teatro Guaíra"
		}
	}

	private func save() {
		let name = title.trimmingCharacters(in: .whitespaces)
		guard canSave else { return }
		busy = true; error = nil
		let s = start.map { Day($0, in: .current).iso }
		let e = (end ?? start).map { Day($0, in: .current).iso }
		let spot = place.trimmingCharacters(in: .whitespaces)
		Task {
			defer { busy = false }
			do {
				if let albumID {
					let a = try await API.updateAlbum(albumID, title: name, place: spot, startsOn: s, endsOn: e,
						kind: kind == editing?.albumKind ? nil : kind)
					repo.put(a)
					dismiss()
				} else {
					let a = try await API.createAlbum(NewAlbum(kind: kind, title: name, place: spot, startsOn: s, endsOn: e))
					repo.albums = [a] + (repo.albums ?? [])
					// Replace this screen with the new album, so "back" goes home.
					repo.path.removeLast()
					repo.path.append(.album(a.id))
				}
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// One kind, in the gradient its albums show before they have photos.
private struct KindCard: View {
	let kind: AlbumKind
	let on: Bool
	let palette: AlbumPalette
	let pick: () -> Void

	var body: some View {
		Button(action: pick) {
			ZStack(alignment: .bottomLeading) {
				kindGradient(kind)
				// A dark wash behind the name, so it reads on the light gradients too.
				Text(kind.label).font(.app(size: 13, weight: .heavy)).foregroundStyle(.white).lineLimit(2)
					.padding(.horizontal, 5).padding(.vertical, 1)
					.background(Color.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
					.padding(.horizontal, 10).padding(.vertical, 8)
			}
			.frame(maxWidth: .infinity).frame(height: 64)
			.overlay(alignment: .topTrailing) {
				if on {
					Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(palette.pickInk)
						.frame(width: 20, height: 20).background(palette.pick, in: Circle()).padding(6)
				}
			}
			.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
			.overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(on ? palette.pick : palette.line, lineWidth: on ? 3 : 1))
		}
		.buttonStyle(.plain)
		.accessibilityLabel(kind.label)
		.accessibilityAddTraits(on ? [.isSelected] : [])
	}
}

/// One day, in the album's colors.
private struct DaySheet: View {
	let title: String
	@State var date: Date
	let from: Date?
	let palette: AlbumPalette
	let done: (Date) -> Void

	init(title: String, date: Date?, from: Date?, palette: AlbumPalette, done: @escaping (Date) -> Void) {
		self.title = title
		self._date = State(initialValue: date ?? from ?? Date())
		self.from = from
		self.palette = palette
		self.done = done
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Text(title).font(.app(size: 20, weight: .heavy)).foregroundStyle(palette.text)
				Spacer()
				Button("Pronto") { done(date) }.font(.app(size: 16, weight: .bold)).foregroundStyle(palette.accentText).touchTarget()
			}
			// accentText, not the accent: the calendar draws today, the picked day and its arrows in the tint, as
			// text on the surface, and Christmas red is too dark there. Android Lite's dialog uses it the same way.
			DatePicker("", selection: $date, in: (from ?? .distantPast)..., displayedComponents: .date)
				.datePickerStyle(.graphical)
				.tint(palette.accentText)
				.environment(\.locale, Locale(identifier: "pt_BR"))
		}
		.padding(16)
		.frame(maxHeight: .infinity, alignment: .top)
		.background(palette.surface.ignoresSafeArea())
		.preferredColorScheme(.dark)
	}
}
