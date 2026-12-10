import CommonCrypto
import CryptoKit
import XCTest
@testable import XS2AiOS

/// Tests for the encryption of requests and telemetry events, which has to stay compatible with
/// `Encryption::decryptAesGcm()` / `Encryption::decrypt()` of the backend.
@available(iOS 13.0, macOS 10.15, *)
final class EncryptionTests: XCTestCase {

	private var privateKey: SecKey!
	private var publicKey: SecKey!

	override func setUpWithError() throws {
		try super.setUpWithError()

		let attributes: [CFString: Any] = [
			kSecAttrKeyType: kSecAttrKeyTypeRSA,
			kSecAttrKeySizeInBits: 2048
		]

		var error: Unmanaged<CFError>?
		privateKey = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, &error))
		publicKey = try XCTUnwrap(SecKeyCopyPublicKey(privateKey))
	}

	// MARK: - Helpers

	private func encrypt(_ message: String) throws -> String {
		try XS2ANetService.encryptData(stringToEncrypt: message, publicKey: publicKey)
	}

	/// The parts of a "v2" message, split the way `Encryption::decryptAesGcm()` does.
	private struct V2Parts {
		let version: String
		let hexKey: String
		let iv: String
		let ciphertextAndTag: String

		init(_ message: String) {
			let halves = message.components(separatedBy: ":::")
			let versionAndKey = halves[0]
			let payload = halves[1]

			version = String(versionAndKey.prefix(2))
			hexKey = String(versionAndKey.dropFirst(2))
			iv = String(payload.prefix(16))
			ciphertextAndTag = String(payload.dropFirst(16))
		}
	}

	private func data(fromHex hex: String) -> Data {
		var data = Data()
		var index = hex.startIndex

		while index < hex.endIndex {
			let next = hex.index(index, offsetBy: 2)
			data.append(UInt8(hex[index..<next], radix: 16)!)
			index = next
		}

		return data
	}

	private func rsaDecrypt(_ data: Data, algorithm: SecKeyAlgorithm) throws -> Data {
		var error: Unmanaged<CFError>?
		let decrypted = SecKeyCreateDecryptedData(privateKey, algorithm, data as CFData, &error)

		return try XCTUnwrap(decrypted) as Data
	}

	/// The key as the server sees it after unwrapping: the base64url text, which the server decodes.
	private func unwrappedKeyText(_ parts: V2Parts) throws -> String {
		let unwrapped = try rsaDecrypt(data(fromHex: parts.hexKey), algorithm: .rsaEncryptionOAEPSHA256)

		return try XCTUnwrap(String(data: unwrapped, encoding: .utf8))
	}

	private func base64Decode(urlSafe text: String) throws -> Data {
		var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
		base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)

		return try XCTUnwrap(Data(base64Encoded: base64))
	}

	/// Counterpart of `Encryption::decryptAesGcm()`.
	private func decryptV2(_ message: String) throws -> String {
		let parts = V2Parts(message)

		let key = try base64Decode(urlSafe: try unwrappedKeyText(parts))
		let iv = try XCTUnwrap(Data(base64Encoded: parts.iv))
		let payload = try XCTUnwrap(Data(base64Encoded: parts.ciphertextAndTag))

		let sealedBox = try AES.GCM.SealedBox(
			nonce: AES.GCM.Nonce(data: iv),
			ciphertext: payload.dropLast(16),
			tag: payload.suffix(16)
		)
		let decrypted = try AES.GCM.open(sealedBox, using: SymmetricKey(data: key))

		return try XCTUnwrap(String(data: decrypted, encoding: .utf8))
	}

	// MARK: - v2

	func testOutputStartsWithV2AndContainsTripleColon() throws {
		let result = try encrypt("hello")

		XCTAssertTrue(result.hasPrefix("v2"))
		XCTAssertEqual(result.components(separatedBy: ":::").count, 2)
	}

	func testOutputIsNotInTheLegacyFormat() throws {
		let result = try encrypt("hello")

		XCTAssertFalse(result.replacingOccurrences(of: ":::", with: "").contains("::"))
	}

	func testKeyPartAfterVersionIsHex() throws {
		let parts = V2Parts(try encrypt("hello"))

		// 2048 bit modulus -> 256 bytes
		XCTAssertEqual(parts.hexKey.count, 512)
		XCTAssertNotNil(parts.hexKey.range(of: "^[0-9a-fA-F]+$", options: .regularExpression))
	}

	func testIVPartIs16Characters() throws {
		let parts = V2Parts(try encrypt("hello"))

		XCTAssertEqual(parts.iv.count, 16)
		XCTAssertEqual(Data(base64Encoded: parts.iv)?.count, 12)
	}

	func testTagIsAppendedToTheCiphertext() throws {
		let message = "hello"
		let parts = V2Parts(try encrypt(message))

		XCTAssertEqual(Data(base64Encoded: parts.ciphertextAndTag)?.count, message.utf8.count + 16)
	}

	func testWrappedKeyIsBase64UrlWithoutPadding() throws {
		let keyText = try unwrappedKeyText(V2Parts(try encrypt("hello")))

		// 32 bytes -> 43 base64 characters without padding
		XCTAssertEqual(keyText.count, 43)
		XCTAssertNotNil(keyText.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression))
		XCTAssertEqual(try base64Decode(urlSafe: keyText).count, 32)
	}

	func testRoundTrip() throws {
		for message in ["hello", "", "äöü €😀", String(repeating: "a", count: 10_000)] {
			XCTAssertEqual(try decryptV2(try encrypt(message)), message)
		}
	}

	func testTwoEncryptionsOfTheSameMessageDiffer() throws {
		XCTAssertNotEqual(try encrypt("same input"), try encrypt("same input"))
	}

	func testTelemetryMessageKeepsTheDoubleEncoding() throws {
		let message = try XCTUnwrap(Telemetry.buildMessage(
			event: .generic("hello"),
			sessionKey: "session_1",
			timestamp: Date(timeIntervalSince1970: 1_700_000_000)
		))

		let decrypted = try decryptV2(try encrypt(message))
		XCTAssertEqual(decrypted, message)

		// One level is unwrapped by the server while decrypting, the rest by `eventLog`.
		let outer = try JSONSerialization.jsonObject(with: Data(decrypted.utf8), options: .fragmentsAllowed)
		let inner = try XCTUnwrap(outer as? String)
		XCTAssertTrue(try JSONSerialization.jsonObject(with: Data(inner.utf8)) is [String: Any])
	}

	func testBackendPublicKeyCanBeUsed() throws {
		// Only checks that the SPKI key built into the SDK can be parsed and used.
		let result = try XS2ANetService.encryptData(stringToEncrypt: "hello")

		XCTAssertTrue(result.hasPrefix("v2"))
	}

	// MARK: - Legacy fallback

	func testLegacyFallbackProducesTheLegacyFormat() throws {
		let result = try XS2ANetService.encryptDataLegacy(stringToEncrypt: "hello", publicKey: publicKey)

		XCTAssertFalse(result.contains(":::"))
		XCTAssertFalse(result.hasPrefix("v2"))
		XCTAssertEqual(result.components(separatedBy: "::").count, 2)
	}

	func testLegacyFallbackRoundTrips() throws {
		let message = "legacy message äöü"
		let result = try XS2ANetService.encryptDataLegacy(stringToEncrypt: message, publicKey: publicKey)

		let halves = result.components(separatedBy: "::")
		let passphrase = try XCTUnwrap(String(
			data: try rsaDecrypt(data(fromHex: halves[0]), algorithm: .rsaEncryptionPKCS1),
			encoding: .utf8
		))
		XCTAssertEqual(Data(base64Encoded: passphrase)?.count, 100)

		let salted = try XCTUnwrap(Data(base64Encoded: halves[1]))
		XCTAssertEqual(String(data: salted.prefix(8), encoding: .utf8), "Salted__")

		let (key, iv) = XS2ANetService.evpBytesToKey(passphrase: passphrase, salt: Array(salted[8..<16]))
		let ciphertext = Array(salted.dropFirst(16))
		var buffer = [UInt8](repeating: 0, count: ciphertext.count + kCCBlockSizeAES128)
		var decryptedCount = 0

		let status = CCCrypt(
			CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
			key, kCCKeySizeAES256, iv,
			ciphertext, ciphertext.count,
			&buffer, buffer.count, &decryptedCount
		)

		XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
		XCTAssertEqual(String(bytes: buffer[0..<decryptedCount], encoding: .utf8), message)
	}

	// MARK: - __xs2a_random

	func testRandomIsAddedToJsonpBodies() {
		let apiService = APIService(wizardSessionKey: "test-wsk", baseURL: "http://localhost:0")

		let body = apiService.addRandom(to: ["action": "submit"])

		XCTAssertEqual(body["action"] as? String, "submit")
		XCTAssertEqual(body["__xs2a_random"] as? Int, apiService.random)
		XCTAssertTrue((100...999).contains(apiService.random))
	}

	func testRandomStaysTheSameWithinASession() {
		let apiService = APIService(wizardSessionKey: "test-wsk", baseURL: "http://localhost:0")

		let first = apiService.addRandom(to: [:])["__xs2a_random"] as? Int
		let second = apiService.addRandom(to: [:])["__xs2a_random"] as? Int

		XCTAssertEqual(first, second)
	}

	func testRandomIsNotPartOfTelemetryEvents() throws {
		let message = try XCTUnwrap(Telemetry.buildMessage(
			event: .generic("hello"),
			sessionKey: "session_1",
			timestamp: Date(timeIntervalSince1970: 1_700_000_000)
		))

		XCTAssertFalse(message.contains("__xs2a_random"))
	}
}
