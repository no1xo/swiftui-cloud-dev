import Foundation

enum ModelFormat: String, CaseIterable, Codable, Sendable {
    case gguf
    case mlx

    var displayName: String {
        switch self {
        case .gguf:
            return "GGUF"
        case .mlx:
            return "MLX"
        }
    }
}

struct ModelDescriptor: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var displayName: String
    var format: ModelFormat
    /// App-managed local file or model-directory path.
    var localPath: String
    var sizeInBytes: Int64?
    /// Runtime memory estimate supplied by the loader/catalog, not inferred from download size.
    var runtimeProfile: ModelRuntimeProfile?

    init(
        id: UUID = UUID(),
        displayName: String,
        format: ModelFormat,
        localPath: String,
        sizeInBytes: Int64? = nil,
        runtimeProfile: ModelRuntimeProfile? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.format = format
        self.localPath = localPath
        self.sizeInBytes = sizeInBytes
        self.runtimeProfile = runtimeProfile
    }

    var validationError: String? {
        guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              displayName.utf8.count <= 256 else {
            return "Model display name is empty or too long."
        }
        guard !localPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              localPath.utf8.count <= 4_096 else {
            return "Local model path is empty or too long."
        }
        if let sizeInBytes, sizeInBytes < 0 {
            return "Model size cannot be negative."
        }
        return nil
    }
}
