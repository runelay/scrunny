import CoreGraphics
import Foundation

struct TimeRange: Codable, Equatable {
    var start: Double
    var end: Double

    init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let start = try container.decode(Double.self, forKey: .start)
        let end = try container.decode(Double.self, forKey: .end)
        guard start.isFinite, end.isFinite, end > start else {
            throw DecodingError.dataCorruptedError(forKey: .end, in: container, debugDescription: "empty range")
        }
        self.start = max(0, start)
        self.end = end
    }

    var duration: Double { max(0, end - start) }
    var middle: Double { (start + end) / 2 }

    func contains(_ time: Double) -> Bool {
        time >= start && time < end
    }

    func overlaps(_ other: TimeRange) -> Bool {
        other.end > start && other.start < end
    }

    func subtracting(_ other: TimeRange) -> [TimeRange] {
        guard overlaps(other) else { return [self] }
        var parts: [TimeRange] = []
        if other.start > start {
            parts.append(TimeRange(start: start, end: other.start))
        }
        if other.end < end {
            parts.append(TimeRange(start: other.end, end: end))
        }
        return parts
    }

    static func merged(_ ranges: [TimeRange]) -> [TimeRange] {
        var result: [TimeRange] = []
        for range in ranges.sorted(by: { $0.start < $1.start }) where range.duration > 0 {
            if let last = result.last, range.start <= last.end + 0.0005 {
                result[result.count - 1].end = max(last.end, range.end)
            } else {
                result.append(range)
            }
        }
        return result
    }
}

struct PauseMap: Equatable {
    private struct Gap: Equatable {
        var start: Double
        var end: Double?
    }

    private var gaps: [Gap] = []

    var isPaused: Bool { gaps.last.map { $0.end == nil } ?? false }

    mutating func pause(at time: Double) {
        guard !isPaused else { return }
        gaps.append(Gap(start: max(time, gaps.last?.end ?? time), end: nil))
    }

    mutating func resume(at time: Double) {
        guard isPaused, let last = gaps.indices.last else { return }
        gaps[last].end = max(time, gaps[last].start)
    }

    func adjusted(_ time: Double) -> Double? {
        let mapped = clamped(time)
        return mapped.inside ? nil : mapped.time
    }

    func end(at time: Double) -> Double {
        clamped(time).time
    }

    private func clamped(_ time: Double) -> (time: Double, inside: Bool) {
        var skipped = 0.0
        for gap in gaps where time >= gap.start {
            guard let end = gap.end, time >= end else { return (gap.start - skipped, true) }
            skipped += end - gap.start
        }
        return (time - skipped, false)
    }
}

enum ZoomStyle: String, Codable, CaseIterable, Identifiable {
    case classic, loupe

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .classic: return "arrow.up.left.and.arrow.down.right"
        case .loupe: return "circle.circle"
        }
    }
}

struct ZoomFocus: Codable, Equatable {
    var x: Double
    var y: Double
}

struct ZoomSegment: Codable, Equatable, Identifiable {
    static let scaleRange: ClosedRange<Double> = 1.25...4
    static let defaultScale = 2.0
    static let minimumDuration = 0.5
    static let loupeSizeRange: ClosedRange<Double> = 0.25...0.9
    static let defaultLoupeSize = 0.55

    var id = UUID()
    var start: Double
    var end: Double
    var scale = ZoomSegment.defaultScale
    var isAuto = false
    var style = ZoomStyle.classic
    var loupeSize = ZoomSegment.defaultLoupeSize
    var focus: ZoomFocus?

    private enum CodingKeys: String, CodingKey {
        case id, start, end, scale, isAuto, style, loupeSize, focus
    }

