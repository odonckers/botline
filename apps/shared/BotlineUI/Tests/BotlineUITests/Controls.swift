import SwiftUI
import XCTest
@testable import BotlineUI

final class Controls: XCTestCase {
    @MainActor func testComposition() async {
        let content = VStack {
            BotlineContactRow(title: "Chief", subtitle: "Studio", selected: true) { Image(systemName: "person") }
            BotlineField("Name", helper: "Helper", error: "Required") { TextField("Name", text: .constant("")) }
            HStack {
                Button("Save") {}.buttonStyle(BotlineButtonStyle(.primary)).disabled(true)
                Button("Cancel") {}.buttonStyle(BotlineButtonStyle(.quiet))
                Button("More", systemImage: "ellipsis") {}.buttonStyle(BotlineButtonStyle(.icon))
            }.botlineComposer(focused: true)
        }.botlinePanel()
        XCTAssertGreaterThanOrEqual(BotlineTheme.target, 32)
        #if os(macOS)
        let host = NSHostingView(rootView: content.frame(width: 320))
        XCTAssertGreaterThan(host.fittingSize.height, 150)
        #endif
    }
}

extension Controls {
    func testSolidChrome() {
        XCTAssertTrue(BotlineTheme.solidChrome(reduceTransparency: true, contrast: .standard))
        XCTAssertTrue(BotlineTheme.solidChrome(reduceTransparency: false, contrast: .increased))
        XCTAssertFalse(BotlineTheme.solidChrome(reduceTransparency: false, contrast: .standard))
    }

    #if os(macOS)
    @MainActor func testLoadingKeepsTarget() async {
        func measure(_ loading: Bool) -> NSSize {
            NSHostingView(rootView: Button("Save on server") {}
                .botlineButton(.primary, loading: loading)).fittingSize
        }
        let idle = measure(false)
        XCTAssertEqual(measure(true), idle)
        XCTAssertGreaterThanOrEqual(idle.height, BotlineTheme.target)
    }

    @MainActor func testNarrowContactAndField() async {
        let row = BotlineContactRow(title: "Chief", subtitle: String(repeating: "Long preview ", count: 12),
                                    selected: true) { Image(systemName: "person") }
        let normal = NSHostingView(rootView: row.frame(width: 180)).fittingSize
        let large = NSHostingView(rootView: row.environment(\.dynamicTypeSize, .accessibility3)
            .frame(width: 180)).fittingSize
        XCTAssertEqual(large.width, 180)
        XCTAssertGreaterThan(large.height, normal.height)
        let field = BotlineField("Server", error: "Enter a host and port or paste a pairing link.", focused: true) {
            SecureField("Link", text: .constant(""))
        }
        let size = NSHostingView(rootView: field.frame(width: 190)).fittingSize
        XCTAssertEqual(size.width, 190)
        XCTAssertGreaterThan(size.height, BotlineTheme.target + 30)
    }
    #endif
}
