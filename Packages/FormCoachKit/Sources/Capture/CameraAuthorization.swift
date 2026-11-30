#if os(iOS)
import AVFoundation

/// Camera permission status and request, without exposing AVFoundation types.
public enum CameraAuthorization {
    public enum Status: Sendable, Equatable {
        case notDetermined
        case authorized
        case denied
        /// Blocked by Screen Time or device management; the user may not be able to change it.
        case restricted
    }

    public static var status: Status {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined: .notDetermined
        case .authorized: .authorized
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }

    /// Shows the system prompt if the status is not determined, then returns the
    /// resulting status. Returns the current status immediately otherwise.
    public static func requestAccess() async -> Status {
        guard status == .notDetermined else { return status }
        _ = await AVCaptureDevice.requestAccess(for: .video)
        return status
    }
}
#endif