    init(start: Double, end: Double, scale: Double = ZoomSegment.defaultScale, isAuto: Bool = false) {
        self.start = start
        self.end = end
        self.scale = scale
        self.isAuto = isAuto
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        let range = try TimeRange(
            start: container.decode(Double.self, forKey: .start),
            end: container.decode(Double.self, forKey: .end)
        )
        guard range.start.isFinite, range.end.isFinite, range.end - range.start >= ZoomSegment.minimumDuration / 2 else {
            throw DecodingError.dataCorruptedError(forKey: .end, in: container, debugDescription: "short segment")
        }
        start = max(0, range.start)
        end = range.end
        let value = (try? container.decode(Double.self, forKey: .scale)) ?? ZoomSegment.defaultScale
        scale = value.isFinite ? min(max(value, ZoomSegment.scaleRange.lowerBound), ZoomSegment.scaleRange.upperBound) : ZoomSegment.defaultScale
        isAuto = (try? container.decode(Bool.self, forKey: .isAuto)) ?? false
        style = (try? container.decode(ZoomStyle.self, forKey: .style)) ?? .classic
        let size = (try? container.decode(Double.self, forKey: .loupeSize)) ?? ZoomSegment.defaultLoupeSize
        loupeSize = size.isFinite ? min(max(size, ZoomSegment.loupeSizeRange.lowerBound), ZoomSegment.loupeSizeRange.upperBound) : ZoomSegment.defaultLoupeSize
        if let point = try? container.decode(ZoomFocus.self, forKey: .focus), point.x.isFinite, point.y.isFinite {
            focus = ZoomFocus(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(start, forKey: .start)
        try container.encode(end, forKey: .end)
        try container.encode(scale, forKey: .scale)
        try container.encode(isAuto, forKey: .isAuto)
        if style != .classic {
            try container.encode(style, forKey: .style)
            try container.encode(loupeSize, forKey: .loupeSize)
        }
        try container.encodeIfPresent(focus, forKey: .focus)
    }

    var range: TimeRange { TimeRange(start: start, end: end) }
}

struct SpeedSegment: Codable, Equatable, Identifiable {
    static let rateRange: ClosedRange<Double> = 1.25...8
    static let defaultRate = 3.0
    static let minimumDuration = 0.3

    var id = UUID()
    var start: Double
    var end: Double
    var rate = SpeedSegment.defaultRate
    var isAuto = false

    init(start: Double, end: Double, rate: Double = SpeedSegment.defaultRate, isAuto: Bool = false) {
        self.start = start
        self.end = end
        self.rate = Self.clamp(rate)
        self.isAuto = isAuto
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        let range = try TimeRange(
            start: container.decode(Double.self, forKey: .start),
            end: container.decode(Double.self, forKey: .end)
        )
        guard range.duration >= SpeedSegment.minimumDuration / 2 else {
            throw DecodingError.dataCorruptedError(forKey: .end, in: container, debugDescription: "short segment")
        }
        start = range.start
        end = range.end
        rate = Self.clamp((try? container.decode(Double.self, forKey: .rate)) ?? SpeedSegment.defaultRate)
        isAuto = (try? container.decode(Bool.self, forKey: .isAuto)) ?? false
    }

    var range: TimeRange { TimeRange(start: start, end: end) }

    static func clamp(_ rate: Double) -> Double {
        rate.isFinite ? min(max(rate, rateRange.lowerBound), rateRange.upperBound) : defaultRate
    }

    static func label(_ rate: Double) -> String {
        let rounded = (rate * 10).rounded() / 10
        return rounded == rounded.rounded() ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }
}

enum TypingPlanner {
    static let maxGap = 1.2
    static let minimumKeys = 5
    static let minimumDuration = 0.8
    static let padding = 0.15
    static let mergeGap = 0.5
    static let transitionGuard = 0.3

    static func segments(keys: [Double], duration: Double, excluded: [TimeRange], zooms: [ZoomSegment], rate: Double) -> [SpeedSegment] {
        let times = keys.filter { $0.isFinite && $0 >= 0 && $0 <= duration }.sorted()
        var runs: [[Double]] = []
        for time in times {
            if let last = runs.last?.last, time - last <= maxGap {
                runs[runs.count - 1].append(time)
            } else {
                runs.append([time])
            }
        }
        var ranges: [TimeRange] = []
        for run in runs {
            guard run.count >= minimumKeys, let first = run.first, let last = run.last, last - first >= minimumDuration else { continue }
            let range = TimeRange(start: max(0, first - padding), end: min(duration, last + padding))
            if let previous = ranges.last, range.start - previous.end < mergeGap {
                ranges[ranges.count - 1].end = max(previous.end, range.end)
            } else {
                ranges.append(range)
            }
        }
        let transitions = zooms.flatMap { [TimeRange(start: $0.start, end: $0.start + transitionGuard), TimeRange(start: $0.end, end: $0.end + transitionGuard)] }
        for blocked in TimeRange.merged(excluded + transitions) {
            ranges = ranges.flatMap { $0.subtracting(blocked) }
        }
        return ranges
            .filter { $0.duration >= SpeedSegment.minimumDuration }
            .map { SpeedSegment(start: $0.start, end: $0.end, rate: rate, isAuto: true) }
    }
}

enum CursorKind: String, CaseIterable {
    case arrow, ibeam, pointingHand, openHand, closedHand, crosshair, resizeLeftRight, resizeUpDown, other
}

struct MotionPoint: Equatable {
    var t: Double
    var x: Double
    var y: Double
    var onTarget = false
}

struct MotionMove: Equatable {
    var t: Double
    var x: Double
    var y: Double
    var kind: CursorKind
}

struct KeyStroke: Equatable {
    var t: Double
    var key: String
    var keys: String
    var modifiers: [String]
}

struct KeystrokePill: Equatable {
    var start: Double
    var end: Double
    var text: String
    var fadesIn = true
    var fadesOut = true

    func opacity(at time: Double) -> Double {
        guard time >= start, time < end else { return 0 }
        let rise = fadesIn ? min(1, (time - start) / 0.12) : 1
        let fall = fadesOut ? min(1, (end - time) / 0.22) : 1
        return max(0, min(rise, fall))
    }
}

enum Spring {
    static func step(_ value: inout Double, _ velocity: inout Double, target: Double, omega: Double, dt: Double) {
        let offset = value - target
        let decay = exp(-omega * dt)
        let blend = velocity + omega * offset
        value = target + (offset + blend * dt) * decay
        velocity = (velocity - omega * blend * dt) * decay
    }
}

enum Search {
    static func lastIndex(_ times: [Double], atOrBefore time: Double) -> Int? {
        var low = 0
        var high = times.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if times[mid] <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }
}

struct SampledTrack {
    let step: Double
    let xs: [Double]
    let ys: [Double]

    static func spring(duration: Double, step: Double, omega: Double, target: (Double) -> CGPoint) -> SampledTrack {
        let count = max(2, Int((duration / step).rounded(.up)) + 2)
        let substeps = 2
        let dt = step / Double(substeps)
        let origin = target(0)
        var x = Double(origin.x)
        var y = Double(origin.y)
        var vx = 0.0
        var vy = 0.0
        var xs: [Double] = []
        var ys: [Double] = []
        xs.reserveCapacity(count)
        ys.reserveCapacity(count)
        for index in 0..<count {
            xs.append(x)
            ys.append(y)
            for sub in 1...substeps {
                let goal = target(Double(index) * step + Double(sub) * dt)
                Spring.step(&x, &vx, target: Double(goal.x), omega: omega, dt: dt)
                Spring.step(&y, &vy, target: Double(goal.y), omega: omega, dt: dt)
            }
        }
        return SampledTrack(step: step, xs: xs, ys: ys)
    }

    func point(at time: Double) -> CGPoint {
        guard !xs.isEmpty else { return .zero }
        let position = max(0, time) / step
        let index = min(Int(position), xs.count - 1)
        let next = min(index + 1, xs.count - 1)
        let fraction = min(1, position - Double(index))
        return CGPoint(
            x: xs[index] + (xs[next] - xs[index]) * fraction,
            y: ys[index] + (ys[next] - ys[index]) * fraction
        )
    }
}

struct CursorTrack {
    static let smoothing = 18.0
    static let rippleDuration = 0.55
    static let pressDuration = 0.36

    let moves: [MotionMove]
    let clicks: [MotionPoint]
    private let moveTimes: [Double]
    private let clickTimes: [Double]
    private let activity: [Double]
    private let smooth: SampledTrack

    init?(moves: [MotionMove], clicks: [MotionPoint], duration: Double) {
        var sorted = moves.sorted { $0.t < $1.t }
        let clicks = clicks.sorted { $0.t < $1.t }
        if sorted.isEmpty {
            sorted = clicks.map { MotionMove(t: $0.t, x: $0.x, y: $0.y, kind: .arrow) }
        }
        guard !sorted.isEmpty else { return nil }
        self.moves = sorted
        self.clicks = clicks
        moveTimes = sorted.map(\.t)
        clickTimes = clicks.map(\.t)
        activity = (moveTimes + clickTimes).sorted()
        let end = max(duration, sorted.last?.t ?? 0) + 0.5
        let rawMoves = sorted
        let rawTimes = moveTimes
        smooth = SampledTrack.spring(duration: end, step: 1.0 / 120, omega: Self.smoothing) { time in
            Self.raw(rawMoves, times: rawTimes, at: time)
        }
    }

    private static func raw(_ moves: [MotionMove], times: [Double], at time: Double) -> CGPoint {
        guard let index = Search.lastIndex(times, atOrBefore: time) else {
            return CGPoint(x: moves[0].x, y: moves[0].y)
        }
        let current = moves[index]
        guard index + 1 < moves.count else { return CGPoint(x: current.x, y: current.y) }
        let next = moves[index + 1]
        let gap = next.t - current.t
        let ramp = min(max(gap, 0.0001), 1.0 / 60)
        let fraction = min(1, max(0, (time - (next.t - ramp)) / ramp))
        return CGPoint(x: current.x + (next.x - current.x) * fraction, y: current.y + (next.y - current.y) * fraction)
    }

    func position(at time: Double, smooth smoothed: Bool) -> CGPoint {
        smoothed ? smooth.point(at: time) : Self.raw(moves, times: moveTimes, at: time)
    }

    func velocity(at time: Double, smooth smoothed: Bool) -> CGVector {
        let step = 1.0 / 120
        let a = position(at: time - step, smooth: smoothed)
        let b = position(at: time, smooth: smoothed)
        return CGVector(dx: (b.x - a.x) / step, dy: (b.y - a.y) / step)
    }

    func kind(at time: Double) -> CursorKind {
        moves[Search.lastIndex(moveTimes, atOrBefore: time) ?? 0].kind
    }

    func visibility(at time: Double, idleDelay: Double?) -> Double {
        guard let idleDelay, !activity.isEmpty else { return 1 }
        let index = Search.lastIndex(activity, atOrBefore: time)
        let previous = index.map { activity[$0] } ?? 0
        var value = 1 - min(1, max(0, (time - previous - idleDelay) / 0.35))
        let nextIndex = index.map { $0 + 1 } ?? 0
        if value < 1, nextIndex < activity.count {
            let ahead = activity[nextIndex] - time
            if ahead < 0.12 {
                value = max(value, 1 - ahead / 0.12)
            }
        }
        return value
    }

    func pressScale(at time: Double) -> Double {
        var scale = 1.0
        let upper = Search.lastIndex(clickTimes, atOrBefore: time + 0.04) ?? -1
        var index = upper
        while index >= 0, time - clickTimes[index] <= Self.pressDuration {
            let progress = (time - clickTimes[index] + 0.04) / Self.pressDuration
            if progress >= 0, progress <= 1 {
                scale = min(scale, 1 - 0.18 * sin(.pi * progress))
            }
            index -= 1
        }
        return scale
    }

    func ripples(at time: Double) -> [(point: MotionPoint, progress: Double)] {
        guard let upper = Search.lastIndex(clickTimes, atOrBefore: time) else { return [] }
        var result: [(MotionPoint, Double)] = []
        var index = upper
        while index >= 0, time - clickTimes[index] <= Self.rippleDuration {
            result.append((clicks[index], (time - clickTimes[index]) / Self.rippleDuration))
            index -= 1
        }
        return result
    }
}

struct RecordingLayout: Equatable {
    var canvas: CGSize
    var screen: CGRect

    static func make(video: CGSize, padding: Double, ratio: Double?) -> RecordingLayout {
        let width = max(2, Double(video.width))
        let height = max(2, Double(video.height))
        let inner = CGSize(width: width + padding * 2, height: height + padding * 2)
        var canvas = inner
        if let ratio, ratio > 0 {
            let canvasWidth = max(Double(inner.width), Double(inner.height) * ratio)
            canvas = CGSize(width: canvasWidth, height: canvasWidth / ratio)
        }
        let screen = CGRect(
            x: (Double(canvas.width) - width) / 2,
            y: (Double(canvas.height) - height) / 2,
            width: width,
            height: height
        )
        return RecordingLayout(canvas: canvas, screen: screen)
    }

    func size(shortSide: Double) -> CGSize {
        scaled(shortSide / max(1, Double(min(canvas.width, canvas.height))))
    }

    func size(longSide: Double) -> CGSize {
        scaled(longSide / max(1, Double(max(canvas.width, canvas.height))))
    }

    private func scaled(_ factor: Double) -> CGSize {
        CGSize(width: Self.even(Double(canvas.width) * factor), height: Self.even(Double(canvas.height) * factor))
    }

    static func even(_ value: Double) -> Double {
        max(2, (value / 2).rounded() * 2)
    }

    func canvasPoint(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: Double(screen.minX) + x * Double(screen.width), y: Double(screen.minY) + y * Double(screen.height))
    }
}

struct CameraFrame: Equatable {
    var scale: Double
    var x: Double
    var y: Double
}

struct CameraVelocity: Equatable {
    static let zero = CameraVelocity(scale: 0, x: 0, y: 0)

