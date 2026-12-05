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
                    .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                    .onSubmit { if form.canSubmit { form.submit() } }
                Button(L10n.tr("license.activate")) { form.submit() }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                    .disabled(!form.canSubmit)
            }
            if let error = form.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("license.title"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(L10n.tr("license.price", License.price))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
                ProBadge(isPro: license.isPro)
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(LicenseFeature.all) { feature in
                    Label {
                        Text(feature.title).foregroundStyle(Theme.primaryText)
                    } icon: {
                        Image(systemName: feature.symbol)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 20)
                    }
                    .font(.system(size: 13))
                }
            }
            .padding(.top, 22)
            Text(L10n.tr("license.price.detail"))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.dimText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
            Spacer(minLength: 16)
            if license.isPro {
                active.transition(.opacity)
            } else {
                purchase.transition(.opacity)
            }
        }
        .animation(Theme.spring, value: license.isPro)
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.window)
        .ignoresSafeArea()
    }

    private var active: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 18))
                .foregroundStyle(Theme.badgeText)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("license.active"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.primaryText)
                Text(license.email ?? L10n.tr("license.override"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondaryText)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.control))
    }

    private var purchase: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { license.buy() } label: {
                Text(L10n.tr("license.buy")).frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: true, height: 34, fontSize: 13))
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("license.key.title"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
                LicenseKeyEntry(form: form)
            }
        }
    }
}

final class UpgradeWindow: NSWindow, NSWindowDelegate {
    static let size = NSSize(width: 400, height: 520)
    let form = LicenseForm()
    private let onClose: () -> Void
    private var languageObserver: NSObjectProtocol?

    init(onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = L10n.tr("license.window.title")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isReleasedWhenClosed = false
        isRestorable = false
        backgroundColor = Theme.nsWindow
        delegate = self
        host(UpgradeView(form: form))
        setContentSize(Self.size)
        center(size: frameRect(forContentRect: NSRect(origin: .zero, size: Self.size)).size, in: NSWindow.visibleFrameUnderMouse)
        languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.title = L10n.tr("license.window.title") }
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
                SettingsRow(L10n.tr("license.plan"), detail: statusDetail) {
                    ProBadge(isPro: license.isPro)
                }
                SettingsSeparator()
                if license.isPro {
                    SettingsRow(L10n.tr("license.deactivate.title"), detail: L10n.tr("license.deactivate.help")) {
                        Button(L10n.tr("license.deactivate")) { license.deactivate() }
                            .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                            .disabled(license.email == nil)
                    }
                } else {
                    SettingsRow(L10n.tr("license.title"), detail: L10n.tr("license.price", License.price)) {
                        HStack(spacing: 6) {
                            Button(L10n.tr("license.features")) { license.presentUpgrade() }
                                .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                            Button(L10n.tr("license.buy")) { license.buy() }
                                .buttonStyle(PillButtonStyle(prominent: true, height: 28, fontSize: 12))
                        }
                    }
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
