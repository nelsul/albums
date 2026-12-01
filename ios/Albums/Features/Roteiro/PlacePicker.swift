import AlbumsKit
import MapKit
import SwiftUI

/// Finds a place, for free: search OpenStreetMap as you type, paste a Google Maps link (or the text
/// Google Maps shares), or drop a pin on the map. Calls `picked` with the result.
struct PlacePicker: View {
	let near: CLLocationCoordinate2D
	var saved: [TripPlace] = []
	let picked: (PlaceResult) -> Void
	var pickedSaved: ((TripPlace) -> Void)?
	@EnvironmentObject private var repo: Repo
	@State private var query = ""
	@State private var results: [PlaceResult] = []
	@State private var searching = false
	@State private var error: String?
	@State private var pinning = false
	@State private var reading = false
	@FocusState private var typing: Bool

	var body: some View {
		List {
			Section {
				HStack {
					Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
					TextField("Buscar lugar", text: $query).autocorrectionDisabled().focused($typing).submitLabel(.search)
					if searching { ProgressView() }
				}
			} footer: {
				if !results.isEmpty { Text("Resultados do OpenStreetMap") }
			}
			if let error { Text(error).foregroundStyle(Ink.error) }
			if !results.isEmpty {
				Section {
					ForEach(results) { r in
						Button { picked(r) } label: { row(r.name, r.detail) }
					}
				}
			}
			Section("Não achou?") {
				// The system's paste button: what was copied comes in without the "allow paste" alert.
				HStack(spacing: 12) {
					if reading { ProgressView() } else { Image(systemName: "link").foregroundStyle(Ink.peach) }
					VStack(alignment: .leading) {
						Text("Link do Google Maps").foregroundStyle(Ink.text)
						Text("No Google Maps: Compartilhar › Copiar, e cole aqui").font(Type.small).foregroundStyle(Ink.muted)
					}
					Spacer(minLength: 0)
					PasteButton(payloadType: String.self) { strings in
						if let text = strings.first { Task { @MainActor in paste(text) } }
					}
					.labelStyle(.titleOnly)
					.disabled(reading)
				}
				Button { pinning = true } label: {
					Label { Text("Marcar no mapa").foregroundStyle(Ink.text) } icon: { Image(systemName: "mappin.and.ellipse").foregroundStyle(Ink.mint) }
				}
			}
			if let pickedSaved, !saved.isEmpty {
				Section("Lugares da viagem") {
					ForEach(saved) { pl in Button { pickedSaved(pl) } label: { row(pl.name, pl.address) } }
				}
			}
		}
		.task(id: query) {
			let q = query.trimmingCharacters(in: .whitespaces)
			guard q.count >= 2 else { results = []; return }
			try? await Task.sleep(for: .milliseconds(350))
			guard !Task.isCancelled else { return }
			searching = true
			defer { searching = false }
			do { results = try await API.searchPlaces(q, near: near.latitude, near.longitude); error = nil } catch { if !Task.isCancelled { self.error = repo.handle(error) } }
		}
		.sheet(isPresented: $pinning) { PinSheet(start: near) { picked($0) } }
		.onAppear { typing = true }
	}

	private func row(_ title: String, _ detail: String) -> some View {
		VStack(alignment: .leading, spacing: 2) {
			Text(title).font(Type.text(15, .bold)).foregroundStyle(Ink.text)
			if !detail.isEmpty { Text(detail).font(Type.small).foregroundStyle(Ink.muted).lineLimit(1) }
		}
	}

	private func paste(_ text: String) {
		guard !text.isEmpty else { error = "Copie o link do lugar no Google Maps primeiro."; return }
		reading = true; error = nil
		Task {
			defer { reading = false }
			do { picked(try await API.placeFromLink(text)) } catch { self.error = repo.handle(error) }
		}
	}
}

/// Drag the map under a fixed pin, then name the place.
private struct PinSheet: View {
	let start: CLLocationCoordinate2D
	let done: (PlaceResult) -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var center: CLLocationCoordinate2D?
	@State private var name = ""