    var scale: Double
    var x: Double
    var y: Double
}

struct CameraTrack {
    static let omega = 6.2
    static let panOmega = 7.5
    static let step = 1.0 / 120
    static let deadZone = 0.3

    static let loupeOmega = 11.0
    static let loupeDamping = 0.62
    static let loupeFollow = 14.0

    let frames: [CameraFrame]
    let loupes: [LoupeFrame]
    let home: CameraFrame

    init(segments: [ZoomSegment], cursor: CursorTrack?, layout: RecordingLayout, duration: Double) {
        let width = Double(layout.canvas.width)
        let height = Double(layout.canvas.height)
        home = CameraFrame(scale: 1, x: width / 2, y: height / 2)
        let valid = segments.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        loupes = Self.loupeFrames(valid.filter { $0.style == .loupe }, cursor: cursor, layout: layout, duration: duration)
        let sorted = valid.filter { $0.style != .loupe }
        guard !sorted.isEmpty else {
            frames = []
            return
        }
        let count = max(2, Int((max(duration, 0) / Self.step).rounded(.up)) + 2)
        let substeps = 2
        let dt = Self.step / Double(substeps)
        var logScale = 0.0
        var logVelocity = 0.0
        var x = home.x
        var y = home.y
        var vx = 0.0
        var vy = 0.0
        var focus = CGPoint(x: home.x, y: home.y)
        var activeID: UUID?
        var frames: [CameraFrame] = []
        frames.reserveCapacity(count)
        let home = self.home
        for index in 0..<count {
            let scale = max(1, exp(logScale))
            frames.append(Self.clamped(CameraFrame(scale: scale, x: x, y: y), width: width, height: height))
            for sub in 1...substeps {
                let time = Double(index) * Self.step + Double(sub) * dt
                var active: ZoomSegment?
                for segment in sorted {
                    if segment.start > time { break }
                    if time < segment.end { active = segment }
                }
                var goal = home
                if let active {
                    let view = CGSize(width: width / active.scale, height: height / active.scale)
                    if let manual = active.focus {
                        activeID = active.id
                        focus = layout.canvasPoint(manual.x, manual.y)
                    } else if activeID != active.id {
                        activeID = active.id
                        focus = Self.initialFocus(active, cursor: cursor, layout: layout)
                    } else if let cursor {
                        let point = cursor.position(at: time, smooth: true)
                        focus = Self.follow(focus, layout.canvasPoint(Double(point.x), Double(point.y)), view: view)
                    }
                    focus = Self.clampFocus(focus, view: view, layout: layout)
                    goal = CameraFrame(scale: active.scale, x: Double(focus.x), y: Double(focus.y))
                } else {
                    activeID = nil
                }
                Spring.step(&logScale, &logVelocity, target: log(goal.scale), omega: Self.omega, dt: dt)
                Spring.step(&x, &vx, target: goal.x, omega: Self.panOmega, dt: dt)
                Spring.step(&y, &vy, target: goal.y, omega: Self.panOmega, dt: dt)
            }
        }
        self.frames = frames
    }

