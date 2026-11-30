import Foundation
import Testing
@testable import Analysis

@Suite("ReplayPoseSource", .timeLimit(.minutes(1)))
struct ReplayPoseSourceTests {
    @Test func immediateModeEmitsEveryFrameInOrderThenFinishes() async throws {
        let recording = try Fixtures.squatSide()
        let source = ReplayPoseSource(recording: recording, mode: .immediate)

        var received: [PoseFrame] = []
        for await frame in await source.start() {
            received.append(frame)
        }

        // Reaching this line means the stream finished on its own.
        #expect(received == recording.frames)
    }

    @Test func loadsFromDataAndURL() async throws {
        let data = try Fixtures.squatSideData()
        let fromData = try ReplayPoseSource(data: data)
        let url = try #require(Bundle.module.url(forResource: "squat_side_fixture", withExtension: "json"))
        let fromURL = try ReplayPoseSource(contentsOf: url)
        #expect(fromData.recording == fromURL.recording)
        #expect(fromData.recording.frames.count == 60)
    }

    @Test func emptyRecordingFinishesImmediately() async {
        let source = ReplayPoseSource(recording: Fixtures.evenlySpaced(count: 0, interval: 1), mode: .paced())
        var count = 0
        for await _ in await source.start() { count += 1 }
        #expect(count == 0)
    }

    @Test func cancellingTheConsumerEndsTheStream() async throws {
        // Ten seconds between frames: without cancellation this would hang.
        let source = ReplayPoseSource(recording: Fixtures.evenlySpaced(count: 5, interval: 10), mode: .paced())
        let stream = await source.start()
        let consumer = Task {
            var count = 0
            for await _ in stream { count += 1 }
            return count
        }
        try await Task.sleep(for: .milliseconds(50))
        consumer.cancel()

        let count = await consumer.value
        #expect(count <= 1)
    }

    @Test func stopEndsTheStream() async throws {
        let source = ReplayPoseSource(recording: Fixtures.evenlySpaced(count: 5, interval: 10), mode: .paced())
        let stream = await source.start()
        let consumer = Task {
            var count = 0
            for await _ in stream { count += 1 }
            return count
        }
        try await Task.sleep(for: .milliseconds(50))
        await source.stop()

        let count = await consumer.value
        #expect(count <= 1)
    }

    @Test func startingAgainFinishesThePreviousStream() async {
        let source = ReplayPoseSource(recording: Fixtures.evenlySpaced(count: 5, interval: 10), mode: .paced())
        let first = await source.start()
        let firstConsumer = Task {
            var count = 0
            for await _ in first { count += 1 }
            return count
        }
        let second = await source.start()

        #expect(await firstConsumer.value <= 1)

        // The new stream is live: its first frame (offset zero) arrives.
        var iterator = second.makeAsyncIterator()
        #expect(await iterator.next() != nil)
        await source.stop()
    }

    @Test func pacedModeFollowsTimestamps() async {
        let interval = 0.05
        let recording = Fixtures.evenlySpaced(count: 6, interval: interval)  // 0.25 s long
        let source = ReplayPoseSource(recording: recording, mode: .paced())
        let clock = ContinuousClock()
        let start = clock.now

        var arrivals: [(timestamp: Double, elapsed: Double)] = []
        for await frame in await source.start() {
            let elapsed = start.duration(to: clock.now)
            arrivals.append((frame.timestamp, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) * 1e-18))
        }

        #expect(arrivals.map(\.timestamp) == recording.frames.map(\.timestamp))
        // Never early (small allowance for clock granularity), and not wildly late.
        for arrival in arrivals {
            #expect(arrival.elapsed >= arrival.timestamp - 0.01)
        }
        let total = arrivals.last?.elapsed ?? 0
        #expect(total >= 0.24)
        #expect(total < 2.0)
    }

    @Test func pacedModeAppliesSpeed() async {
        // 1 s of recording at 5x speed should take about 0.2 s.
        let recording = Fixtures.evenlySpaced(count: 6, interval: 0.2)
        let source = ReplayPoseSource(recording: recording, mode: .paced(speed: 5))
        let clock = ContinuousClock()

        let elapsed = await clock.measure {
            for await _ in await source.start() {}
        }

        #expect(elapsed >= .milliseconds(190))
        #expect(elapsed < .milliseconds(900))
    }

    @Test func loopingKeepsTimestampsIncreasing() async {
        let recording = Fixtures.evenlySpaced(count: 3, interval: 0.1)  // one pass = 0.3 s
        let source = ReplayPoseSource(recording: recording, mode: .paced(speed: 50, loop: true))

        var timestamps: [Double] = []
        for await frame in await source.start() {
            timestamps.append(frame.timestamp)
            if timestamps.count == 8 { break }
        }
        await source.stop()

        #expect(timestamps.count == 8)
        #expect(zip(timestamps, timestamps.dropFirst()).allSatisfy { $0 < $1 })
        // Went past the end of the recording, so it looped.
        #expect((timestamps.last ?? 0) > recording.duration)
    }
}
