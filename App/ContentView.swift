import SwiftUI

struct ContentView: View {
    private let model = AppModel()

    var body: some View {
        VStack(spacing: 12) {
            Text(model.title)
                .font(.largeTitle)
                .fontWeight(.semibold)

            Text(model.subtitle)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
