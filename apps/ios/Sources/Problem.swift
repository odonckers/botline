import BotdClient
import SwiftUI
import BotlineUI
import UIKit

struct Issue: Error, Equatable {
    enum Recovery { case retry, pairAgain, edit }
    let recovery: Recovery
    let title: String
    let message: String
    let details: String

    init(_ title: String, _ message: String, _ details: String, recovery: Recovery = .edit) {
        self.recovery = recovery
        self.title = title
        self.message = message
        self.details = details
    }

    static let unsupported = Issue("Directory unavailable", "Ask the server owner to update botd to a version with a contact directory.", "BotdClient.ContactDirectory.unsupported · unknown_method")
    static let privateAddress = Issue("Contact unavailable", "Check the exact address with the server owner and add it again.", "Botline.contact · No matching authorized entry for this address.")
    static let changedBot = Issue("Bot identity changed", "Verify the address and add the intended bot separately.", "Botline.contact · The returned bot UUID or certificate differs from the saved key.")
    static let storage = Issue("Saved hosts unavailable", "Unlock this device and try again.", "Botline.storage · Could not read or save the Keychain record.")
    static let identity = Issue("Server identity changed", "Check the identity on the host before pairing separately.", "Botline.identity · The saved binding differs from the authenticated server or thread owner.")
    static let existing = Issue("Already paired", "Use Pair again from the saved host menu.", "Botline.existing · This certificate already has a device pairing.")
    static let duplicate = Issue("Name in use", "Give this server a different name.", "Botline.duplicate · Host labels must be unique.")
    static let missing = Issue("Invalid pairing link", "Paste a fresh link from botd pair that includes the certificate fingerprint.", "Botline.invalidLink · Expected a pinned botd-pair URI with a host, port and valid code.")
    static let address = Issue("Check the address", "Use host:port, such as nas.example:7443.", "Botline.invalidEndpoint · Web URLs and missing or invalid ports are unsupported.")
    static let mismatch = Issue("Different server", "This link is for a different address.", "Botline.endpointMismatch · The host or port differs from the pairing link.")
    static let label = Issue("Check the name", "Choose a name without @.", "Botline.invalidLabel · Expected a nonempty display name.")
    static let stale = Issue("Offline", "Reconnecting to your server with the last known data on screen.", "BotdClient.Sync.stale · The live subscription lost its connection.")
    static let unavailable = Issue("Subscription unavailable", "Check device access on the server and try again.", "BotdClient.Sync.failed · The server refused the subscription.")
    static let invalidSetting = Issue("Check the value", "Use the format shown and stay within 8,000 characters.", "Botline.invalidSetting · The value failed the bot file schema check.")
    static let permission = Issue("Can’t send", "Check your connection and operator access before sending.", "Botline.send · Sending requires an authenticated operator on this host.")

    static func keychain(_ status: OSStatus) -> Issue {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "Keychain operation failed."
        return Issue(storage.title, storage.message, "NSOSStatusErrorDomain (\(status)) · \(message)")
    }

    // Server messages, unknown codes and decoding errors can contain private input.
    static func describe(_ error: Error) -> Issue {
        if let issue = error as? Issue { return issue }
        guard let sdk = error as? BotdError else { return storage }
        func known(_ title: String, _ message: String, _ detail: String, recovery: Recovery = .edit) -> Issue {
            Issue(title, message, "BotdClient.BotdError (\(sdk.code.rawValue)) · \(detail)", recovery: recovery)
        }
        switch sdk.code {
        case .certificateChanged:
            return known("Certificate changed", "Verify the certificate on the server before pairing again.", "The TLS certificate did not match the pinned fingerprint.")
        case .unauthenticated:
            return known("Device access revoked", "Pair again using a new link from the server.", "The server rejected the device token.", recovery: .pairAgain)
        case .forbidden:
            return known("Access denied", "Check your device role on the server.", "The server refused this operation.")
        case .invalidURI, .invalidCode, .pairingFailed:
            return known("Pairing failed", "Request a fresh pairing link from the host.", "The pairing link or proof was rejected.")
        case .rejected, .tooLarge, .malformed:
            return known("Request rejected", "Check your input before trying again.", "The server declined the request.")
        case .outcomeUnknown:
            return known("Delivery unconfirmed", "Check the conversation before sending again.", "The connection ended without an acknowledgement.")
        case .unreachable, .closed, .notConnected, .unavailable:
            let reason: String
            if sdk.message.contains("Connection refused") { reason = "TCP connection refused." }
            else if sdk.message.contains("did not answer in time") { reason = "Connection timed out." }
            else if sdk.message.contains("No route to host") { reason = "No route to host." }
            else { reason = "Could not establish or maintain a botd connection." }
            return known("Offline", "Check your network and make sure botd is listening on the paired host and port.", reason, recovery: .retry)
        case .init(rawValue: "invalid_config"):
            return known("Setting rejected", "Check the value and available options on this server.", "Server configuration validation failed.")
        case .unexpected:
            return known("Unexpected reply", "Check that this server supports the app’s protocol.", "Client received an unexpected frame.")
        default:
            return Issue("Request failed", "Check the connection and try again.", "BotdClient.BotdError · Unrecognized server error. Private details withheld.")
        }
    }
}

struct ProblemView: View {
    let issue: Issue
    var messageInField = false
    var action: String?
    var perform: (() -> Void)?
    @State private var expanded = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: BotlineTheme.gap) {
            Label(issue.title, systemImage: "exclamationmark.triangle")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if !messageInField { Text(issue.message).foregroundStyle(BotlineTheme.ink) }
            if let action, let perform {
                Button(action, action: perform).buttonStyle(BotlineButtonStyle(.quiet))
            }
            DisclosureGroup("Show details", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: issue.details)
                        .font(.footnote.monospaced()).textSelection(.enabled)
                        .accessibilityIdentifier("error-details")
                    Button {
                        let board = UIPasteboard.general
                        board.setItems([["public.utf8-plain-text": issue.details]],
                            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                        copied = board.string == issue.details
                        if copied { AccessibilityNotification.Announcement("Details copied").post() }
                    } label: {
                        Label(copied ? "Details copied" : "Copy details", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(minHeight: 44)
                    }.buttonStyle(BotlineButtonStyle(.quiet))
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: expanded) { copied = false }
        }
        .botlinePanel()
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: issue) { expanded = false; copied = false }
    }
}
