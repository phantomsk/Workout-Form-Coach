import Foundation
import Testing
@testable import Analysis

/// Interior angle computed on raw tuples, used only to show how wrong
/// normalized coordinates are.
private func naiveAngle(at vertex: (x: Double, y: Double), _ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
    Geometry.angle(at: PixelPoint(x: vertex.x, y: vertex.y), PixelPoint(x: a.x, y: a.y), PixelPoint(x: b.x, y: b.y))!
}

@Suite("Pixel space")
struct PixelSpaceTests {
    @Test func convertsNormalizedToPixels() {
        let joint = Joint(name: .leftKnee, x: 0.25, y: 0.75, confidence: 0.9)
        #expect(joint.pixelPoint(imageWidth: 720, imageHeight: 1280) == PixelPoint(x: 180, y: 960))

        let frame = PoseFrame(timestamp: 0, joints: [joint], imageWidth: 720, imageHeight: 1280, isMirrored: false)
        #expect(frame.pixelPoint(.leftKnee) == PixelPoint(x: 180, y: 960))
        #expect(frame.pixelPoint(.rightKnee) == nil)
    }

    @Test func anglesAreOnlyCorrectInPixelSpace() {
        // A true right angle at the knee in a portrait 720x1280 image: the hip and
        // ankle sit 100 px away along the two diagonals.
        let width = 720, height = 1280
        let kneePx = (x: 360.0, y: 640.0)
        let hipPx = (x: kneePx.x + 100, y: kneePx.y + 100)
        let anklePx = (x: kneePx.x + 100, y: kneePx.y - 100)

        func normalized(_ p: (x: Double, y: Double), _ name: JointName) -> Joint {
            Joint(name: name, x: p.x / Double(width), y: p.y / Double(height), confidence: 1)
        }
        let frame = PoseFrame(
            timestamp: 0,
            joints: [normalized(kneePx, .leftKnee), normalized(hipPx, .leftHip), normalized(anklePx, .leftAnkle)],
            imageWidth: width,
            imageHeight: height,
            isMirrored: false
        )

        // Computed on raw normalized coordinates, the angle is badly distorted.
        let knee = frame[.leftKnee]!, hip = frame[.leftHip]!, ankle = frame[.leftAnkle]!
        let normalizedAngle = naiveAngle(at: (knee.x, knee.y), (hip.x, hip.y), (ankle.x, ankle.y))
        #expect(abs(normalizedAngle - 90) > 25)

        // In pixel space it is the true 90 degrees.
        let k = frame.pixelPoint(.leftKnee)!, h = frame.pixelPoint(.leftHip)!, a = frame.pixelPoint(.leftAnkle)!
        let pixelAngle = Geometry.angle(at: k, h, a)!
        #expect(abs(pixelAngle - 90) < 1e-9)
    }

    @Test func fixtureKneeAngleSpansASquat() throws {
        // Sanity check that the fixture is a plausible squat in pixel space.
        let recording = try Fixtures.squatSide()
        let angles = recording.frames.compactMap { frame -> Double? in
            guard let k = frame.pixelPoint(.leftKnee), let h = frame.pixelPoint(.leftHip), let a = frame.pixelPoint(.leftAnkle) else {
                return nil
            }
            return Geometry.angle(at: k, h, a)
        }
        #expect(angles.count == recording.frames.count)
        #expect((angles.max() ?? 0) > 165)
        #expect((angles.min() ?? 180) < 95)
    }
}

@Suite("Geometry")
struct GeometryHelperTests {
    @Test func rightAndStraightAngles() {
        let o = PixelPoint(x: 0, y: 0)
        #expect(abs(Geometry.angle(at: o, PixelPoint(x: 1, y: 0), PixelPoint(x: 0, y: 5))! - 90) < 1e-9)
        #expect(abs(Geometry.angle(at: o, PixelPoint(x: -2, y: 0), PixelPoint(x: 3, y: 0))! - 180) < 1e-9)
        #expect(abs(Geometry.angle(at: o, PixelPoint(x: 1, y: 1), PixelPoint(x: 2, y: 2))!) < 1e-4)  // acos loses precision near 0
    }

    @Test func degenerateAngleIsNil() {
        let o = PixelPoint(x: 3, y: 4)
        #expect(Geometry.angle(at: o, o, PixelPoint(x: 1, y: 1)) == nil)
        #expect(Geometry.angleFromVertical(from: o, to: o) == nil)
    }

