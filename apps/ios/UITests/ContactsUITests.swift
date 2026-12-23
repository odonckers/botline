import XCTest

final class ContactsUITests: XCTestCase {
    private let chief = "0190a000-0000-7000-8000-000000000001"
    private let itID = "0190a000-0000-7000-8000-000000000002"
    private var nasID: String { fixturePin + "/0190a000-0000-7000-8000-000000000000" }
    private var macID: String { String(repeating: "0", count: 64) + "/offline" }

    @MainActor
    private func contact(_ app: XCUIApplication, host: String, bot: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@", "contact-\(host)-\(bot)")).firstMatch
    }

    @MainActor
    func testPairedHostsSurviveRelaunchAndRouteToTheirOwnThreads() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh for the loopback daemon")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BOTD_FIXTURE"] = fixturePin
        app.launchEnvironment["BOTD_SEED"] = "1"
        app.launch()

        pairHost(app, port: 46173)
        let nas = contact(app, host: nasID, bot: chief)
        let mac = contact(app, host: macID, bot: chief)
        XCTAssertTrue(nas.waitForExistence(timeout: 10))
        XCTAssertTrue(mac.waitForExistence(timeout: 10))
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "BOTD_SEED")
        app.launch()
        XCTAssertTrue(mac.waitForExistence(timeout: 10))
        XCTAssertTrue(nas.waitForExistence(timeout: 10))

        func textContaining(_ text: String) -> XCUIElement {
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }

        XCTAssertEqual(nas.label, "Chief")
        XCTAssertEqual(mac.label, "Chief")
        XCTAssertTrue(app.navigationBars["Contacts"].exists)
        capture("Botline")
        mac.tap()
        XCTAssertTrue(textContaining("Offline").waitForExistence(timeout: 40))
        capture("Offline")
        app.buttons["Retry"].tap()
        XCTAssertTrue(textContaining("Offline").waitForExistence(timeout: 10))
        XCTAssertFalse(textContaining("overnight backup").exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        XCTAssertTrue(nas.waitForExistence(timeout: 5))
        nas.tap()
        XCTAssertTrue(textContaining("overnight backup").waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["contact-tasks"].exists)
        XCTAssertTrue(textContaining("Every file matches").waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Chief"].exists)
        capture("Observer")
        app.buttons["Profile for Chief"].tap()
        XCTAssertFalse(app.buttons["Edit"].exists)
        XCTAssertTrue(app.staticTexts["Only an authorized operator can change server settings."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["field-description"].exists)
        capture("ReadOnly")
        app.buttons["Done"].tap()
        XCTAssertTrue(textContaining("observer").exists)
        XCTAssertFalse(app.buttons["Send message"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["add-nas"].tap()
        let it = app.buttons["candidate-" + itID]
        XCTAssertTrue(it.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["candidate-" + chief].exists)
        it.tap()
        let saved = contact(app, host: nasID, bot: itID)
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.label, "IT")
        capture("Contacts")
        let search = app.textFields["Search contacts"]
        search.tap()
        search.typeText("IT")
        XCTAssertTrue(saved.exists)
        XCTAssertFalse(nas.exists || mac.exists)
        capture("Filtered")
        app.buttons["Clear search"].tap()
        XCTAssertTrue(nas.waitForExistence(timeout: 5))
        saved.swipeLeft()
        if app.buttons["Delete"].waitForExistence(timeout: 2) { app.buttons["Delete"].tap() }
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5))
        XCTAssertTrue(nas.exists && mac.exists)

        let pair = app.buttons["Pair host"]
        XCTAssertTrue(pair.waitForExistence(timeout: 5))
        pair.tap()
        let savedAddress = app.textFields["address"]
        savedAddress.tap()
        savedAddress.typeText("127.0.0.1:46173")
        XCTAssertTrue(app.buttons["Browse bots"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Pair"].isEnabled)
        capture("SavedMatch")
        app.buttons.matching(NSPredicate(format: "identifier == %@", "matched-\(nasID)-\(chief)")).firstMatch.tap()
        XCTAssertTrue(textContaining("overnight backup").waitForExistence(timeout: 12))
        // The Contacts bar is still in the hierarchy behind the pairing sheet.
        let back = app.navigationBars["Chief"].buttons.element(boundBy: 0)
        waitForInteraction(back)
        back.tap()
        let cancel = app.navigationBars["Pair Botline"].buttons["Cancel"]
        waitForInteraction(cancel)
        cancel.tap()
        waitForInteraction(pair)
        pair.tap()
        let sheet = app.navigationBars["Pair Botline"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 20))
        let uri = app.secureTextFields["uri"]
        waitForInteraction(uri)
        uri.tap()
        uri.typeText("invalid")
        // On smaller displays the keyboard can leave the validation row
        // outside the visible portion of the form.
        let error = textContaining("Invalid pairing link")
        if !error.exists { uri.swipeUp() }
        XCTAssertTrue(error.waitForExistence(timeout: 15))
        let submit = sheet.buttons["Pair"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        XCTAssertFalse(submit.isEnabled)
    }

    // SwiftUI exposes the destination to accessibility before the outgoing
    // sheet or navigation transition has finished receiving touches.
    @MainActor
    private func waitForInteraction(_ element: XCUIElement, timeout: TimeInterval = 15,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let ready = NSPredicate(format: "exists == true AND hittable == true AND enabled == true")
        let condition = XCTNSPredicateExpectation(predicate: ready, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: timeout), .completed,
                       "Control unavailable after transition: \(element.identifier)", file: file, line: line)
    }

    @MainActor
    private func pairHost(_ app: XCUIApplication, port: Int) {
        let pairHost = app.buttons["Pair host"]
        waitForInteraction(pairHost)
        pairHost.tap()
        // A cold simulator can expose the sheet before its first field accepts taps.
        XCTAssertTrue(app.navigationBars["Pair Botline"].waitForExistence(timeout: 20))
        let alias = app.textFields["alias"]
        if port == 46173 {
            let address = app.textFields["address"]
            waitForInteraction(address)
            capture("Pairing")
            address.tap()
            address.typeText("127.0.0.1:46173")
            XCTAssertTrue(app.staticTexts["Pairing required"].waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["Pair"].isEnabled)
            // Use the keyboard's Next action when the form scrolls behind it.
            address.typeText("\n")
        } else {
            waitForInteraction(alias)
            alias.tap()
        }
        alias.typeText("nas\n")
        let link = app.secureTextFields["uri"]
        link.typeText("botd-pair://127.0.0.1:\(port)?code=0123456789ABCDEF&fp=" + fixturePin)
        let submit = app.buttons["Pair"]
        waitForInteraction(submit)
        submit.tap()
        let add = app.buttons["add-nas"]
        XCTAssertTrue(app.navigationBars["Pair Botline"].waitForNonExistence(timeout: 15))
        waitForInteraction(add)
        add.tap()
        let candidate = app.buttons["candidate-" + chief]
        waitForInteraction(candidate)
        XCTAssertEqual(candidate.label, "Chief")
        candidate.tap()
        // Saving waits for a second lookup on the paired connection.
        waitForInteraction(contact(app, host: nasID, bot: chief))
    }

    @MainActor
    func testAlternativeAndEmptyServer() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "empty"]
        for port in [46176, 46177, 46178] {
            app.launch()
            app.buttons["Connect to server"].tap()
            let link = app.secureTextFields["uri"]
            link.tap()
            link.typeText("botd-pair://127.0.0.1:\(port)?code=0123456789ABCDEF&fp=" + fixturePin)
            app.buttons["Pair"].tap()
            XCTAssertTrue(app.navigationBars["Start a chat"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["candidate-" + chief].exists)
            let alternative = app.buttons["candidate-" + itID]
            if port == 46176 {
                XCTAssertTrue(alternative.waitForExistence(timeout: 6))
                alternative.tap()
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Hello it'")).firstMatch.waitForExistence(timeout: 8))
                capture("Alternative")
            } else if port == 46177 {
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'No public bots'")).firstMatch.waitForExistence(timeout: 6))
                XCTAssertFalse(alternative.exists)
                capture("Empty")
                let input = app.textFields["bot-address"]
                input.tap()
                input.typeText("chief@fixture")
                app.buttons["Look up address"].tap()
                let exact = app.buttons["exact-" + chief]
                XCTAssertTrue(exact.waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["candidate-" + chief].exists)
                capture("Exact")
                exact.tap()
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Every file matches'")).firstMatch.waitForExistence(timeout: 8))
                XCTAssertFalse(app.buttons["Send message"].exists)
                capture("Private")
            } else {
                XCTAssertTrue(app.staticTexts["Directory unavailable"].waitForExistence(timeout: 6))
                XCTAssertFalse(app.textFields["bot-address"].exists)
                capture("Unsupported")
            }
            app.terminate()
        }
    }

    @MainActor
    func testRealDirectory() throws {
        try XCTSkipUnless(fixturePin.hasPrefix("/private/tmp/ios-"), "Run Fixture/real.py in UI mode")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": "real-loopback", "BOTD_SEED": "empty"]
        app.launch()
        app.buttons["Connect to server"].tap()
        let link = app.secureTextFields["uri"]
        let invite = try String(contentsOfFile: fixturePin, encoding: .utf8)
        guard invite.hasPrefix("botd-pair://127.0.0.1:") else { return XCTFail("Expected a loopback fixture") }
        link.tap()
        link.typeText(invite)
        app.buttons["Pair"].tap()
        let candidates = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-'"))
        let scenario = URL(fileURLWithPath: fixturePin).lastPathComponent
        if scenario == "none" {
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'No public bots'")).firstMatch.waitForExistence(timeout: 12))
            XCTAssertEqual(candidates.count, 0)
            XCTAssertTrue(app.textFields["bot-address"].exists)
            XCTAssertFalse(app.buttons["Send message"].exists)
            capture("RustEmpty")
            return
        }
        XCTAssertTrue(candidates.firstMatch.waitForExistence(timeout: 12))
        if ["edit", "view", "earlier"].contains(scenario) {
            candidates.firstMatch.tap()
            let profile = app.buttons["Profile for Chief"]
            if scenario == "view" {
                XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 10))
                XCTAssertFalse(app.buttons["Send message"].exists)
            } else {
                XCTAssertTrue(app.buttons["Send message"].waitForExistence(timeout: 10))
            }
            XCTAssertTrue(profile.waitForExistence(timeout: 6))
            profile.tap()
            if scenario == "view" {
                XCTAssertTrue(app.staticTexts["Only an authorized operator can change server settings."].waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["Edit"].exists)
                XCTAssertFalse(app.buttons["Save changes"].exists)
                capture("ServerObserver")
                try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .textClipped])
                return
            }
            app.buttons["Edit"].tap()
            if scenario == "earlier" {
                XCTAssertTrue(app.buttons["field-description"].waitForExistence(timeout: 8))
                XCTAssertFalse(app.buttons["Save changes"].exists)
                capture("ServerLegacy")
                return
            }
            let input = app.descendants(matching: .any)["server-description"]
            XCTAssertTrue(input.waitForExistence(timeout: 10))
            let save = app.buttons["Save changes"]
            XCTAssertFalse(save.isEnabled)
            app.buttons["server-avatar"].tap()
            app.buttons["Bounce"].tap()
            input.tap()
            input.typeText("Trip helper")
            XCTAssertTrue(save.isEnabled)
            capture("ServerDraft")
            save.tap()
            XCTAssertTrue(app.staticTexts["Saved on server"].waitForExistence(timeout: 10))
            capture("ServerSaved")
            let home = URL(fileURLWithPath: fixturePin).deletingLastPathComponent()
            guard home.path.range(of: #"^/private/tmp/ios-[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil else {
                return XCTFail("Expected isolated simulator fixture")
            }
            let file = home.appendingPathComponent("config/botd/bots/chief.toml")
            let saved = try String(contentsOf: file, encoding: .utf8)
            XCTAssertTrue(saved.contains("Trip helper") && saved.contains("bounce"))
            app.buttons["Use inherited description"].tap()
            input.tap()
            input.typeText("Weekend trip draft")
            try ("# concurrent fixture change\n" + saved).write(to: file, atomically: true, encoding: .utf8)
            save.tap()
            XCTAssertTrue(app.staticTexts["Settings changed"].waitForExistence(timeout: 8))
            XCTAssertEqual(input.value as? String, "Weekend trip draft")
            XCTAssertFalse(save.isEnabled)
            capture("ServerConflict")
            app.buttons["Reload settings"].tap()
            XCTAssertTrue(app.staticTexts["Review your draft against the current server values."].waitForExistence(timeout: 8))
            XCTAssertEqual(input.value as? String, "Weekend trip draft")
            capture("ServerReview")
            return
        }
        if scenario.hasPrefix("renamed-") {
            let uuid = String(scenario.dropFirst("renamed-".count))
            XCTAssertEqual(candidates.count, 1)
            XCTAssertEqual(candidates.firstMatch.identifier, "candidate-" + uuid)
            XCTAssertTrue(candidates.firstMatch.label.contains("Captain"))
            capture("RustCaptain")
            candidates.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Captain"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["Send message"].exists)
            capture("RustCaptainChat")
            app.terminate()
            app.launchEnvironment.removeValue(forKey: "BOTD_SEED")
            app.launch()
            let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'contact-' AND identifier ENDSWITH %@", uuid)).firstMatch
            XCTAssertTrue(saved.waitForExistence(timeout: 8))
            XCTAssertEqual(saved.label, "Captain")
            return
        }
        XCTAssertEqual(candidates.count, 1)
        XCTAssertTrue(candidates.firstMatch.label.contains("Chief"))
        capture("RustDirectory")
        let address = app.textFields["bot-address"]
        address.tap()
        address.typeText("hidden@home")
        app.buttons["Look up address"].tap()
        let exact = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exact-'")).firstMatch
        XCTAssertTrue(exact.waitForExistence(timeout: 6))
        XCTAssertTrue(exact.label.contains("Hidden"))
        XCTAssertEqual(candidates.count, 1)
        capture("RustExact")
        exact.tap()
        XCTAssertTrue(app.navigationBars["Hidden"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Send message"].exists)
        capture("RustThread")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "BOTD_SEED")
        app.launch()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'contact-'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        XCTAssertEqual(saved.label, "Hidden")
        saved.tap()
        XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Send message"].exists)
        if scenario == "126" {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.buttons["add-127.0.0.1"].tap()
            XCTAssertTrue(address.waitForExistence(timeout: 8))
            address.tap()
            address.typeText("vault@home")
            app.buttons["Look up address"].tap()
            XCTAssertTrue(app.staticTexts["Contact unavailable"].waitForExistence(timeout: 6))
            XCTAssertFalse(exact.exists)
            XCTAssertFalse(app.staticTexts["error-details"].exists)
            app.buttons["Show details"].tap()
            XCTAssertEqual(app.staticTexts["error-details"].label, "Botline.contact · No matching authorized entry for this address.")
            app.buttons["Copy details"].tap()
            XCTAssertTrue(app.buttons["Details copied"].waitForExistence(timeout: 5))
            capture("RustUnavailable")
        }
    }

    @MainActor
    func testFirstRunAndSettings() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "empty"]
        app.launch()
        app.buttons["Connect to server"].tap()
        let link = app.secureTextFields["uri"]
        link.tap()
        link.typeText("botd-pair://127.0.0.1:46175?code=0123456789ABCDEF&fp=" + fixturePin)
        app.buttons["Pair"].tap()
        let choice = app.buttons["candidate-" + chief]
        XCTAssertTrue(choice.waitForExistence(timeout: 12))
        capture("ChooseChat")
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        XCTAssertTrue(choice.label.contains("Verifying contact"))
        XCTAssertFalse(choice.isEnabled)
        capture("ConfirmingContact")
        XCTAssertTrue(app.buttons["Profile for Chief"].waitForExistence(timeout: 10))
        app.buttons["Profile for Chief"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 6))
        capture("Profile")
        app.buttons["Edit"].tap()
        let description = app.buttons["field-description"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))
        capture("Settings")
        app.buttons["local-icon"].tap()
        app.buttons["Orbit"].tap()
        XCTAssertTrue(app.buttons["local-icon"].label.contains("Orbit") ||
                      String(describing: app.buttons["local-icon"].value).contains("Orbit"))
        capture("Orbit")
        description.tap()
        let input = app.descendants(matching: .any)["setting-value"]
        input.tap()
        input.typeText("Fixture note")
        XCTAssertFalse(app.buttons["Save change"].exists)
        XCTAssertTrue(app.staticTexts["Preview only"].exists)
        capture("Preview")
        app.navigationBars.buttons["Bot settings"].tap()
        app.buttons["field-model"].tap()
        input.tap()
        input.typeText("invalid")
        XCTAssertFalse(app.buttons["Save change"].exists)
        XCTAssertTrue(app.staticTexts["Check the value"].exists)
        capture("InvalidModel")
        app.navigationBars.buttons["Bot settings"].tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("escalate")
        XCTAssertTrue(app.buttons["field-access.escalate"].waitForExistence(timeout: 4))
        XCTAssertFalse(description.exists)
    }

    @MainActor
    func testCompactConversation() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "1"]
        app.launch()
        pairHost(app, port: 46175)
        let field = app.descendants(matching: .any)["composer"]
        func open(_ id: String) {
            app.buttons["add-nas"].tap()
            let entry = app.buttons["candidate-" + id]
            XCTAssertTrue(entry.waitForExistence(timeout: 8))
            entry.tap()
            let saved = contact(app, host: nasID, bot: id)
            XCTAssertTrue(saved.waitForExistence(timeout: 5))
            saved.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 10))
        }
        open("0190a000-0000-7000-8000-000000000003")
        XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Send message"].isEnabled)
        capture("EmptyChat")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        open(itID)
        let contains = { (body: String) in app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", body)).firstMatch }
        XCTAssertTrue(contains("North Coast").waitForExistence(timeout: 5))
        capture("LongReply")
        field.tap()
        field.typeText("Keep the originals.")
        XCTAssertTrue(contains("Every file matches").waitForExistence(timeout: 8))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        field.typeText(" Can you also group the edited copies into a separate album for printing?")
        XCTAssertTrue((field.value as? String)?.contains("printing?") == true)
        XCTAssertTrue(app.buttons["Send message"].isHittable)
        capture("Multiline")
        let options = app.buttons["Conversation options"]
        options.tap()
        XCTAssertTrue(app.buttons["View profile"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Bot settings"].exists)
        capture("Options")
        app.buttons["Hide keyboard"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue((field.value as? String)?.contains("printing?") == true)
        options.tap()
        app.buttons["Bot settings"].tap()
        XCTAssertTrue(app.navigationBars["Bot settings"].waitForExistence(timeout: 6))
        app.buttons["Done"].tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue((field.value as? String)?.contains("printing?") == true)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "BOTD_SEED")
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        contact(app, host: nasID, bot: chief).tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Next backup?")
        XCTAssertTrue(app.buttons["Send message"].isHittable)
        capture("LargeType")
    }

    @MainActor
    func testOperatorOpensOnlyTheSelectedBotsWorker() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "1"]
        app.launch()
        pairHost(app, port: 46179)
        contact(app, host: nasID, bot: chief).tap()
        // Tasks become available only after both contact resolution and a live
        // snapshot for the selected bot's standing thread.
        let transcript = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'overnight backup'")).firstMatch
        XCTAssertTrue(transcript.waitForExistence(timeout: 30))
        let tasks = app.buttons["contact-tasks"]
        waitForInteraction(tasks)
        tasks.tap()
        let job = app.descendants(matching: .any)["task-0190a000-0000-7000-8000-000000000021"]
        XCTAssertTrue(job.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["task-0190a000-0000-7000-8000-000000000022"].exists)
        job.tap()
        let worker = app.descendants(matching: .any)["worker-0190a000-0000-7000-8000-000000000031"]
        XCTAssertTrue(worker.waitForExistence(timeout: 5))
        worker.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Worker verified'")).firstMatch.waitForExistence(timeout: 8))
        let send = app.buttons["Send message"]
        XCTAssertFalse(send.exists && send.isHittable)
        XCTAssertTrue(app.staticTexts["Run swift test"].waitForExistence(timeout: 5))
        let allow = app.buttons["approval-allow"]
        let deny = app.buttons["approval-deny"]
        let cancel = app.buttons["approval-cancel"]
        let confirm = app.buttons["approval-confirm"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5))
        allow.tap()
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertEqual(confirm.label, "Confirm allow once")
        cancel.tap()
        XCTAssertTrue(deny.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.exists)
        XCTAssertFalse(app.staticTexts["Answer accepted."].exists)
        deny.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertEqual(confirm.label, "Confirm denial")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Answer accepted."].waitForExistence(timeout: 8))
        XCTAssertFalse(allow.exists || deny.exists || confirm.exists)
    }

    @MainActor
    func testOperatorSendAndRevocation() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "1"]
        app.launch()
        pairHost(app, port: 46175)
        contact(app, host: nasID, bot: chief).tap()
        let send = app.buttons["Send message"]
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        XCTAssertFalse(send.isEnabled)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Every file matches'")).firstMatch.waitForExistence(timeout: 8))
        capture("Chat")
        let activity = app.buttons["Replying"]
        XCTAssertTrue(activity.waitForExistence(timeout: 4))
        activity.tap()
        XCTAssertTrue(app.staticTexts["Receiving text from Chief."].waitForExistence(timeout: 4))
        capture("Activity")
        activity.tap()
        let message = app.descendants(matching: .any)["composer"]
        message.tap()
        message.typeText("When is the next backup?")
        capture("Composer")
        let sendSize = send.frame.size
        XCTAssertGreaterThanOrEqual(sendSize.width, 44)
        XCTAssertGreaterThanOrEqual(sendSize.height, 44)
        send.tap()
        let pending = app.buttons["Sending message"]
        XCTAssertTrue(pending.waitForExistence(timeout: 3))
        XCTAssertFalse(pending.isEnabled)
        XCTAssertEqual(pending.frame.size, sendSize)
        XCTAssertEqual(pending.value as? String, "In progress")
        capture("Sending")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Message received'")).firstMatch.waitForExistence(timeout: 8))
        let revoked = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Device access revoked'")).firstMatch
        XCTAssertTrue(revoked.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Pair again"].exists)
        XCTAssertFalse(app.staticTexts["error-details"].exists)
        capture("Revoked")
        app.buttons["Show details"].tap()
        let details = app.staticTexts["error-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertEqual(details.label, "BotdClient.BotdError (unauthenticated) · The server rejected the device token.")
        app.buttons["Copy details"].tap()
        XCTAssertTrue(app.buttons["Details copied"].waitForExistence(timeout: 5))
        capture("Copied")
        XCTAssertFalse(send.exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Message received'")).firstMatch.exists)
    }

    @MainActor
    func testCertificateMismatch() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "1"]
        app.launch()
        app.buttons["Pair host"].tap()
        app.textFields["alias"].tap()
        app.textFields["alias"].typeText("nas")
        let link = app.secureTextFields["uri"]
        link.tap()
        link.typeText("botd-pair://127.0.0.1:46173?code=0123456789ABCDEF&fp=" + String(repeating: "b", count: 64))
        app.buttons["Pair"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Certificate changed'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '0123456789ABCDEF'")).firstMatch.exists)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    #if BOTLINE_ROUTE_PROBE && DEBUG && targetEnvironment(simulator)
    @MainActor
    func testSimulatedRoute() throws {
        continueAfterFailure = false
        let path = URL(fileURLWithPath: fixturePin)
        let folder = path.deletingLastPathComponent()
        guard folder.path.hasPrefix("/private/tmp/ios-route-"), path.lastPathComponent == "route" else {
            return XCTFail("Use the local route harness")
        }
        let invite = try String(contentsOf: path, encoding: .utf8)
        guard invite.hasPrefix("botd-pair://botd.invalid:"), let fp = invite.range(of: "fp=") else {
            return XCTFail("Expected pinned fixture")
        }
        let wrong = String(invite[..<fp.upperBound]) + String(repeating: "b", count: 64)
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE":"route-probe", "BOTD_ROUTE_FOLDER":folder.path, "BOTD_SEED":"empty"]
        app.launch()
        let settings = app.buttons["Botline connection settings"]
        settings.tap()
        XCTAssertTrue(app.staticTexts["System Network"].exists)
        XCTAssertFalse(app.buttons["Sign in"].exists)
        let select = app.buttons["Use simulated route"]
        select.tap()
        XCTAssertTrue(app.staticTexts["Authorization required"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["error-details"].exists)
        app.buttons["Show details"].tap()
        XCTAssertEqual(app.staticTexts["error-details"].label, "Botline.RouteProbe (authorization_required) · The test adapter has no active session.")
        app.buttons["Copy details"].tap()
        XCTAssertTrue(app.buttons["Details copied"].waitForExistence(timeout: 4))
        capture("RouteAuthorization")
        let state = folder.appendingPathComponent("route-state")
        try "offline".write(to: state, atomically: true, encoding: .utf8)
        app.buttons["Check again"].tap()
        XCTAssertTrue(app.staticTexts["Test route offline"].waitForExistence(timeout: 4))
        capture("RouteOffline")
        try "ready".write(to: state, atomically: true, encoding: .utf8)
        app.buttons["Check again"].tap()
        XCTAssertTrue(app.staticTexts["Test adapter ready"].waitForExistence(timeout: 4))
        capture("RouteReady")
        app.buttons["Done"].tap()
        let connect = app.buttons["Connect to server"]
        let link = app.secureTextFields["uri"]
        connect.tap()
        XCTAssertTrue(app.staticTexts["Simulated Tailnet"].waitForExistence(timeout: 4))
        link.tap()
        link.typeText(wrong)
        app.buttons["Pair"].tap()
        XCTAssertTrue(app.staticTexts["Certificate changed"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["Retry"].exists)
        capture("RoutePinRejected")
        app.buttons["Cancel"].tap()
        connect.tap()
        let address = app.textFields["address"]
        address.tap()
        address.typeText(String(invite.dropFirst("botd-pair://".count).prefix { $0 != "?" }))
        XCTAssertFalse(app.buttons["Pair"].isEnabled)
        XCTAssertTrue(app.staticTexts["Pairing required"].exists)
        link.tap()
        link.typeText(invite)
        app.buttons["Pair"].tap()
        let chief = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-'")).firstMatch
        XCTAssertTrue(chief.waitForExistence(timeout: 14))
        XCTAssertTrue(chief.label.contains("Chief"))
        capture("RouteDirectory")
        chief.tap()
        XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Send message"].exists)
        capture("RouteObserver")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "BOTD_SEED")
        app.launch()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'contact-'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 6))
        saved.tap()
        XCTAssertTrue(app.staticTexts["Test route required"].waitForExistence(timeout: 4))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settings.tap()
        select.tap()
        app.buttons["Done"].tap()
        let drop = folder.appendingPathComponent("drop")
        try Data().write(to: drop)
        saved.tap()
        XCTAssertTrue(app.staticTexts["Test route offline"].waitForExistence(timeout: 15))
        app.buttons["Show details"].tap()
        XCTAssertEqual(app.staticTexts["error-details"].label, "Botline.RouteProbe (offline) · No verified connection through the local proxy.")
        capture("RouteRefused")
        try FileManager.default.removeItem(at: drop)
        app.buttons["Retry"].tap()
        XCTAssertTrue(app.staticTexts["No messages yet"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Send message"].exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        settings.tap()
        app.buttons["Use System Network"].tap()
        XCTAssertTrue(app.staticTexts["System Network"].exists)
        app.buttons["Done"].tap()
    }
    #endif

    @MainActor
    func testRoutes() {
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": "settings", "BOTD_SEED": "empty"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Botline"].waitForExistence(timeout: 5))
        app.buttons["Botline connection settings"].tap()
        XCTAssertTrue(app.staticTexts["System Network"].exists)
        XCTAssertTrue(app.staticTexts["Built-in Tailscale · Unavailable"].exists)
        capture("Network")
        XCTAssertFalse(app.buttons["Sign in"].exists)
        app.buttons["Done"].tap()
    }

    @MainActor
    func testRemoteOnboarding() throws {
        try XCTSkipIf(fixturePin.isEmpty, "Run Fixture/test.sh")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment = ["BOTD_FIXTURE": fixturePin, "BOTD_SEED": "empty"]
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        let connect = app.buttons["Connect to server"]
        XCTAssertTrue(connect.waitForExistence(timeout: 5))
        capture("Welcome")
        connect.tap()
        let address = app.textFields["address"]
        address.tap()
        address.typeText("https://nas.example:7443")
        let labels = app.staticTexts
        XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS 'Check the address'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Pair"].isEnabled)
        XCTAssertEqual(address.value as? String, "https://nas.example:7443")
        capture("AddressError")
        app.buttons["Cancel"].tap()
        connect.tap()
        address.tap()
        address.typeText("nas.example:7443")
        XCTAssertTrue(labels["Pairing required"].waitForExistence(timeout: 4))
        capture("Address")
        let link = app.secureTextFields["uri"]
        link.tap()
        link.typeText("botd-pair://127.0.0.1:46173?code=0123456789ABCDEF&fp=" + fixturePin)
        XCTAssertTrue(labels.matching(NSPredicate(format: "label CONTAINS 'different address'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Pair"].isEnabled)
    }
}
