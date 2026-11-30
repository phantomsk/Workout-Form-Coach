import SwiftUI

/// Shown before the system camera prompt, so the request has context.
struct PermissionExplainerView: View {
    /// Triggers the system prompt and updates the route when it resolves.
    let requestAccess: () async -> Void

    @State private var isRequesting = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "figure.strengthtraining.functional")
                .font(.system(size: 72))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            VStack(spacing: 12) {
                Text("Check your squat form")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)

                Text("FormCoach uses the camera to follow your joints while you lift, so it can count reps and spot form issues.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            Label {
                Text("Video is processed on this iPhone. It is never stored or uploaded.")
            } icon: {
                Image(systemName: "lock.shield")
            }
            .font(.callout)
            .padding()
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12))

            Spacer()

            Button {
                isRequesting = true
                Task {
                    await requestAccess()
                    isRequesting = false
                }
            } label: {
                Text("Continue")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isRequesting)
            .accessibilityHint("Asks for permission to use the camera.")
        }
        .padding(24)
        .frame(maxWidth: 560)
    }
}

#Preview {
    PermissionExplainerView {}
}
