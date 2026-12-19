import ActivityKit
import SwiftUI
import WidgetKit

@main
struct AlbumsWidgets: WidgetBundle {
	var body: some Widget {
		TripWidget()
		UploadLiveActivity()
	}
}

// MARK: Sending, on the lock screen and in the Dynamic Island

struct UploadLiveActivity: Widget {
	var body: some WidgetConfiguration {
		ActivityConfiguration(for: UploadActivityAttributes.self) { ctx in
			HStack(spacing: 14) {
				Ring(fraction: fraction(ctx.state)).frame(width: 44, height: 44)
				VStack(alignment: .leading, spacing: 2) {
					Text("Enviando para \(ctx.attributes.albumTitle)").font(.system(size: 16, weight: .bold)).lineLimit(1)
					Text(detail(ctx.state)).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).monospacedDigit()
				}
				Spacer(minLength: 0)
				Text("\(Int(fraction(ctx.state) * 100))%").font(.system(size: 22, weight: .heavy)).foregroundStyle(blue).monospacedDigit()
			}
			.padding(16)
			.activityBackgroundTint(Color.black.opacity(0.75))
			.activitySystemActionForegroundColor(.white)
		} dynamicIsland: { ctx in
			DynamicIsland {
				DynamicIslandExpandedRegion(.leading) { Ring(fraction: fraction(ctx.state)).frame(width: 36, height: 36) }
				DynamicIslandExpandedRegion(.trailing) {
					Text("\(ctx.state.sentFiles)/\(ctx.state.totalFiles)").font(.system(size: 17, weight: .heavy)).foregroundStyle(blue).monospacedDigit()
				}
				DynamicIslandExpandedRegion(.bottom) {
					VStack(alignment: .leading, spacing: 4) {
						Text("Enviando para \(ctx.attributes.albumTitle)").font(.system(size: 15, weight: .bold)).lineLimit(1)
						Text(detail(ctx.state)).font(.system(size: 13)).foregroundStyle(.secondary)
					}
				}
			} compactLeading: {
				Ring(fraction: fraction(ctx.state)).frame(width: 18, height: 18)
			} compactTrailing: {
				Text("\(ctx.state.sentFiles)/\(ctx.state.totalFiles)").font(.system(size: 13, weight: .bold)).foregroundStyle(blue).monospacedDigit()
			} minimal: {
				Ring(fraction: fraction(ctx.state)).frame(width: 18, height: 18)
			}
		}
	}

	private var blue: Color { Color(red: 0.35, green: 0.69, blue: 1) }

	private func fraction(_ s: UploadActivityAttributes.ContentState) -> Double {
		s.totalBytes > 0 ? min(Double(s.sentBytes) / Double(s.totalBytes), 1) : 0
	}

	private func detail(_ s: UploadActivityAttributes.ContentState) -> String {
		let f = ByteCountFormatter()
		f.countStyle = .file
		let base = "\(s.sentFiles) de \(s.totalFiles) · \(f.string(fromByteCount: s.sentBytes)) de \(f.string(fromByteCount: s.totalBytes))"
		return s.waitingWiFi ? base + " · esperando Wi-Fi" : base
	}
}

private struct Ring: View {
	let fraction: Double
	var body: some View {
		ZStack {
			Circle().stroke(Color.white.opacity(0.2), lineWidth: 4)
			Circle().trim(from: 0, to: fraction).stroke(Color(red: 0.35, green: 0.69, blue: 1), style: StrokeStyle(lineWidth: 4, lineCap: .round))
				.rotationEffect(.degrees(-90))
		}
	}
}

// MARK: The trip on the home screen

struct TripEntry: TimelineEntry {
	let date: Date
	let trip: TripSnapshot?
	let photo: UIImage?
}

struct TripProvider: TimelineProvider {
	func placeholder(in context: Context) -> TripEntry {
		TripEntry(date: .now, trip: TripSnapshot(albumID: "", title: "Curitiba", day: 3, days: 8, dates: "11–18 nov", hasPhoto: false, updated: .now), photo: nil)
	}

	func getSnapshot(in context: Context, completion: @escaping (TripEntry) -> Void) { completion(entry()) }

	func getTimeline(in context: Context, completion: @escaping (Timeline<TripEntry>) -> Void) {
		// The day changes at midnight; the app reloads the widget when the album changes.
		let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
		completion(Timeline(entries: [entry()], policy: .after(midnight)))
	}

	private func entry() -> TripEntry {
		let trip = WidgetStore.load()
		let photo = trip?.hasPhoto == true ? WidgetStore.photoURL.flatMap { UIImage(contentsOfFile: $0.path) } : nil
		return TripEntry(date: .now, trip: trip, photo: photo)
	}
}

struct TripWidget: Widget {
	var body: some WidgetConfiguration {
		StaticConfiguration(kind: "trip", provider: TripProvider()) { e in
			TripWidgetView(entry: e)
				.backdrop {
					if let photo = e.photo {
						Image(uiImage: photo).resizable().scaledToFill()
							.overlay(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom))
					} else {
						LinearGradient(colors: [Color(red: 0.56, green: 0.77, blue: 0.91), Color(red: 0.09, green: 0.24, blue: 0.28)], startPoint: .top, endPoint: .bottom)
					}
				}
				.widgetURL(e.trip.flatMap { URL(string: "albums://album/\($0.albumID)") })
		}
		.configurationDisplayName("Viagem")
		.description("O dia da viagem e a capa do álbum.")
		.supportedFamilies([.systemSmall, .systemMedium])
	}
}

private extension View {
	/// The widget's own background (iOS 17). Before it a widget has no margins or background of its
	/// own: the view fills it, padded, over the same drawing.
	@ViewBuilder func backdrop(@ViewBuilder _ drawing: () -> some View) -> some View {
		if #available(iOS 17, *) {
			containerBackground(for: .widget, content: drawing)
		} else {
			padding(16).frame(maxWidth: .infinity, maxHeight: .infinity).background(drawing())
		}
	}
}

struct TripWidgetView: View {
	let entry: TripEntry

	var body: some View {
		VStack(alignment: .leading, spacing: 2) {
			Spacer()
			if let t = entry.trip {
				if let day = t.day {
					Text("Dia \(day) de \(t.days)").font(.system(size: 13, weight: .heavy))
						.padding(.horizontal, 8).padding(.vertical, 3)
						.background(Color(red: 1, green: 0.83, blue: 0.43), in: Capsule()).foregroundStyle(.black)
				}
				Text(t.title).font(.system(size: 22, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
				Text(t.dates).font(.system(size: 13, weight: .semibold)).opacity(0.85)
			} else {
				Text("Abra o Albums").font(.system(size: 17, weight: .heavy))
				Text("A sua viagem aparece aqui.").font(.system(size: 13)).opacity(0.85)
			}
		}
		.foregroundStyle(.white)
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}
