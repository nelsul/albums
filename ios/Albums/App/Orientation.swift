import UIKit

/// The iPhone stays upright, except full-screen photos and videos, which turn with the phone (a
/// landscape video fills the screen). Leaving them turns the screen back upright.
enum Orientation {
	static func allowSideways(_ on: Bool) {
		guard UIDevice.current.userInterfaceIdiom == .phone else { return }
		AppDelegate.orientations = on ? .allButUpsideDown : .portrait
		guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
		for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
		if !on, scene.effectiveGeometry.interfaceOrientation != .portrait {
			scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
		}
	}
}
