# Recorded sets

Real squat sets recorded with the app's debug recorder, used as golden tests
for rep counting (`RecordedSetsTests`).

- Each file is a `PoseRecording` (keypoints only, never video) with
  `metadata.expectedRepCount` set to the number of reps a person counted.
- Participant codes are anonymous (for example `P001`). Never use a name.
- Commit only recordings of people who agreed to it.

To add one: record a set in a debug build, enter your hand count when saving,
AirDrop or copy the JSON from the Files app (On My iPhone > FormCoach >
Recordings) into this folder, and run `swift test`. Files without a hand count
are skipped.
