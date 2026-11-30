# Workout Form Coach: iOS Implementation Plan

Nov 29, 2026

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
| Fully native stack | Swift 6, SwiftUI, Swift concurrency (async/await, actors), SwiftData, AVFoundation, Vision, Core ML. Aim for zero third-party packages. | Package.swift or project file with no dependencies, noted in the README |
| Privacy by design | Run all inference on-device. Store only keypoints and rep metadata, never raw video. Write a clear camera permission string and a privacy manifest. No analytics SDKs. | A "Processed on your device" line in the UI and a README privacy section |
| Deep system integration | Save workouts to HealthKit, expose "Start squat set" through App Intents and Shortcuts, show a streak widget, run a Live Activity for the set and rest timer. | Short GIFs of each integration in the README |
| Accessibility | VoiceOver labels on every control, Dynamic Type, Reduce Motion support, sufficient contrast, and audio plus haptic cues so feedback never depends on looking at the screen. | An accessibility audit checklist and Xcode Accessibility Inspector results |
| HIG-level polish | System components and SF Symbols, native navigation, dark mode, landscape handling, a pre-permission explainer screen, and designed empty, error, and low-light states. | Screenshots of each state in the README |
| Performance and energy | Hold roughly 30 fps pose tracking, react to thermal state by lowering frame rate, and measure battery impact. Avoid main-thread work in the camera pipeline. | Instruments traces (Time Profiler, Energy) and a latency and battery table |
| Engineering craft | Protocol-based modules, dependency injection, unit tests on the rep and angle logic, a few UI tests, and CI that builds and tests on every push. | Green CI badge and test coverage on the core logic |
| Shipped and explained | Release through TestFlight, write an architecture section with design tradeoffs, and record a 90-second demo. | TestFlight link, demo video, and a short design-decisions doc |

**Things to avoid**

- Sending camera frames or keypoints to a cloud API. It contradicts the privacy story.
- Cross-platform frameworks or heavy dependencies that hide your own engineering.
- A model with no evaluation. A number with a method beats a claim of "it works well."
- Many shallow integrations. Pick the few that make the core loop better.

## Scope

The MVP is one exercise (the bodyweight or barbell squat) done end to end, because a polished single exercise is more convincing than three half-working ones.

**MVP (weeks 1 to 6)**

- Live camera preview with a skeleton overlay from Vision body pose detection.
- Rep counting from joint-angle signals.
- Real-time form feedback on two to three faults, for example insufficient depth, knee cave, and forward lean, first through rules and then through a learned Core ML classifier compared against them.
- Audio and haptic cues, plus a set summary screen with per-rep scores.
- Workout history stored locally with SwiftData and saved to HealthKit.
- One App Intent ("Start a squat set") and one widget (weekly streak).

**Stretch (weeks 7 to 8, only if the MVP is solid)**

- Deadlift and push-up support through a shared exercise protocol.
- Live Activity for the rest timer.
- Apple Watch companion for heart rate and haptic cues.
- Share sheet export of a set summary as an image.

**Non-goals**

- No accounts, backend, or social features.
- No medical or injury-prevention claims. Position it as a training aid.
- No support for arbitrary exercises or multi-person scenes.

## Architecture

Frames flow from the camera through pose estimation and rule or model-based checks to live feedback, and each finished set is stored locally and shared with Health and widgets. Keep the capture, analysis, and UI layers separate so each can be tested on its own.

```mermaid
flowchart TD
  A[Camera capture<br/>AVFoundation capture queue] --> B[Pose estimation<br/>Vision joint positions]
  B --> C[Feature extraction<br/>Angles, torso-normalized]
  C --> D[Rep segmentation<br/>Hysteresis state machine]
  D --> E[Fault detection<br/>Rules, then Core ML model]
  E --> F[Live feedback<br/>Audio, haptics, overlay]
  F --> G[Set summary<br/>Per-rep scores and faults]
  G --> H[Local storage<br/>SwiftData workout history]
  H --> I[System integrations<br/>HealthKit, Intents, widgets]
```

Every stage runs on the device. No frames or keypoints are uploaded. The fault detection stage is the one that changes between versions: rules first, then the Core ML model behind the same interface.

**Modules**

- **Capture:** wraps `AVCaptureSession` and Vision behind a `PoseSource` protocol, with a live implementation and a replay implementation that reads recorded keypoints.
- **Analysis:** pure Swift with no UIKit, covering features, rep segmentation, and the `Exercise` protocol. This is the module you unit test hardest.
- **Feedback:** turns rep events and faults into audio, haptics, and overlay state.
- **Persistence:** SwiftData models plus a thin HealthKit writer.
- **App:** SwiftUI views, App Intents, and widgets.

**Concurrency model.** The camera queue produces poses into an `AsyncStream`, a `FormAnalyzer` actor consumes them and emits rep and fault events, and a `@MainActor` view model publishes only small display models to SwiftUI. This keeps the main thread free and makes the data flow easy to explain in an interview.