    private static func loupeFrames(_ segments: [ZoomSegment], cursor: CursorTrack?, layout: RecordingLayout, duration: Double) -> [LoupeFrame] {
        guard !segments.isEmpty else { return [] }
        let count = max(2, Int((max(duration, 0) / step).rounded(.up)) + 2)
        let substeps = 4
        let dt = step / Double(substeps)
        let stiffness = loupeOmega * loupeOmega
        let damping = 2 * loupeDamping * loupeOmega
        var amount = 0.0
        var amountVelocity = 0.0
        var x = Double(layout.screen.midX)
        var y = Double(layout.screen.midY)
        var vx = 0.0
        var vy = 0.0
        var scale = segments[0].scale
        var size = segments[0].loupeSize
        var frames: [LoupeFrame] = []
        frames.reserveCapacity(count)
        for index in 0..<count {
            frames.append(LoupeFrame(amount: max(0, amount), x: x, y: y, scale: scale, size: size))
            for sub in 1...substeps {
                let time = Double(index) * step + Double(sub) * dt
                var active: ZoomSegment?
                for segment in segments {
                    if segment.start > time { break }
                    if time < segment.end { active = segment }
                }
                if let active {
                    var goal = CGPoint(x: layout.screen.midX, y: layout.screen.midY)
                    if let manual = active.focus {
                        goal = layout.canvasPoint(manual.x, manual.y)
                    } else if let cursor {
                        let point = cursor.position(at: time, smooth: true)
                        goal = layout.canvasPoint(min(max(Double(point.x), 0), 1), min(max(Double(point.y), 0), 1))
                    }
                    if amount < 0.02 {
                        x = Double(goal.x)
                        y = Double(goal.y)
                        vx = 0
                        vy = 0
                    } else {
                        Spring.step(&x, &vx, target: Double(goal.x), omega: loupeFollow, dt: dt)
                        Spring.step(&y, &vy, target: Double(goal.y), omega: loupeFollow, dt: dt)
                    }
                    scale += (active.scale - scale) * min(1, dt * 12)
                    size += (active.loupeSize - size) * min(1, dt * 12)
                }
                let target = active == nil ? 0.0 : 1.0
                amountVelocity += (-stiffness * (amount - target) - damping * amountVelocity) * dt
                amount += amountVelocity * dt
            }
        }
        return frames
    }

