#if os(iOS)
import Analysis
import AVFoundation

public enum CameraPosition: Sendable, Equatable {
    case front
    case back

    var avPosition: AVCaptureDevice.Position {
        switch self {
        case .front: .front
        case .back: .back
        }
    }
}

public enum CaptureError: Error, Equatable {
    case notAuthorized
    case configurationFailed(String)
}

/// The live camera as a `PoseSource`.
///
/// Frames are captured at about 720p on a dedicated serial queue with late
/// frames discarded, run through Vision on that same queue, and delivered as
/// `PoseFrame` values through an `AsyncStream` that keeps only the newest few.
/// Session configuration, start, and stop run on a separate serial session
/// queue, never on the main thread.
///
/// @unchecked Sendable: the AVFoundation objects held here are configured,
/// started, and stopped only on `sessionQueue` (`isConfigured` and
/// `isRequestedRunning` are confined to it too); per-frame state lives in
/// `PoseFrameProcessor`'s mutexes and the state broadcaster is Sendable.
public final class LivePoseSource: PoseSource, @unchecked Sendable {
    /// Joints below this Vision confidence are dropped.
    public static let defaultMinimumJointConfidence = 0.3
    /// Frames buffered when the consumer falls behind. Small on purpose: a
    /// stale pose is worse than a skipped one.
    static let frameBufferSize = 2

    public let position: CameraPosition
    /// For `AVCaptureVideoPreviewLayer` only. Do not reconfigure it elsewhere.
    public let captureSession = AVCaptureSession()
    /// The camera in use; needed by `AVCaptureDevice.RotationCoordinator`.
    public let captureDevice: AVCaptureDevice

    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "dev.formcoach.capture.session")
    private let videoQueue = DispatchQueue(label: "dev.formcoach.capture.video", qos: .userInitiated)
    private let processor: PoseFrameProcessor
    private let broadcaster = CaptureStateBroadcaster()
    private var observers: [any NSObjectProtocol] = []

    // sessionQueue only
    private var isConfigured = false
    private var isRequestedRunning = false

    /// Returns nil when the device has no camera at `position` (for example, the simulator).
    public init?(
        position: CameraPosition = .front,
        minimumJointConfidence: Double = LivePoseSource.defaultMinimumJointConfidence
    ) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position.avPosition) else {
            return nil
        }
        self.position = position
        self.captureDevice = device
        self.processor = PoseFrameProcessor(
            minimumConfidence: minimumJointConfidence,
            isMirroredDisplay: position == .front
        )
        observeSessionNotifications()
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        processor.takeCurrent()?.finish()
        broadcaster.finishAll()
    }

    // MARK: PoseSource

    public func start() async throws -> AsyncStream<PoseFrame> {
        guard CameraAuthorization.status == .authorized else { throw CaptureError.notAuthorized }

        let (stream, continuation) = AsyncStream.makeStream(
            of: PoseFrame.self,
            bufferingPolicy: .bufferingNewest(Self.frameBufferSize)
        )
        let generation = processor.install(continuation)
        continuation.onTermination = { [weak self] _ in
            self?.streamTerminated(generation: generation)
        }

        do {
            try await onSessionQueue { [self] in
                try configureIfNeeded()
                isRequestedRunning = true
                if !captureSession.isRunning {
                    captureSession.startRunning()
                }
                broadcaster.send(captureSession.isRunning ? .running : .failed("The camera did not start."))
            }
        } catch {
            if processor.clear(generation: generation) {
                continuation.finish()
            }
            broadcaster.send(.failed(String(describing: error)))
            throw error
        }
        return stream
    }

    public func stop() async {
        processor.takeCurrent()?.finish()
        await onSessionQueue { [self] in stopSession() }
    }

    // MARK: State and rotation

    /// The current capture state.
    public var state: CaptureState {
        broadcaster.current
    }

    /// A stream of capture states, starting with the current one. Each call
    /// returns an independent stream; cancel the iterating task to unsubscribe.
    public func stateUpdates() -> AsyncStream<CaptureState> {
        broadcaster.updates()
    }

    /// Sets the clockwise rotation (degrees) applied to the preview, so Vision
    /// analyzes the image in the same orientation the user sees. That keeps the
    /// overlay mapping a plain aspect-fill transform. `CameraPreviewView` calls
    /// this from its rotation coordinator.
    public func setVideoRotationAngle(_ degrees: Double) {
        processor.setRotationAngle(degrees)
    }

    // MARK: Session (sessionQueue only)

    private func configureIfNeeded() throws {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        guard !isConfigured else { return }

        captureSession.beginConfiguration()
        defer { captureSession.commitConfiguration() }

        if captureSession.canSetSessionPreset(.hd1280x720) {
            captureSession.sessionPreset = .hd1280x720
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: captureDevice)
        } catch {
            throw CaptureError.configurationFailed("Camera input: \(error.localizedDescription)")
        }
        guard captureSession.canAddInput(input) else {
            throw CaptureError.configurationFailed("The camera input could not be added.")
        }
        captureSession.addInput(input)

        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ]
        videoOutput.setSampleBufferDelegate(processor, queue: videoQueue)
        guard captureSession.canAddOutput(videoOutput) else {
            captureSession.removeInput(input)
            throw CaptureError.configurationFailed("The video output could not be added.")
        }
        captureSession.addOutput(videoOutput)

        // Keep buffers un-rotated and un-mirrored: rotating every buffer costs
        // time, so Vision is told the orientation instead, and un-mirrored
        // input keeps Vision's left/right labels anatomically correct.
        if let connection = videoOutput.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }

        isConfigured = true
    }

    private func stopSession() {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        isRequestedRunning = false
        if captureSession.isRunning {
            captureSession.stopRunning()
        }
        broadcaster.send(.idle)
    }

    private func streamTerminated(generation: Int) {
        // Ignore streams that were already replaced or explicitly stopped.
        guard processor.clear(generation: generation) else { return }
        sessionQueue.async { [self] in stopSession() }
    }

    private func onSessionQueue(_ work: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            sessionQueue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    private func onSessionQueue(_ work: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async {
                work()
                continuation.resume()
            }
        }
    }

    // MARK: Interruptions

    /// Minimal handling: publish the state, and restart after a media-services
    /// reset if the session should be running. Pausing a set on interruption
    /// is handled by the analyzer later.
    private func observeSessionNotifications() {
        let center = NotificationCenter.default
        let broadcaster = broadcaster

        observers.append(center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: captureSession,
            queue: nil
        ) { notification in
            let reason = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            broadcaster.send(.interrupted(InterruptionReason(avReason: reason)))
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: captureSession,
            queue: nil
        ) { _ in
            broadcaster.send(.running)
        })

        observers.append(center.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: captureSession,
            queue: nil
        ) { [weak self] notification in
            let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
            broadcaster.send(.failed(error?.localizedDescription ?? "Camera error"))
            guard error?.code == .mediaServicesWereReset else { return }
            self?.sessionQueue.async { [weak self] in self?.restartIfRequested() }
        })
    }

    private func restartIfRequested() {
        dispatchPrecondition(condition: .onQueue(sessionQueue))
        guard isRequestedRunning, !captureSession.isRunning else { return }
        captureSession.startRunning()
        broadcaster.send(captureSession.isRunning ? .running : .failed("The camera did not restart."))
    }
}
#endif
