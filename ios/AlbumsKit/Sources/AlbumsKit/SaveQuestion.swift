import Foundation

/// The question before saving originals to Photos: as new (on top, as if just taken) or with the original
/// date (on the day they were taken). The same words as Android (`Saver.ask`).
public struct SaveQuestion: Sendable, Equatable {
	public let title: String
	public let asNew: String
	public let asNewHint: String
	public let original: String
	public let originalHint: String
	/// For big batches: how much it is.
	public let note: String?

	public init(_ items: [Media]) {
		let ready = items.filter(\.canSave)
		let list = ready.isEmpty ? items : ready
		self.init(count: list.count, videos: list.filter(\.isVideo).count, bytes: list.reduce(0) { $0 + $1.sizeBytes })
	}

	public init(count n: Int, videos: Int, bytes: Int64) {
		let photos = n - videos
		let one = n == 1
		title = one ? (videos == 1 ? "Salvar o vídeo na galeria" : "Salvar a foto na galeria")
			: videos == 0 ? "Salvar \(n) fotos na galeria"
			: photos == 0 ? "Salvar \(n) vídeos na galeria"
			: "Salvar \(n) itens na galeria"
		asNew = one ? (videos == 1 ? "Como novo" : "Como nova") : videos == 0 ? "Como novas" : "Como novos"
		asNewHint = one ? "No topo da galeria, como se fosse de agora" : "No topo da galeria, como se fossem de agora"
		original = "Com a data original"
		originalHint = one ? (videos == 1 ? "No dia em que foi gravado" : "No dia em que foi tirada")
			: videos == 0 ? "No dia em que foram tiradas"
			: photos == 0 ? "No dia em que foram gravados"
			: "Cada um no dia em que foi feito"
		note = n > 50 ? "São os originais, cerca de \(Self.size(bytes)). Use o Wi-Fi." : nil
	}

	/// A confirmation dialog's message, which can't put a hint under each button.
	public var message: String {
		var lines = ["\(asNew): \(Self.lowered(asNewHint)).", "\(original): \(Self.lowered(originalHint))."]
		if let note { lines.append(note) }
		return lines.joined(separator: "\n")
	}

	/// "850 MB", "1,2 GB" (decimal, as Android's).
	static func size(_ bytes: Int64) -> String {
		if bytes >= 1_000_000_000 {
			let tenths = (Double(bytes) / 1e8).rounded()
			return "\(Int(tenths) / 10),\(Int(tenths) % 10) GB"
		}
		return "\(max(1, Int((Double(bytes) / 1e6).rounded()))) MB"
	}

	private static func lowered(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }
}
