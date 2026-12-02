import SwiftUI

/// Why notifications, before iOS asks: once someone has an album, never on the first screen.
struct NotificationOffer: View {
	let done: () -> Void

	var body: some View {
		ScrollView {
		VStack(spacing: 16) {
			Image(systemName: "bell.badge.fill").font(.system(size: 44, weight: .semibold)).foregroundStyle(Ink.butter).padding(.top, 28)
				.accessibilityHidden(true)
			Text("Quer saber quando alguém curtir ou comentar?").font(Type.display(26)).foregroundStyle(Ink.text).multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
			Text("Avisamos de fotos novas, curtidas, comentários e convites dos seus álbuns. Dá para mudar depois nos Ajustes.")
				.font(Type.body).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
				.fixedSize(horizontal: false, vertical: true)
				.padding(.bottom, 8)
			Button {
				done()
				Task { await Push.shared.ask() }
			} label: {
				Text("Ativar notificações").font(Type.text(17, .bold)).foregroundStyle(Ink.bg).frame(maxWidth: .infinity, minHeight: 54).background(Ink.text, in: Capsule())
			}
			.buttonStyle(.plain)
			Button("Agora não") { Push.shared.declineOffer(); done() }
				.font(Type.text(16, .semibold)).foregroundStyle(Ink.text).frame(minHeight: 44)
		}
		.padding(.horizontal, 24).padding(.bottom, 12)
		}
		// Medium where it fits; the whole text on a small phone or with big text.
		.presentationDetents([.medium, .large])
		.interactiveDismissDisabled()
	}
}
