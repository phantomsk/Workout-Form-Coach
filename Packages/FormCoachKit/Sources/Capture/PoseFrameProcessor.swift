#if os(iOS)
import Analysis
import AVFoundation
import ImageIO
import Synchronization
import Vision

/// The sample-buffer delegate. Runs Vision synchronously on the video queue and
/// converts the result to a `PoseFrame` before anything leaves that queue, so
/// the `CMSampleBuffer` never crosses an isolation boundary.
///
/// @unchecked Sendable: `request` is only touched from delegate callbacks on the
/// single serial video queue; all other mutable state is behind a `Mutex`.
final class PoseFrameProcessor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private struct Sink {
        var generation = 0
        var continuation: AsyncStream<PoseFrame>.Continuation?
    }

    private let request = VNDetectHumanBodyPoseRequest()
    private let minimumConfidence: Float
    private let isMirroredDisplay: Bool
    private let sink = Mutex(Sink())
    /// Clockwise rotation, in degrees, that makes the sensor's buffers upright as
    /// shown in the preview. Written from the main actor, read per frame.
    private let rotationAngle = Mutex<Double>(90)

    init(minimumConfidence: Double, isMirroredDisplay: Bool) {
        self.minimumConfidence = Float(minimumConfidence)
        self.isMirroredDisplay = isMirroredDisplay
    }

    // MARK: Stream management

    /// Installs a new continuation, finishing the previous one. Returns the new
    /// stream's generation, used to ignore termination of superseded streams.
    func install(_ continuation: AsyncStream<PoseFrame>.Continuation) -> Int {
        let (generation, previous) = sink.withLock { sink in
            let previous = sink.continuation
            sink.generation += 1
            sink.continuation = continuation
            return (sink.generation, previous)
        }
        previous?.finish()
        return generation
    }

    /// Clears the continuation if it still belongs to `generation`.
    /// Returns true if it did (that stream was the current one).
    func clear(generation: Int) -> Bool {
        sink.withLock { sink in
            guard sink.generation == generation, sink.continuation != nil else { return false }
            sink.continuation = nil
            return true
        }
    }

    /// Removes and returns the current continuation, if any.
    func takeCurrent() -> AsyncStream<PoseFrame>.Continuation? {
        sink.withLock { sink in
            defer { sink.continuation = nil }
            return sink.continuation
        }
    }

    func setRotationAngle(_ degrees: Double) {
        rotationAngle.withLock { $0 = degrees }
    }

    // MARK: AVCaptureVideoDataOutputSampleBufferDelegate

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Skip the Vision work entirely when nobody is listening.
        guard sink.withLock({ $0.continuation != nil }) else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let orientation = CGImagePropertyOrientation(clockwiseRotation: rotationAngle.withLock { $0 })
        let bufferWidth = CVPixelBufferGetWidth(pixelBuffer)
        let bufferHeight = CVPixelBufferGetHeight(pixelBuffer)
        let isQuarterTurn = orientation == .left || orientation == .right
        let imageWidth = isQuarterTurn ? bufferHeight : bufferWidth
        let imageHeight = isQuarterTurn ? bufferWidth : bufferHeight

        let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: orientation, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return
        }

        let frame = PoseFrame(
            timestamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds,
            joints: joints(from: request.results ?? []),
            imageWidth: imageWidth,
            imageHeight: imageHeight,
            isMirrored: isMirroredDisplay
        )
        sink.withLock { $0.continuation }?.yield(frame)
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didDrop sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Late frames are discarded by design (`alwaysDiscardsLateVideoFrames`).
        // Hook for a dropped-frame counter later.
    }

    // MARK: Conversion

    /// Picks the most confident person (multi-person scenes are a non-goal) and
    /// keeps joints at or above the confidence threshold.
    private func joints(from observations: [VNHumanBodyPoseObservation]) -> [Analysis.Joint] {
        let candidates = observations.compactMap { try? $0.recognizedPoints(.all) }
        guard let points = candidates.max(by: { totalConfidence($0) < totalConfidence($1) }) else {
            return []
        }
        return JointName.allCases.compactMap { name in
            guard let point = points[name.visionJointName], point.confidence >= minimumConfidence else {
                return nil
            }
            // Vision locations are normalized with a bottom-left origin, which
            // is exactly the `Joint` convention.
            return Analysis.Joint(
                name: name,
                x: Double(point.location.x),
                y: Double(point.location.y),
                confidence: Double(point.confidence)
            )
        }
    }

    private func totalConfidence(_ points: [VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]) -> Float {
        points.values.reduce(0) { $0 + $1.confidence }
    }
}

extension JointName {
    var visionJointName: VNHumanBodyPoseObservation.JointName {
        switch self {
        case .nose: .nose
        case .neck: .neck
        case .leftShoulder: .leftShoulder
        case .rightShoulder: .rightShoulder
        case .leftElbow: .leftElbow
        case .rightElbow: .rightElbow
        case .leftWrist: .leftWrist
        case .rightWrist: .rightWrist
        case .leftHip: .leftHip
        case .rightHip: .rightHip
        case .leftKnee: .leftKnee
        case .rightKnee: .rightKnee
        case .leftAnkle: .leftAnkle
        case .rightAnkle: .rightAnkle
        case .root: .root
        }
    }
}

extension CGImagePropertyOrientation {
    /// Orientation that tells Vision how to rotate an un-mirrored sensor buffer
    /// clockwise by `degrees` (snapped to a quarter turn) to make it upright.
    /// Matches `AVCaptureConnection.videoRotationAngle` semantics.
    /// Unverified on device: confirm on a real iPhone in each orientation.
    init(clockwiseRotation degrees: Double) {
        let quarterTurns = Int((degrees / 90).rounded()) % 4
        switch (quarterTurns + 4) % 4 {
        case 1: self = .right
        case 2: self = .down
        case 3: self = .left
        default: self = .up
        }
    }
}
#endif
