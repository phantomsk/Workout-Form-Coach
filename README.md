# FormCoach

<!-- CI badge: replace OWNER/REPO once the repo is on GitHub -->
<!-- [![CI](https://github.com/OWNER/REPO/actions/workflows/ci.yml/badge.svg)](https://github.com/OWNER/REPO/actions/workflows/ci.yml) -->

An iOS app that watches you squat through the camera, tracks your joints on the device, and (soon) counts reps and flags form faults.

**Status:** week 1 of the [implementation plan](PLAN.md): camera, Vision body pose, and a live skeleton overlay. Rep counting and form feedback are not built yet.

## Privacy

All processing happens on the iPhone. Camera frames go to Apple's Vision framework on the device and are discarded right away. Video is never stored, and nothing is uploaded. The app has no analytics and no network code.

## Repository layout

```
FormCoach/                  Xcode app project (SwiftUI)
  FormCoach.xcodeproj
  FormCoach/                App sources (folder-synchronized group)
Packages/FormCoachKit/      Local Swift package with all non-UI code
  Sources/Analysis/         Pure Swift (Foundation only): pose types, keypoint JSON
                            format, PoseSource protocol, replay source, geometry
  Sources/Capture/          AVFoundation + Vision: live camera pose source,
                            camera permission, preview view (iOS only)
  Tests/AnalysisTests/      Swift Testing unit tests and keypoint fixtures
PLAN.md                     Implementation plan
```

There are no third-party dependencies.

## Build and test

Requires Xcode 16.4 or later (Swift 6, iOS 18 SDK).

Run the package tests on macOS (no simulator needed):

```sh
swift test --package-path Packages/FormCoachKit
```

Build the app for the simulator:

```sh
xcodebuild build \
  -project FormCoach/FormCoach.xcodeproj \
  -scheme FormCoach \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```

Or open `FormCoach/FormCoach.xcodeproj` in Xcode and run. The simulator has no camera, so the app plays a recorded keypoint fixture on a loop and draws its skeleton instead. To force the replay on a device, enable the `-FCReplay` launch argument in the scheme. Running on a device needs your own signing team.
