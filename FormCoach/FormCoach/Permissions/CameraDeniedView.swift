import SwiftUI
import UIKit

/// Shown when camera access is denied or restricted, with a link to Settings.
struct CameraDeniedView: View {
    let isRestricted: Bool

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "video.slash")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text("Camera access is off")
                .font(.title.bold())
                .multilineTextAlignment(.center)

            Text(message)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Text("Open Settings")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityHint("Opens FormCoach in the Settings app, where you can allow camera access.")
        }
        .padding(24)
        .frame(maxWidth: 560)
    }

    private var message: LocalizedStringKey {
        if isRestricted {
            "Camera use is restricted on this iPhone, for example by Screen Time or device management. FormCoach needs the camera to see your form. Video stays on this iPhone."
        } else {
            "FormCoach needs the camera to see your form. You can turn on camera access in Settings. Video stays on this iPhone and is never uploaded."
        }
    }
}

#Preview("Denied") {
    CameraDeniedView(isRestricted: false)
}

#Preview("Restricted") {
    CameraDeniedView(isRestricted: true)
}