    func loupe(at time: Double) -> LoupeFrame {
        guard !loupes.isEmpty else { return .none }
        let position = max(0, time) / Self.step
        let index = min(Int(position), loupes.count - 1)
        let next = min(index + 1, loupes.count - 1)
        let fraction = min(1, position - Double(index))
        let a = loupes[index]
        let b = loupes[next]
        return LoupeFrame(
            amount: a.amount + (b.amount - a.amount) * fraction,
            x: a.x + (b.x - a.x) * fraction,
            y: a.y + (b.y - a.y) * fraction,
            scale: a.scale + (b.scale - a.scale) * fraction,
            size: a.size + (b.size - a.size) * fraction
        )
    }

    func frame(at time: Double) -> CameraFrame {
        guard !frames.isEmpty else { return home }
        let position = max(0, time) / Self.step
        let index = min(Int(position), frames.count - 1)
        let next = min(index + 1, frames.count - 1)
        let fraction = min(1, position - Double(index))
        let a = frames[index]
        let b = frames[next]
        return CameraFrame(
            scale: a.scale + (b.scale - a.scale) * fraction,
            x: a.x + (b.x - a.x) * fraction,
            y: a.y + (b.y - a.y) * fraction
        )
    }

    func velocity(at time: Double) -> CameraVelocity {
        guard frames.count > 1 else { return .zero }
        let index = min(Int(max(0, time) / Self.step), frames.count - 2)
        let a = frames[index]
        let b = frames[index + 1]
        return CameraVelocity(
            scale: (log(b.scale) - log(a.scale)) / Self.step,
            x: (b.x - a.x) / Self.step,
            y: (b.y - a.y) / Self.step
        )
    }

