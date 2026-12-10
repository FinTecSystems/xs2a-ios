import XCTest
import SwiftyJSON
@testable import XS2AiOS

/// Tests for the telemetry, which has to stay compatible with the event endpoint of the backend.
final class TelemetryTests: XCTestCase {

    /// Mirrors `LogWizardClientEvent::EVENTS` of the backend, which identifies events by their index.
    private let backendEvents = [
        "GENERIC", "INIT", "INPUT_FOCUS", "INPUT_GIVEN", "SUBMIT_CLICKED", "BACK_CLICKED", "ABORT_CLICKED",
        "RESTART_CLICKED", "REDIRECT_CLICKED", "TAB_CLICKED", "RENDER", "CALLBACK_EXEC", "LINK_CLICKED",
        "AUTOSUBMIT_LINK_CLICKED", "INFO_SHOWN", "WARNING_SHOWN", "ERROR_SHOWN", "ALERT_SHOWN",
        "CLOSE_ALERT_CLICKED", "VISIBILITY_CHANGED", "CONNECTION_RESET", "PAGEHIDE", "BEFOREUNLOAD",
        "AUTOCOMPLETE_RESULT_CLICKED", "OPENING_REDIRECT_TAB_FAILED", "REDIRECTING_IN_SAME_TAB",
        "REDIRECT_TAB_OPENED", "REDIRECT_TAB_CLOSED", "REDIRECT_DONE_RECEIVED", "REDIRECT_FAIL_RECEIVED",
        "ERROR"
    ]

    /// Collects the messages the telemetry would send.
    private var sentMessages: [String] = []

    override func setUpWithError() throws {
        try super.setUpWithError()
        sentMessages = []

        XS2A.configure(
            withConfig: XS2A.Configuration(wizardSessionKey: "test-wsk", baseURL: "http://localhost:0"),
            withStyle: XS2A.StyleProvider()
        )
        XS2A.shared.telemetry = Telemetry(sessionKey: "test-wsk") { [weak self] in
            self?.sentMessages.append($0)
        }
    }

    // MARK: - Helpers

    /// Reverses the encoding the backend applies: unwraps the string literal, then parses the object.
    private func decode(_ message: String, file: StaticString = #filePath, line: UInt = #line) -> [String: Any] {
        guard let outer = try? JSONSerialization.jsonObject(with: Data(message.utf8), options: .fragmentsAllowed),
              let inner = outer as? String else {
            XCTFail("The message has to be a JSON string literal", file: file, line: line)
            return [:]
        }

        guard let object = try? JSONSerialization.jsonObject(with: Data(inner.utf8)) as? [String: Any] else {
            XCTFail("The string literal has to contain a JSON object", file: file, line: line)
            return [:]
        }

        return object
    }

    private func build(_ event: XS2AEvent, timestamp: Date = Date(timeIntervalSince1970: 1_700_000_000)) -> [String: Any] {
        let message = Telemetry.buildMessage(event: event, sessionKey: "session_1", timestamp: timestamp)
        XCTAssertNotNil(message)

        return decode(message ?? "")
    }

    private func sentEvents() -> [(type: Int, payload: Any?)] {
        return sentMessages.map {
            let object = decode($0)

            return (object["evt"] as? Int ?? -1, object["pl"])
        }
    }

    // MARK: - Contract

    func testEventTypes_matchBackendList() {
        let names = XS2AEventType.allCases.map { type -> String in
            // camelCase case name → SNAKE_CASE, with the two names that differ for readability
            let name = "\(type)"
                .replacingOccurrences(of: "initialized", with: "init")
                .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1_$2", options: .regularExpression)

            return name.uppercased()
        }

        XCTAssertEqual(names, backendEvents)

        for (index, type) in XS2AEventType.allCases.enumerated() {
            XCTAssertEqual(type.rawValue, index)
        }
    }

    func testMessage_isDoubleEncodedLikeTheJsApi() {
        let object = build(.submitClicked())

        XCTAssertEqual(object["evt"] as? Int, XS2AEventType.submitClicked.rawValue)
        XCTAssertEqual(object["ts"] as? Int64, 1_700_000_000_000)
        XCTAssertEqual(object["id"] as? String, "session_1")
    }

    func testMessage_escapesQuotesAndSlashes() {
        let object = build(.generic("say \"hi\" to https://a/b\\c\n"))

        XCTAssertEqual(object["pl"] as? String, "say \"hi\" to https://a/b\\c\n")
    }

    // MARK: - Payloads

    func testPayload_defaultsToEmptyArray() {
        let object = build(.backClicked())

        XCTAssertEqual((object["pl"] as? [Any])?.count, 0)
    }

    func testPayload_callbackExecCarriesNameAndCount() {
        let payload = build(.callbackExec("finish", 1))["pl"] as? [Any]

        XCTAssertEqual(payload?[0] as? String, "finish")
        XCTAssertEqual(payload?[1] as? Int, 1)
    }

    func testPayload_initIsWrappedInArray() {
        let payload = build(.initialized(["client": "ios_sdk"]))["pl"] as? [[String: Any]]

        XCTAssertEqual(payload?.first?["client"] as? String, "ios_sdk")
    }

    func testPayload_visibilityIsBoolean() {
        XCTAssertEqual(build(.visibilityChanged(false))["pl"] as? Bool, false)
        XCTAssertEqual(build(.visibilityChanged(true))["pl"] as? Bool, true)
    }

