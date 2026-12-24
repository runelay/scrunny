import AppKit
import SwiftUI

@MainActor
final class LicenseForm: ObservableObject {
    @Published var key = "" {
        didSet { error = nil }
    }
    @Published private(set) var error: String?

    var canSubmit: Bool { !LicenseKey.normalized(key).isEmpty }

    func submit(_ value: String? = nil) {
        if let value {
            key = value
        }
        do {
            try License.shared.activate(key: key)
            key = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct LicenseKeyEntry: View {
    @ObservedObject var form: LicenseForm

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField(L10n.tr("license.key.placeholder"), text: $form.key)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Color.black.opacity(0.4)))
                    .onSubmit { if form.canSubmit { form.submit() } }
                Button(L10n.tr("license.activate")) { form.submit() }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    .disabled(!form.canSubmit)
            }
            if let error = form.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: form.error)
    }
}

struct LicenseFeature: Identifiable {
    let id: String
    let symbol: String

    var title: String { L10n.tr("license.feature.\(id)") }

    static let all = [
        LicenseFeature(id: "recording", symbol: "record.circle"),
        LicenseFeature(id: "editor", symbol: "wand.and.stars"),
        LicenseFeature(id: "cursor", symbol: "cursorarrow.motionlines"),
        LicenseFeature(id: "backgrounds", symbol: "photo.on.rectangle"),
        LicenseFeature(id: "webcam", symbol: "web.camera"),
        LicenseFeature(id: "export", symbol: "square.and.arrow.up")
    ]
}

struct ProBadge: View {
    let isPro: Bool

    var body: some View {
        Text(L10n.tr(isPro ? "license.plan.pro" : "license.plan.free"))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isPro ? Theme.badgeText : Theme.secondaryText)
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(isPro ? Theme.badgeFill : Theme.control))
    }
}

struct UpgradeView: View {
    @ObservedObject var form: LicenseForm
    @ObservedObject private var license = License.shared
    @State private var currency = Currency.local

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.tr("license.title"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                Text(L10n.tr("license.badge"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(currency.price)
                    .font(.system(size: 40, weight: .bold))
                    .tracking(-1.6)
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(L10n.tr("license.once"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 0)
                if !license.isPro {
                    currencyPicker
                }
            }
            .padding(.top, 14)
            Text(L10n.tr("license.tagline"))
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            VStack(alignment: .leading, spacing: 11) {
                ForEach(LicenseFeature.all) { feature in
                    Label {
                        Text(feature.title).foregroundStyle(.white)
                    } icon: {
                        Image(systemName: feature.symbol)
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 20)
                    }
                    .font(.system(size: 13.5))
                }
            }
            .padding(.top, 22)
            Spacer(minLength: 16)
            Text(L10n.tr("license.price.detail"))
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            if license.isPro {
                active.transition(.opacity)
            } else {
                purchase.transition(.opacity)
            }
        }
        .animation(Theme.spring, value: license.isPro)
        .animation(Theme.spring, value: currency)
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PaywallBackdrop(glow: Color(red: 0.47, green: 0.36, blue: 0.92), core: Color(red: 0.84, green: 0.79, blue: 1)))
        .ignoresSafeArea()
    }

    private var currencyPicker: some View {
        HStack(spacing: 2) {
            ForEach(Currency.allCases) { option in
                Button(option.symbol) { currency = option }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(option == currency ? 1 : 0.55))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(Color.white.opacity(option == currency ? 0.18 : 0)))
                    .contentShape(Capsule())
                    .clickableCursor()
                    .accessibilityAddTraits(option == currency ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    private var active: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 18))
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("license.active"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(license.email ?? L10n.tr("license.override"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.8))
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.black.opacity(0.35)))
    }

    private var purchase: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { license.buy(currency) } label: {
                Text(L10n.tr("license.buy"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.white))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .clickableCursor()
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("license.key.title"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                LicenseKeyEntry(form: form)
            }
        }
    }
}

struct PaywallBackdrop: View {
    let glow: Color
    let core: Color

    var body: some View {
        ZStack {
            Color.black
            LinearGradient(
                stops: [.init(color: .clear, location: 0.45), .init(color: glow.opacity(0.9), location: 1)],
                startPoint: .top,
                endPoint: .bottom
            )
            EllipticalGradient(colors: [core.opacity(0.55), .clear], center: .bottom, endRadiusFraction: 0.45)
        }
    }
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

final class UpgradeWindow: PaywallWindow {
    let form = LicenseForm()

    init(onClose: @escaping () -> Void) {
        super.init(titleKey: "license.window.title", size: NSSize(width: 400, height: 580), onClose: onClose)
        host(UpgradeView(form: form))
    }
}

class PaywallWindow: NSWindow, NSWindowDelegate {
    private let onClose: () -> Void
    private var languageObserver: NSObjectProtocol?

    init(titleKey: String, size: NSSize, onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = L10n.tr(titleKey)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        appearance = NSAppearance(named: .darkAqua)
        backgroundColor = .black
        delegate = self
        center(size: frameRect(forContentRect: NSRect(origin: .zero, size: size)).size, in: NSWindow.visibleFrameUnderMouse)
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.title = L10n.tr(titleKey) }
        }
    }

    func present() {
        Presence.shared.track(self)
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        Presence.shared.untrack(self)
        if let languageObserver {
            NotificationCenter.default.removeObserver(languageObserver)
        }
        onClose()
    }
}

struct LicenseSettings: View {
    @ObservedObject private var license = License.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(footer: L10n.tr("license.price.detail")) {
                SettingsRow(L10n.tr("license.plan"), detail: statusDetail, symbol: license.isPro ? "checkmark.seal.fill" : "checkmark.seal") {
                    ProBadge(isPro: license.isPro)
                }
                SettingsSeparator()
                if license.isPro {
                    SettingsRow(L10n.tr("license.deactivate.title"), detail: L10n.tr("license.deactivate.help"), symbol: "laptopcomputer") {
                        Button(L10n.tr("license.deactivate")) { license.deactivate() }
                            .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                            .disabled(license.email == nil)
                    }
                } else {
                    SettingsRow(L10n.tr("license.title"), detail: L10n.tr("license.price", License.price), symbol: "sparkles") {
                        HStack(spacing: 6) {
                            Button(L10n.tr("license.features")) { license.presentUpgrade() }
                                .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                            Button(L10n.tr("license.buy")) { license.buy() }
                                .buttonStyle(PillButtonStyle(prominent: true, height: 28, fontSize: 12))
                        }
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(LicenseFeature.all) { feature in
                    VStack(spacing: 8) {
                        Image(systemName: feature.symbol)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(license.isPro ? Theme.accentTop : Theme.secondaryText)
                            .frame(height: 28)
                            .accessibilityHidden(true)
                        Text(feature.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.primaryText)
                            .multilineTextAlignment(.center)
                            .frame(height: 30, alignment: .top)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.fill))
                }
            }
        }
        .animation(Theme.spring, value: license.isPro)
    }

    private var statusDetail: String {
        guard license.isPro else { return L10n.tr("license.free.detail") }
        return license.email.map { L10n.tr("license.registered", $0) } ?? L10n.tr("license.override")
    }
}