    static func clamped(_ frame: CameraFrame, width: Double, height: Double) -> CameraFrame {
        let halfWidth = width / (2 * frame.scale)
        let halfHeight = height / (2 * frame.scale)
        return CameraFrame(
            scale: frame.scale,
            x: min(max(frame.x, halfWidth), width - halfWidth),
            y: min(max(frame.y, halfHeight), height - halfHeight)
        )
    }

    static func initialFocus(_ segment: ZoomSegment, cursor: CursorTrack?, layout: RecordingLayout) -> CGPoint {
        if let click = cursor?.clicks.first(where: { $0.t >= segment.start && $0.t < segment.end && (0...1).contains($0.x) && (0...1).contains($0.y) }) {
            return layout.canvasPoint(click.x, click.y)
        }
        if let cursor {
            let point = cursor.position(at: segment.start + min(0.6, (segment.end - segment.start) / 2), smooth: true)
            return layout.canvasPoint(Double(point.x), Double(point.y))
        }
        return CGPoint(x: layout.screen.midX, y: layout.screen.midY)
    }

    static func follow(_ focus: CGPoint, _ point: CGPoint, view: CGSize) -> CGPoint {
        let halfWidth = view.width / 2 * deadZone
        let halfHeight = view.height / 2 * deadZone
        var result = focus
        if point.x < focus.x - halfWidth {
            result.x = point.x + halfWidth
        } else if point.x > focus.x + halfWidth {
            result.x = point.x - halfWidth
        }
        if point.y < focus.y - halfHeight {
            result.y = point.y + halfHeight
        } else if point.y > focus.y + halfHeight {
            result.y = point.y - halfHeight
        }
        return result
    }

    static func clampFocus(_ focus: CGPoint, view: CGSize, layout: RecordingLayout) -> CGPoint {
        let screen = layout.screen
        let x = view.width <= screen.width
            ? min(max(focus.x, screen.minX + view.width / 2), screen.maxX - view.width / 2)
            : screen.midX
        let y = view.height <= screen.height
            ? min(max(focus.y, screen.minY + view.height / 2), screen.maxY - view.height / 2)
            : screen.midY
        return CGPoint(x: x, y: y)
    }
}

struct LoupeFrame: Equatable {
    static let none = LoupeFrame(amount: 0, x: 0, y: 0, scale: 1, size: 0)

    var amount: Double
    var x: Double
    var y: Double
    var scale: Double
    var size: Double
}

enum ZoomPlanner {
    static let lead = 0.4
    static let hold = 2.0
    static let clusterGap = 2.5
    static let areaFraction = 0.6
    static let maxLength = 8.0
    static let minimumGap = 0.8
    static let minimumLength = 1.0
    static let panLead = 1.0
    static let minimumDwell = 1.2
    static let untargetedDwell = 2.0

    private struct Cluster {
        var first: Double
        var last: Double
        var minX: Double
        var maxX: Double
        var minY: Double
        var maxY: Double
        var left: Double?
        var onTarget: Bool

        init(_ point: MotionPoint) {
            onTarget = point.onTarget
            first = point.t
            last = point.t
            minX = point.x
            maxX = point.x
            minY = point.y
            maxY = point.y
        }

        func fits(_ other: Cluster, span: Double) -> Bool {
            max(maxX, other.maxX) - min(minX, other.minX) <= span && max(maxY, other.maxY) - min(minY, other.minY) <= span
        }

        mutating func absorb(_ other: Cluster) {
            onTarget = onTarget || other.onTarget
            first = min(first, other.first)
            last = max(last, other.last)
            minX = min(minX, other.minX)
            maxX = max(maxX, other.maxX)
            minY = min(minY, other.minY)
            maxY = max(maxY, other.maxY)
        }
    }

