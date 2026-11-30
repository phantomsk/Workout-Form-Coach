import Analysis
import SwiftUI

#if DEBUG
/// Collects the hand count and labels for a recorded set, then saves it.
///
/// The app's own rep count is deliberately not shown here, so it cannot
/// influence the hand count that it will be tested against.
struct SaveRecordingSheet: View {
    let recorder: PoseRecorder
    let onFinish: () -> Void

    @AppStorage("recording.participantCode") private var participantCode = "P001"
    @State private var handCount = 0
    @State private var cameraView: CameraView = .side
    @State private var notes = ""
    @State private var savedURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Length", value: Duration.seconds(recorder.duration).formatted(.time(pattern: .minuteSecond)))
                    LabeledContent("Frames", value: "\(recorder.frames.count)")
                }

                Section {
                    Stepper(value: $handCount, in: 0...100) {
                        LabeledContent("Reps you counted", value: "\(handCount)")
                    }
                    Picker("Camera view", selection: $cameraView) {
                        Text("Side").tag(CameraView.side)
                        Text("Front").tag(CameraView.front)
                        Text("Other").tag(CameraView.unknown)
                    }
                    TextField("Participant code", text: $participantCode)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("Notes (for example: 2 shallow reps)", text: $notes, axis: .vertical)
                } header: {
                    Text("Labels")
                } footer: {
                    Text("Count the reps yourself. Use an anonymous code, never a name. Only keypoints are saved, never video.")
                }

                if let savedURL {
                    Section("Saved") {
                        Text(savedURL.lastPathComponent)
                            .font(.footnote.monospaced())
                        ShareLink(item: savedURL) {
                            Label("Share recording", systemImage: "square.and.arrow.up")
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Save recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if savedURL == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Discard", role: .destructive, action: onFinish)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: onFinish)
                    }
                }
            }
        }
        .interactiveDismissDisabled(savedURL == nil)
    }

    private func save() {
        let metadata = PoseRecording.Metadata(
            exercise: .squat,
            cameraView: cameraView,
            participantCode: participantCode.trimmingCharacters(in: .whitespacesAndNewlines),
            createdAt: .now,
            notes: notes.isEmpty ? nil : notes,
            expectedRepCount: handCount
        )
        do {
            savedURL = try RecordingStore.save(recorder.recording(metadata: metadata))
            errorMessage = nil
        } catch {
            errorMessage = "Could not save: \(error.localizedDescription)"
        }
    }
}
#endif