    func testPayload_autosubmitLinkCarriesParameters() {
        let payload = build(.autosubmitLinkClicked(["name": "value"]))["pl"] as? [String: String]

        XCTAssertEqual(payload, ["name": "value"])
    }

    // MARK: - Telemetry

    func testLog_sendsMessageWithCurrentTime() {
        var messages: [String] = []
        let telemetry = Telemetry(sessionKey: "session", now: { Date(timeIntervalSince1970: 42) }) {
            messages.append($0)
        }

        telemetry.log(.restartClicked())

        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(decode(messages[0])["ts"] as? Int, 42_000)
    }

    func testLog_sendsNothingWhenDisabled() {
        var messages: [String] = []
        let telemetry = Telemetry(sessionKey: "session", isEnabled: false) {
            messages.append($0)
        }

        telemetry.log(.restartClicked())

        XCTAssertTrue(messages.isEmpty)
    }

    func testConfiguration_telemetryIsDisabledByDefault() {
        XCTAssertFalse(XS2A.Configuration(wizardSessionKey: "test").enableTelemetry)
        XCTAssertTrue(XS2A.Configuration(wizardSessionKey: "test", enableTelemetry: true).enableTelemetry)
    }

    func testIsoTimestamp_matchesToISOString() {
        XCTAssertEqual(Telemetry.isoTimestamp(Date(timeIntervalSince1970: 1_700_000_000)), "2023-11-14T22:13:20.000Z")
        XCTAssertEqual(Telemetry.isoTimestamp(Date(timeIntervalSince1970: 0.123)), "1970-01-01T00:00:00.123Z")
    }

    // MARK: - Endpoint

    func testEventEndpoint_sitsNextToJsonp() {
        XCTAssertEqual(APIService.eventEndpoint(forBaseURL: "https://api.xs2a.com/jsonp"), "https://api.xs2a.com/event")
        XCTAssertEqual(APIService.eventEndpoint(forBaseURL: "http://10.0.2.2:8000/jsonp"), "http://10.0.2.2:8000/event")
        XCTAssertEqual(APIService.eventEndpoint(forBaseURL: "https://api.xs2a.com/beta/jsonp"), "https://api.xs2a.com/beta/event")
    }

    func testEventEndpoint_dropsQueryAndHandlesMissingPath() {
        XCTAssertEqual(APIService.eventEndpoint(forBaseURL: "https://host/jsonp?a=1#b"), "https://host/event")
        XCTAssertEqual(APIService.eventEndpoint(forBaseURL: "https://host"), "https://host/event")
    }

    // MARK: - Inputs

    /// The names have to come from the form lines, including the PasswordLine, which gets its
    /// conformance in an extension.
    func testNamedFormLines_exposeTheirName() {
        let json = JSON([
            "form": [
                ["type": "text", "name": "login", "label": "L", "invalid": false],
                ["type": "password", "name": "pin", "label": "P", "invalid": false],
                ["type": "captcha", "name": "captcha", "label": "C", "data": "", "placeholder": "", "invalid": false],
                ["type": "flicker", "name": "flicker", "label": "F", "code": [[1, 0, 1]], "invalid": false]
            ],
            "callback": "login"
        ])

        let names = decodeJSON(json: json).compactMap { ($0 as? TelemetryNamedFormLine)?.name }

        XCTAssertEqual(names, ["login", "pin", "captcha", "flicker"])
    }

    /// Simulates the user typing into the field. `UIControl` delivers target-action pairs through
    /// `UIApplication`, which does not exist in this host-less test bundle, so the registered
    /// actions are invoked directly. This still verifies that the handler is registered for the event.
    private func simulateUserInput(on textfield: UITextField) {
        for target in textfield.allTargets {
            for action in textfield.actions(forTarget: target, forControlEvent: .editingChanged) ?? [] {
                _ = (target as AnyObject).perform(Selector(action))
            }
        }
    }

    private final class NamedDelegate: TextfieldParentDelegate, TelemetryNamedFormLine {
        let name = "pin"

        func shouldBeginEditing() -> Bool { true }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool { true }
        func textFieldDidEndEditing(_ textField: UITextField) {}
    }

    func testTextfield_reportsFocusEveryTimeAndFirstChangeOnly() {
        let delegate = NamedDelegate()
        let textfield = Textfield()
        textfield.parentDelegate = delegate

        textfield.textFieldDidBeginEditing(textfield)
        simulateUserInput(on: textfield)
        simulateUserInput(on: textfield)
        textfield.textFieldDidBeginEditing(textfield)

        XCTAssertEqual(
            sentEvents().map { $0.type },
            [XS2AEventType.inputFocus, .inputGiven, .inputFocus].map { $0.rawValue }
        )
        XCTAssertEqual(sentEvents().first?.payload as? String, "pin")
    }

    func testTextfield_withoutNamedFormLineReportsNothing() {
        let textfield = Textfield()

        textfield.textFieldDidBeginEditing(textfield)
        simulateUserInput(on: textfield)

        XCTAssertTrue(sentMessages.isEmpty)
    }

    func testParagraph_reportsItsSeverity() {
        _ = ParagraphLine(title: "t", text: "x", severity: .warning).view

        XCTAssertEqual(sentEvents().map { $0.type }, [XS2AEventType.warningShown.rawValue])
    }
}
