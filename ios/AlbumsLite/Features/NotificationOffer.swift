import SwiftUI

/// Why notifications, before iOS asks: once someone has an album, never on the first screen
/// (Shared/Push.swift does the asking and registering).
struct NotificationOffer: View {
	let done: () -> Void

	var body: some View {
		ScrollView {
			VStack(spacing: 14) {
				Image(systemName: "bell.badge.fill").font(.app(size: 40, weight: .semibold)).foregroundStyle(Stickers.butter.fill)
					.padding(.top, 28).accessibilityHidden(true)
				Text("Quer saber quando alguém curtir ou comentar?").font(.app(size: 22, weight: .heavy)).foregroundStyle(AppColors.text)
					.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
				Text("Avisamos de fotos novas, curtidas, comentários e convites dos seus álbuns. Dá para mudar depois nos Ajustes.")
					.font(Type.body).foregroundStyle(AppColors.muted).multilineTextAlignment(.center)
					.fixedSize(horizontal: false, vertical: true)
					.padding(.bottom, 6)
				PillButton(title: "Ativar notificações") {
					done()
					Task { await Push.shared.ask() }
				}
				Button("Agora não") { Push.shared.declineOffer(); done() }
					.font(Type.label).foregroundStyle(AppColors.muted).frame(maxWidth: .infinity).touchTarget()
			}
			.padding(.horizontal, 20).padding(.bottom, 12)
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color(hex: 0x16161C).ignoresSafeArea())
		// Medium where it fits; the whole text on a small phone or with big text.
		.presentationDetents([.medium, .large])
		.interactiveDismissDisabled()
	}
}
