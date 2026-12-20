import Foundation
import Security

/// Where WebKit's text input client may advertise the one-time-code content type.
struct MessageCodeTarget: Equatable {
    let tab: UUID
    let document: UInt64
    let page: URL
    let field: String

    init?(
        tab: UUID,
        active: UUID?,
        document: UInt64,
        committed: URL?,
        field: String?,
        enabled: Bool,
        privateTab: Bool,
        agent: Bool
    ) {
        guard enabled,
              !privateTab,
              !agent,
              tab == active,
              let page = committed,
              page.scheme?.lowercased() == "https",
              let host = page.host(),
              !host.isEmpty,
              let field,
              UUID(uuidString: field) != nil else {
            return nil
        }
        self.tab = tab
        self.document = document
        self.page = page
        self.field = field
    }

    /// Recheck the server's chain without a network lookup. Continuing past a
    /// certificate warning lets someone visit the page, not use autofill on it.
    static func trusts(_ trust: SecTrust, host: String) async -> Bool {
        await Task.detached {
            guard let chain = SecTrustCopyCertificateChain(trust) else {
                return false
            }
            var local: SecTrust?
            guard SecTrustCreateWithCertificates(chain, SecPolicyCreateSSL(true, host as CFString), &local) ==
                errSecSuccess,
                let local,
                SecTrustSetNetworkFetchAllowed(local, false) == errSecSuccess else {
                return false
            }
            return SecTrustEvaluateWithError(local, nil)
        }.value
    }
}
