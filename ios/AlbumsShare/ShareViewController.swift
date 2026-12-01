import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Compartilhar › Albums": photos and videos from Photos or the camera, or a place from Google Maps.
/// They're copied into the App Group's inbox; the app, when opened, asks which album they go to.
final class ShareViewController: UIViewController {
	override func viewDidLoad() {
		super.viewDidLoad()
		let host = UIHostingController(rootView: ShareView(done: { [weak self] in
			self?.extensionContext?.completeRequest(returningItems: nil)
		}, work: { [weak self] in await self?.collect() ?? 0 }))
		addChild(host)
		host.view.frame = view.bounds
		host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(host.view)
		host.didMove(toParent: self)
	}

	/// Copies what was shared into the inbox; returns how many items.
	private func collect() async -> Int {
		guard Inbox.folder != nil else { return -1 }
		let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
		var n = 0
		for p in providers {
			if p.hasItemConformingToTypeIdentifier(UTType.movie.identifier), let url = await file(p, .movie) {
				if (try? Inbox.add(file: url, isVideo: true, text: nil)) != nil { n += 1 }
			} else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier), let url = await file(p, .image) {
				if (try? Inbox.add(file: url, isVideo: false, text: nil)) != nil { n += 1 }
			} else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let url = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
				if (try? Inbox.add(file: nil, isVideo: false, text: url.absoluteString)) != nil { n += 1 }
			} else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let text = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
				if (try? Inbox.add(file: nil, isVideo: false, text: text)) != nil { n += 1 }
			}
		}
		return n
	}

	/// The shared file in its original encoding (with its date and place), copied while it's readable.
	private func file(_ p: NSItemProvider, _ type: UTType) async -> URL? {
		await withCheckedContinuation { cont in
			_ = p.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
				guard let url else { return cont.resume(returning: nil) }
				let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "-" + url.lastPathComponent)
				cont.resume(returning: (try? FileManager.default.copyItem(at: url, to: copy)) != nil ? copy : nil)
			}
		}
	}
}

private struct ShareView: View {
	let done: () -> Void
	let work: () async -> Int
	@State private var count: Int?

	var body: some View {
		VStack(spacing: 14) {
			Spacer()
			if let count {
				Image(systemName: count > 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
					.font(.system(size: 48)).foregroundStyle(count > 0 ? .green : .orange)
				Text(count > 0 ? "Pronto" : "Não deu para receber").font(.title2.bold())
				Text(count > 0 ? "Abra o Albums para escolher o álbum." : count < 0 ? "Ative o compartilhamento no Albums (App Group)." : "Nada que o Albums aceite.")
					.multilineTextAlignment(.center).foregroundStyle(.secondary)
				Button("OK", action: done).buttonStyle(.borderedProminent).padding(.top, 8)
			} else {
				ProgressView()
				Text("Recebendo…").foregroundStyle(.secondary)
			}
			Spacer()
		}
		.padding(24)
		.task { count = await work() }
	}
}
