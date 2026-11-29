import CoreGraphics
import Foundation

@main
struct RecordingCheck {
    static var failures = 0

    static func expect(_ condition: Bool, _ message: String) {
        if !condition {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func close(_ a: Double, _ b: Double, _ tolerance: Double = 0.001) -> Bool {
        abs(a - b) <= tolerance
    }

    static func main() {
        checkSpring()
        checkPlanner()
        checkTimeMap()
        checkTyping()
        checkSpeedMap()
        checkCamera()
        checkCursor()
        checkKeystrokes()
        if failures == 0 {
            print("recording checks passed")
        } else {
            print("\(failures) recording checks failed")
            exit(1)
        }
    }

    static func checkSpring() {
        var value = 0.0
        var velocity = 0.0
        var previous = 0.0
        var reached: Double?
        let dt = 1.0 / 240
        for step in 1...480 {
            Spring.step(&value, &velocity, target: 1, omega: CameraTrack.omega, dt: dt)
            expect(value >= previous - 1e-12, "spring is monotonic")
            expect(value <= 1 + 1e-9, "spring never overshoots")
            previous = value
            if reached == nil, value >= 0.99 {
                reached = Double(step) * dt
            }
            if step == 24 {
                expect(value < 0.25, "spring eases in, got \(value) at 0.1s")
            }
        }
        expect((reached ?? 9) > 0.6 && (reached ?? 9) < 1.3, "spring settles in about a second, got \(reached ?? -1)")
    }

    static func checkPlanner() {
        let clicks = [
            MotionPoint(t: 1, x: 0.5, y: 0.5),
            MotionPoint(t: 2, x: 0.52, y: 0.5),
            MotionPoint(t: 8, x: 0.1, y: 0.1),
            MotionPoint(t: 8.5, x: 0.9, y: 0.9),
            MotionPoint(t: 12, x: 1.4, y: 0.5),
            MotionPoint(t: 20, x: 0.5, y: 0.5)
        ]
        let segments = ZoomPlanner.segments(clicks: clicks, duration: 21, aspect: 1.6)
        expect(segments.count == 3, "three zoom segments, got \(segments.count)")
        guard segments.count == 3 else { return }
        expect(close(segments[0].start, 0.2) && close(segments[0].end, 3.6), "first segment covers both nearby clicks")
        expect(close(segments[1].start, 7.2) && close(segments[1].end, 10.1), "close clicks far apart merge into one segment")
        expect(close(segments[2].start, 19.2) && close(segments[2].end, 21), "last segment is clamped to the end")
        expect(segments.allSatisfy { $0.isAuto && $0.scale == ZoomSegment.defaultScale }, "auto segments use the default scale")
        expect(ZoomPlanner.segments(clicks: [], duration: 10, aspect: 1).isEmpty, "no clicks, no zoom")
    }

    static func checkTimeMap() {
        let map = TimeMap(duration: 10, trim: TimeRange(start: 1, end: 9), cuts: [TimeRange(start: 3, end: 4), TimeRange(start: 6, end: 7)])
        expect(map.pieces.count == 3, "trim and two cuts leave three pieces")
        expect(close(map.duration, 6), "output duration is 6, got \(map.duration)")
        expect(close(map.source(at: 2.5), 4.5), "output 2.5 maps to source 4.5")
        expect(close(map.output(at: 3.5), 2), "a cut time snaps to the next piece")
        expect(close(map.output(at: 0.2), 0), "time before trim snaps to start")
        expect(close(map.output(at: 9.5), map.duration), "time after trim snaps to end")
        for output in stride(from: 0.0, through: map.duration, by: 0.25) {
            expect(close(map.output(at: map.source(at: output)), output), "round trip at \(output)")
        }
        let everything = TimeMap(duration: 4, trim: nil, cuts: [TimeRange(start: 0, end: 4)])
        expect(everything.duration > 0, "cutting everything still leaves a frame")
    }

    static func checkTyping() {
        let first = (0..<10).map { 2 + Double($0) * 0.25 }
        let second = (0..<8).map { 9 + Double($0) * 0.3 }
        let sparse = [14.0, 15.5, 17.2, 19, 20.6, 22.3]
        let segments = TypingPlanner.segments(keys: first + second + sparse, duration: 30, excluded: [], zooms: [], rate: 3)
        expect(segments.count == 2, "two bursts make two speed segments, got \(segments.count)")
        if segments.count == 2 {
            expect(close(segments[0].start, 1.85) && close(segments[0].end, 4.4), "first burst is padded, got \(segments[0].range)")
            expect(close(segments[1].start, 8.85) && close(segments[1].end, 11.25), "second burst is padded, got \(segments[1].range)")
            expect(segments.allSatisfy { $0.isAuto && $0.rate == 3 }, "auto segments use the typing rate")
        }
        expect(TypingPlanner.segments(keys: sparse, duration: 30, excluded: [], zooms: [], rate: 3).isEmpty, "sparse keys make no segment")
        let short = (0..<5).map { 1 + Double($0) * 0.5 }
        expect(TypingPlanner.segments(keys: short, duration: 30, excluded: [], zooms: [], rate: 3).isEmpty, "five keys are not typing")
        let merged = TypingPlanner.segments(keys: first + (0..<8).map { 5.2 + Double($0) * 0.25 }, duration: 30, excluded: [], zooms: [], rate: 3)
        expect(merged.count == 1, "bursts close together join into one segment, got \(merged.count)")
        let cut = TypingPlanner.segments(keys: first, duration: 30, excluded: [TimeRange(start: 2.5, end: 3.2)], zooms: [], rate: 3)
        expect(cut.allSatisfy { !$0.range.overlaps(TimeRange(start: 2.5, end: 3.2)) }, "cut regions are never sped up")
        let zoomed = TypingPlanner.segments(keys: first, duration: 30, excluded: [], zooms: [ZoomSegment(start: 3, end: 8)], rate: 3)
        expect(zoomed.allSatisfy { !$0.range.overlaps(TimeRange(start: 3, end: 3.3)) }, "zoom transitions keep normal speed")
    }

    static func checkSpeedMap() {
        let speed = SpeedSegment(start: 5, end: 8, rate: 3)
        let map = TimeMap(duration: 12, trim: TimeRange(start: 1, end: 11), cuts: [TimeRange(start: 2, end: 3)], speeds: [speed])
        expect(close(map.sourceDuration, 9), "source duration ignores speed, got \(map.sourceDuration)")
        expect(close(map.duration, 7), "3x over three seconds saves two, got \(map.duration)")
        expect(close(map.source(at: 3), 5), "speed starts at output 3")
        expect(close(map.source(at: 3.5), 6.5), "inside the segment source runs three times faster")
        expect(close(map.output(at: 8), 4), "segment end lands at output 4")
        expect(close(map.output(at: 10), 6), "after the segment speed is normal")
        expect(map.rate(at: 3.5) == 3 && map.rate(at: 1) == 1 && map.rate(at: 5) == 1, "rate lookup by output time")
        var previous = -1.0
        var monotonic = true
        for output in stride(from: 0.0, through: map.duration, by: 0.05) {
            let source = map.source(at: output)
            if source < previous - 1e-9 { monotonic = false }
            previous = source
            expect(close(map.output(at: source), output), "speed round trip at \(output)")
        }
        expect(monotonic, "source time never goes back")
        let straddling = TimeMap(duration: 10, trim: nil, cuts: [TimeRange(start: 4, end: 6)], speeds: [SpeedSegment(start: 3, end: 7, rate: 2)])
        expect(close(straddling.duration, 7), "a cut inside a speed segment only speeds the kept parts, got \(straddling.duration)")
        expect(straddling.pieces.allSatisfy { $0.end - $0.start >= TimeMap.minimumPiece }, "no slivers")
        let sliver = TimeMap(duration: 10, trim: nil, cuts: [], speeds: [SpeedSegment(start: 0.01, end: 9.99, rate: 2)])
        expect(sliver.pieces.count == 1 && close(sliver.duration, 5), "tiny gaps snap to the edges, got \(sliver.pieces.count)")
        let overlapping = TimeMap(duration: 10, trim: nil, cuts: [], speeds: [SpeedSegment(start: 1, end: 5, rate: 2), SpeedSegment(start: 4, end: 6, rate: 4)])
        expect(close(overlapping.duration, 10 - 2 - 0.75), "overlapping segments do not double count, got \(overlapping.duration)")
    }

    static func checkCamera() {
        let layout = RecordingLayout.make(video: CGSize(width: 1000, height: 600), padding: 40, ratio: 16.0 / 9)
        expect(close(Double(layout.canvas.width / layout.canvas.height), 16.0 / 9), "canvas keeps the aspect ratio")
        let cursor = CursorTrack(
            moves: [MotionMove(t: 0, x: 0.95, y: 0.95, kind: .arrow), MotionMove(t: 3, x: 0.05, y: 0.05, kind: .arrow)],
            clicks: [MotionPoint(t: 1.5, x: 0.95, y: 0.95)],
            duration: 8
        )
        let segment = ZoomSegment(start: 1, end: 4, scale: 2)
        let camera = CameraTrack(segments: [segment], cursor: cursor, layout: layout, duration: 8)
        expect(close(camera.frame(at: 0).scale, 1), "no zoom before the segment")
        expect(camera.frame(at: 3).scale > 1.85, "zoomed in during the segment, got \(camera.frame(at: 3).scale)")
        expect(camera.frame(at: 7.5).scale < 1.05, "zoomed out after the segment, got \(camera.frame(at: 7.5).scale)")
        let still = camera.velocity(at: 0.5)
        let moving = camera.velocity(at: 1.2)
        expect(abs(still.scale) < 1e-6 && abs(still.x) < 1e-6 && abs(still.y) < 1e-6, "camera velocity is zero while static, got \(still)")
        expect(moving.scale > 0.05, "camera velocity is positive mid-transition, got \(moving.scale)")
        let width = Double(layout.canvas.width)
        let height = Double(layout.canvas.height)
        var inside = true
        for time in stride(from: 0.0, through: 8, by: 1.0 / 60) {
            let frame = camera.frame(at: time)
            let halfWidth = width / (2 * frame.scale)
            let halfHeight = height / (2 * frame.scale)
            if frame.x - halfWidth < -0.01 || frame.x + halfWidth > width + 0.01 || frame.y - halfHeight < -0.01 || frame.y + halfHeight > height + 0.01 {
                inside = false
            }
        }
        expect(inside, "the camera never shows outside the canvas")
        let zoomed = camera.frame(at: 2.4)
        expect(zoomed.x > width / 2 && zoomed.y > height / 2, "the camera moves toward the click")
        expect(zoomed.x + width / (2 * zoomed.scale) <= Double(layout.screen.maxX) + 0.5, "the camera is clamped to the screen edge")
    }

    static func checkCursor() {
        var moves: [MotionMove] = []
        for index in 0..<240 {
            let jitter = index % 2 == 0 ? 0.01 : -0.01
            moves.append(MotionMove(t: Double(index) / 60, x: 0.5 + jitter, y: 0.5, kind: index < 120 ? .arrow : .ibeam))
        }
        guard let track = CursorTrack(moves: moves, clicks: [MotionPoint(t: 2, x: 0.5, y: 0.5)], duration: 4) else {
            expect(false, "cursor track builds")
            return
        }
        var raw = 0.0
        var smooth = 0.0
        for time in stride(from: 1.0, through: 3.5, by: 1.0 / 120) {
            raw = max(raw, abs(track.position(at: time, smooth: false).x - 0.5))
            smooth = max(smooth, abs(track.position(at: time, smooth: true).x - 0.5))
        }
        expect(smooth < raw * 0.5, "smoothing removes jitter, raw \(raw) smooth \(smooth)")
        expect(track.kind(at: 1) == .arrow && track.kind(at: 3) == .ibeam, "cursor kind follows the events")
        expect(track.pressScale(at: 2.14) < 0.9, "click squeezes the cursor")
        expect(close(track.pressScale(at: 3), 1), "cursor scale recovers after the click")
        expect(!track.ripples(at: 2.2).isEmpty && track.ripples(at: 3).isEmpty, "ripple shows only right after the click")
        expect(close(track.visibility(at: 3.9, idleDelay: 2), 1), "cursor visible right after moving")
        expect(close(track.visibility(at: 9, idleDelay: 2), 0), "cursor hidden when idle")
        expect(close(track.visibility(at: 9, idleDelay: nil), 1), "cursor always visible when hiding is off")
    }

    static func checkKeystrokes() {
        let strokes = [
            KeyStroke(t: 1, key: "H", keys: "H", modifiers: []),
            KeyStroke(t: 1.2, key: "I", keys: "I", modifiers: []),
            KeyStroke(t: 1.4, key: "⌫", keys: "⌫", modifiers: []),
            KeyStroke(t: 4, key: "K", keys: "⌘K", modifiers: ["command"])
        ]
        let pills = KeystrokePlanner.pills(strokes)
        expect(pills.map(\.text) == ["h", "hi", "h", "⌘K"], "typing builds up and shortcuts stand alone, got \(pills.map(\.text))")
        expect(KeystrokePlanner.active(pills, at: 1.3)?.text == "hi", "active pill lookup")
        expect(KeystrokePlanner.active(pills, at: 3.5) == nil, "no pill between bursts")
        expect(pills[1].fadesIn == false && pills[0].fadesOut == false, "typing pills swap without flicker")
    }
}
