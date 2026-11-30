import AlbumsKit
import SwiftUI

private struct Example {
	let kind: AlbumKind, title: String, when: String, place: String, dot: Color
}

private let examples = [
	Example(kind: .trip, title: "Patagônia", when: "3–10 fev", place: "Calafate · Chaltén · Ushuaia", dot: Color(hex: 0x5AB0FF)),
	Example(kind: .wedding, title: "Ana & Léo", when: "Sáb, 14 nov", place: "Fazenda Vila Rica", dot: Color(hex: 0xFFE3B0)),
	Example(kind: .birthday, title: "30 da Bia", when: "Sáb, 2 out", place: "Casa da Bia", dot: Color(hex: 0xFFD66B)),
	Example(kind: .nightOut, title: "Sexta no Baixo", when: "Sex, 21 nov", place: "Centro", dot: Color(hex: 0xFF2E93)),
]

/// First screen: a carousel of example albums, as in Apple Invites, then email and code in a glass sheet.
struct WelcomeView: View {
	@EnvironmentObject private var repo: Repo
	private enum Step { case welcome, email, code }

	@State private var index = 0
	@State private var drag: CGFloat = 0
	@State private var step = Step.welcome
	@State private var email = ""
	@State private var code = ""
	@State private var busy = false
	@State private var error: String?

	var body: some View {
		let current = examples[mod(index, examples.count)]
		ZStack(alignment: .bottom) {
			AppColors.bg.ignoresSafeArea()
			kindGradient(current.kind).opacity(0.55).ignoresSafeArea().animation(.easeInOut(duration: 0.4), value: index)
			LinearGradient(colors: [Color(argb: 0x400B0B0F), Color(argb: 0x8C1E120E), Color(argb: 0xEB0B0B0F)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()

			VStack {
				carousel.padding(.top, 24)
				Spacer()
			}

			if step == .welcome {
				VStack(spacing: 0) {
					Text("Boas-vindas ao").font(Type.label).foregroundStyle(AppColors.faint)
					Text("Albums").font(.system(size: 42, weight: .heavy)).foregroundStyle(AppColors.text)
					Text("Um álbum para cada viagem, casamento, aniversário ou rolê. Todo mundo envia as fotos, em qualidade original.")
						.font(.system(size: 14)).foregroundStyle(AppColors.muted).multilineTextAlignment(.center).padding(.top, 8)
					PillButton(title: "Entrar com e-mail") { error = nil; step = .email }
						.frame(width: 236).padding(.top, 28)
					Text("Mesmo login da Cotinha e do Games Night").font(Type.small).foregroundStyle(AppColors.faint).padding(.top, 6)
				}
				.padding(.horizontal, 24).padding(.bottom, 8)
				.transition(.opacity)
			} else {
				loginSheet.transition(.move(edge: .bottom).combined(with: .opacity))
			}
		}
		.animation(.easeOut(duration: 0.2), value: step)
	}

	/// Three cards at a time; drag to turn them. The middle one stands up, the others lean away.
	private var carousel: some View {
		ZStack {
			ForEach(-1...1, id: \.self) { slot in
				let offset = CGFloat(slot) + drag / 196
				ExampleCard(e: examples[mod(index + slot, examples.count)])
					.frame(width: 196, height: 300)
					.scaleEffect(1 - 0.14 * min(abs(offset), 1))
					.rotationEffect(.degrees(Double(-offset * 6)))
					.offset(x: offset * 196, y: min(abs(offset), 1) * 12)
					.zIndex(slot == 0 ? 1 : 0)
			}
		}
		.frame(maxWidth: .infinity).frame(height: 300)
		.contentShape(Rectangle())
		.gesture(
			DragGesture()
				.onChanged { drag = $0.translation.width }
				.onEnded { v in
					let step = v.predictedEndTranslation.width < -80 ? 1 : v.predictedEndTranslation.width > 80 ? -1 : 0
					withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
						index += step
						drag = 0
					}
				}
		)
	}

	private var loginSheet: some View {
		VStack(alignment: .leading, spacing: 12) {
			HStack(alignment: .top) {
				VStack(alignment: .leading, spacing: 2) {
					Text(step == .email ? "Entrar" : "Confira seu e-mail").font(.system(size: 22, weight: .heavy)).foregroundStyle(AppColors.text)
					if step == .code { Text("Mandamos 6 números para \(email)").font(.system(size: 13)).foregroundStyle(AppColors.muted) }
				}
				Spacer()
				GlassIconButton(systemName: "xmark", label: "Fechar") { step = .welcome; error = nil }
			}
			if step == .email {
				EmailField(email: $email, onSubmit: sendCode)
			} else {
				CodeField(code: $code) { if $0.count == 6 { verify() } }
			}
			if let error { Text(error).font(Type.label).foregroundStyle(AppColors.error) }
			if step == .email {
				PillButton(title: "Receber código", enabled: email.contains("@"), loading: busy, action: sendCode)
			} else {
				PillButton(title: "Entrar", enabled: code.count == 6, loading: busy, action: verify)
				Button("Trocar e-mail") { step = .email; error = nil }
					.font(Type.label).foregroundStyle(AppColors.muted)
					.frame(maxWidth: .infinity).touchTarget()
			}
		}
		.padding(16)
		.glass(RoundedRectangle(cornerRadius: 30, style: .continuous), tint: Color(argb: 0xE616161C))
		.padding(12)
	}

	private func sendCode() {
		guard !busy, email.contains("@") else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				try await Accounts.requestCode(email)
				code = ""
				step = .code
			} catch { self.error = (error as? APIError)?.message ?? "Algo deu errado." }
		}
	}

	private func verify() {
		guard !busy, code.count == 6 else { return }
		busy = true; error = nil
		Task {
			defer { busy = false }
			do {
				try await Accounts.verify(email, code)
				await repo.signedInNow()
			} catch {
				self.error = (error as? APIError)?.message ?? "Algo deu errado."
				code = ""
			}
		}
	}
}

