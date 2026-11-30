import Foundation

/// The result of analyzing one frame.
public struct AnalyzedFrame: Sendable, Equatable {
    /// The frame as the pose source delivered it. Recordings store this, so
    /// smoothing can be re-tuned later on the same data.
    public var raw: PoseFrame
    /// The frame after smoothing. Draw and measure this one.
    public var smoothed: PoseFrame
    public var features: SquatFeatures
    public var phase: RepPhase
    /// Hip height as a ratio of standing height, if measured.
    public var hipRatio: Double?
    /// Reps counted so far, including any completed on this frame.
    public var repCount: Int
}

/// What the analyzer reports.
public enum AnalyzerEvent: Sendable, Equatable {
    /// Sent for every frame.
    case frame(AnalyzedFrame)
    /// Sent once per counted rep, right after the `frame` event that completed it.
    case repCompleted(Rep)
}

/// Settings for the whole analysis pipeline.
public struct AnalysisConfiguration: Sendable, Codable, Equatable {
    public var smoothing: PoseSmoother.Configuration
    public var squat: SquatThresholds

    public static let `default` = AnalysisConfiguration(smoothing: .default, squat: .default)

    public init(smoothing: PoseSmoother.Configuration, squat: SquatThresholds) {
        self.smoothing = smoothing
        self.squat = squat
    }
}

/// Smoothing → features → rep segmentation, as one synchronous, deterministic
/// step per frame.
///
/// Plain value type with no concurrency, so tests (and offline evaluation
/// tools) can run it over a recording directly. `FormAnalyzer` wraps it for
/// live use.
public struct FramePipeline: Sendable {
    public let configuration: AnalysisConfiguration
    private var smoother: PoseSmoother
    private var extractor = SquatFeatureExtractor()
    private var segmenter: RepSegmenter

    public init(configuration: AnalysisConfiguration = .default) {
        self.configuration = configuration
        smoother = PoseSmoother(configuration: configuration.smoothing)
        segmenter = RepSegmenter(thresholds: configuration.squat)
    }

    public var repCount: Int { segmenter.repCount }

    public mutating func process(_ frame: PoseFrame) -> [AnalyzerEvent] {
        let smoothed = smoother.smooth(frame)
        let features = extractor.extract(from: smoothed)
        let output = segmenter.process(features)
        let analyzed = AnalyzedFrame(
            raw: frame,
            smoothed: smoothed,
            features: features,
            phase: output.phase,
            hipRatio: output.hipRatio,
            repCount: segmenter.repCount
        )
        if let rep = output.completedRep {
            return [.frame(analyzed), .repCompleted(rep)]
        }
        return [.frame(analyzed)]
    }

    public mutating func reset() {
        smoother.reset()
        extractor.reset()
        segmenter.reset()
    }

    /// Runs a whole recording through a fresh pipeline and returns the counted reps.
    public static func reps(in recording: PoseRecording, configuration: AnalysisConfiguration = .default) -> [Rep] {
        var pipeline = FramePipeline(configuration: configuration)
        return recording.frames.flatMap { pipeline.process($0) }.compactMap { event in
            if case let .repCompleted(rep) = event { rep } else { nil }
        }
    }
}
