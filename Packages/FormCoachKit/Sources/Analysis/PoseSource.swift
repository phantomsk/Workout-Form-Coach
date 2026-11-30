import Foundation

/// Something that produces pose frames: the live camera, or a recorded replay.
///
/// Lifecycle:
/// - `start()` begins producing frames and returns a fresh stream. Calling it
///   again while running finishes the previous stream and starts a new one.
/// - The stream finishes when the source runs out of frames (replay), when
///   `stop()` is called, or when the consuming task is cancelled. Cancelling
///   the consumer also stops the source, so a `for await` loop in a task is
///   enough to manage its lifetime.
/// - `stop()` is idempotent.
public protocol PoseSource: Sendable {
    func start() async throws -> AsyncStream<PoseFrame>
    func stop() async
}