func mod(_ a: Int, _ n: Int) -> Int { ((a % n) + n) % n }

private struct ExampleCard: View {
	let e: Example

	var body: some View {
		ZStack(alignment: .bottom) {
			kindGradient(e.kind)
			LinearGradient(colors: [.clear, Color(argb: 0x99000000)], startPoint: .top, endPoint: .bottom).frame(height: 170)
			VStack(spacing: 2) {
				HStack(spacing: -6) {
					ForEach([0xFFD66B, 0x8EC9FF, 0xF28DB2, 0x9BE3B5] as [UInt32], id: \.self) { c in
						Circle().fill(Color(hex: c)).frame(width: 16, height: 16).padding(2).background(Circle().fill(.white))
					}
				}
				.padding(.bottom, 6)
				Text(e.title).font(.system(size: 23, weight: .heavy)).foregroundStyle(.white).multilineTextAlignment(.center)
				Text(e.when).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.88))
				Text(e.place).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center)
			}
			.padding(.horizontal, 10).padding(.bottom, 14)
		}
		.overlay(alignment: .topLeading) {
			HStack(spacing: 5) {
				Circle().fill(e.dot).frame(width: 8, height: 8)
				Text(e.kind.label).font(.system(size: 11, weight: .medium)).foregroundStyle(AppColors.text)
			}
			.padding(.horizontal, 9).frame(height: 26)
			// A plain tint, not Liquid Glass: glass doesn't follow the cards' tilt and scale.
			.background(AppColors.glass, in: Capsule())
			.overlay(Capsule().stroke(AppColors.glassLine, lineWidth: 1))
			.padding(10)
		}
		.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
		.overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color(argb: 0x38FFFFFF), lineWidth: 1))
	}
}

private struct EmailField: View {
	@Binding var email: String
	let onSubmit: () -> Void
	@FocusState private var focused: Bool

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text("Seu e-mail").font(Type.small).foregroundStyle(AppColors.muted)
			TextField("", text: $email)
				.font(.system(size: 16)).foregroundStyle(AppColors.text)
				.keyboardType(.emailAddress).textContentType(.emailAddress)
				.textInputAutocapitalization(.never).autocorrectionDisabled()
				.submitLabel(.send).onSubmit(onSubmit)
				.focused($focused)
		}
		.padding(.horizontal, 14).padding(.vertical, 10)
		.background(AppColors.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
		.onAppear { focused = true }
	}
}

/// Six boxes over one hidden field, so iOS can offer the code from Mail ("one-time code").
private struct CodeField: View {
	@Binding var code: String
	let onChange: (String) -> Void
	@FocusState private var focused: Bool

	var body: some View {
		ZStack {
			TextField("", text: $code)
				.keyboardType(.numberPad).textContentType(.oneTimeCode)
				.focused($focused)
				.opacity(0.02)
				.onChange(of: code) { v in
					let clean = String(v.filter(\.isNumber).prefix(6))
					if clean != v { code = clean }
					onChange(clean)
				}
			HStack(spacing: 6) {
				ForEach(0..<6, id: \.self) { i in
					let chars = Array(code)
					Text(i < chars.count ? String(chars[i]) : "")
						.font(.system(size: 22, weight: .heavy)).foregroundStyle(AppColors.text)
						.frame(maxWidth: .infinity, minHeight: 50)
						.background(AppColors.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
						.overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
							.stroke(i == code.count ? AppColors.text.opacity(0.9) : Color(argb: 0x2EFFFFFF), lineWidth: 1.5))
				}
			}
			.allowsHitTesting(false)
		}
		.contentShape(Rectangle())
		.onTapGesture { focused = true }
		.onAppear { focused = true }
	}
}
