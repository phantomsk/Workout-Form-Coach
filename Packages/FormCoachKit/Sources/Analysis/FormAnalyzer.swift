import Foundation

/// Consumes a `PoseSource` and emits `AnalyzerEvent`s, off the main actor.
///
/// The camera queue produces pose frames; this actor runs each one through a
/// `FramePipeline` and forwards the results. UI code subscribes to the event
/// stream and keeps only the small parts it displays.
///
/// Lifecycle mirrors `PoseSource`: `start()` returns a fresh event stream
/// (finishing any previous one and resetting the rep count); the stream ends
/// when the source runs out, on `stop()`, or when the consumer cancels, and
/// ending it stops the source.
public actor FormAnalyzer {
    /// Events kept if the consumer falls behind. Each `frame` event carries the
    /// cumulative rep count, so a dropped frame never loses the count; the
    /// buffer is large enough (about 4 seconds at 30 fps) that `repCompleted`
    /// events are not dropped in practice.
    static let bufferSize = 120

    private let source: any PoseSource
    private var pipeline: FramePipeline
    private var consumer: Task<Void, Never>?
    private var continuation: AsyncStream<AnalyzerEvent>.Continuation?

    public init(source: any PoseSource, configuration: AnalysisConfiguration = .default) {
        self.source = source
        pipeline = FramePipeline(configuration: configuration)
    }

    public func start() async throws -> AsyncStream<AnalyzerEvent> {
        finishCurrent()
        pipeline.reset()
        let frames = try await source.start()

        let (events, continuation) = AsyncStream.makeStream(
            of: AnalyzerEvent.self,
            bufferingPolicy: .bufferingNewest(Self.bufferSize)
        )
        let consumer = Task { [weak self] in
            for await frame in frames {
                guard let self else { break }
                for event in await self.process(frame) {
                    continuation.yield(event)
                }
            }
            continuation.finish()
            // Leaving the loop drops the frame stream, which stops the source.
        }
        continuation.onTermination = { _ in consumer.cancel() }
        self.consumer = consumer
        self.continuation = continuation
        return events
    }

    public func stop() async {
        finishCurrent()
        await source.stop()
    }

    private func process(_ frame: PoseFrame) -> [AnalyzerEvent] {
        pipeline.process(frame)
    }

    private func finishCurrent() {
        consumer?.cancel()
        continuation?.finish()
        consumer = nil
        continuation = nil
    }
}
