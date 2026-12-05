import AppKit
import Combine
import SwiftUI

struct AboutView: View {
    @ObservedObject private var updates = UpdateCenter.shared

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text("Scrunny")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
                .padding(.top, 10)
            Text(UpdateCenter.versionLabel)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Theme.secondaryText)
                .textSelection(.enabled)
                .padding(.top, 4)
            Text(L10n.tr("about.tagline"))
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            HStack(spacing: 8) {
                AboutLink(title: L10n.tr("about.code"), symbol: "chevron.left.forwardslash.chevron.right", url: UpdateCenter.repository)
                AboutLink(title: L10n.tr("about.license"), symbol: "doc.text", url: UpdateCenter.license)
                AboutLink(title: L10n.tr("about.support"), symbol: "heart", url: UpdateCenter.sponsor)
            }
            .padding(.top, 16)
            VStack(spacing: 10) {
                if updates.available != nil {
                    UpdateCard()
                } else {
                    HStack(spacing: 10) {
                        Text(statusText)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button(L10n.tr("update.checknow")) { Task { await updates.check(manual: true) } }
                            .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                            .disabled(updates.state.isBusy)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))
                }
            }
            .padding(.top, 20)
            .animation(Theme.spring, value: updates.available)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 40)
        .padding(.bottom, 24)
        .frame(width: AboutWindow.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.window)
        .ignoresSafeArea()
    }

    private var statusText: String {
        switch updates.state {
        case .checking: return L10n.tr("update.status.checking")
        case .upToDate: return L10n.tr("update.status.uptodate")
        case .failed(let message): return message
        default: return updates.automatic ? L10n.tr("update.status.daily") : L10n.tr("update.status.off")
        }
    }
}

struct AboutLink: View {
    let title: String
    let symbol: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
        }
        .buttonStyle(ClickableButtonStyle())
        .help(url.absoluteString)
    }
}

final class AboutWindow: NSWindow {
    static let width: CGFloat = 380
    static let size = NSSize(width: width, height: 372)
    static let expandedSize = NSSize(width: width, height: 560)
    private var observer: AnyCancellable?
    private var languageObserver: NSObjectProtocol?

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = L10n.tr("about.window.title")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        backgroundColor = Theme.nsWindow
        host(AboutView())
        let initial = UpdateCenter.shared.available == nil ? Self.size : Self.expandedSize
        setContentSize(initial)
        center(size: frameRect(forContentRect: NSRect(origin: .zero, size: initial)).size, in: NSWindow.visibleFrameUnderMouse)
        observer = UpdateCenter.shared.$available.dropFirst().receive(on: RunLoop.main).sink { [weak self] release in
            self?.resize(to: release == nil ? Self.size : Self.expandedSize)
        }
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.title = L10n.tr("about.window.title") }
        }
    }

    private func resize(to size: NSSize) {
        let target = frameRect(forContentRect: NSRect(origin: .zero, size: size))
        var next = frame
        next.origin.y += next.height - target.height
        next.size.height = target.height
        setFrame(next, display: true, animate: isVisible)
    }

    func present() {
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
