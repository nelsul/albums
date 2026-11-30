// swift-tools-version: 6.0
// AlbumsKit is everything in the iOS apps that isn't UI: the shapes of api/API.md, the HTTP clients
// for the Albums API and the account service, the session in the Keychain, and dates. It builds and
// tests with `swift test`, no simulator needed.
import PackageDescription

let package = Package(
	name: "AlbumsKit",
	defaultLocalization: "pt-BR",
	platforms: [.iOS(.v16), .macOS(.v13)],
	products: [.library(name: "AlbumsKit", targets: ["AlbumsKit"])],
	targets: [
		.target(name: "AlbumsKit"),
		.testTarget(name: "AlbumsKitTests", dependencies: ["AlbumsKit"]),
	],
	swiftLanguageModes: [.v6]
)
