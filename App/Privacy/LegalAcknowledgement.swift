import Foundation

/// Records separate user actions for the privacy notice and the terms of use.
/// A notice acknowledgement is deliberately not represented as consent to data processing.
struct LegalAcknowledgement: Codable, Equatable, Sendable {
    var acknowledgedNoticeVersion: String?
    var noticeAcknowledgedAt: Date?
    var acceptedTermsVersion: String?
    var termsAcceptedAt: Date?

    func isComplete(
        currentNoticeVersion: String,
        currentTermsVersion: String
    ) -> Bool {
        acknowledgedNoticeVersion == currentNoticeVersion
            && noticeAcknowledgedAt != nil
            && acceptedTermsVersion == currentTermsVersion
            && termsAcceptedAt != nil
    }

    mutating func acknowledgeNotice(version: String, at date: Date = Date()) {
        acknowledgedNoticeVersion = version
        noticeAcknowledgedAt = date
    }

    mutating func acceptTerms(version: String, at date: Date = Date()) {
        acceptedTermsVersion = version
        termsAcceptedAt = date
    }

    mutating func clear() {
        acknowledgedNoticeVersion = nil
        noticeAcknowledgedAt = nil
        acceptedTermsVersion = nil
        termsAcceptedAt = nil
    }
}
