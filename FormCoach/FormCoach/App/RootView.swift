import Analysis
import Capture
import SwiftUI

/// Routes between the permission screens and the camera screen.
/// Replay mode (no camera) needs no permission and goes straight to the camera screen.
struct RootView: View {
    let dependencies: AppDependencies

    @State private var model: SessionModel
    @State private var authorization = CameraAuthorization.status
    @Environment(\.scenePhase) private var scenePhase

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        _model = State(initialValue: SessionModel(analyzer: FormAnalyzer(source: dependencies.poseSource)))
    }

    var body: some View {
        Group {
            switch dependencies.camera {
            case .replay:
                CameraScreen(camera: dependencies.camera, model: model)
            case .live:
                switch authorization {
                case .authorized:
                    CameraScreen(camera: dependencies.camera, model: model)
                case .notDetermined:
                    PermissionExplainerView {
                        authorization = await CameraAuthorization.requestAccess()
                    }
                case .denied:
                    CameraDeniedView(isRestricted: false)
                case .restricted:
                    CameraDeniedView(isRestricted: true)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // The user may have changed the permission in Settings.
            if phase == .active {
                authorization = CameraAuthorization.status
            }
        }
    }
}
