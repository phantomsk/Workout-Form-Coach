# FormCoach

[![CI](https://github.com/phantomsk/Workout-Form-Coach/actions/workflows/ci.yml/badge.svg)](https://github.com/phantomsk/Workout-Form-Coach/actions/workflows/ci.yml)

An iOS app that watches you squat through the camera, tracks your joints on the device, counts your reps, and (soon) flags form faults.

**Status:** camera, Vision body pose, smoothed skeleton overlay, and live rep counting work. Rep counting has only been tested on synthetic data so far; accuracy on real recorded sets is next. Form-fault checks are not built yet. See the [implementation plan](PLAN.md).

## Privacy

All processing happens on the iPhone. Camera frames go to Apple's Vision framework on the device and are discarded right away. Video is never stored, and nothing is uploaded. The app has no analytics and no network code. Debug builds can save joint keypoints (never video) to the device for testing, and only the user can share those files.

## How rep counting works

1. Vision detects body joints in each camera frame.
2. A One Euro filter smooths each joint, removing jitter without adding much lag.
3. For each frame, the app measures the knee, hip, and trunk angles, and the height of the hip above the ankle in shin lengths. Measuring in shin lengths cancels out body size and distance from the camera.
4. A state machine (standing → descending → ascending → standing) follows the hip height relative to your standing height, with hysteresis so jitter cannot start or end a rep. A rep counts if the hip drops at least 10% (about a 45 degree knee bend) and the rep lasts at least 0.6 seconds.

All thresholds live in `SquatThresholds`.

## Repository layout

```
FormCoach/                  Xcode app project (SwiftUI)
  FormCoach.xcodeproj
  FormCoach/                App sources (folder-synchronized group)
  Config/                   Signing settings (Signing.xcconfig, Local.xcconfig.example)
Packages/FormCoachKit/      Local Swift package with all non-UI code
  Sources/Analysis/         Pure Swift (Foundation only): pose types, keypoint JSON
                            format, smoothing, squat features, rep segmentation,
                            FormAnalyzer, recorder
  Sources/Capture/          AVFoundation + Vision: live camera pose source,
                            camera permission, preview view (iOS only)
  Sources/DemoContent/      Synthetic recording used by replay mode and tests
  Tests/AnalysisTests/      Swift Testing unit tests
    Fixtures/recorded/      Real recorded sets with hand counts (golden tests)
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

Or open `FormCoach/FormCoach.xcodeproj` in Xcode and run. The simulator has no camera, so the app plays a synthetic recording on a loop and counts its reps instead. To force the replay on a device, enable the `-FCReplay` launch argument in the scheme.

## Run on your iPhone

A free Apple ID is enough; no paid developer account is needed.

1. In Xcode, open **Settings > Accounts** and add your Apple ID. This creates a "Personal Team".
2. Copy `FormCoach/Config/Local.xcconfig.example` to `FormCoach/Config/Local.xcconfig` and set:
   - `DEVELOPMENT_TEAM` to your team ID (select the FormCoach target, open **Signing & Capabilities**, pick your team, and copy the ID Xcode shows; then set it back so the project file stays unchanged).
   - `BUNDLE_ID_SUFFIX` to something unique, such as `.yourname`.

   Git ignores `Local.xcconfig`, so your team ID stays out of the repository.
3. Connect the iPhone, select it as the run destination, and run. The first time, iOS asks you to trust the developer: **Settings > General > VPN & Device Management**, then trust your Apple ID. Developer Mode must also be on (**Settings > Privacy & Security > Developer Mode**).

Apps signed with a free team expire after 7 days; run again from Xcode to renew.

## Record sets for testing

Debug builds show a **Record** button on the camera screen.

1. Prop the phone so your whole body is in view, tap **Record**, and do a set.
2. Count your reps yourself, then tap stop.
3. Enter your hand count, the camera view, and an anonymous participant code (such as `P001`), then **Save**.
4. Share the file with **Share recording** (for example by AirDrop), or find it later in the Files app under **On My iPhone > FormCoach > Recordings**.
5. Copy the JSON into `Packages/FormCoachKit/Tests/AnalysisTests/Fixtures/recorded/` and run `swift test`. The `Recorded sets` test checks every file is counted within one rep of your hand count and prints the exact-match rate.

Recordings hold joint keypoints only, never video.
