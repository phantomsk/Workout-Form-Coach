# Workout Form Coach: iOS Implementation Plan

Nov 29, 2026 · Revised Nov 30, 2026 (see [Revision log](#revision-log))

## Overview

FormCoach (working name) is an on-device iOS app that watches a lifter through the camera, counts reps, and flags form faults in real time, starting with squats and extending to deadlifts and push-ups. This plan gets a TestFlight build in 8 weeks, backed by a measured model and a README that doubles as interview material.

- **Target user:** a gym-goer training alone with no coach nearby.
- **Core loop:** pick an exercise, prop the phone, lift, get live visual and audio cues, review a set summary, save the workout to Apple Health.
- **Hard constraint:** all video and pose data stay on the device. Nothing is uploaded.

**What success looks like for the application**

- A public repo with a clean architecture and a 90-second demo video.
- A TestFlight link with at least 10 real testers and a few pieces of written feedback.
- A written evaluation covering rep-count accuracy, fault-classifier precision and recall, and on-device latency.
- Three or four system integrations done well, rather than ten done shallowly.

The guidance below reflects Apple's public developer principles (Human Interface Guidelines, privacy, accessibility, WWDC sessions). It is not insider knowledge of Apple's hiring criteria, so treat it as a strong-craft checklist rather than a guarantee.

## Apple signal guidelines

The project reads as Apple-quality when it feels native, respects privacy by design, uses system frameworks well, and shows measured evidence. Treat the table as a checklist you review at the end of every week, not just at the end.

| Principle | What to do | Proof to show |
| --- | --- | --- |
| Fully native stack | Swift 6 language mode, SwiftUI, Swift concurrency (async/await, actors), SwiftData, AVFoundation, Vision, Core ML, Create ML. Zero third-party packages in the app. | `Package.swift` and project file with no external dependencies, noted in the README |
| Privacy by design | Run all inference on-device. Normal use stores only rep metadata and scores; keypoints are kept only in an opt-in data-collection mode, and raw video is never stored. Write a clear camera permission string and a privacy manifest. No analytics SDKs. | A "Processed on your device" line in the UI and a README privacy section |
| Deep system integration | Save workouts to HealthKit, expose "Start squat set" through App Intents and Shortcuts, show a streak widget. Live Activity for the rest timer is stretch. | Short GIFs of each integration in the README |
| Accessibility | VoiceOver labels on every control, Dynamic Type, Reduce Motion support, sufficient contrast, and audio plus haptic cues so feedback never depends on looking at the screen. | An accessibility audit checklist and Xcode Accessibility Inspector results |
| HIG-level polish | System components and SF Symbols, native navigation, dark mode, landscape handling, a pre-permission explainer screen, a camera-placement setup screen, and designed empty, error, and low-light states. | Screenshots of each state in the README |
| Performance and energy | Hold roughly 30 fps pose tracking, react to thermal state by lowering frame rate, and measure battery impact. No main-thread work in the camera pipeline. | Instruments traces (Time Profiler, Energy) and a latency and battery table |
| Engineering craft | Protocol-based modules in a local Swift package, dependency injection, unit tests on the rep and angle logic, a few UI tests, and CI that builds and tests on every push. | Green CI badge and test coverage on the core logic |
| Shipped and explained | Release through TestFlight, write an architecture section with design tradeoffs, and record a 90-second demo. | TestFlight link, demo video, and a short design-decisions doc |

**Things to avoid**

- Sending camera frames or keypoints to a cloud API. It contradicts the privacy story.
- Cross-platform frameworks or heavy dependencies that hide your own engineering. Offline tooling (Create ML, and Python only if you build the optional neural model) lives outside the app and is not a runtime dependency.
- A model with no evaluation. A number with a method beats a claim of "it works well."
- Many shallow integrations. Pick the few that make the core loop better.
- Reimplementing feature extraction in a second language for training. Train and serve from the same Swift code so the model sees exactly what the app computes.

## Scope

The MVP is one exercise (the bodyweight or barbell squat) done end to end, because a polished single exercise is more convincing than three half-working ones.

**MVP (weeks 1 to 6)**

- Live camera preview with a skeleton overlay from Vision body pose detection.
- A setup screen that checks framing (all needed joints visible) and detects the camera view (side or front).
- Rep counting from joint-angle signals.
- Real-time form feedback on faults the current view can actually see. A single 2D camera cannot see every fault, so checks are view-aware:
  - **Side view (primary):** insufficient depth, excessive forward lean.
  - **Front view:** knee cave (valgus).
- Fault detection first through rules, then through a learned Core ML classifier compared against them on the same held-out people.
- Audio and haptic cues, plus a set summary screen with per-rep scores.
- Workout history stored locally with SwiftData and saved to HealthKit.
- One App Intent ("Start a squat set") and one widget (weekly streak).

**Stretch (weeks 7 to 8, only if the MVP is solid)**

- Deadlift and push-up support through the shared `Exercise` protocol.
- Live Activity for the rest timer.
- Apple Watch companion for heart rate and wrist haptics.
- Neural sequence model (1D CNN or GRU) and quantization study, if the labeled dataset is large enough to justify it.
- On-device coaching summary with Foundation Models.
- Share sheet export of a set summary as an image.

**Non-goals**

- No accounts, backend, or social features.
- No iCloud sync. SwiftData stays local (`cloudKitDatabase: .none`).
- No medical or injury-prevention claims. Position it as a training aid.
- No support for arbitrary exercises or multi-person scenes.

## Platform and technology choices

| Decision | Choice | Why |
| --- | --- | --- |
| Minimum OS | iOS 18 (built with Xcode 16.4) | Covers every MVP framework (SwiftData, App Intents, WidgetKit, Vision, HealthKit) and runs on older iPhones for the device test. Foundation Models (stretch) needs a newer Xcode and SDK, an `#available(iOS 26, *)` check, and a runtime capability check, since it depends on Apple Intelligence hardware. |
| Language mode | Swift 6 with complete strict concurrency checking | Data-race safety is checked by the compiler, which makes the concurrency story concrete rather than claimed. |
| Project structure | Xcode app project (app, widget extension, UI tests) plus a local Swift package, `FormCoachKit`, holding all non-UI modules | Package targets enforce module boundaries at compile time, and the pure-Swift core can be tested with `swift test` on macOS without a simulator. |
| Pose API | `VNDetectHumanBodyPoseRequest` run synchronously on the capture queue | The `CMSampleBuffer` never crosses an isolation boundary; results are converted to `Sendable` value types immediately. With `alwaysDiscardsLateVideoFrames`, a slow frame drops the next one instead of queueing it, which bounds latency. |
| Learned model | Create ML boosted-tree classifier, trained by a Swift command-line tool that links the same `Analysis` module the app uses | No train/serve feature skew, zero Python, and a model small enough that quantization is unnecessary. A neural model is a stretch goal. |
| CI | GitHub Actions on a macOS runner: `swift test` for `FormCoachKit`, then `xcodebuild test` on a simulator for the app and UI tests | Fast feedback on core logic; full build on every push. |

## Architecture

Frames flow from the camera through pose estimation and feature extraction into an analyzer that emits a single stream of events. Live feedback, the set summary, and persistence are independent consumers of that stream, not a chain. Keep the capture, analysis, and UI layers separate so each can be tested on its own.

```mermaid
flowchart TD
  A[Camera capture<br/>AVFoundation capture queue] --> B[Pose estimation<br/>Vision, on capture queue]
  R[Replay source<br/>recorded keypoint JSON] -.-> C
  B --> C[Pose smoothing + features<br/>One Euro filter, pixel-space angles]
  C --> D[Rep segmentation<br/>Hysteresis state machine]
  C --> L[Live checks<br/>per-frame rules, e.g. forward lean]
  D --> V[Rep evaluation<br/>rules, then Core ML model]
  L --> E((Analyzer events))
  D --> E
  V --> E
  E --> F[Live feedback<br/>audio, haptics, overlay]
  E --> G[Set summary<br/>per-rep scores and faults]
  G --> H[Local storage<br/>SwiftData in App Group]
  H --> I[System integrations<br/>HealthKit, App Intents, widget]
```

Every stage runs on the device. No frames or keypoints are uploaded. Faults are reported on two timings:

- **Live checks** run on every smoothed frame and can cue mid-rep (forward lean, knee cave). These are what the frame-to-cue latency target measures.
- **Rep evaluation** runs once when a rep completes, over that rep's window (depth, and the learned classifier's verdict). This is the stage that changes between versions: rules first, then Core ML behind the same `RepEvaluator` protocol.

**Modules (`FormCoachKit` targets)**

- **Analysis:** pure Swift, imports only Foundation. Pose value types, smoothing, features, rep segmentation, live checks, rule-based rep evaluation, and the `Exercise` protocol. Builds and tests on macOS. This is the module you unit test hardest.
- **Capture:** wraps `AVCaptureSession` and Vision behind a `PoseSource` protocol, with a live implementation and a replay implementation that reads recorded keypoints. Handles orientation, front-camera mirroring, and session interruptions.
- **Inference:** the Core ML `RepEvaluator` implementation and its compute-unit configuration.
- **Feedback:** turns analyzer events into audio, haptics, and overlay state, behind a `FeedbackSink` protocol so tests can assert which cues fire.
- **Persistence:** SwiftData models in an App Group container (shared with the widget) plus a thin HealthKit writer.
- **App (Xcode project):** SwiftUI views, App Intents, and the widget extension.
- **Tools (separate package, macOS only):** `fc-train` and `fc-eval`, which import `Analysis` and Create ML to train models and produce the evaluation table.

**Concurrency model.** The capture delegate runs Vision on the capture queue and yields `Sendable` `PoseFrame` values (joints, confidences, timestamp, image size, mirroring) into an `AsyncStream` with a small `.bufferingNewest` policy. A `FormAnalyzer` actor consumes the stream and emits `AnalyzerEvent` values (`liveFault`, `repCompleted`, `setEnded`). A `@MainActor` view model subscribes and publishes only small display models to SwiftUI. All time-based logic (filters, minimum rep duration) uses frame timestamps, never frame counts, so dropped frames and thermal frame-rate reductions do not change results.

**Data model and storage**

| Data | Where | When |
| --- | --- | --- |
| Workouts, sets, reps, per-rep fault scores | SwiftData, App Group container, local only | Always |
| Strength-training workout (duration, energy if known) | HealthKit, write-only permission | After a set, if the user granted access |
| Per-frame keypoints and protocol labels | JSON files in the app's Documents folder | Only in data-collection mode, exported by the user through the share sheet |
| Raw video | Never stored | Never |

## ML pipeline

Ship a rule-based checker first, then add a learned classifier once you have labeled data. That way the app works early, and the ML is justified by a measured comparison against a baseline.

1. **Pose estimation.** Run `VNDetectHumanBodyPoseRequest` on frames from `AVCaptureVideoDataOutput` at a moderate resolution (720p is plenty for pose and saves energy). Pass the correct image orientation. Drop joints below a confidence threshold. The 3D body pose request is an optional upgrade for depth.
2. **Coordinate conversion.** Vision returns normalized coordinates in both axes, so convert to pixel space using the image's aspect ratio before computing any angle; otherwise angles are distorted on non-square frames. Un-mirror front-camera frames so left and right joints stay correct.
3. **Smoothing.** Use a One Euro filter per joint. It removes jitter when the joint is still and adds little lag when it moves fast, which a plain exponential moving average cannot do at the same time.
4. **Feature extraction.** Compute knee, hip, and trunk angles, knee-over-toe offset, knee-to-ankle width ratio (front view), and left-right symmetry. Angles are scale-invariant already; normalize distance features by torso length so they do not depend on distance from the camera.
5. **View detection.** Classify the camera view from the shoulder and hip widths relative to torso length, and enable only the checks that view supports.
6. **Rep segmentation.** A small state machine with hysteresis: standing, descending, bottom, ascending, standing. Its signal is the hip's height above the ankle measured in shin lengths, as a ratio of the lifter's standing height. That reads the same from the side or the front (a front view hides most of the knee bend) and cancels out body size and distance from the camera. Count a rep when the cycle completes, the hip dropped far enough, and it passes a minimum-duration filter.
7. **Fault detection v1 (rules).** Live checks threshold per-frame features (trunk angle for forward lean, width ratio for knee cave), debounced over a short window. Rep evaluation thresholds rep-level features (minimum knee angle for depth). Keep every threshold in one `Codable` config struct per exercise so tuning is easy and the values can be logged with each evaluation run.
8. **Data collection.** Collect with a scripted protocol so labels come from the instructions, not from guesswork: each participant does sets of good reps and sets of each deliberate fault, from side and front positions, at two camera heights. Aim for at least 6 people and 150 to 300 reps. Review each set as a skeleton replay in the app (no video needed) and relabel or discard reps that did not match the script. Record consent and use an anonymous participant code in every file.
9. **Fault detection v2 (learned).** `fc-train` loads the exported JSON, runs the app's own `Analysis` feature extraction over each rep window, and trains one boosted-tree classifier per fault with Create ML. Export the `.mlmodel` into the app's `Inference` module.
10. **Neural model (stretch).** Only if the dataset grows: a small 1D CNN or GRU on time-resampled keypoint sequences, converted with `coremltools`, then quantized to float16 or 8-bit with the accuracy and latency change recorded. The boosted-tree model stays as the default if the neural one does not beat it on held-out people.
11. **Feedback.** Turn events into short cues, haptics, and an overlay highlight on the offending joint. Throttle to at most one spoken cue per rep, with live faults outranking rep verdicts.

**Evaluation rules that make the numbers credible**

- Split by person, not by rep, using leave-one-person-out cross validation. Splitting by rep leaks the same lifter into train and test.
- Report precision and recall per fault, not just accuracy, because faults are rare.
- Hand-count reps in recorded sets to measure rep-count accuracy.
- Compare rules against the learned model on the same held-out people, with the threshold config and model version recorded next to each result.

**Optional on-device LLM touch.** Use Apple's Foundation Models framework to turn a set's rep statistics into a short plain-language coaching summary. Check `SystemLanguageModel.default.availability` at runtime and keep a template fallback for unsupported devices.

## iOS feature integration

Each integration should make the core loop better, not just add a checkbox. Build them in the order below so the app is useful at every stage.

| Framework | What it does here | Priority |
| --- | --- | --- |
| AVFoundation (capture) | Camera session, frame delivery on a dedicated queue, front or back camera, orientation, interruption handling | MVP |
| AVFoundation (audio) | Audio session set to play over the lifter's music, ducking it for cues; pre-rendered cue clips | MVP |
| Vision | Body pose detection and joint confidences | MVP |
| Core ML and Create ML | Fault classifier training (offline) and inference, with a compute-unit setting you can benchmark | MVP |
| SwiftData | Workouts, sets, reps, and per-rep fault scores, local only, in an App Group container | MVP |
| HealthKit | Save each session as a traditional strength training workout with `HKWorkoutBuilder` | MVP |
| App Intents | "Start a squat set" through an App Shortcuts provider, so it appears in Shortcuts, Spotlight, and Siri with no setup | MVP |
| WidgetKit | Weekly streak and last-session summary, read from the shared SwiftData store | MVP |
| ActivityKit | Live Activity for the rest timer and current set | Stretch |
| WatchKit and HealthKit on watch | Heart rate, wrist haptics for cues | Stretch |
| Foundation Models | On-device coaching summary of a set | Stretch |

**Implementation notes**

- Keep the camera and Vision work off the main actor, and publish only lightweight results (an overlay model and analyzer events) to the UI.
- Request HealthKit and camera permissions at the moment they are needed, with a short explainer screen first. Ask HealthKit only for write access to workouts; the streak comes from SwiftData, so no read permission is needed.
- Heart rate is not available from the iPhone alone, so it belongs with the Watch stretch goal, not the MVP HealthKit save.
- The "Start a squat set" intent must open the app into the camera screen, because the camera cannot run in the background.
- Configure the SwiftData `ModelContainer` with the App Group so the widget can read it, and call `WidgetCenter.shared.reloadAllTimelines()` after saving a session.
- Speech synthesis has noticeable startup delay. Render each cue phrase to an audio buffer at launch (or bundle short clips) and play those, so audio cues fit the latency budget. Haptics and the overlay highlight fire immediately.
- Handle `AVCaptureSession` interruptions (calls, multitasking, the app backgrounding) by pausing the set rather than ending it.
- Observe `ProcessInfo.thermalState` changes and lower the analysis frame rate when the device runs hot.
- Put each exercise behind an `Exercise` protocol (segmentation angle, supported views, live checks, rep evaluators, threshold config) so deadlifts and push-ups are additions, not rewrites.

## Build timeline

Eight weeks at roughly 10 to 12 hours a week gets you to TestFlight. The app is fully usable with rule-based feedback by the end of week 4, so a slip in data collection or training never leaves you with nothing to show.

| Week | Focus | Deliverable | Exit check |
| --- | --- | --- | --- |
| 0 | Prerequisites | Xcode installed, Apple Developer Program decision made, test iPhone ready | Can run a blank app on the phone |
| 1 | Skeleton, camera, Vision | `FormCoachKit` package with pose types, `PoseSource`, replay source; app shell; CI; live skeleton overlay on a real device | Overlay near 30 fps on device, `swift test` and app build green in CI |
| 2 | Features and rep counting | Pixel-space angles, One Euro filter, rep state machine, debug "record fixture" button, first recorded sets of yourself | Unit tests pass, rep count within one on 10 recorded sets |
| 3 | Rule-based faults and feedback | View detection, live checks, rep evaluation, cue scheduler with pre-rendered audio, haptics, joint highlights, set summary | A full side-view squat set with correct live cues |
| 4 | Persistence and system hooks | SwiftData history in App Group, HealthKit save, App Intent, streak widget | End-to-end flow works with permissions denied and granted |
| 5 | Data collection | Collection mode with protocol prompts, skeleton replay review, export; 150+ labeled reps from 6+ people | Labels reviewed, consent recorded |
| 6 | Train and integrate model | `fc-train` and `fc-eval`, boosted-tree models, Core ML `RepEvaluator`, evaluation table | Learned model compared against rules on held-out people |
| 7 | Quality pass | Accessibility audit, Instruments profiling, thermal handling, empty and error states | Latency, energy, and VoiceOver checks recorded |
| 8 | Ship | TestFlight build, privacy manifest, README, demo video, 10 testers invited | Public repo and TestFlight link live |

**Gate at the end of week 4.** If the rule-based app is not solid, spend week 5 fixing it rather than collecting data. A reliable simple app beats a flaky clever one. Because you have been recording your own sets since week 2, a slip here still leaves you with some data.

## Testing and evaluation

Test the logic with recorded keypoints so it runs in CI without a camera, and measure the app on a real device so every claim in your README has a number behind it. The targets below are goals to aim for, not results, so replace them with what you actually measure.

| Metric | Method | Target |
| --- | --- | --- |
| Rep-count accuracy | Hand-count 30 recorded sets and compare | At least 95% of sets within one rep, with the exact-match rate reported alongside |
| Fault precision and recall | Leave-one-person-out cross validation, per fault, rules versus model | Precision of 0.85 or better on the main faults, with recall reported alongside |
| Frame-to-live-cue latency | `os_signpost` intervals from frame capture to haptic or overlay, viewed in Instruments | Under 150 ms |
| Rep-end-to-verdict latency | `os_signpost` from rep completion to the rep cue | Under 250 ms |
| Sustained frame rate | A 5-minute set on a physical iPhone | Steady 30 fps analysis |
| Energy and thermals | Instruments Energy Log over a 20-minute session | No sustained serious thermal state, battery drop recorded |
| Model size and speed | Model file size and per-rep inference time on CPU and Neural Engine (plus float32, float16, and 8-bit if the neural stretch is built) | Inference well under 10 ms per rep |
| Accessibility | Accessibility Inspector plus a VoiceOver walkthrough | Zero unlabeled controls on the main flow |
| Unit-test coverage | Coverage on the `Analysis` module | 80% or better |

**Test approach**

- Put the camera behind `PoseSource` and use the replay source to feed recorded keypoint JSON, so the whole pipeline runs deterministically in unit tests and in the simulator.
- Keep golden fixtures: recorded sets with known rep counts and faults, asserted in tests so threshold changes that break them are caught.
- Write UI tests for the permission flows (granted, denied, restricted) and the main navigation path, launching the app with the replay source.
- Run `swift test` and `xcodebuild test` in GitHub Actions on every push and show the badge in the README.
- Keep a short results table in the repo, generated by `fc-eval`, and update it whenever the model or thresholds change.

## Shipping

A TestFlight build with real testers is the single strongest proof that this is a product and not a tutorial, so treat week 8 as seriously as any coding week.

- [ ] Join the Apple Developer Program before week 4 (TestFlight requires it, and check which entitlements you need, such as App Groups and HealthKit, against your account type).
- [ ] Add a privacy manifest (`PrivacyInfo.xcprivacy`) declaring required-reason APIs such as `UserDefaults`, accurate camera and Health usage strings, and an App Privacy answer of "data not collected."
- [ ] Test on at least two physical devices or OS versions, including one older iPhone to check performance.
- [ ] Upload through Xcode Cloud or Archive, then invite 10 or more testers with a short feedback form.
- [ ] Record a 90-second demo: set up the phone, do a set, show live cues, show the summary, show the Shortcut and widget.
- [ ] Write the README with a one-line pitch, a GIF, an architecture diagram, setup steps, the evaluation table, privacy notes, and known limitations (including which faults each camera view can detect).
- [ ] Add a short design-decisions doc covering why on-device, why rules first, why boosted trees before a neural model, and what you would do next.
- [ ] Capture two or three tester quotes or fixes you made from feedback. Iterating on real feedback is a strong interview story.

## Resume bullets, interview prep, and risks

The bullets below are templates. Fill the bracketed values only with numbers you actually measured, and cut any bullet you cannot back up.

**Resume bullet templates**

- Built FormCoach, a native SwiftUI iOS app that tracks squat form in real time with Vision pose estimation and a Core ML classifier, running entirely on-device so no video leaves the phone.
- Trained and evaluated a fault classifier on [N] labeled reps from [P] people using leave-one-person-out validation, reaching [X] precision and [Y] recall versus [Z] for a rule-based baseline.
- Reduced frame-to-feedback latency from [A] ms to [B] ms by [what you changed, e.g. dropping late frames, pre-rendering audio cues], profiled with Instruments.
- Integrated HealthKit, App Intents, and WidgetKit, and shipped through TestFlight to [N] testers, iterating on their feedback.

**Interview talking points**

- Why on-device inference: privacy, latency, and offline use, and what it cost in model size and battery.
- Why rules first: a working baseline, a fair comparison, and a fallback if the model underperforms.
- Why you split by person and not by rep, and what data leakage would have hidden.
- Why training reuses the app's Swift feature code: avoiding train/serve skew.
- Why the checks are view-aware: the limits of single-camera 2D pose.
- A concrete performance story: what you measured, what you changed, and the before and after numbers.
- One real bug or tester complaint, how you found it, and how you fixed it.
- What you would build next, such as more exercises, Watch sensing, 3D pose, or personalized thresholds.

**Risks and mitigations**

| Risk | Mitigation |
| --- | --- |
| Pose jitter or occlusion from bad camera placement | Setup screen that checks all joints are visible, confidence gating, One Euro smoothing, and clear framing guidance |
| One 2D camera cannot see every fault | View detection, view-aware checks, and stating the limitation in the README |
| Too little labeled data | Keep the rule-based fallback, prefer boosted trees over neural models, augment keypoints with mirroring and small scale or rotation changes, and limit the number of fault classes |
| Noisy labels | Scripted collection protocol, skeleton-replay review, and discarding reps that did not match the script |
| Train/serve skew | Training tool imports the app's `Analysis` module, so features are computed by the same code |
| Audio cues that are late or too chatty | Pre-rendered cue audio, at most one spoken cue per rep, haptics for anything time-critical |
| Scope creep | Hold to the non-goals list and the week 4 gate |
| Device overheating during long sets | Lower the analysis frame rate based on thermal state; timestamp-based logic keeps results stable |
| Health or safety claims | Present it as a training aid with a plain disclaimer, and make no injury-prevention claims |
| Consent for friends' recordings | Get written consent, store keypoints only, and use anonymous participant codes |
| Running out of time | Ship the single-exercise MVP first and treat extra exercises as stretch |

## Revision log

**Nov 30, 2026.** Reviewed the original plan against its own guidelines and changed the following:

- **Architecture diagram.** Feedback, summary, and storage were drawn as a chain; they are independent consumers of one analyzer event stream. Added the replay source to the diagram.
- **Two fault timings.** A per-rep classifier can only answer after a rep ends, so it cannot meet a 150 ms frame-to-cue target. Split faults into per-frame live checks and per-rep evaluation, and split the latency metric to match.
- **View-aware faults.** Depth and forward lean need a side view; knee cave needs a front view. One phone cannot see all three at once, so checks now depend on a detected camera view.
- **Coordinates and smoothing.** Added aspect-ratio conversion of Vision's normalized coordinates before computing angles, front-camera un-mirroring, and a One Euro filter in place of an EMA to keep lag low.
- **Learned model.** With 150 to 300 reps, a neural model is unlikely to beat boosted trees. Made a Create ML boosted-tree model, trained by a Swift tool that reuses the app's feature code, the MVP model; moved the neural model and quantization to stretch.
- **Labeling without video.** "Never store raw video" left no way to label reps. Added a scripted collection protocol and skeleton-replay review, so labels need no video.
- **Storage.** Normal use stores rep metadata only; keypoints are stored only in opt-in data-collection mode. SwiftData lives in an App Group (needed by the widget) and never syncs to iCloud.
- **Technology choices.** Added a section fixing the minimum OS, Swift 6 strict concurrency, the app-plus-local-package structure, the synchronous Vision call on the capture queue with late-frame dropping, and CI that runs `swift test` and `xcodebuild test`.
- **Integration details.** Audio session that ducks the lifter's music, pre-rendered cue audio, an App Intent that opens the app, `HKWorkoutBuilder` with write-only permission, heart rate moved to the Watch stretch goal, and session interruption handling.
- **Timeline.** Added a week 0 for prerequisites, started recording fixtures in week 2 so data collection is not a cold start, and required at least 6 people for leave-one-person-out to mean something.

**Nov 30, 2026 (later).** While building rep counting:

- **Segmentation signal.** Changed from the knee or hip angle to hip height in shin lengths relative to standing height, because the knee angle is unreliable from the front and raw hip height changes when the lifter moves toward or away from the camera.
