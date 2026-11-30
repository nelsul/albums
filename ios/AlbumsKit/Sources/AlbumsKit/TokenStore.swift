import Foundation
import os
import Security

/// The account service session token, in the Keychain (this device only, readable after the first
/// unlock so background uploads work), cached in memory. Never log it.
public final class TokenStore: Sendable {
	public static let shared = TokenStore()

	private let service = "com.nelsul.albums.session"
	private let cache = OSAllocatedUnfairLock<String?>(initialState: nil)
	private let loaded = OSAllocatedUnfairLock(initialState: false)

	public var token: String? {
		if !loaded.withLock({ $0 }) {
			let stored = read()
			cache.withLock { $0 = stored }
			loaded.withLock { $0 = true }
		}
		return cache.withLock { $0 }
	}

	public func save(_ token: String) {
		cache.withLock { $0 = token }
		loaded.withLock { $0 = true }
		let query = base()
		SecItemDelete(query as CFDictionary)
		var add = query
		add[kSecValueData as String] = Data(token.utf8)
		add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
		SecItemAdd(add as CFDictionary, nil)
	}

	public func clear() {
		cache.withLock { $0 = nil }
		loaded.withLock { $0 = true }
		SecItemDelete(base() as CFDictionary)
	}

	private func base() -> [String: Any] {
		[kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "token"]
	}

	private func read() -> String? {
		var q = base()
		q[kSecReturnData as String] = true
		q[kSecMatchLimit as String] = kSecMatchLimitOne
		var out: AnyObject?
		guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}
}
