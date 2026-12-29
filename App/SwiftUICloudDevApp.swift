import SwiftUI

@main
struct SwiftUICloudDevApp: App {
    @StateObject private var toolApprovalCoordinator = ToolApprovalCoordinator()

    var body: some Scene {
        WindowGroup {
            ContentView(approvalCoordinator: toolApprovalCoordinator)
        }
    }
}
