import CryptoKit
import Foundation
import Network
import Security

public enum PeerSecurity {
    /// Bonjour service type. Also listed under NSBonjourServices in project.yml.
    public static let serviceType = "_courtside._tcp"

    /// A six digit code for the host to read out.
    public static func newCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }

    /// TCP with TLS, keyed by the game code. A phone with the wrong code cannot finish the handshake.
    static func parameters(code: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        let key = HMAC<SHA256>.authenticationCode(
            for: Data("Courtside game".utf8), using: SymmetricKey(data: Data(code.utf8))
        )
        sec_protocol_options_add_pre_shared_key(
            options, dispatchData(Data(key)), dispatchData(Data("courtside".utf8))
        )
        // Network framework supports keys like this one up to TLS 1.2.
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        // TLS_PSK_WITH_AES_128_GCM_SHA256
        if let suite = tls_ciphersuite_t(rawValue: 0x00A8) {
            sec_protocol_options_append_tls_ciphersuite(options, suite)
        }

        // Notice within about ten seconds when the other phone walks out of range.
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 4
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3

        let parameters = NWParameters(tls: tls, tcp: tcp)
        // Lets the phones connect directly, with no Wi-Fi network around.
        parameters.includePeerToPeer = true
        return parameters
    }

    private static func dispatchData(_ data: Data) -> __DispatchData {
        data.withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData
    }
}