## ML pipeline

Ship a rule-based checker first, then add a learned classifier once you have labeled data. That way the app works early, and the ML is justified by a measured comparison against a baseline.

1. **Pose estimation.** Run `VNDetectHumanBodyPoseRequest` on frames from `AVCaptureVideoDataOutput`. Drop joints below a confidence threshold and smooth the rest with an exponential moving average. The 3D pose request is an optional upgrade for depth.
2. **Feature extraction.** Compute knee, hip, and trunk angles, knee-over-toe offset, and left-right symmetry. Normalize by torso length so results do not depend on distance from the camera, and keep a sliding window of about one second.
3. **Rep segmentation.** Use a small state machine over the hip or knee angle with hysteresis: standing, descending, bottom, ascending, standing. Count a rep when the cycle completes and passes a minimum-duration filter.
4. **Fault detection v1 (rules).** Threshold each fault, for example knee angle at the bottom of the rep for depth. Keep every threshold in one config struct so tuning is easy.
5. **Fault detection v2 (learned).** Record roughly 150 to 300 labeled reps from yourself and consenting friends, at varied camera angles, storing keypoints only. Train a baseline (logistic regression or gradient-boosted trees on engineered features), then a small 1D CNN or GRU on keypoint sequences, and convert with `coremltools`. Create ML is a fine alternative for the tabular baseline.
6. **Compression.** Quantize to float16 or 8-bit weights and record the accuracy and latency change.
7. **Feedback.** Turn per-rep results into spoken cues (`AVSpeechSynthesizer`), haptics, and an overlay highlight on the offending joint.

**Evaluation rules that make the numbers credible**

- Split by person, not by rep, using leave-one-person-out cross validation. Splitting by rep leaks the same lifter into train and test.
- Report precision and recall per fault, not just accuracy, because faults are rare.
- Hand-count reps in a set of videos to measure rep-count accuracy.
- Compare rules against the learned model on the same held-out people.

**Optional on-device LLM touch.** Use Apple's Foundation Models framework to turn a set's rep statistics into a short plain-language coaching summary. It is a good showcase of the newest APIs, but it depends on device support, so wrap it behind a capability check and keep a template fallback.

## iOS feature integration

Each integration should make the core loop better, not just add a checkbox. Build them in the order below so the app is useful at every stage.

| Framework | What it does here | Priority |
| --- | --- | --- |
| AVFoundation | Camera session, frame delivery on a dedicated queue, front or back camera, orientation handling | MVP |
| Vision | Body pose detection and joint confidences | MVP |
| Core ML | Fault classifier inference, with a compute-unit setting you can benchmark (CPU, GPU, Neural Engine) | MVP |
| SwiftData | Workouts, sets, reps, and per-rep fault scores, kept local | MVP |
| HealthKit | Save each session as a strength training workout, with duration and optional heart rate | MVP |
| App Intents | "Start a squat set" in Shortcuts, Spotlight, and Siri | MVP |
| WidgetKit | Weekly streak and last-session summary widget | MVP |
| ActivityKit | Live Activity for the rest timer and current set | Stretch |
| WatchKit and HealthKit on watch | Heart rate, wrist haptics for cues | Stretch |
| Foundation Models | On-device coaching summary of a set | Stretch |

**Implementation notes**

- Keep the camera and Vision work off the main actor, and publish only lightweight results (an overlay model and rep events) to the UI.
- Request HealthKit and camera permissions at the moment they are needed, with a short explainer screen first.
- Read `ProcessInfo.thermalState` and drop the analysis frame rate when the device runs hot.
- Put each exercise behind an `Exercise` protocol (angles to track, segmentation rules, fault checks) so deadlifts and push-ups are additions, not rewrites.

## Build timeline

Eight weeks at roughly 10 to 12 hours a week gets you to TestFlight. The app is fully usable with rule-based feedback by the end of week 4, so a slip in data collection or training never leaves you with nothing to show.

| Week | Focus | Deliverable | Exit check |
| --- | --- | --- | --- |
| 1 | Setup, camera, Vision | Repo, CI, live skeleton overlay on a real device | Stable overlay near 30 fps, CI green |
| 2 | Features and rep counting | Angle features, rep state machine, fixtures of recorded keypoints | Unit tests pass, rep count within one on 10 test sets |
| 3 | Rule-based faults and feedback | Fault checks, spoken and haptic cues, joint highlights, set summary | A full squat set with correct live cues |
| 4 | Persistence and system hooks | SwiftData history, HealthKit save, App Intent, streak widget | End-to-end flow works with permissions denied and granted |
| 5 | Data collection | In-app keypoint export, labeling sheet, 150+ labeled reps from several people | Labels reviewed, consent recorded |
| 6 | Train and integrate model | Baseline and neural model, Core ML conversion, quantization, evaluation table | Learned model compared against rules on held-out people |
| 7 | Quality pass | Accessibility audit, Instruments profiling, thermal handling, empty and error states | Latency, energy, and VoiceOver checks recorded |
| 8 | Ship | TestFlight build, privacy manifest, README, demo video, 10 testers invited | Public repo and TestFlight link live |

