import XCTest

/// Walks through KENNI like a person would. Simulator only: the tests start with
/// an erased app.
@MainActor
final class kenniUITests: XCTestCase {
    private let app = XCUIApplication()
    private let pin = "482913"

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: String...) {
        // Nothing here needs the relay, except the test that names one.
        let server = ProcessInfo.processInfo.environment["KENNI_API"] ?? "http://127.0.0.1:9"
        app.launchArguments = arguments + ["-kenni.apiBaseURL", server, "-kenni.language", "en"]
        app.launch()
    }

    private func tap(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), "No button “\(label)”", file: file, line: line)
        button.tap()
    }

    private func expect(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 12),
                      "Missing “\(text)”", file: file, line: line)
    }

    private func type(_ text: String, into field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(field.waitForExistence(timeout: 8), "No text field", file: file, line: line)
        field.tap()
        field.typeText(text)
    }

    /// Sets up a new seal and returns its 12 words.
    private func setUpNewSeal(contactBackup: Bool) -> [String] {
        tap("Get my seal")
        for _ in 0..<3 { tap("Continue") }
        expect("If you lose this phone")
        // The Keychain copy stays off, so only the words on paper are left.
        setSwitch(0, to: false)
        setSwitch(1, to: contactBackup)
        tap("Continue")

        expect("Write these 12 words on paper")
        let words = (1...12).map { number in
            let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "\(number), ")).firstMatch
            return String(row.label.dropFirst("\(number), ".count))
        }
        tap("I wrote them down")
        for question in 1...3 {
            expect("A quick look at your paper. Question \(question) of 3.")
            let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Which one is word'")).firstMatch.label
            tap(words[Int(title.filter(\.isNumber))! - 1])
        }
        finishSetup(name: "Elias")
        return words
    }

    private func finishSetup(name: String) {
        let usePIN = app.buttons["Use a KENNI PIN instead"]
        if usePIN.waitForExistence(timeout: 4) { usePIN.tap() }
        type(pin, into: app.secureTextFields["New PIN"])
        type(pin, into: app.secureTextFields["Once more"])
        tap("Set PIN")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        if (field.value as? String) != name { type(name, into: field) }
        tap("Continue")
        tap("Not now")
        expect("This is your seal, \(name)")
    }

    private func setSwitch(_ index: Int, to isOn: Bool) {
        let toggle = app.switches.element(boundBy: index)
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        guard (toggle.value as? String == "1") != isOn else { return }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(toggle.value as? String, isOn ? "1" : "0")
    }

    func testSetupAndLock() {
        launch("--fresh")
        _ = setUpNewSeal(contactBackup: false)
        tap("Start")
        expect("Who’s contacting you?")
        expect("Start with one person you trust")

        // An open sheet has to disappear behind the lock too.
        tap("Settings")
        expect("Simple mode")
        XCUIDevice.shared.press(.home)
        app.activate()
        let field = app.secureTextFields["Enter your KENNI PIN"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Simple mode"].firstMatch.isHittable)
        type("111111", into: field)
        expect("Wrong PIN. Try again.")
        type(pin, into: field)
        expect("Simple mode")
        XCTAssertTrue(app.staticTexts["Simple mode"].firstMatch.isHittable)

        // Proving who you are needs the PIN again, even though KENNI is unlocked.
        addNora()
        tap("Nora")
        tap("No internet? Use a spoken code")
        tap("I’m proving")
        type("123456", into: app.textFields.firstMatch)
        type(pin, into: app.secureTextFields["Enter your KENNI PIN"])
        expect("Then say this back")
    }

    func testFindingYourWay() {
        launch("--fresh", "--demo")
        tap("Ladina")
        expect("How is Ladina contacting you?")
        for channel in ["Phone call", "Message", "Video call", "Face to face"] {
            XCTAssertTrue(app.buttons[channel].exists, channel)
        }
        tap("About Ladina")
        expect("Last check")
        tap("Back")
        tap("No internet? Use a spoken code")
        expect("Check Ladina by voice")
        tap("I’m proving")
        expect("Type the code Ladina reads out")
        tap("Back")
        tap("Back")
        tap("My seal")
        expect("Elias’s seal")
        tap("Companies")
        expect("Is it really your bank?")
    }

    /// Needs a relay: TEST_RUNNER_KENNI_API=http://127.0.0.1:8080 xcodebuild test …
    func testPeopleComeBackOnANewPhone() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["KENNI_API"] == nil, "No relay given")
        launch("--fresh")
        let words = setUpNewSeal(contactBackup: true)
        tap("Start")
        expect("Who’s contacting you?")
        addNora()
        tap("Settings")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved'"))
            .firstMatch.waitForExistence(timeout: 12))

        // The new phone knows nothing but the 12 words.
        launch("--fresh")
        tap("I already have one")
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        type(words.joined(separator: " "), into: field)
        tap("Use these 12 words")
        expect("If you lose this phone")
        setSwitch(0, to: false)
        setSwitch(1, to: true)
        tap("Continue")
        finishSetup(name: "Elias")
        expect("1 person is back.")
        tap("Start")
        XCTAssertTrue(app.buttons["Nora"].firstMatch.waitForExistence(timeout: 8))
    }

    /// Opening a link starts the app again, so it has to wait behind the lock.
    private func addNora() {
        app.launchArguments.removeAll { $0 == "--fresh" }
        app.open(URL(string: Self.linkFromNora)!)
        let field = app.secureTextFields["Enter your KENNI PIN"]
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["Add Nora"].exists)
        type(pin, into: field)
        tap("Add Nora")
        tap("Done")
        XCTAssertTrue(app.buttons["Nora"].firstMatch.waitForExistence(timeout: 8))
    }

    /// Made with a throwaway key.
    private static let linkFromNora = "kenni://x?b=eyJzaWciOiJ4XC9JWFY1NFJiSTFDdFZQeDVYQ00wd3R4WCtkUnk2KzBhZmdwdTJXbytyRWlNQXViSGx5MFRIT2RnWEZ6WTRDRnc4OUthZ1J1VkdsZGhYVCtFalA1RHc9PSIsInYiOjEsImlkIjoieE16SVpsQ0hzMkUzeGFKVjJqZkozMWpEZk9jWENuXC9TRGlYSUZ3RjZHTTQ9Iiwia2EiOiJlaDl4enIwWnpobU5SQ1FkaGZYdU5NZFdzMnQ1TEE3cDJKMEI4XC8zUmszdz0iLCJuYW1lIjoiTm9yYSJ9"
}
