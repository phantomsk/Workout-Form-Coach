import Accessibility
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

/// The analysis numbers the screen shows.
struct AnalysisDisplay: Equatable, Sendable {
    var repCount = 0
    var phase: RepPhase = .notTracking
    var kneeAngle: Double?
    var hipRatio: Double?

    init() {}

    init(frame: AnalyzedFrame) {
        repCount = frame.repCount
        phase = frame.phase
        kneeAngle = frame.features.kneeAngle
        hipRatio = frame.hipRatio
    }
}

/// Runs a `FormAnalyzer` for the camera screen and publishes what it displays.
///
/// Analyzer events are read in a detached task, off the main actor; per-frame
/// work (display conversion, frame-rate measurement) happens there, and only
/// the finished display values hop to the main actor.
@MainActor
@Observable
final class SessionModel {
    enum Status: Equatable {
        case idle
        case running
        case failed(String)
    }

    /// Progress of the debug recorder, nil when not recording.
    struct RecordingProgress: Equatable {
        var frameCount: Int
        var duration: Double
        var isFull: Bool
    }

    private(set) var skeleton: SkeletonDisplay?
    private(set) var framesPerSecond: Double = 0
    private(set) var analysis = AnalysisDisplay()
    private(set) var status: Status = .idle
    private(set) var recordingProgress: RecordingProgress?

    @ObservationIgnored private let analyzer: FormAnalyzer
    @ObservationIgnored private var consumer: Task<Void, Never>?
    @ObservationIgnored private var recorder: PoseRecorder?

    init(analyzer: FormAnalyzer) {
        self.analyzer = analyzer
    }

    func start() {
        guard consumer == nil else { return }
        status = .running
        let analyzer = analyzer
        consumer = Task.detached(priority: .userInitiated) { [weak self] in
            let events: AsyncStream<AnalyzerEvent>
            do {
                events = try await analyzer.start()
            } catch {
                await self?.fail(String(describing: error))
                return
            }
            var meter = FrameRateMeter()
            for await event in events {
                guard let self else { break }
                switch event {
                case let .frame(frame):
                    let fps = meter.record(timestamp: frame.raw.timestamp)
                    await self.apply(
                        skeleton: SkeletonDisplay(frame: frame.smoothed),
                        analysis: AnalysisDisplay(frame: frame),
                        raw: frame.raw,
                        fps: fps
                    )
                case let .repCompleted(rep):
                    await self.announce(rep)
                }
            }
            // Leaving the loop (cancelled or finished) ends the event stream,
            // which stops the analyzer and its pose source.
        }
    }

    /// Starts recording raw keypoints (debug builds use this to capture sets).
    func startRecording() {
        recorder = PoseRecorder()
        recordingProgress = RecordingProgress(frameCount: 0, duration: 0, isFull: false)
    }

    /// Stops recording and returns what was captured, or nil if nothing was.
    func stopRecording() -> PoseRecorder? {
        defer {
            recorder = nil
            recordingProgress = nil
        }
        guard let recorder, !recorder.frames.isEmpty else { return nil }
        return recorder
    }

    /// Stops the session. A recording in progress is discarded.
    func stop() {
        recorder = nil
        recordingProgress = nil
        consumer?.cancel()
        consumer = nil
        skeleton = nil
        framesPerSecond = 0
        analysis = AnalysisDisplay()
        status = .idle
        let analyzer = analyzer
        Task { await analyzer.stop() }
    }

    private func apply(skeleton: SkeletonDisplay, analysis: AnalysisDisplay, raw: PoseFrame, fps: Double) {
        guard consumer != nil else { return }  // a late frame after stop()
        self.skeleton = skeleton
        self.analysis = analysis
        framesPerSecond = fps
        if recorder != nil {
            recorder?.append(raw)
            if let recorder {
                recordingProgress = RecordingProgress(
                    frameCount: recorder.frames.count,
                    duration: recorder.duration,
                    isFull: recorder.isFull
                )
            }
        }
    }

    private func announce(_ rep: Rep) {
        guard consumer != nil else { return }
        // VoiceOver users hear the count without looking at the screen.
        AccessibilityNotification.Announcement("Rep \(rep.number)").post()
    }

    private func fail(_ message: String) {
        consumer = nil
        status = .failed(message)
    }
}
