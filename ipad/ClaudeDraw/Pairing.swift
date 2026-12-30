import Foundation
import Network
import Security

/// The secret shared with the Mac, from the QR code of `make pair`. Kept in the keychain.
enum Pairing {
    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "claude-draw",
        kSecAttrAccount: "pairing-key",
    ]

    static func key(in url: URL) -> Data? {
        guard url.scheme == "claude-draw", url.host() == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let text = items.first(where: { $0.name == "key" })?.value
        else { return nil }
        return decode(text)
    }

    static func decode(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let key = Data(base64Encoded: base64), key.count == 32 else { return nil }
        return key
    }

    static func load() -> Data? {
        #if DEBUG
        // For the end-to-end test, which can't scan a QR code.
        if let text = ProcessInfo.processInfo.environment["CLAUDE_DRAW_KEY"] { return decode(text) }
        #endif
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        SecItemCopyMatching(query as CFDictionary, &found)
        return found as? Data
    }

    static func save(_ key: Data) -> Bool {
        SecItemDelete(item as CFDictionary)
        let new = item.merging([
            kSecValueData: key,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }

    /// TLS where both sides prove that they have the key. There are no certificates.
    static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_add_pre_shared_key(options, dispatchData(key), dispatchData(Data("ipad".utf8)))
        sec_protocol_options_append_tls_ciphersuite(
            options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        return NWParameters(tls: tls, tcp: tcp)
    }

    private static func dispatchData(_ data: Data) -> dispatch_data_t {
        data.withUnsafeBytes { DispatchData(bytes: $0) } as dispatch_data_t
    }
}
