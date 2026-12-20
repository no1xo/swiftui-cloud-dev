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

    init(
        id: UUID = UUID(),
        displayName: String,
        format: ModelFormat,
        localPath: String,
        sizeInBytes: Int64? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.format = format
        self.localPath = localPath
        self.sizeInBytes = sizeInBytes
    }
}