**Gate at the end of week 4.** If the rule-based app is not solid, spend week 5 fixing it rather than collecting data. A reliable simple app beats a flaky clever one.

## Testing and evaluation

Test the logic with recorded keypoints so it runs in CI without a camera, and measure the app on a real device so every claim in your README has a number behind it. The targets below are goals to aim for, not results, so replace them with what you actually measure.

| Metric | Method | Target |
| --- | --- | --- |
| Rep-count accuracy | Hand-count 30 recorded sets and compare | At least 95% of sets exact or within one rep |
| Fault precision and recall | Leave-one-person-out cross validation, per fault | Precision of 0.85 or better on the main faults, with recall reported alongside |
| Frame-to-cue latency | `os_signpost` intervals viewed in Instruments | Under 150 ms from frame to feedback |
| Sustained frame rate | A 5-minute set on a physical iPhone | Steady 30 fps analysis |
| Energy and thermals | Instruments Energy Log over a 20-minute session | No sustained serious thermal state, battery drop recorded |
| Model size and speed | Compare float32, float16, and 8-bit on CPU, GPU, and Neural Engine | Smallest variant within about one point of the best accuracy |
| Accessibility | Accessibility Inspector plus a VoiceOver walkthrough | Zero unlabeled controls on the main flow |
| Unit-test coverage | Xcode coverage on angles, segmentation, and fault logic | 80% or better on the core module |

**Test approach**

- Put the camera behind a protocol and add a replay source that feeds recorded keypoint JSON, so the whole pipeline runs deterministically in unit tests and in the simulator.
- Write UI tests for the permission flows (granted, denied, restricted) and the main navigation path.
- Run `xcodebuild test` in GitHub Actions on every push and show the badge in the README.
- Keep a short results table in the repo and update it whenever the model or thresholds change.

## Shipping

A TestFlight build with real testers is the single strongest proof that this is a product and not a tutorial, so treat week 8 as seriously as any coding week.

- [ ] Join the Apple Developer Program (paid membership is required for TestFlight).
- [ ] Add a privacy manifest, accurate camera and Health usage strings, and an App Privacy answer of "data not collected."
- [ ] Test on at least two physical devices or OS versions, including one older iPhone to check performance.
- [ ] Upload through Xcode Cloud or Archive, then invite 10 or more testers with a short feedback form.
- [ ] Record a 90-second demo: set up the phone, do a set, show live cues, show the summary, show the Shortcut and widget.
- [ ] Write the README with a one-line pitch, a GIF, an architecture diagram, setup steps, the evaluation table, privacy notes, and known limitations.
- [ ] Add a short design-decisions doc covering why on-device, why rules first, and what you would do next.
- [ ] Capture two or three tester quotes or fixes you made from feedback. Iterating on real feedback is a strong interview story.

## Resume bullets, interview prep, and risks

The bullets below are templates. Fill the bracketed values only with numbers you actually measured, and cut any bullet you cannot back up.

**Resume bullet templates**

- Built FormCoach, a native SwiftUI iOS app that tracks squat form in real time with Vision pose estimation and a Core ML classifier, running entirely on-device so no video leaves the phone.
- Trained and evaluated a fault classifier on [N] labeled reps using leave-one-person-out validation, reaching [X] precision and [Y] recall versus [Z] for a rule-based baseline.
- Reduced frame-to-feedback latency from [A] ms to [B] ms by moving Vision work off the main actor and quantizing the model, profiled with Instruments.
- Integrated HealthKit, App Intents, and WidgetKit, and shipped through TestFlight to [N] testers, iterating on their feedback.

**Interview talking points**

- Why on-device inference: privacy, latency, and offline use, and what it cost in model size and battery.
- Why rules first: a working baseline, a fair comparison, and a fallback if the model underperforms.
- Why you split by person and not by rep, and what data leakage would have hidden.
- A concrete performance story: what you measured, what you changed, and the before and after numbers.
- One real bug or tester complaint, how you found it, and how you fixed it.
- What you would build next, such as more exercises, Watch sensing, or personalized thresholds.

**Risks and mitigations**

| Risk | Mitigation |
| --- | --- |
| Pose jitter or occlusion from bad camera placement | Setup screen that checks all joints are visible, confidence gating, smoothing, and clear framing guidance |
| Too little labeled data | Keep the rule-based fallback, augment keypoints with mirroring and small scale or rotation changes, and limit the number of fault classes |
| Scope creep | Hold to the non-goals list and the week 4 gate |
| Device overheating during long sets | Lower the analysis frame rate based on thermal state |
| Health or safety claims | Present it as a training aid with a plain disclaimer, and make no injury-prevention claims |
| Consent for friends' recordings | Get written consent, store keypoints only, and anonymize the files |
| Running out of time | Ship the single-exercise MVP first and treat extra exercises as stretch |
