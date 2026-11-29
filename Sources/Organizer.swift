import AppKit

struct OrganizeRule: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case titleContains, app

        var id: String { rawValue }
        var title: String { self == .app ? L10n.tr("organizer.kind.app") : L10n.tr("organizer.kind.title_contains") }
    }

    var id = UUID()
    var kind: Kind
    var pattern: String
    var folder: String
}

struct OrganizeDestination: Hashable {
    let components: [String]
    let bundleID: String?

    var path: String { components.joined(separator: "/") }
}

enum Organizer {
    private static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.canary",
        "company.thebrowser.Browser", "company.thebrowser.dia", "org.mozilla.firefox", "com.microsoft.edgemac",
        "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "app.zen-browser.zen",
        "com.kagi.kagimacOS", "ai.perplexity.comet", "org.chromium.Chromium"
    ]

    private static let knownSites = [
        "GitHub", "GitLab", "YouTube", "Figma", "Linear", "Notion", "Slack", "Gmail", "Google Docs", "Google Sheets",
        "Google Drive", "WhatsApp", "Instagram", "TikTok", "LinkedIn", "ChatGPT", "Claude", "Vercel", "Cloudflare",
        "Supabase", "Stack Overflow", "Reddit", "Trello", "Jira", "Miro", "Canva", "Stripe", "Discord"
    ]

    private static let separators = [" - ", " | ", " · ", " — ", " – "]

    static func destination(for source: CaptureSource?, rules: [OrganizeRule]) -> OrganizeDestination? {
        guard let source else { return nil }
        let bundleID = source.windowBundleID ?? source.appBundleID
        let appName = source.windowBundleID == nil ? source.appName : (source.windowAppName ?? source.windowBundleID.flatMap(AppIcons.name))
        let title = source.windowBundleID == nil ? nil : source.windowTitle
        for rule in rules {
            let pattern = rule.pattern.trimmingCharacters(in: .whitespaces)
            let components = folderComponents(rule.folder)
            guard !pattern.isEmpty, !components.isEmpty else { continue }
            let matches: Bool
            switch rule.kind {
            case .titleContains: matches = title?.localizedStandardContains(pattern) == true
            case .app: matches = appName?.localizedStandardContains(pattern) == true || bundleID?.caseInsensitiveCompare(pattern) == .orderedSame
            }
            if matches {
                return OrganizeDestination(components: components, bundleID: nil)
            }
        }
        guard let bundleID, let appName, let app = LibraryDisk.sanitizedFolderName(appName) else { return nil }
        if browsers.contains(bundleID), let site = title.flatMap({ site(fromTitle: $0, browser: appName) }) {
            return OrganizeDestination(components: [app, site], bundleID: bundleID)
        }
        return OrganizeDestination(components: [app], bundleID: bundleID)
    }

    static func folderComponents(_ folder: String) -> [String] {
        Array(folder.components(separatedBy: "/").compactMap(LibraryDisk.sanitizedFolderName).prefix(LibraryDisk.maxFolderDepth))
    }

    static func site(fromTitle raw: String, browser: String) -> String? {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for separator in separators {
            if let range = title.range(of: separator + browser, options: [.caseInsensitive, .backwards]) {
                title = String(title[..<range.lowerBound])
            }
        }
        for site in knownSites {
            let pattern = "(?<![\\p{L}\\p{N}])\(NSRegularExpression.escapedPattern(for: site))(?![\\p{L}\\p{N}])"
            if title.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
                return site
            }
        }
        let last = separators.compactMap { title.range(of: $0, options: .backwards) }.max { $0.lowerBound < $1.lowerBound }
        guard let last else { return nil }
        let segment = title[last.upperBound...].trimmingCharacters(in: .whitespaces)
        guard segment.count >= 2, segment.count <= 28, segment.split(separator: " ").count <= 3 else { return nil }
        guard segment.contains(where: \.isLetter) else { return nil }
        return LibraryDisk.sanitizedFolderName(segment)
    }
}

enum AppIcons {
    private static let lock = NSLock()
    private static var icons: [String: NSImage] = [:]

    private static func url(_ bundleID: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func name(_ bundleID: String) -> String? {
        url(bundleID).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    static func icon(_ bundleID: String) -> NSImage? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = icons[bundleID] {
            return cached
        }
        guard let url = url(bundleID) else { return nil }
        let source = NSWorkspace.shared.icon(forFile: url.path)
        let small = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        icons[bundleID] = small
        return small
    }

    static func clear() {
        lock.lock()
        icons = [:]
        lock.unlock()
    }

    static func dominantColor(_ bundleID: String) -> UInt32? {
        guard let url = url(bundleID) else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let ctx = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        var rect = CGRect(x: 0, y: 0, width: side, height: side)
        guard let image = NSWorkspace.shared.icon(forFile: url.path).cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var total = (r: 0.0, g: 0.0, b: 0.0, weight: 0.0)
        for index in stride(from: 0, to: pixels.count, by: 4) where pixels[index + 3] > 200 {
            let r = Double(pixels[index]), g = Double(pixels[index + 1]), b = Double(pixels[index + 2])
            let high = max(r, g, b), low = min(r, g, b)
            let saturation = high == 0 ? 0 : (high - low) / high
            let weight = saturation * saturation * (high / 255)
            total = (total.r + r * weight, total.g + g * weight, total.b + b * weight, total.weight + weight)
        }
        guard total.weight > 6 else { return 0x8A8F99 }
        let channel = { (value: Double) in UInt32(min(255, value / total.weight)) }
        return channel(total.r) << 16 | channel(total.g) << 8 | channel(total.b)
    }
}
