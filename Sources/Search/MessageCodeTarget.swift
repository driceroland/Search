import Foundation

/// Captured before presenting the native sheet and compared again before reading its field.
/// Contains only destination metadata. The code is never part of observable browser state.
struct MessageCodeTarget: Equatable {
    let tab: UUID
    let document: UInt64
    let page: URL
    let field: String

    init?(tab: UUID, active: UUID?, document: UInt64, committed: URL?, field: String?,
          enabled: Bool, privateTab: Bool, agent: Bool) {
        guard enabled, !privateTab, !agent, tab == active, let page = committed,
              page.scheme?.lowercased() == "https", let host = page.host(), !host.isEmpty,
              let field, UUID(uuidString: field) != nil else { return nil }
        self.tab = tab
        self.document = document
        self.page = page
        self.field = field
    }
}
