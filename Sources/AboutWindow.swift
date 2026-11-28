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
            Text("Capturas de tela já com moldura. Código aberto, licença MIT.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            HStack(spacing: 8) {
                link("Código", symbol: "chevron.left.forwardslash.chevron.right", UpdateCenter.repository)
                link("Licença", symbol: "doc.text", UpdateCenter.license)
                link("Apoiar", symbol: "heart", UpdateCenter.sponsor)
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
                        Button("Procurar agora") { Task { await updates.check(manual: true) } }
                            .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                            .disabled(updates.state.isBusy)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.control))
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
        case .checking: return "Procurando atualizações…"
        case .upToDate: return "Você está na versão mais nova."
        case .failed(let message): return message
        default: return updates.automatic ? "Procura atualizações uma vez por dia." : "A procura automática está desligada."
        }
    }

    private func link(_ title: String, symbol: String, _ url: URL) -> some View {
        Link(destination: url) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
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

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "Sobre o Scrunny"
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
