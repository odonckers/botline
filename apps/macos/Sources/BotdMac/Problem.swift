import BotlineUI
import SwiftUI
import BotdClient

/// Diagnostic text is constructed from trusted categories. A server's arbitrary
/// message, a private request, or a URL never becomes a UI or clipboard string.
@MainActor @Observable
final class Problem {
    let title: String
    let explanation: String
    let details: String
    let requiresPairing: Bool
    var expanded = false
    var copied: Bool?

    init(_ title: String, _ explanation: String, _ code: String, cause: Error? = nil, pair: Bool = false) {
        self.title = title
        self.explanation = explanation
        self.requiresPairing = pair
        var diagnostics = ["Botline · " + code, explanation]
        if let cause {
            if let sdk = cause as? BotdError {
                let known = ["unreachable", "closed", "certificate_changed", "invalid_uri", "invalid_code",
                             "unauthenticated", "forbidden", "pairing_failed", "not_connected", "rejected",
                             "outcome_unknown", "unavailable", "malformed", "too_large", "unexpected", "version_mismatch", "invalid_config", "config_conflict", "unknown_method"]
                diagnostics.append("BotdClient · " + (known.contains(sdk.code.rawValue) ? sdk.code.rawValue : "unknown"))
            }
            var underlying: NSError? = cause as NSError
            for _ in 0..<4 {
                guard let issue = underlying else { break }
                let safe = [NSPOSIXErrorDomain, NSCocoaErrorDomain, NSURLErrorDomain, NSOSStatusErrorDomain,
                            "BotdClient.BotdError", "SMAppServiceErrorDomain", "CFErrorDomainLaunchd"]
                let domain = safe.contains(issue.domain) ? issue.domain : "System"
                diagnostics.append("\(domain) · \(issue.code)")
                if issue.domain == NSPOSIXErrorDomain, let code = Int32(exactly: issue.code) {
                    diagnostics.append(String(cString: strerror(code)))
                }
                underlying = issue.userInfo[NSUnderlyingErrorKey] as? NSError
            }
        }
        details = diagnostics.joined(separator: "\n")
    }

    static func connection(_ error: Error, route: Session.Route?) -> Problem {
        if let failure = error as? LocalSocket.Failure, failure == .unsafe {
            return Problem("Unsafe local socket", "Check the local server path and permissions. Use a private directory owned by your account and restart botd.", "unsafe_local_socket")
        }
        if let sdk = error as? BotdError {
            switch sdk.code {
            case .certificateChanged:
                return Problem("Server identity changed", "Verify the new certificate with the server owner before pairing again.", "identity", cause: sdk, pair: true)
            case .unauthenticated, .invalidCode, .pairingFailed, .invalidURI:
                return Problem("Pairing needs attention", "Get a fresh pairing link from the server owner and verify its fingerprint.", "pairing", cause: sdk, pair: true)
            case .forbidden:
                return Problem("Access denied", "Ask the server owner to check this device’s access.", "access", cause: sdk)
            default: break
            }
        }
        switch route {
        case .external: return Problem("Local server unavailable", "Start botd on this Mac, then try connecting again.", "external_socket", cause: error)
        case .managed: return Problem("Managed server unavailable", "Check the server status and login approval in Server Settings.", "managed_socket", cause: error)
        case .remote: return Problem("Can’t reach the server", "Check the server address and your network, then try again.", "remote_tls", cause: error)
        case nil: return Problem("Temporary server couldn’t start", "Check the selected executable and make sure PostgreSQL 16 or later is available.", "temporary_start", cause: error)
        }
    }

    func copy(to board: NSPasteboard = .general) {
        board.clearContents()
        copied = board.setString(details, forType: .string)
    }
}

struct ProblemView: View {
    @Bindable var problem: Problem
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(problem.title)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(BotlineTheme.error)
            }.font(.headline)
            Text(problem.explanation).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ProblemDetails(problem: problem)
        }.frame(maxWidth: .infinity, alignment: .leading).botlinePanel()
    }
}

struct ProblemDetails: View {
    @Bindable var problem: Problem
    var body: some View {
        DisclosureGroup("Show details", isExpanded: $problem.expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text(problem.details).font(.caption.monospaced()).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Copy details", systemImage: "doc.on.doc") { problem.copy() }.buttonStyle(BotlineButtonStyle(.quiet))
                    if let copied = problem.copied {
                        Text(copied ? "Copied" : "Copy failed").font(.caption)
                    }
                }
            }.padding(.vertical, 6)
        }.accessibilityHint("Technical information without private data")
    }
}
