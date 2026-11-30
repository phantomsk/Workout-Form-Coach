import Analysis
import Observation

/// What the overlay draws for one frame: normalized joint positions plus the
/// image geometry needed to map them onto the screen. Deliberately small, so
/// the main actor only receives what SwiftUI needs.
struct SkeletonDisplay: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        var x: Double
        var y: Double
    }

    var points: [JointName: Point]
    var imageWidth: Int
    var imageHeight: Int
    var isMirrored: Bool

    init(frame: PoseFrame) {
        points = frame.joints.mapValues { Point(x: $0.x, y: $0.y) }
        imageWidth = frame.imageWidth
        imageHeight = frame.imageHeight
        isMirrored = frame.isMirrored
    }
}

/// Consumes a `PoseSource` and publishes the skeleton and frame rate to SwiftUI.
///
/// The stream is iterated in a detached task, off the main actor; per-frame
/// work (display conversion, frame-rate measurement) happens there, and only
/// the finished `SkeletonDisplay` and FPS hop to the main actor.
@MainActor
@Observable
final class PoseOverlayModel {
    enum Status: Equatable {
        case idle
        case running
        case failed(String)
    }

    private(set) var skeleton: SkeletonDisplay?
    private(set) var framesPerSecond: Double = 0
    private(set) var status: Status = .idle

    @ObservationIgnored private let source: any PoseSource
    @ObservationIgnored private var consumer: Task<Void, Never>?

    init(source: any PoseSource) {
        self.source = source
    }

    func start() {
        guard consumer == nil else { return }
        status = .running
        let source = source
        consumer = Task.detached(priority: .userInitiated) { [weak self] in
            let stream: AsyncStream<PoseFrame>
            do {
                stream = try await source.start()
            } catch {
                await self?.fail(String(describing: error))
                return
            }
            var meter = FrameRateMeter()
            for await frame in stream {
                let fps = meter.record(timestamp: frame.timestamp)
                let display = SkeletonDisplay(frame: frame)
                guard let self else { break }
                await self.apply(display, fps: fps)
            }
            // Leaving the loop (cancelled or finished) terminates the stream,
            // which stops the source.
        }
    }

    func stop() {
        consumer?.cancel()
        consumer = nil
        skeleton = nil
        framesPerSecond = 0
        status = .idle
        let source = source
        Task { await source.stop() }
    }

    private func apply(_ display: SkeletonDisplay, fps: Double) {
        guard consumer != nil else { return }  // a late frame after stop()
        skeleton = display
        framesPerSecond = fps
    }

    private func fail(_ message: String) {
        consumer = nil
        status = .failed(message)
    }
}
