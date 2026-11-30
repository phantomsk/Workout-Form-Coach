import Foundation
import Testing
@testable import Analysis

@Suite("FramePipeline")
struct FramePipelineTests {
    @Test func countsTheFixturesTwoReps() throws {
        let recording = try Fixtures.squatSide()
        let reps = FramePipeline.reps(in: recording)
        #expect(reps.map(\.number) == [1, 2])
        for rep in reps {
            #expect(try #require(rep.minimumKneeAngle) < 95)
            #expect(rep.lowestHipRatio < 0.75)
        }
    }

    @Test func emitsAFrameEventForEveryFrame() throws {
        let recording = try Fixtures.squatSide()
        var pipeline = FramePipeline()
        var frames: [AnalyzedFrame] = []
        var reps: [Rep] = []
        for frame in recording.frames {
            for event in pipeline.process(frame) {
                switch event {
                case let .frame(analyzed): frames.append(analyzed)
                case let .repCompleted(rep): reps.append(rep)
                }
            }
        }
        #expect(frames.count == recording.frames.count)
        #expect(frames.map(\.raw) == recording.frames)
        #expect(frames.last?.repCount == 2)
        #expect(frames.last?.phase == .standing)
        // The rep event follows the frame whose count includes it.
        let completing = try #require(frames.first { $0.repCount == 1 })
        #expect(abs(completing.raw.timestamp - reps[0].endTime) < 1e-9)
    }

    @Test func resetStartsCountingAgain() throws {
        let recording = try Fixtures.squatSide()
        var pipeline = FramePipeline()
        recording.frames.forEach { _ = pipeline.process($0) }
        #expect(pipeline.repCount == 2)
        pipeline.reset()
        #expect(pipeline.repCount == 0)
        recording.frames.forEach { _ = pipeline.process($0) }
        #expect(pipeline.repCount == 2)
    }
}

@Suite("FormAnalyzer")
struct FormAnalyzerTests {
    @Test func analyzesAReplayEndToEnd() async throws {
        let recording = try Fixtures.squatSide()
        let analyzer = FormAnalyzer(source: ReplayPoseSource(recording: recording, mode: .immediate))
        var frameCount = 0
        var reps: [Rep] = []
        for await event in try await analyzer.start() {
            switch event {
            case .frame: frameCount += 1
            case let .repCompleted(rep): reps.append(rep)
            }
        }
        #expect(frameCount == recording.frames.count)
        #expect(reps.count == 2)
    }

    @Test func restartResetsTheCount() async throws {
        let recording = try Fixtures.squatSide()
        let analyzer = FormAnalyzer(source: ReplayPoseSource(recording: recording, mode: .immediate))
        for _ in 0..<2 {
            var lastCount = -1
            for await event in try await analyzer.start() {
                if case let .frame(frame) = event { lastCount = frame.repCount }
            }
            #expect(lastCount == 2)
        }
    }

    @Test func stopEndsTheStream() async throws {
        let recording = try Fixtures.squatSide()
        let analyzer = FormAnalyzer(source: ReplayPoseSource(recording: recording, mode: .paced(speed: 1, loop: true)))
        let events = try await analyzer.start()
        var iterator = events.makeAsyncIterator()
        _ = await iterator.next()  // at least one frame arrives
        await analyzer.stop()
        var remaining = 0
        while await iterator.next() != nil {
            remaining += 1
        }
        #expect(remaining <= FormAnalyzer.bufferSize)
    }
}
