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

    private var capabilityTint: Color {
        switch prepared.capability {
        case .readOnly: return .green
        case .externalSideEffect: return .orange
        case .destructive: return .red
        }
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
                .foregroundStyle(Color.accentColor)

            Text(prepared.call.name)
                .font(.subheadline.weight(.semibold))

            Text(capabilityDescription)
                .font(.caption.weight(.semibold))
                .foregroundStyle(capabilityTint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(capabilityTint.opacity(0.12), in: Capsule())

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

            HStack(spacing: 12) {
                Button("Reddet", role: .cancel, action: onDeny)
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("toolApproval.deny")

                Button("Onayla", action: onApprove)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .accessibilityIdentifier("toolApproval.approve")
            }
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.primary.opacity(0.07), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}
