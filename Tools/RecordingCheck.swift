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
        checkWebcamAlignment()
        checkPauses()
        checkFrameMargin()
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
        let segments = ZoomPlanner.segments(clicks: clicks, duration: 21)
        expect(segments.count == 3, "three zoom segments, got \(segments.count)")
        if segments.count == 3 {
            expect(close(segments[0].start, 0.6) && close(segments[0].end, 4), "first segment covers both nearby clicks, got \(segments[0].range)")
            expect(close(segments[1].start, 8.1) && close(segments[1].end, 10.5), "a click abandoned right away gets no zoom, got \(segments[1].range)")
            expect(close(segments[2].start, 19.6) && close(segments[2].end, 21), "last segment is clamped to the end, got \(segments[2].range)")
        }
        expect(segments.allSatisfy { $0.isAuto && $0.scale == ZoomSegment.defaultScale }, "auto segments use the default scale")
        expect(ZoomPlanner.segments(clicks: [], duration: 10).isEmpty, "no clicks, no zoom")

        let browsing = [
            MotionPoint(t: 0.24, x: 0.6684, y: 0.9317),
            MotionPoint(t: 3.24, x: 0.4335, y: 0.9144),
            MotionPoint(t: 4.356, x: 0.7104, y: 0.1894),
            MotionPoint(t: 6.582, x: 0.975, y: 0.0543),
            MotionPoint(t: 8.374, x: 0.1405, y: 0.282),
            MotionPoint(t: 10.39, x: 0.4578, y: 0.8975)
        ]
        let session = ZoomPlanner.segments(clicks: browsing, duration: 20.83)
        expect(session.count == 4, "each area of the screen gets its own zoom, got \(session.map(\.range))")
        expect(session.allSatisfy { $0.end - $0.start <= ZoomPlanner.maxLength }, "no zoom is longer than the cap")
        expect(zip(session, session.dropFirst()).allSatisfy { $0.end <= $1.start + 1e-9 }, "zooms never overlap")
        expect(session.first.map { close($0.start, 0) } ?? false, "first zoom starts before the first click")
        expect(session.last.map { close($0.end, 12.39) } ?? false, "last zoom holds two seconds after the last click, got \(session.last?.range as Any)")

        let pair = ZoomPlanner.segments(clicks: [MotionPoint(t: 11.412, x: 0.2013, y: 0.7112), MotionPoint(t: 14.011, x: 0.5507, y: 0.5669)], duration: 16.46)
        expect(pair.count == 2, "two clicks far apart become two zooms, got \(pair.count)")
        if pair.count == 2 {
            expect(close(pair[0].start, 11.012) && close(pair[1].end, 16.011), "the zooms hug the clicks, got \(pair.map(\.range))")
            expect(close(pair[0].end, pair[1].start), "close zooms in different places pan instead of zooming out")
        }

        var long: [MotionPoint] = []
        for index in 0..<17 {
            long.append(MotionPoint(t: 1 + Double(index) * 1.5, x: 0.4 + (index % 2 == 0 ? 0.04 : -0.04), y: 0.5 + (index % 3 == 0 ? 0.03 : -0.03)))
        }
        let capped = ZoomPlanner.segments(clicks: long, duration: 30)
        expect(capped.count >= 4, "a long session in one place is split, got \(capped.count)")
        expect(capped.allSatisfy { $0.end - $0.start <= ZoomPlanner.maxLength + 1e-9 }, "split zooms respect the cap, got \(capped.map(\.range))")

        let sameSpot = ZoomPlanner.segments(clicks: [MotionPoint(t: 1, x: 0.3, y: 0.3), MotionPoint(t: 3.9, x: 0.32, y: 0.3)], duration: 10)
        expect(sameSpot.count == 1 && close(sameSpot[0].end, 5.9), "clicks in the same place just past the gap share a zoom, got \(sameSpot.map(\.range))")
        let later = ZoomPlanner.segments(clicks: [MotionPoint(t: 1, x: 0.3, y: 0.3), MotionPoint(t: 5, x: 0.32, y: 0.3)], duration: 10)
        expect(later.count == 2 && later[0].end < later[1].start, "a pause zooms out between clicks, got \(later.map(\.range))")
        let jump = ZoomPlanner.segments(clicks: [MotionPoint(t: 1, x: 0.1, y: 0.1), MotionPoint(t: 2.5, x: 0.9, y: 0.9)], duration: 10)
        expect(jump.count == 1 && close(jump[0].start, 2.1), "a quick jump across the screen zooms only where it lands, got \(jump.map(\.range))")

        let keys = (0..<18).map { MotionPoint(t: 2.5 + Double($0) * 0.2, x: 0.31, y: 0.3) }
        let typed = ZoomPlanner.segments(clicks: [MotionPoint(t: 2, x: 0.3, y: 0.3)], activity: keys, duration: 20)
        expect(typed.count == 1 && close(typed[0].end, 7.9), "typing in the clicked area holds the zoom, got \(typed.map(\.range))")
        let elsewhere = keys.map { MotionPoint(t: $0.t, x: 0.9, y: 0.9) }
        let ignored = ZoomPlanner.segments(clicks: [MotionPoint(t: 2, x: 0.3, y: 0.3)], activity: elsewhere, duration: 20)
        expect(ignored.count == 1 && close(ignored[0].end, 4), "activity elsewhere does not hold the zoom, got \(ignored.map(\.range))")
        expect(ZoomPlanner.segments(clicks: [], activity: keys, duration: 20).isEmpty, "activity alone never starts a zoom")

        let plain = [MotionPoint(t: 1, x: 0.1, y: 0.1), MotionPoint(t: 3.5, x: 0.9, y: 0.9)]
        expect(ZoomPlanner.segments(clicks: plain, duration: 12).count == 2, "without pointer data every settled click zooms")
        let aimed = [plain[0], MotionPoint(t: 3.5, x: 0.9, y: 0.9, onTarget: true)]
        let targeted = ZoomPlanner.segments(clicks: aimed, duration: 12)
        expect(targeted.count == 1 && close(targeted[0].start, 3.1), "a click off any target needs a longer stay, got \(targeted.map(\.range))")
        let stayed = ZoomPlanner.segments(clicks: [plain[0], MotionPoint(t: 4.5, x: 0.9, y: 0.9, onTarget: true)], duration: 12)
        expect(stayed.count == 2, "a long stay off target still zooms, got \(stayed.map(\.range))")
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
        let owner = [5.096, 5.713, 5.88, 6.361]
        expect(TypingPlanner.segments(keys: owner, duration: 16.46, excluded: [], zooms: [], rate: 3).isEmpty, "four keys are not typing")
        let five = (0..<5).map { 1 + Double($0) * 0.25 }
        expect(TypingPlanner.segments(keys: five, duration: 30, excluded: [], zooms: [], rate: 3).count == 1, "five quick keys are typing")
        let realistic = [3.0, 3.12, 3.21, 3.4, 3.48, 3.9, 4.05, 5.15, 5.3, 5.41, 5.6, 6.5, 6.62, 6.7]
        let burst = TypingPlanner.segments(keys: realistic, duration: 30, excluded: [], zooms: [], rate: 3)
        expect(burst.count == 1 && close(burst[0].start, 2.85) && close(burst[0].end, 6.85), "pauses up to 1.2 s stay in one burst, got \(burst.map(\.range))")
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

    static func checkWebcamAlignment() {
        let late = WebcamAlignment.offset(webcamStart: 10262.467629958, firstFrame: 10261.259308708, recordingStart: 10261.239922916, logStart: 10261.13952025)
        expect(close(late, 1.2083), "late webcam offset is positive seconds, got \(late)")
        expect(close(WebcamAlignment.offset(webcamStart: nil, firstFrame: 5, recordingStart: nil, logStart: 1), 0), "no webcam start means no offset")
        expect(close(WebcamAlignment.offset(webcamStart: 4, firstFrame: nil, recordingStart: nil, logStart: 5), -1), "falls back to the log start")

        let behind = WebcamAlignment.segments(start: 0, end: 9.57, offset: 1.2, duration: 8.0)
        expect(behind.count == 3, "late webcam holds first frame, plays, holds last frame, got \(behind.count)")
        if behind.count == 3 {
            expect(behind[0].kind == .holdFirst && close(behind[0].at, 0) && close(behind[0].duration, 1.2), "head gap is filled with the first frame")
            expect(behind[1].kind == .media && close(behind[1].at, 1.2) && close(behind[1].source, 0) && close(behind[1].duration, 8.0), "webcam media starts at its offset")
            expect(behind[2].kind == .holdLast && close(behind[2].at, 9.2) && close(behind[2].duration, 0.37), "tail gap is filled with the last frame")
        }

        let ahead = WebcamAlignment.segments(start: 0, end: 5, offset: -2.5, duration: 9)
        expect(ahead == [WebcamAlignment.Segment(kind: .media, at: 0, duration: 5, source: 2.5)], "early webcam trims its head, got \(ahead)")

        let cut = WebcamAlignment.segments(start: 4, end: 6, offset: -2.5, duration: 9)
        expect(cut.count == 1 && close(cut[0].source, 6.5) && close(cut[0].at, 0), "a later piece reads webcam at piece start minus offset")

        let covered = WebcamAlignment.segments(start: 0, end: 3, offset: 1.002, duration: 1.9)
        expect(covered.count == 3 && covered.allSatisfy { $0.duration > 0 }, "holds and media share the piece")
        let joined = covered.reduce(0) { $0 + $1.duration }
        expect(close(joined, 3), "segments cover the whole piece, got \(joined)")

        let tiny = WebcamAlignment.segments(start: 0, end: 4, offset: 0.002, duration: 3.997)
        expect(tiny.count == 1 && tiny[0].kind == .media && close(tiny[0].at, 0) && close(tiny[0].duration, 4), "sub-frame gaps are absorbed into media, got \(tiny)")

        let before = WebcamAlignment.segments(start: 0, end: 1, offset: 3, duration: 5)
        expect(before == [WebcamAlignment.Segment(kind: .holdFirst, at: 0, duration: 1, source: 0)], "piece entirely before the webcam holds its first frame")
        let after = WebcamAlignment.segments(start: 10, end: 11, offset: 0, duration: 5)
        expect(after == [WebcamAlignment.Segment(kind: .holdLast, at: 0, duration: 1, source: 5)], "piece entirely after the webcam holds its last frame")
        expect(WebcamAlignment.segments(start: 0, end: 1, offset: 0, duration: 0).isEmpty, "empty webcam adds nothing")
    }

    static func checkFrameMargin() {
        expect(close(FrameMargin.effective(56, shortSide: 88, proportional: true), 19.6), "88 pt capture uses the floor")
        expect(close(FrameMargin.effective(160, shortSide: 88, proportional: true), 56), "floor scales the slider linearly")
        expect(close(FrameMargin.effective(56, shortSide: 200, proportional: true), 40), "200 pt capture scales by 200/280")
        expect(close(FrameMargin.effective(160, shortSide: 200, proportional: true), 160 * 200 / 280), "200 pt capture at the top of the slider")
        expect(close(FrameMargin.effective(56, shortSide: 800, proportional: true), 56), "large captures are unchanged")
        expect(close(FrameMargin.effective(160, shortSide: 280, proportional: true), 160), "reference size is unchanged")
        expect(close(FrameMargin.effective(56, shortSide: 88, proportional: false), 56), "off keeps the fixed margin")
        expect(close(FrameMargin.effective(0, shortSide: 88, proportional: true), 0), "zero stays zero")
    }

    static func checkPauses() {
        var map = PauseMap()
        expect(map.adjusted(5) == 5 && !map.isPaused, "without pauses time is untouched")
        map.pause(at: 10)
        expect(map.isPaused, "pausing marks the map as paused")
        expect(map.adjusted(9.5) == 9.5, "time before a pause is untouched")
        expect(map.adjusted(10) == nil && map.adjusted(12) == nil, "time inside an open pause is dropped")
        expect(close(map.end(at: 12), 10), "stopping while paused ends at the pause start")
        map.pause(at: 11)
        map.resume(at: 13)
        expect(!map.isPaused, "resuming clears the paused state")
        expect(map.adjusted(11) == nil, "time inside a closed pause is dropped")
        expect(close(map.adjusted(13) ?? -1, 10), "the first instant after a pause continues where it stopped")
        expect(close(map.adjusted(15) ?? -1, 12), "time after a pause shifts back by its length")
        map.resume(at: 20)
        expect(close(map.adjusted(15) ?? -1, 12), "resuming twice changes nothing")
        map.pause(at: 16)
        map.resume(at: 20)
        expect(close(map.adjusted(21) ?? -1, 14), "pauses add up")
        expect(close(map.adjusted(14) ?? -1, 11), "time between two pauses only loses the first")
        expect(close(map.end(at: 22), 15), "stopping after pauses ends on the shifted clock")
        map.pause(at: 19)
        expect(map.adjusted(20.5) == nil && close(map.end(at: 25), 13), "a pause stamped before the last resume starts at that resume")
    }
}
