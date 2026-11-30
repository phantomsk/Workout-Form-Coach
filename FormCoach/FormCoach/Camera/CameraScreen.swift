import Analysis
import Capture
import SwiftUI

/// The live screen: camera preview (or a plain background in replay) with the
/// skeleton overlay, a rep counter, a privacy label, and debug readouts.
struct CameraScreen: View {
    let camera: AppDependencies.Camera
    let model: SessionModel

    @State private var captureState: CaptureState?
    #if DEBUG
    @State private var pendingRecording: PendingRecording?
    #endif
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            backgroundView
            SkeletonOverlay(skeleton: model.skeleton, contentMode: overlayContentMode)
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { bottomBar }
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
        #if DEBUG
        .sheet(item: $pendingRecording) { pending in
            SaveRecordingSheet(recorder: pending.recorder) { pendingRecording = nil }
        }
        #endif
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

            VStack(alignment: .trailing, spacing: 6) {
                Text("\(Int(model.framesPerSecond.rounded())) fps")
                    .accessibilityLabel("Debug frame rate")
                    .accessibilityValue("\(Int(model.framesPerSecond.rounded())) frames per second")
                #if DEBUG
                AnalysisDebugReadout(analysis: model.analysis)
                #endif
            }
            .font(.caption.monospacedDigit())
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
        .padding()
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            statusMessage
            HStack(alignment: .bottom) {
                RepCounter(count: model.analysis.repCount)
                Spacer()
                #if DEBUG
                RecordButton(progress: model.recordingProgress, isEnabled: model.status == .running) {
                    if model.recordingProgress == nil {
                        model.startRecording()
                    } else if let recorder = model.stopRecording() {
                        pendingRecording = PendingRecording(recorder: recorder)
                    }
                }
                #endif
            }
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

/// The set's rep count, large enough to read from a few meters away.
private struct RepCounter: View {
    let count: Int
    @ScaledMetric(relativeTo: .largeTitle) private var size = 64

    var body: some View {
        VStack(spacing: 0) {
            Text("\(count)")
                .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: Double(count)))
                .animation(.snappy, value: count)
            Text("Reps")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reps")
        .accessibilityValue("\(count)")
    }
}

#if DEBUG
/// A finished recording waiting for its labels.
private struct PendingRecording: Identifiable {
    let id = UUID()
    let recorder: PoseRecorder
}

/// Starts and stops the debug keypoint recorder.
private struct RecordButton: View {
    let progress: SessionModel.RecordingProgress?
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: progress == nil ? "record.circle" : "stop.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.red)
                if let progress {
                    Text(Duration.seconds(progress.duration).formatted(.time(pattern: .minuteSecond)))
                        .font(.callout.monospacedDigit())
                    if progress.isFull {
                        Text("Full").font(.caption.weight(.semibold))
                    }
                } else {
                    Text("Record").font(.callout.weight(.medium))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(progress == nil ? "Start recording keypoints" : "Stop recording keypoints")
    }
}

/// Phase, knee angle, and hip ratio, for tuning thresholds on a device.
private struct AnalysisDebugReadout: View {
    let analysis: AnalysisDisplay

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(analysis.phase.rawValue)
            Text("knee " + (analysis.kneeAngle.map { "\(Int($0.rounded()))°" } ?? "–"))
            Text("hip " + (analysis.hipRatio.map { String(format: "%.2f", $0) } ?? "–"))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Debug analysis")
    }
}
#endif
