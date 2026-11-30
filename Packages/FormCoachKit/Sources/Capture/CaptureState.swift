#if os(iOS)
import AVFoundation
import Synchronization

/// The capture session's state, for the UI. Full interruption UX comes later;
/// for now the app can show a simple banner.
public enum CaptureState: Sendable, Equatable {
    case idle
    case running
    case interrupted(InterruptionReason)
    case failed(String)
}

public enum InterruptionReason: Sendable, Equatable {
    /// The app went to the background, or another app is in the foreground.
    case notAvailableInBackground
    case inUseByAnotherClient
    case notAvailableWithMultipleForegroundApps
    case systemPressure
    case unknown

    init(avReason rawValue: Int?) {
        guard let rawValue, let reason = AVCaptureSession.InterruptionReason(rawValue: rawValue) else {
            self = .unknown
            return
        }
        switch reason {
        case .videoDeviceNotAvailableInBackground: self = .notAvailableInBackground
        case .audioDeviceInUseByAnotherClient, .videoDeviceInUseByAnotherClient: self = .inUseByAnotherClient
        case .videoDeviceNotAvailableWithMultipleForegroundApps: self = .notAvailableWithMultipleForegroundApps
        case .videoDeviceNotAvailableDueToSystemPressure: self = .systemPressure
        default: self = .unknown
        }
    }
}

/// Fans the current capture state out to any number of `AsyncStream` subscribers.
final class CaptureStateBroadcaster: Sendable {
    private struct Storage {
        var current: CaptureState = .idle
        var subscribers: [UUID: AsyncStream<CaptureState>.Continuation] = [:]
    }

    private let storage = Mutex(Storage())

    var current: CaptureState {
        storage.withLock { $0.current }
    }

    func send(_ state: CaptureState) {
        // Yielding inside the lock keeps every subscriber's order consistent.
        // `yield` never blocks and never calls back into `onTermination`.
        storage.withLock { storage in
            guard storage.current != state else { return }
            storage.current = state
            for subscriber in storage.subscribers.values {
                subscriber.yield(state)
            }
        }
    }

    /// A stream that starts with the current state and then delivers changes.
    func updates() -> AsyncStream<CaptureState> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: CaptureState.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let id = UUID()
        storage.withLock { storage in
            storage.subscribers[id] = continuation
            continuation.yield(storage.current)
        }
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { _ = $0.subscribers.removeValue(forKey: id) }
        }
        return stream
    }

    func finishAll() {
        let subscribers = storage.withLock { storage in
            defer { storage.subscribers.removeAll() }
            return Array(storage.subscribers.values)
        }
        subscribers.forEach { $0.finish() }
    }
}
#endif
