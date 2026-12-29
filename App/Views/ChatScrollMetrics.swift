import SwiftUI

struct ChatScrollMetrics: Equatable {
    static let bottomThreshold: CGFloat = 80

    let contentHeight: CGFloat
    let contentMinY: CGFloat
    let viewportHeight: CGFloat

    var distanceFromBottom: CGFloat {
        max(0, contentHeight + contentMinY - viewportHeight)
    }

    var isNearBottom: Bool {
        distanceFromBottom <= Self.bottomThreshold
    }

    func preservesBottomProximity(from previous: ChatScrollMetrics) -> Bool {
        contentHeight > previous.contentHeight
            && abs(contentMinY - previous.contentMinY) < 1
            && abs(viewportHeight - previous.viewportHeight) < 1
    }
}

struct ChatScrollMetricsPreferenceKey: PreferenceKey {
    static var defaultValue = ChatScrollMetrics(
        contentHeight: 0,
        contentMinY: 0,
        viewportHeight: 0
    )

    static func reduce(value: inout ChatScrollMetrics, nextValue: () -> ChatScrollMetrics) {
        value = nextValue()
    }
}
