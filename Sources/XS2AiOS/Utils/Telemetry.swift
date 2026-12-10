import Foundation

/// All event types understood by the XS2A backend (see `LogWizardClientEvent::EVENTS`).
///
/// The backend identifies events by their position in this list, so the **order must never change**.
/// New events may only be appended. The list mirrors `lib/events.ts` of the js-api.
enum XS2AEventType: Int, CaseIterable {
	case generic = 0
	case initialized
	case inputFocus
	case inputGiven
	case submitClicked
	case backClicked
	case abortClicked
	case restartClicked
	case redirectClicked
	case tabClicked
	case render
	case callbackExec
	case linkClicked
	case autosubmitLinkClicked
	case infoShown
	case warningShown
	case errorShown
	case alertShown
	case closeAlertClicked
	case visibilityChanged
	case connectionReset
	case pagehide
	case beforeunload
	case autocompleteResultClicked
	case openingRedirectTabFailed
	case redirectingInSameTab
	case redirectTabOpened
	case redirectTabClosed
	case redirectDoneReceived
	case redirectFailReceived
	case error
}

/// A single telemetry event.
///
/// Mirrors `eventObject(eventInt, payload)` of the js-api: `payload` defaults to an empty array.
/// The payload has to be a valid JSON value (`String`, `Bool`, `Int`, `[Any]` or `[String: Any]`).
struct XS2AEvent {
	let type: XS2AEventType
	let payload: Any

	private init(_ type: XS2AEventType, payload: Any = [Any]()) {
		self.type = type
		self.payload = payload
	}

	static func generic(_ message: String) -> XS2AEvent { XS2AEvent(.generic, payload: message) }

	static func initialized(_ payload: [String: Any]) -> XS2AEvent { XS2AEvent(.initialized, payload: [payload]) }

	static func inputFocus(_ inputName: String) -> XS2AEvent { XS2AEvent(.inputFocus, payload: inputName) }

	static func inputGiven(_ inputName: String) -> XS2AEvent { XS2AEvent(.inputGiven, payload: inputName) }

	static func submitClicked() -> XS2AEvent { XS2AEvent(.submitClicked) }

	static func backClicked() -> XS2AEvent { XS2AEvent(.backClicked) }

	static func abortClicked() -> XS2AEvent { XS2AEvent(.abortClicked) }

	static func restartClicked() -> XS2AEvent { XS2AEvent(.restartClicked) }

	static func redirectClicked() -> XS2AEvent { XS2AEvent(.redirectClicked) }

	static func tabClicked(_ tabName: String) -> XS2AEvent { XS2AEvent(.tabClicked, payload: tabName) }

	static func render(_ stateName: String) -> XS2AEvent { XS2AEvent(.render, payload: stateName) }

	static func callbackExec(_ callbackName: String, _ parameterCount: Int) -> XS2AEvent {
		XS2AEvent(.callbackExec, payload: [callbackName, parameterCount] as [Any])
	}

	static func linkClicked(_ linkUrl: String) -> XS2AEvent { XS2AEvent(.linkClicked, payload: linkUrl) }

	static func autosubmitLinkClicked(_ payload: [String: Any]) -> XS2AEvent {
		XS2AEvent(.autosubmitLinkClicked, payload: payload)
	}

	static func infoShown() -> XS2AEvent { XS2AEvent(.infoShown) }

	static func warningShown() -> XS2AEvent { XS2AEvent(.warningShown) }

	static func errorShown() -> XS2AEvent { XS2AEvent(.errorShown) }

	static func alertShown(_ type: String) -> XS2AEvent { XS2AEvent(.alertShown, payload: type) }

	static func closeAlertClicked() -> XS2AEvent { XS2AEvent(.closeAlertClicked) }

	static func visibilityChanged(_ visible: Bool) -> XS2AEvent { XS2AEvent(.visibilityChanged, payload: visible) }

	static func connectionReset(_ wentOfflineTimestamp: String) -> XS2AEvent {
		XS2AEvent(.connectionReset, payload: wentOfflineTimestamp)
	}

	static func pagehide() -> XS2AEvent { XS2AEvent(.pagehide) }

	static func beforeunload() -> XS2AEvent { XS2AEvent(.beforeunload) }

