import AppKit

enum Tool: String, CaseIterable, Identifiable {
    case select, arrow, rectangle, ellipse, pen, highlighter, text, step, pixelate, position

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .pen: return "scribble"
        case .highlighter: return "highlighter"
        case .text: return "textformat"
        case .step: return "1.circle"
        case .pixelate: return "checkerboard.rectangle"
        case .position: return "arrow.up.and.down.and.arrow.left.and.right"
        }
    }

    var title: String {
        switch self {
        case .select: return L10n.tr("annotation.tool.select")
        case .arrow: return L10n.tr("annotation.tool.arrow")
        case .rectangle: return L10n.tr("annotation.tool.rectangle")
        case .ellipse: return L10n.tr("annotation.tool.ellipse")
        case .pen: return L10n.tr("annotation.tool.pen")
        case .highlighter: return L10n.tr("annotation.tool.highlighter")
        case .text: return L10n.tr("annotation.tool.text")
        case .step: return L10n.tr("annotation.tool.step")
        case .pixelate: return L10n.tr("annotation.tool.pixelate")
        case .position: return L10n.tr("annotation.tool.position")
        }
    }

    var shortcut: String {
        switch self {
        case .select: return "v"
        case .arrow: return "a"
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .pen: return "p"
        case .highlighter: return "h"
        case .text: return "t"
        case .step: return "n"
        case .pixelate: return "b"
        case .position: return "m"
        }
    }

    var annotationKind: AnnotationKind? {
        switch self {
        case .select, .position: return nil
        case .arrow: return .arrow
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .pen: return .pen
        case .highlighter: return .highlighter
        case .text: return .text
        case .step: return .step
        case .pixelate: return .pixelate
        }
    }
}

enum PaletteColor: String, CaseIterable, Identifiable {
    case red, yellow, green, blue, white, black

    var id: String { rawValue }

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1)
        case .yellow: return NSColor(srgbRed: 1.0, green: 0.8, blue: 0.0, alpha: 1)
        case .green: return NSColor(srgbRed: 0.2, green: 0.78, blue: 0.35, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1)
        case .white: return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black: return NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1)
        }
    }

    var title: String {
        switch self {
        case .red: return L10n.tr("annotation.color.red")
        case .yellow: return L10n.tr("annotation.color.yellow")
        case .green: return L10n.tr("annotation.color.green")
        case .blue: return L10n.tr("annotation.color.blue")
        case .white: return L10n.tr("annotation.color.white")
        case .black: return L10n.tr("annotation.color.black")
        }
    }

    var shortcut: String {
        switch self {
        case .red: return "1"
        case .yellow: return "2"
        case .green: return "3"
        case .blue: return "4"
        case .white: return "5"
        case .black: return "6"
        }
    }
}

enum StrokeSize: Int, CaseIterable, Identifiable {
    case small, medium, large

    var id: Int { rawValue }

    var lineWidth: CGFloat {
        switch self {
        case .small: return 3
        case .medium: return 6
        case .large: return 10
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: return 18
        case .medium: return 28
        case .large: return 44
        }
    }

    var dotSize: CGFloat {
        switch self {
        case .small: return 5
        case .medium: return 8
        case .large: return 12
        }
    }

    var title: String {
        switch self {
        case .small: return L10n.tr("annotation.size.small")
        case .medium: return L10n.tr("annotation.size.medium")
        case .large: return L10n.tr("annotation.size.large")
        }
    }
}

enum AnnotationKind: String, Codable {
    case arrow, rectangle, ellipse, pen, highlighter, text, pixelate, step
}

struct Annotation: Identifiable, Equatable, Codable {
    var id = UUID()
    var kind: AnnotationKind
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var color: NSColor
    var lineWidth: CGFloat
    var text: String = ""
    var fontSize: CGFloat = 0
    var note: String = ""

    private enum CodingKeys: String, CodingKey {
        case kind, start, end, points, color, lineWidth, text, fontSize, note
    }