    static func segments(clicks: [MotionPoint], activity: [MotionPoint] = [], scrolls: [MotionPoint] = [], duration: Double, scale: Double = ZoomSegment.defaultScale) -> [ZoomSegment] {
        let span = areaFraction / max(scale, 1)
        let valid: (MotionPoint) -> Bool = { point in
            point.t.isFinite && point.t >= 0 && point.t <= duration && (0...1).contains(point.x) && (0...1).contains(point.y)
        }
        let events = (clicks.filter(valid).map { (point: $0, isClick: true, leaves: true) }
            + scrolls.filter(valid).map { (point: $0, isClick: false, leaves: false) }
            + activity.filter(valid).map { (point: $0, isClick: false, leaves: false) })
            .sorted { $0.point.t < $1.point.t }
        var clusters: [Cluster] = []
        let usesTargets = clicks.contains { $0.onTarget }
        for (point, isClick, leaves) in events {
            var single = Cluster(point)
            if !leaves {
                single.onTarget = true
            }
            if var current = clusters.last, point.t - current.last <= clusterGap, current.fits(single, span: span) {
                if point.t - current.first + lead + hold <= maxLength {
                    current.absorb(single)
                    clusters[clusters.count - 1] = current
                } else {
                    clusters[clusters.count - 1].left = point.t
                    clusters.append(single)
                }
            } else {
                if leaves, let last = clusters.indices.last, clusters[last].left == nil {
                    clusters[last].left = point.t
                }
                if isClick {
                    clusters.append(single)
                }
            }
        }
        let settled = clusters.filter { cluster in
            let needed = usesTargets && !cluster.onTarget ? untargetedDwell : minimumDwell
            return cluster.left.map { $0 - cluster.first >= needed } ?? true
        }
        var planned: [(range: TimeRange, cluster: Cluster)] = []
        for cluster in settled {
            var range = TimeRange(start: max(0, cluster.first - lead), end: min(duration, cluster.last + hold))
            guard range.end > range.start else { continue }
            guard var previous = planned.last, range.start - previous.range.end < minimumGap else {
                planned.append((range, cluster))
                continue
            }
            let joined = TimeRange(start: previous.range.start, end: max(previous.range.end, range.end))
            if previous.cluster.fits(cluster, span: span), joined.duration <= maxLength {
                previous.range = joined
                previous.cluster.absorb(cluster)
                planned[planned.count - 1] = previous
                continue
            }
            let boundary = range.start >= previous.range.end
                ? previous.range.end
                : max(cluster.first - panLead, (previous.cluster.last + cluster.first) / 2)
            if boundary - previous.range.start < minimumLength {
                previous.range = TimeRange(start: previous.range.start, end: max(previous.range.end, range.end))
                previous.cluster.absorb(cluster)
                planned[planned.count - 1] = previous
                continue
            }
            planned[planned.count - 1].range.end = boundary
            range.start = boundary
            planned.append((range, cluster))
        }
        return planned
            .filter { $0.range.duration >= ZoomSegment.minimumDuration }
            .map { ZoomSegment(start: $0.range.start, end: $0.range.end, scale: scale, isAuto: true) }
    }
}

struct TimeMap: Equatable {
    struct Piece: Equatable {
        let start: Double
        let end: Double
        let offset: Double
        var rate = 1.0

        var length: Double { (end - start) / rate }
    }

    static let minimumPiece = 1.0 / 30

    let pieces: [Piece]
    let duration: Double
    let sourceDuration: Double

    init(duration total: Double, trim: TimeRange?, cuts: [TimeRange], speeds: [SpeedSegment] = []) {
        let total = max(0, total)
        let lower = min(max(0, trim?.start ?? 0), total)
        let upper = max(lower, min(trim?.end ?? total, total))
        var kept = [TimeRange(start: lower, end: upper)]
        for cut in TimeRange.merged(cuts) {
            kept = kept.flatMap { $0.subtracting(cut) }
        }
        kept = kept.filter { $0.duration >= Self.minimumPiece }
        if kept.isEmpty {
            kept = [TimeRange(start: lower, end: min(total, max(upper, lower + Self.minimumPiece)))]
        }
        let speeds = Self.sanitized(speeds)
        var offset = 0.0
        var pieces: [Piece] = []
        for range in kept {
            for (part, rate) in Self.split(range, by: speeds) {
                let piece = Piece(start: part.start, end: part.end, offset: offset, rate: rate)
                pieces.append(piece)
                offset += piece.length
            }
        }
        self.pieces = pieces
        duration = offset
        sourceDuration = kept.reduce(0) { $0 + $1.duration }
    }

    private static func sanitized(_ speeds: [SpeedSegment]) -> [SpeedSegment] {
        var result: [SpeedSegment] = []
        for segment in speeds.sorted(by: { $0.start < $1.start }) where segment.rate.isFinite && abs(segment.rate - 1) > 0.001 {
            var segment = segment
            segment.rate = SpeedSegment.clamp(segment.rate)
            if let last = result.last {
                segment.start = max(segment.start, last.end)
            }
            if segment.end - segment.start >= minimumPiece {
                result.append(segment)
            }
        }
        return result
    }

    private static func split(_ range: TimeRange, by speeds: [SpeedSegment]) -> [(TimeRange, Double)] {
        var spans: [(start: Double, end: Double, rate: Double)] = []
        for segment in speeds where segment.end > range.start && segment.start < range.end {
            var start = max(segment.start, range.start)
            var end = min(segment.end, range.end)
            if start - range.start < minimumPiece { start = range.start }
            if range.end - end < minimumPiece { end = range.end }
            if let last = spans.last, start - last.end < minimumPiece {
                if last.rate == segment.rate {
                    spans[spans.count - 1].end = end
                    continue
                }
                start = last.end
            }
            guard end - start >= minimumPiece else { continue }
            spans.append((start, end, segment.rate))
        }
        var parts: [(TimeRange, Double)] = []
        var cursor = range.start
        for span in spans {
            if span.start > cursor {
                parts.append((TimeRange(start: cursor, end: span.start), 1))
            }
            parts.append((TimeRange(start: span.start, end: span.end), span.rate))
            cursor = span.end
        }
        if range.end > cursor {
            parts.append((TimeRange(start: cursor, end: range.end), 1))
        }
        return parts
    }