	static func autocompleteResultClicked(_ resultValue: String) -> XS2AEvent {
		XS2AEvent(.autocompleteResultClicked, payload: resultValue)
	}

	static func openingRedirectTabFailed() -> XS2AEvent { XS2AEvent(.openingRedirectTabFailed) }

	static func redirectingInSameTab() -> XS2AEvent { XS2AEvent(.redirectingInSameTab) }

	static func redirectTabOpened() -> XS2AEvent { XS2AEvent(.redirectTabOpened) }

	static func redirectTabClosed() -> XS2AEvent { XS2AEvent(.redirectTabClosed) }

	static func redirectDoneReceived() -> XS2AEvent { XS2AEvent(.redirectDoneReceived) }

	static func redirectFailReceived() -> XS2AEvent { XS2AEvent(.redirectFailReceived) }

	static func error(_ message: String) -> XS2AEvent { XS2AEvent(.error, payload: message) }
}

/// Sends telemetry events of a single wizard session to the XS2A backend.
///
/// This is the counterpart of `Net.log` of the js-api. Telemetry is strictly best effort:
/// it never throws and never influences the wizard flow.
final class Telemetry {
	private let sessionKey: String
	private let send: (String) -> Void
	private let now: () -> Date
	private let isEnabled: Bool

	/**
	 - Parameters:
	   - sessionKey: The wizard session key, sent as `id` with every event.
	   - isEnabled: If false, `log` does nothing. Telemetry is disabled by default in `XS2A.Configuration`.
	   - now: The time source.
	   - send: The transport, receives the plaintext message built by `buildMessage`.
	*/
	init(sessionKey: String, isEnabled: Bool = true, now: @escaping () -> Date = Date.init, send: @escaping (String) -> Void) {
		self.sessionKey = sessionKey
		self.isEnabled = isEnabled
		self.now = now
		self.send = send
	}

	/// Logs the event. Failures are swallowed on purpose.
	func log(_ event: XS2AEvent) {
		guard isEnabled,
			  let message = Telemetry.buildMessage(event: event, sessionKey: sessionKey, timestamp: now()) else {
			return
		}

		send(message)
	}

	/**
	 Builds the plaintext message for an event.

	 The event object (`evt`, `pl`, `ts`, `id`) is serialized to a JSON string, which is then
	 serialized *again* into a JSON string literal. This double encoding is intentional and
	 identical to the js-api (`_encrypt(JSON.stringify(object))`): the backend unwraps one
	 level while decrypting and `json_decode`s the remaining string in `eventLog`.
	*/
	static func buildMessage(event: XS2AEvent, sessionKey: String, timestamp: Date) -> String? {
		let eventObject: [String: Any] = [
			"evt": event.type.rawValue,
			"pl": event.payload,
			"ts": Int64(timestamp.timeIntervalSince1970 * 1000),
			"id": sessionKey
		]

		guard JSONSerialization.isValidJSONObject(eventObject),
			  let eventData = try? JSONSerialization.data(withJSONObject: eventObject),
			  let eventString = String(data: eventData, encoding: .utf8) else {
			return nil
		}

		return jsonStringLiteral(eventString)
	}

	/// Serializes a string into a JSON string literal, including the quotes.
	/// `JSONSerialization` can only write top level fragments from iOS 13 on,
	/// so the string is wrapped into an array and the brackets are removed again.
	static func jsonStringLiteral(_ string: String) -> String? {
		guard let data = try? JSONSerialization.data(withJSONObject: [string]),
			  let array = String(data: data, encoding: .utf8),
			  array.hasPrefix("["), array.hasSuffix("]") else {
			return nil
		}

		return String(array.dropFirst().dropLast())
	}

	/// ISO-8601 UTC timestamp, equivalent to `new Date().toISOString()`.
	static func isoTimestamp(_ date: Date) -> String {
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.timeZone = TimeZone(identifier: "UTC")
		formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"

		return formatter.string(from: date)
	}
}

/// All FormLines that have a name sent by the backend, used to attribute input events.
protocol TelemetryNamedFormLine {
	var name: String { get }
}

extension TextLine: TelemetryNamedFormLine {}
extension PasswordLine: TelemetryNamedFormLine {}
extension CaptchaLine: TelemetryNamedFormLine {}
extension FlickerLine: TelemetryNamedFormLine {}