    init(
        kind: AnnotationKind,
        start: CGPoint,
        end: CGPoint,
        points: [CGPoint] = [],
        color: NSColor,
        lineWidth: CGFloat
    ) {
        self.kind = kind
        self.start = start
        self.end = end
        self.points = points
        self.color = color
        self.lineWidth = lineWidth
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(AnnotationKind.self, forKey: .kind)
        start = try container.decode(CGPoint.self, forKey: .start)
        end = try container.decode(CGPoint.self, forKey: .end)
        points = (try? container.decode([CGPoint].self, forKey: .points)) ?? []
        color = BackgroundStyle.rgb((try? container.decode(UInt32.self, forKey: .color)) ?? 0xFF3B30)
        lineWidth = try container.decode(CGFloat.self, forKey: .lineWidth)
        text = (try? container.decode(String.self, forKey: .text)) ?? ""
        fontSize = (try? container.decode(CGFloat.self, forKey: .fontSize)) ?? 0
        note = (try? container.decode(String.self, forKey: .note)) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(start, forKey: .start)
        try container.encode(end, forKey: .end)
        try container.encode(points, forKey: .points)
        try container.encode(BackgroundStyle.hex(color), forKey: .color)
        try container.encode(lineWidth, forKey: .lineWidth)
        try container.encode(text, forKey: .text)
        try container.encode(fontSize, forKey: .fontSize)
        try container.encode(note, forKey: .note)
    }

    var rect: CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    var textAttributes: [NSAttributedString.Key: Any] {
        Annotation.textAttributes(color: color, fontSize: fontSize)
    }

    static func textAttributes(color: NSColor, fontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowOffset = NSSize(width: 0, height: -fontSize * 0.04)
        shadow.shadowBlurRadius = fontSize * 0.12
        return [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: color,
            .shadow: shadow
        ]
    }

    var textSize: CGSize {
        let size = (text as NSString).size(withAttributes: textAttributes)
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    var bounds: CGRect {
        switch kind {
        case .arrow:
            return rect.insetBy(dx: -lineWidth * 2.5, dy: -lineWidth * 2.5)
        case .rectangle, .ellipse:
            return rect.insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
        case .pixelate:
            return rect
        case .pen, .highlighter:
            guard let first = points.first else { return .zero }
            var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
            for point in points {
                minX = min(minX, point.x)
                minY = min(minY, point.y)
                maxX = max(maxX, point.x)
                maxY = max(maxY, point.y)
            }
            let inset = effectiveLineWidth / 2
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .insetBy(dx: -inset, dy: -inset)
        case .text:
            return CGRect(origin: start, size: textSize)
        case .step:
            let radius = stepDiameter / 2
            return CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
        }
    }

    var stepDiameter: CGFloat {
        max(fontSize * 1.3, (text as NSString).size(withAttributes: [.font: stepFont]).width + fontSize * 0.7)
    }

    var stepFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: fontSize * 0.75, weight: .bold)
    }

    var effectiveLineWidth: CGFloat {
        kind == .highlighter ? lineWidth * 4 : lineWidth
    }

    var isMeaningful: Bool {
        switch kind {
        case .arrow:
            return hypot(end.x - start.x, end.y - start.y) > lineWidth * 2
        case .rectangle, .ellipse, .pixelate:
            return rect.width > 3 && rect.height > 3
        case .pen, .highlighter:
            return !points.isEmpty
        case .text, .step:
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func hitTest(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        let reach = tolerance + effectiveLineWidth / 2
        switch kind {
        case .arrow:
            return Annotation.distance(from: point, toSegment: start, end) <= reach + lineWidth
        case .rectangle:
            let outer = rect.insetBy(dx: -reach, dy: -reach)
            let inner = rect.insetBy(dx: reach, dy: reach)
            return outer.contains(point) && (inner.isNull || inner.width <= 0 || inner.height <= 0 || !inner.contains(point))
        case .ellipse:
            let r = rect
            guard r.width > 0, r.height > 0 else { return false }
            let dx = (point.x - r.midX) / (r.width / 2)
            let dy = (point.y - r.midY) / (r.height / 2)
            let normalized = sqrt(dx * dx + dy * dy)
            let band = reach / max(1, min(r.width, r.height) / 2)
            return abs(normalized - 1) <= band
        case .pixelate, .text, .step:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .pen, .highlighter:
            guard points.count > 1 else {
                guard let first = points.first else { return false }
                return hypot(point.x - first.x, point.y - first.y) <= reach
            }
            for index in 1..<points.count {
                if Annotation.distance(from: point, toSegment: points[index - 1], points[index]) <= reach {
                    return true
                }
            }
            return false
        }
    }

    func translated(dx: CGFloat, dy: CGFloat) -> Annotation {
        var copy = self
        copy.start = CGPoint(x: start.x + dx, y: start.y + dy)
        copy.end = CGPoint(x: end.x + dx, y: end.y + dy)
        copy.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return copy
    }

    static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        let projection = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(point.x - projection.x, point.y - projection.y)
    }
}