    var kept: [TimeRange] {
        TimeRange.merged(pieces.map { TimeRange(start: $0.start, end: $0.end) })
    }

    var isSpedUp: Bool {
        pieces.contains { $0.rate != 1 }
    }

    func source(at output: Double) -> Double {
        guard let first = pieces.first else { return output }
        for piece in pieces.reversed() where output >= piece.offset {
            return min(piece.end, piece.start + (output - piece.offset) * piece.rate)
        }
        return first.start
    }

    func output(at source: Double) -> Double {
        for piece in pieces {
            if source < piece.start { return piece.offset }
            if source <= piece.end { return piece.offset + (source - piece.start) / piece.rate }
        }
        return duration
    }

    func rate(at output: Double) -> Double {
        pieces.last(where: { output >= $0.offset })?.rate ?? 1
    }

    func isKept(_ source: Double) -> Bool {
        pieces.contains { source >= $0.start && source < $0.end }
    }
}

enum KeystrokePlanner {
    static let shortcutHold = 1.4
    static let typingHold = 1.4
    static let typingGap = 1.2
    static let typingLimit = 28
    static let specials: Set<String> = ["↩", "⇥", "␣", "⌫", "⌦", "⎋", "←", "→", "↓", "↑", "↖", "↘", "⇞", "⇟"]

    static func pills(_ strokes: [KeyStroke]) -> [KeystrokePill] {
        var pills: [KeystrokePill] = []
        var buffer = ""
        var lastTyping: Double?
        for stroke in strokes.sorted(by: { $0.t < $1.t }) {
            let modifiers = Set(stroke.modifiers)
            let textual = modifiers.isSubset(of: ["shift"])
                && ((stroke.key.count == 1 && !specials.contains(stroke.key)) || stroke.key == "␣")
            let continuing = lastTyping.map { stroke.t - $0 <= typingGap } ?? false
            let erasing = modifiers.isEmpty && stroke.key == "⌫" && continuing
            if textual || erasing {
                if !continuing {
                    buffer = ""
                }
                if erasing {
                    if !buffer.isEmpty { buffer.removeLast() }
                } else if stroke.key == "␣" {
                    buffer += " "
                } else {
                    buffer += modifiers.contains("shift") ? stroke.key : stroke.key.lowercased()
                }
                lastTyping = stroke.t
                let text = String(buffer.suffix(typingLimit))
                push(&pills, KeystrokePill(start: stroke.t, end: stroke.t + typingHold, text: text.isEmpty ? "⌫" : text))
            } else {
                lastTyping = nil
                buffer = ""
                push(&pills, KeystrokePill(start: stroke.t, end: stroke.t + shortcutHold, text: stroke.keys))
            }
        }
        return pills.filter { $0.end > $0.start }
    }

    private static func push(_ pills: inout [KeystrokePill], _ pill: KeystrokePill) {
        var pill = pill
        if let last = pills.last, last.end > pill.start {
            pills[pills.count - 1].end = pill.start
            pills[pills.count - 1].fadesOut = false
            pill.fadesIn = false
        }
        pills.append(pill)
    }

    static func active(_ pills: [KeystrokePill], at time: Double) -> KeystrokePill? {
        var low = 0
        var high = pills.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if pills[mid].start <= time {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard let found, pills[found].end > time else { return nil }
        return pills[found]
    }
}

enum WebcamAlignment {
    enum Kind: Equatable {
        case holdFirst, media, holdLast
    }

    struct Segment: Equatable {
        let kind: Kind
        let at: Double
        let duration: Double
        let source: Double
    }

    static func offset(webcamStart: Double?, firstFrame: Double?, recordingStart: Double?, logStart: Double) -> Double {
        guard let webcamStart else { return 0 }
        let value = webcamStart - (firstFrame ?? recordingStart ?? logStart)
        return value.isFinite ? value : 0
    }

    static func segments(start: Double, end: Double, offset: Double, duration: Double, minimum: Double = 1.0 / 240) -> [Segment] {
        guard end - start >= minimum, duration > 0, offset.isFinite else { return [] }
        var first = min(max(offset, start), end)
        var last = min(max(offset + duration, first), end)
        if first - start < minimum { first = start }
        if end - last < minimum { last = end }
        var result: [Segment] = []
        if first > start {
            result.append(Segment(kind: .holdFirst, at: 0, duration: first - start, source: 0))
        }
        if last - first >= minimum {
            result.append(Segment(kind: .media, at: first - start, duration: last - first, source: max(0, first - offset)))
        }
        if end > last {
            result.append(Segment(kind: .holdLast, at: last - start, duration: end - last, source: duration))
        }
        return result
    }
}
