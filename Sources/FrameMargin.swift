import Foundation

enum FrameMargin {
    static let reference = 280.0
    static let floor = 0.35

    static func factor(shortSide: Double) -> Double {
        guard shortSide.isFinite, shortSide > 0 else { return 1 }
        return min(1, max(floor, shortSide / reference))
    }

    static func effective(_ setting: Double, shortSide: Double, proportional: Bool) -> Double {
        proportional ? setting * factor(shortSide: shortSide) : setting
    }
}
