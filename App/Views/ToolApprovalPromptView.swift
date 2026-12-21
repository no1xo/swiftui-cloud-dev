import SwiftUI

/// Explicit confirmation surface for tools that can affect external state.
struct ToolApprovalPromptView: View {
    let prepared: PreparedToolCall
    let onApprove: () -> Void
    let onDeny: () -> Void

    private var formattedArguments: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(prepared.call.arguments),
              let value = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return value
    }

    private var capabilityDescription: String {
        switch prepared.capability {
        case .readOnly:
            return "Salt okunur"
        case .externalSideEffect:
            return "Harici etki oluşturur"
        case .destructive:
            return "Yıkıcı işlem"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Araç izni gerekiyor", systemImage: "hand.raised.fill")
                .font(.headline)

            Text(prepared.call.name)
                .font(.subheadline.weight(.semibold))

            Text(capabilityDescription)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text("İşlem parametreleri")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ScrollView {
                Text(formattedArguments)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxHeight: 180)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))

            Text("Onaylamazsan bu araç çalıştırılmaz.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack {
                Button("Reddet", role: .cancel, action: onDeny)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("toolApproval.deny")

                Spacer()

                Button("Onayla", action: onApprove)
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("toolApproval.approve")
            }
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(.quaternary, lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}
