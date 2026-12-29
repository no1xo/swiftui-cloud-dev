import XCTest
@testable import SwiftUICloudDev

final class UserFacingErrorMessageTests: XCTestCase {
    func testUnknownErrorsNeverExposeArbitraryDescriptions() {
        let secret = "https://user:secret@example.com/private?token=hidden"
        let error = NSError(domain: "PrivateTransport", code: 42,
                            userInfo: [NSLocalizedDescriptionKey: "Request failed: \(secret)"])
        let fallback = "İşlem tamamlanamadı."
        let message = UserFacingErrorMessage.message(for: error, fallback: fallback)
        XCTAssertEqual(message, fallback)
        XCTAssertFalse(message.contains(secret))
        XCTAssertFalse(message.contains("PrivateTransport"))
    }

    func testKnownApplicationErrorsRetainSafeDiagnostics() {
        XCTAssertEqual(UserFacingErrorMessage.message(for: ChatApplicationError.networkUnavailable, fallback: "fallback"),
                       "Ağ bağlantısı kurulamadı.")
        XCTAssertEqual(UserFacingErrorMessage.message(for: ProviderAPIError.httpStatus(429), fallback: "fallback"),
                       "Sağlayıcı isteği HTTP 429 hatasıyla reddetti.")
    }

    func testAttachmentValidationErrorsRetainSafeDiagnostics() {
        XCTAssertEqual(
            UserFacingErrorMessage.message(for: AttachmentValidationError.fileTooLarge, fallback: "fallback"),
            "Dosya uygulamanın 25 MB sınırını aşıyor."
        )
    }

    func testNetworkErrorsUseStableSanitizedMessages() {
        XCTAssertEqual(UserFacingErrorMessage.message(for: URLError(.timedOut), fallback: "fallback"),
                       "İstek zaman aşımına uğradı.")
    }

    func testDynamicTypedErrorTextUsesFallback() {
        let secret = "https://user:secret@example.com/private?token=hidden"
        let fallback = "Güvenli hata."
        let errors: [Error] = [
            ChatApplicationError.invalidCommand(secret),
            ProviderAPIError.invalidConfiguration(secret),
            ProviderConnectionRepositoryError.invalidBaseURL(secret)
        ]

        for error in errors {
            XCTAssertEqual(
                UserFacingErrorMessage.message(for: error, fallback: fallback),
                fallback
            )
        }
    }
}