    @Test func leanFromVertical() {
        let hip = PixelPoint(x: 100, y: 100)
        #expect(abs(Geometry.angleFromVertical(from: hip, to: PixelPoint(x: 100, y: 300))!) < 1e-9)
        #expect(abs(Geometry.angleFromVertical(from: hip, to: PixelPoint(x: 200, y: 200))! - 45) < 1e-9)
        #expect(abs(Geometry.angleFromVertical(from: hip, to: PixelPoint(x: 0, y: 200))! - 45) < 1e-9)  // unsigned
        #expect(abs(Geometry.angleFromVertical(from: hip, to: PixelPoint(x: 300, y: 100))! - 90) < 1e-9)
    }

    @Test func distanceAndMidpoint() {
        let a = PixelPoint(x: 0, y: 0), b = PixelPoint(x: 6, y: 8)
        #expect(Geometry.distance(a, b) == 10)
        #expect(Geometry.midpoint(a, b) == PixelPoint(x: 3, y: 4))
    }
}

@Suite("ViewportMapping")
struct ViewportMappingTests {
    @Test func flipsVisionYAxis() {
        let mapping = ViewportMapping(imageWidth: 100, imageHeight: 200, viewWidth: 100, viewHeight: 200, contentMode: .aspectFill, isMirrored: false)
        #expect(mapping.viewPoint(normalizedX: 0, normalizedY: 0) == ViewPoint(x: 0, y: 200))  // bottom-left
        #expect(mapping.viewPoint(normalizedX: 1, normalizedY: 1) == ViewPoint(x: 100, y: 0))  // top-right
    }

    @Test func aspectFillCropsTheOverflowingAxis() {
        // 720x1280 image in a 400x400 view: scale = max(400/720, 400/1280) = 0.5556,
        // so the image is 400 wide and 711 tall, cropped top and bottom.
        let mapping = ViewportMapping(imageWidth: 720, imageHeight: 1280, viewWidth: 400, viewHeight: 400, contentMode: .aspectFill, isMirrored: false)
        let scale = 400.0 / 720.0
        #expect(abs(mapping.scale - scale) < 1e-12)

        let center = mapping.viewPoint(normalizedX: 0.5, normalizedY: 0.5)
        #expect(abs(center.x - 200) < 1e-9 && abs(center.y - 200) < 1e-9)

        let top = mapping.viewPoint(normalizedX: 0.5, normalizedY: 1)
        #expect(abs(top.y - (200 - 640 * scale)) < 1e-9)
        #expect(top.y < 0)  // cropped off the top
    }

    @Test func aspectFitLetterboxes() {
        let mapping = ViewportMapping(imageWidth: 720, imageHeight: 1280, viewWidth: 400, viewHeight: 400, contentMode: .aspectFit, isMirrored: false)
        let scale = 400.0 / 1280.0
        let bottomLeft = mapping.viewPoint(normalizedX: 0, normalizedY: 0)
        #expect(abs(bottomLeft.x - (400 - 720 * scale) / 2) < 1e-9)
        #expect(abs(bottomLeft.y - 400) < 1e-9)
    }

    @Test func mirroringFlipsX() {
        let plain = ViewportMapping(imageWidth: 720, imageHeight: 1280, viewWidth: 390, viewHeight: 844, contentMode: .aspectFill, isMirrored: false)
        let mirrored = ViewportMapping(imageWidth: 720, imageHeight: 1280, viewWidth: 390, viewHeight: 844, contentMode: .aspectFill, isMirrored: true)
        let a = plain.viewPoint(normalizedX: 0.3, normalizedY: 0.6)
        let b = mirrored.viewPoint(normalizedX: 0.3, normalizedY: 0.6)
        #expect(abs(a.x + b.x - 390) < 1e-9)
        #expect(a.y == b.y)
    }
}

@Suite("FrameRateMeter")
struct FrameRateMeterTests {
    @Test func measuresSteadyRate() {
        var meter = FrameRateMeter(window: 1)
        var fps = 0.0
        for index in 0..<90 {
            fps = meter.record(timestamp: Double(index) / 30)
        }
        #expect(abs(fps - 30) < 0.01)
    }

    @Test func reflectsDroppedFrames() {
        var meter = FrameRateMeter(window: 1)
        var fps = 0.0
        for index in stride(from: 0, to: 90, by: 2) {  // every other 30 fps frame
            fps = meter.record(timestamp: Double(index) / 30)
        }
        #expect(abs(fps - 15) < 0.01)
    }

    @Test func resetsWhenTimeGoesBackwards() {
        var meter = FrameRateMeter()
        _ = meter.record(timestamp: 10)
        _ = meter.record(timestamp: 10.1)
        #expect(meter.record(timestamp: 0) == 0)
    }
}
