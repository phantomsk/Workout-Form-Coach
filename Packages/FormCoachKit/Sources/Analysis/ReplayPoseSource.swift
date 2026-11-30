import Foundation

/// Plays a `PoseRecording` as a `PoseSource`.
///
/// Used by unit tests (``Mode/immediate``) and by the simulator, which has no
/// camera (``Mode/paced(speed:loop:)``).
public actor ReplayPoseSource: PoseSource {
    public enum Mode: Sendable, Equatable {
        /// Emits every frame, in order, as fast as the consumer reads them,
        /// then finishes. The stream buffers without limit so no frame is
        /// dropped; recordings are finite, so this is bounded by the file.
        case immediate
        /// Emits frames at their recorded timestamps, divided by `speed`.
        /// Like the live camera, the stream keeps only the newest frames if the
        /// consumer falls behind. With `loop`, playback repeats forever and
        /// timestamps keep increasing across passes, so time-based logic
        /// downstream never sees time go backwards.
        case paced(speed: Double = 1.0, loop: Bool = false)
    }

    public nonisolated let recording: PoseRecording
    public nonisolated let mode: Mode

    private var producer: Task<Void, Never>?
    private var continuation: AsyncStream<PoseFrame>.Continuation?

    /// Frames buffered in paced mode when the consumer is slow.
    static let pacedBufferSize = 2

    public init(recording: PoseRecording, mode: Mode = .immediate) {
        self.recording = recording
        self.mode = mode
    }

    public init(data: Data, mode: Mode = .immediate) throws {
        self.init(recording: try PoseRecording(jsonData: data), mode: mode)
    }

    public init(contentsOf url: URL, mode: Mode = .immediate) throws {
        self.init(recording: try PoseRecording(contentsOf: url), mode: mode)
    }

    public func start() -> AsyncStream<PoseFrame> {
        finishCurrent()

        let policy: AsyncStream<PoseFrame>.Continuation.BufferingPolicy =
            switch mode {
            case .immediate: .unbounded
            case .paced: .bufferingNewest(Self.pacedBufferSize)
            }
        let (stream, continuation) = AsyncStream.makeStream(of: PoseFrame.self, bufferingPolicy: policy)

        let recording = recording
        let mode = mode
        let producer = Task {
            await Self.play(recording, mode: mode, into: continuation)
            continuation.finish()
        }
        // Consumer cancelled or stopped iterating: stop producing.
        continuation.onTermination = { _ in producer.cancel() }

        self.producer = producer
        self.continuation = continuation
        return stream
    }

    public func stop() {
        finishCurrent()
    }

    private func finishCurrent() {
        producer?.cancel()
        continuation?.finish()
        producer = nil
        continuation = nil
    }

    private static func play(
        _ recording: PoseRecording,
        mode: Mode,
        into continuation: AsyncStream<PoseFrame>.Continuation
    ) async {
        let frames = recording.frames
        guard let first = frames.first else { return }

        switch mode {
        case .immediate:
            for frame in frames {
                if Task.isCancelled { return }
                continuation.yield(frame)
            }

        case let .paced(speed, loop):
            let speed = speed > 0 ? speed : 1.0
            // One pass lasts the recording plus one typical frame gap, so the
            // first frame of the next pass does not land on the last frame.
            let gap = frames.count > 1 ? recording.duration / Double(frames.count - 1) : 1.0 / 30.0
            let passLength = recording.duration + gap
            let clock = ContinuousClock()
            let start = clock.now
            var pass = 0

            repeat {
                for frame in frames {
                    let offset = Double(pass) * passLength + (frame.timestamp - first.timestamp)
                    do {
                        try await Task.sleep(until: start.advanced(by: .seconds(offset / speed)), clock: clock)
                    } catch {
                        return  // cancelled
                    }
                    var emitted = frame
                    emitted.timestamp += Double(pass) * passLength
                    continuation.yield(emitted)
                }
                pass += 1
            } while loop && !Task.isCancelled
        }
    }
}
