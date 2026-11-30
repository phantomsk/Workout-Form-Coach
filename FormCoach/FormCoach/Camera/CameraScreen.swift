import Analysis
import Capture
import SwiftUI

/// The live screen: camera preview (or a plain background in replay) with the
/// skeleton overlay, a privacy label, and a debug FPS readout.
struct CameraScreen: View {
    let camera: AppDependencies.Camera
    let model: PoseOverlayModel

    @State private var captureState: CaptureState?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            backgroundView
            SkeletonOverlay(skeleton: model.skeleton, contentMode: overlayContentMode)
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { statusMessage }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .onChange(of: scenePhase) { _, phase in
            // The camera cannot run in the background; stop and restart cleanly.
            switch phase {
            case .active: model.start()
            case .background: model.stop()
            default: break
            }
        }
        .task(id: liveSourceID) {
            guard case let .live(source) = camera else { return }
            for await state in source.stateUpdates() {
                captureState = state
            }
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var backgroundView: some View {
        switch camera {
        case let .live(source):
            CameraPreview(source: source)
        case .replay:
            Color(.secondarySystemBackground)
                .accessibilityHidden(true)
        }
    }

    /// Live video fills the screen like the preview layer; replay fits so the whole skeleton shows.
    private var overlayContentMode: ViewportMapping.ContentMode {
        switch camera {
        case .live: .aspectFill
        case .replay: .aspectFit
        }
    }

    private var isReplay: Bool {
        if case .replay = camera { true } else { false }
    }

    private var liveSourceID: ObjectIdentifier? {
        if case let .live(source) = camera { ObjectIdentifier(source) } else { nil }
    }

    private var topBar: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Processed on your device", systemImage: "lock.shield")
                if isReplay {
                    Label("Recorded replay, no camera", systemImage: "play.rectangle")
                }
            }
            .font(.footnote.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .combine)

            Spacer()

            Text("\(Int(model.framesPerSecond.rounded())) fps")
                .font(.caption.monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .accessibilityLabel("Debug frame rate")
                .accessibilityValue("\(Int(model.framesPerSecond.rounded())) frames per second")
        }
        .padding()
    }

    @ViewBuilder
    private var statusMessage: some View {
        if let message = statusText {
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding()
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var statusText: LocalizedStringKey? {
        if case let .failed(message) = model.status {
            return "The camera could not start. \(message)"
        }
        switch captureState {
        case .interrupted?:
            return "Camera paused. It will resume when FormCoach is back in front."
        case let .failed(message)?:
            return "Camera error: \(message)"
        default:
            break
        }
        guard model.status == .running else { return nil }
        guard let skeleton = model.skeleton, !skeleton.points.isEmpty else {
            return "Step back until your whole body is in view."
        }
        return nil
    }
}
