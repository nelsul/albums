import SwiftUI

/// Perfil › Desempenho: how heavy the app lets itself be on this iPhone (`Tuning`). Three choices at
/// the top set everything; each piece below can be changed by itself. An older iPhone starts on
/// "Leve".
struct PerformanceView: View {
	@ObservedObject private var tuning = Tuning.shared

	var body: some View {
		List {
			Section {
				ForEach(Tuning.Preset.allCases) { preset($0) }
			} header: {
				Text("Modo")
			} footer: {
				Text(Tuning.modest
					? "Este iPhone tem pouca memória: o app começa no Leve. Se ele travar ou fechar sozinho, volte para o Leve."
					: "Se o app travar ou fechar sozinho, escolha o Leve.")
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				Picker("Qualidade das fotos", selection: $tuning.quality) {
					Text("Baixa").tag(Tuning.Level.low)
					Text("Média").tag(Tuning.Level.medium)
					Text("Alta").tag(Tuning.Level.high)
				}
				Picker("Fotos na memória", selection: $tuning.memory) {
					Text("Poucas").tag(Tuning.Level.low)
					Text("Normal").tag(Tuning.Level.medium)
					Text("Muitas").tag(Tuning.Level.high)
				}
				Toggle("Efeitos visuais", isOn: $tuning.effects)
			} header: {
				Text("Ajustes")
			} footer: {
				Text("Qualidade: a nitidez da foto em tela cheia e no Início; a original salva na galeria não muda. Memória: com poucas, o app pesa menos e baixa menos fotos de uma vez, e voltar a uma foto já vista pode demorar um instante. Efeitos: o vidro desfocado dos botões e a capa que se move ao rolar.")
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				Toggle("Vídeos começam sozinhos", isOn: $tuning.autoplay)
			} footer: {
				Text("Desligado, o vídeo só é baixado e tocado quando você toca nele: menos dados e bateria.")
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				Toggle("Mapas", isOn: $tuning.maps)
			} footer: {
				Text("O mapa das fotos, o do roteiro e \"Ver no mapa\". Desligado, o roteiro mostra só a lista do dia.")
			}
			.listRowBackground(Color.white.opacity(0.05))

			Section {
				Button("Voltar ao padrão deste iPhone") { tuning.reset() }
			}
			.listRowBackground(Color.white.opacity(0.05))
		}
		// The app's tint is white: a switch that's on would be white on white.
		.tint(Ink.mint)
		.scrollContentBackground(.hidden)
		.background(Ink.bg.ignoresSafeArea())
		.navigationTitle("Desempenho")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar(.hidden, for: .tabBar)
	}

	private func preset(_ p: Tuning.Preset) -> some View {
		let on = tuning.preset == p
		return Button { tuning.use(p) } label: {
			HStack(spacing: 12) {
				VStack(alignment: .leading, spacing: 2) {
					Text(Self.name(p)).font(Type.text(16, .bold)).foregroundStyle(Ink.text)
					Text(Self.detail(p)).font(Type.small).foregroundStyle(Ink.muted)
				}
				Spacer(minLength: 0)
				if on { Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Ink.mint) }
			}
			.frame(minHeight: 44)
			.contentShape(Rectangle())
		}
		.buttonStyle(.plain)
		.accessibilityAddTraits(on ? .isSelected : [])
	}

	private static func name(_ p: Tuning.Preset) -> String {
		switch p {
		case .light: "Leve"
		case .balanced: "Equilibrado"
		case .full: "Completo"
		}
	}

	private static func detail(_ p: Tuning.Preset) -> String {
		switch p {
		case .light: "Para iPhones mais antigos: fotos menores, sem efeitos."
		case .balanced: "Fotos nítidas, com efeitos, usando menos memória."
		case .full: "Tudo no máximo, para iPhones recentes."
		}
	}
}
