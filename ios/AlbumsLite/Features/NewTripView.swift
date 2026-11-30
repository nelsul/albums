import AlbumsKit
import SwiftUI

/// A new trip: name, dates and where. Already in the trip's look (Cotinha in blue).
struct NewTripView: View {
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var title = ""
	@State private var place = ""
	@State private var start: Date?
	@State private var end: Date?
	@State private var picking: Which?
	@State private var busy = false
	@State private var error: String?
	@FocusState private var focus: Field?

	private enum Which: Identifiable { case start, end; var id: Self { self } }
	private enum Field { case title, place }

	var body: some View {
		VStack(spacing: 0) {
			ScrollView {
				VStack(alignment: .leading, spacing: 0) {
					HStack(spacing: 12) {
						Button { dismiss() } label: {
							Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(TripColors.text)
								.frame(width: 44, height: 44).background(TripColors.surface, in: Circle())
						}
						.buttonStyle(.plain).accessibilityLabel("Cancelar")
						Text("Nova viagem").font(Type.title).foregroundStyle(TripColors.text)
					}
					.padding(.top, 6).padding(.bottom, 20)

					VStack(spacing: 0) {
						field("Nome da viagem", text: $title, hint: "Ex.: Patagônia", big: true, max: 80).focused($focus, equals: .title)
						Divider().overlay(TripColors.line)
						HStack(spacing: 0) {
							dateCell("Ida", start) { focus = nil; picking = .start }
							Rectangle().fill(TripColors.line).frame(width: 1, height: 64)
							dateCell("Volta", end) { focus = nil; picking = .end }
						}
						Divider().overlay(TripColors.line)
						field("Para onde? (opcional)", text: $place, hint: "Ex.: Calafate, Chaltén e Ushuaia", max: 120).focused($focus, equals: .place)
					}
					.background(TripColors.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
					.overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(TripColors.line, lineWidth: 1))

					Text("Com as datas, cada dia da viagem vira um cartão e as fotos se organizam sozinhas.")
						.font(.system(size: 12)).foregroundStyle(TripColors.muted).padding(.top, 10).padding(.leading, 4)
					if let error { Text(error).font(Type.label).foregroundStyle(Color(hex: 0xFF9C9C)).padding(.top, 12).padding(.leading, 4) }
				}
				.padding(.horizontal, 16)
			}
			// Below the fields, not over them: with the keyboard open, the fields scroll above the button.
			TactileButton(title: busy ? "Criando…" : "Criar viagem", action: create)
				.opacity(title.trimmingCharacters(in: .whitespaces).isEmpty ? 0.55 : 1)
				.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || busy)
				.padding(16)
		}
		.background(TripColors.bg.ignoresSafeArea())
		.onAppear { focus = .title }
		.sheet(item: $picking) { which in
			DaySheet(title: which == .start ? "Ida" : "Volta", date: which == .start ? start : end ?? start, from: which == .end ? start : nil) { d in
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
			Text(label).font(Type.small).foregroundStyle(TripColors.muted)
			TextField("", text: text, prompt: Text(hint).foregroundColor(TripColors.muted.opacity(0.6)))
				.font(big ? .system(size: 17, weight: .heavy) : Type.body).foregroundStyle(TripColors.text).tint(TripColors.accent)
				.textInputAutocapitalization(.sentences).submitLabel(.next)
				.onChange(of: text.wrappedValue) { v in if v.count > max { text.wrappedValue = String(v.prefix(max)) } }
		}
		.padding(.horizontal, 16).padding(.vertical, 10)
	}

	private func dateCell(_ label: String, _ date: Date?, tap: @escaping () -> Void) -> some View {
		Button(action: tap) {
			VStack(alignment: .leading, spacing: 4) {
				Text(label).font(Type.small).foregroundStyle(TripColors.muted)
				Text(date.map(Self.label) ?? "Escolher").font(.system(size: 15, weight: .semibold))
					.foregroundStyle(date == nil ? TripColors.accent : TripColors.text)
			}
			.frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).padding(.horizontal, 16)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityLabel("Escolher a data de \(label.lowercased())")
	}

	static func label(_ d: Date) -> String {
		let day = Day(d, in: .current)
		return "\(Trips.range(day, nil)) \(day.year)"
	}

	private func create() {
		let name = title.trimmingCharacters(in: .whitespaces)
		guard !name.isEmpty, !busy else { return }
		busy = true; error = nil
		let s = start.map { Day($0, in: .current).iso }
		let e = (end ?? start).map { Day($0, in: .current).iso }
		Task {
			defer { busy = false }
			do {
				let a = try await API.createAlbum(NewAlbum(kind: .trip, title: name, place: place.trimmingCharacters(in: .whitespaces), startsOn: s, endsOn: e))
				repo.albums = [a] + (repo.albums ?? [])
				// Replace this screen with the new album, so "back" goes home.
				repo.path.removeLast()
				repo.path.append(.album(a.id))
			} catch { self.error = repo.handle(error) }
		}
	}
}

/// One day, in the trip's colors.
private struct DaySheet: View {
	let title: String
	@State var date: Date
	let from: Date?
	let done: (Date) -> Void

	init(title: String, date: Date?, from: Date?, done: @escaping (Date) -> Void) {
		self.title = title
		self._date = State(initialValue: date ?? from ?? Date())
		self.from = from
		self.done = done
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			HStack {
				Text(title).font(.system(size: 20, weight: .heavy)).foregroundStyle(TripColors.text)
				Spacer()
				Button("Pronto") { done(date) }.font(.system(size: 16, weight: .bold)).foregroundStyle(TripColors.accent).touchTarget()
			}
			DatePicker("", selection: $date, in: (from ?? .distantPast)..., displayedComponents: .date)
				.datePickerStyle(.graphical)
				.tint(TripColors.accent)
				.environment(\.locale, Locale(identifier: "pt_BR"))
		}
		.padding(16)
		.frame(maxHeight: .infinity, alignment: .top)
		.background(TripColors.surface.ignoresSafeArea())
		.preferredColorScheme(.dark)
	}
}
