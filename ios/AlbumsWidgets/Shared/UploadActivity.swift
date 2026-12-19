import ActivityKit
import Foundation

/// Sending photos, on the lock screen and in the Dynamic Island. The app starts, updates and ends it
/// (LiveUpload.swift); the widget extension draws it (AlbumsWidgets.swift).
@available(iOS 16.1, *)
nonisolated struct UploadActivityAttributes: ActivityAttributes {
	nonisolated struct ContentState: Codable, Hashable {
		var sentFiles: Int
		var totalFiles: Int
		var sentBytes: Int64
		var totalBytes: Int64
		var waitingWiFi: Bool
	}

	var albumTitle: String
}
