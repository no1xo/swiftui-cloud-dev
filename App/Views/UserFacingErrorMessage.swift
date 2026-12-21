import Foundation

/// Whitelists application-owned diagnostics before presenting errors in the UI.
/// Arbitrary NSError and URLSession descriptions may contain endpoint URLs or other sensitive data.
enum UserFacingErrorMessage {
    static func message(for error: Error, fallback: String) -> String {
        if let error = error as? ChatApplicationError {
            if case .invalidCommand = error { return fallback }
            return error.localizedDescription
        }
        if let error = error as? ProviderAPIError {
            if case .invalidConfiguration = error { return fallback }
            return error.localizedDescription
        }
        if let error = error as? ProviderConnectionRepositoryError {
            if case .invalidBaseURL = error { return fallback }
            return error.localizedDescription
        }
        if let error = error as? AttachmentValidationError { return error.localizedDescription }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut: return "İstek zaman aşımına uğradı."
            case .notConnectedToInternet: return "İnternet bağlantısı yok."
            case .cannotFindHost, .dnsLookupFailed: return "Sunucu adresi bulunamadı."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
                return "Güvenli bağlantı kurulamadı."
            case .cancelled: return "İşlem iptal edildi."
            default: return "Ağ isteği tamamlanamadı."
            }
        }
        return fallback
    }
}
