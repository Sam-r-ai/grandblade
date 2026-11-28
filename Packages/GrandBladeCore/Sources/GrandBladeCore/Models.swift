import Foundation

/// Which physical camera is in use.
public enum CameraPosition: String, Codable, Sendable, CaseIterable {
    case front, back

    /// The other camera.
    public var flipped: CameraPosition { self == .front ? .back : .front }
}

/// Whether a project is still being recorded or has been exported.
public enum ProjectStatus: String, Codable, Sendable { case draft, finished }

/// One recorded take inside a draft project.
public struct SegmentInfo: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var order: Int
    public var fileName: String
    public var durationMs: Int
    public var trimStartMs: Int
    public var trimEndMs: Int
    public var camera: CameraPosition
    public var beatId: UUID?

    public init(id: UUID = UUID(), order: Int, fileName: String, durationMs: Int,
                trimStartMs: Int = 0, trimEndMs: Int? = nil,
                camera: CameraPosition, beatId: UUID? = nil) {
        self.id = id
        self.order = order
        self.fileName = fileName
        self.durationMs = durationMs
        self.trimStartMs = trimStartMs
        self.trimEndMs = trimEndMs ?? durationMs
        self.camera = camera
        self.beatId = beatId
    }

    /// Length after trimming, never negative.
    public var trimmedDurationMs: Int { max(0, trimEndMs - trimStartMs) }
}