	var body: some View {
		NavigationStack {
			VStack(spacing: 0) {
				Map(initialPosition: .region(MKCoordinateRegion(center: start, latitudinalMeters: 4000, longitudinalMeters: 4000)))
					.onMapCameraChange(frequency: .continuous) { center = $0.region.center }
					.overlay { Image(systemName: "mappin").font(.system(size: 34, weight: .bold)).foregroundStyle(Ink.peach).offset(y: -17).allowsHitTesting(false) }
				TextField("Nome do lugar", text: $name).font(Type.text(17, .medium)).padding(16)
			}
			.navigationTitle("Marcar no mapa")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				ToolbarItem(placement: .confirmationAction) {
					Button("Usar") {
						let c = center ?? start
						dismiss()
						done(PlaceResult(name: name.trimmingCharacters(in: .whitespaces), lat: c.latitude, lng: c.longitude))
					}
					.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
				}
			}
		}
	}
}

/// A new stop for a day: a place (found, from a link, pinned, or already in the trip), then its
/// time, category and how to get there.
struct AddStopSheet: View {
	let albumID: String
	let day: Day
	let roteiro: Roteiro
	let near: CLLocationCoordinate2D
	let saved: (Roteiro) -> Void
	@EnvironmentObject private var repo: Repo
	@Environment(\.dismiss) private var dismiss
	@State private var found: PlaceResult?
	@State private var existing: TripPlace?
	@State private var hasTime = false
	@State private var time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
	@State private var category = "passeio"
	@State private var transport = ""
	@State private var note = ""
	@State private var busy = false
	@State private var error: String?

	var body: some View {
		NavigationStack {
			Group {
				if found == nil && existing == nil {
					PlacePicker(near: near, saved: roteiro.places, picked: { found = $0 }, pickedSaved: { existing = $0 })
				} else {
					Form {
						Section {
							Text(existing?.name ?? found?.name ?? "").font(Type.text(18, .bold))
							if let d = existing?.address ?? found?.detail, !d.isEmpty { Text(d).foregroundStyle(Ink.muted) }
							Button("Trocar lugar") { found = nil; existing = nil }
						}
						Section {
							Toggle("Horário", isOn: $hasTime.animation())
							if hasTime { DatePicker("Hora", selection: $time, displayedComponents: .hourAndMinute) }
							if existing == nil {
								Picker("Tipo", selection: $category) {
									Text("Passeio").tag("passeio"); Text("Comer").tag("comer"); Text("Outro").tag("outro")
								}
							}
							Picker("Como ir", selection: $transport) {
								Text("—").tag("")
								ForEach(Stops.transports, id: \.id) { Text($0.label).tag($0.id) }
							}
							TextField("Anotação", text: $note, axis: .vertical)
						}
						if let error { Text(error).foregroundStyle(Ink.error) }
					}
				}
			}
			.scrollContentBackground(.hidden)
			.environment(\.locale, Locale(identifier: "pt_BR"))
			// Short: "Parada no dia N" was cut between Cancelar and Adicionar on a 4.7" iPhone.
			.navigationTitle("Dia \(day - (Day(repo.album(albumID)?.startsOn) ?? day) + 1)")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
				if found != nil || existing != nil {
					ToolbarItem(placement: .confirmationAction) { Button("Adicionar", action: add).disabled(busy) }
				}
			}
		}
	}

	private func add() {
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				var placeID = existing?.id
				if placeID == nil, let f = found {
					placeID = try await API.addPlace(albumID, PlaceInput(name: f.name, category: category, address: f.detail, lat: f.lat, lng: f.lng, hours: f.hours, link: f.link)).id
				}
				// "9h", "14h30", and in its place among the day's stops by time.
				let c = Calendar.current.dateComponents([.hour, .minute], from: time)
				let when = hasTime ? Stops.label(minutes: (c.hour ?? 0) * 60 + (c.minute ?? 0)) : ""
				let current = roteiro.stops(on: day)
				var stops = current.map(StopInput.init)
				stops.insert(StopInput(time: when, placeID: placeID, transport: transport, note: note), at: Stops.insertionIndex(when, in: current))
				saved(try await API.putDay(albumID, day, stops))
				dismiss()
			} catch { self.error = repo.handle(error) }
		}
	}
}
