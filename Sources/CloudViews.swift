import AppKit
import SwiftUI

struct CloudSettings: View {
    @ObservedObject private var cloud = Cloud.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let failure = cloud.failure {
                failureBanner(failure)
                    .transition(.opacity)
            }
            if cloud.isConnected {
                connected.transition(.opacity)
            } else {
                disconnected.transition(.opacity)
            }
        }
        .animation(Theme.spring, value: cloud.isConnected)
        .animation(Theme.spring, value: cloud.failure)
        .animation(Theme.spring, value: cloud.account)
        .task { await cloud.refresh() }
    }

    private func failureBanner(_ failure: CloudError) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
            Text(failure.localizedDescription)
                .font(.system(size: 12))
                .foregroundStyle(Theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if failure.needsPlan {
                Button(L10n.tr("cloud.upgrade")) { cloud.openManage() }
                    .buttonStyle(PillButtonStyle(prominent: true, height: 26, fontSize: 12))
            }
            Button { cloud.dismissFailure() } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(ToolButtonStyle(isActive: false))
            .help(L10n.tr("common.close"))
            .accessibilityLabel(L10n.tr("common.close"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.badgeFill))
    }

    private var disconnected: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "icloud")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.silverGradient)
                    .frame(width: 36)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.tr("cloud.title"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(L10n.tr("cloud.pitch"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 7) {
                Text(L10n.tr("cloud.plans"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.leading, 4)
                HStack(spacing: 8) {
                    ForEach(CloudOffer.all) { CloudOfferCard(offer: $0) }
                }
            }
            SettingsGroup {
                SettingsRow(L10n.tr("cloud.connect.title"), detail: L10n.tr(cloud.isConnecting ? "cloud.connecting" : "cloud.connect.help"), symbol: "person.crop.circle") {
                    Button(L10n.tr("cloud.connect")) { cloud.connect() }
                        .buttonStyle(PillButtonStyle(prominent: true, height: 28, fontSize: 12))
                }
            }
        }
    }

    private var connected: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup {
                SettingsRow(L10n.tr("cloud.account"), detail: cloud.account?.email ?? "…", symbol: "person.crop.circle") {
                    if cloud.isRefreshing && cloud.account == nil {
                        ProgressView().controlSize(.small)
                    } else if let plan = cloud.account?.plan {
                        CloudStatusBadge(plan: plan)
                    }
                }
                if let account = cloud.account {
                    SettingsSeparator()
                    if let plan = account.plan {
                        SettingsRow(L10n.tr("cloud.plan"), detail: renewal(plan), symbol: "icloud") {
                            Text(plan.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Theme.primaryText)
                        }
                        SettingsSeparator()
                        CloudUsage(used: account.usedBytes, quota: plan.quotaBytes)
                    } else {
                        SettingsRow(L10n.tr("cloud.plan.none"), detail: L10n.tr("cloud.plan.none.help"), symbol: "icloud.slash") {
                            Button(L10n.tr("cloud.choose_plan")) { cloud.openManage() }
                                .buttonStyle(PillButtonStyle(prominent: true, height: 28, fontSize: 12))
                        }
                    }
                }
                SettingsSeparator()
                SettingsRow(L10n.tr("cloud.session"), detail: L10n.tr("cloud.disconnect.help"), symbol: "laptopcomputer") {
                    HStack(spacing: 6) {
                        Button(L10n.tr("cloud.manage")) { cloud.openManage() }
                        Button(L10n.tr("cloud.disconnect")) { cloud.disconnect() }
                    }
                    .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                }
            }
            SettingsGroup(title: L10n.tr("cloud.uploads")) {
                SettingsToggleRow(L10n.tr("cloud.auto"), detail: L10n.tr("cloud.auto.help"), symbol: "icloud.and.arrow.up", isOn: $cloud.autoUpload)
                SettingsSeparator()
                VisualChoice(
                    title: L10n.tr("cloud.expiry"),
                    detail: L10n.tr("cloud.expiry.help"),
                    options: CloudExpiry.allCases,
                    selection: cloud.defaultExpiry,
                    label: \.title,
                    onSelect: { cloud.defaultExpiry = $0 },
                    art: { ExpiryArt(days: $0.days) }
                )
            }
        }
    }

    private func renewal(_ plan: CloudPlan) -> String? {
        guard let date = plan.renewsAt else { return nil }
        let text = CloudDates.day(date)
        return L10n.tr(plan.status == "cancelled" ? "cloud.ends" : "cloud.renews", text)
    }
}

private struct CloudOfferCard: View {
    let offer: CloudOffer

    private var fraction: Double {
        let largest = CloudOffer.all.compactMap(\.quotaBytes).max() ?? 1
        return Double(offer.quotaBytes ?? largest) / Double(largest)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(offer.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            Text(offer.size)
                .font(.system(size: 20, weight: .bold).monospacedDigit())
                .foregroundStyle(Theme.primaryText)
            Capsule()
                .fill(Theme.control)
                .overlay {
                    Capsule().fill(Theme.accentGradient).scaleEffect(x: fraction, anchor: .leading)
                }
                .clipShape(Capsule())
                .frame(height: 6)
                .padding(.vertical, 6)
                .accessibilityHidden(true)
            Text(L10n.tr("cloud.plan.price", offer.price))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.primaryText)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Theme.fill))
        .accessibilityElement(children: .combine)
    }
}

enum CloudDates {
    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

struct CloudStatusBadge: View {
    let plan: CloudPlan

    var body: some View {
        Text(plan.statusTitle)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(plan.isActive ? Theme.badgeText : Theme.secondaryText)
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(plan.isActive ? Theme.badgeFill : Theme.control))
    }
}

struct CloudUsage: View {
    let used: Int64
    let quota: Int64?

    private var fraction: Double {
        guard let quota, quota > 0 else { return 0 }
        return min(1, Double(used) / Double(quota))
    }

    private var label: String {
        guard let quota, quota > 0 else { return L10n.tr("cloud.usage.unlimited", Format.bytes(used)) }
        return L10n.tr("cloud.usage.of", Format.bytes(used), Format.bytes(quota))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.tr("cloud.usage"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.primaryText)
                Spacer(minLength: 8)
                Text(label)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
            if quota.map({ $0 > 0 }) == true {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.control)
                        Capsule()
                            .fill(Theme.silverGradient)
                            .frame(width: max(6, proxy.size.width * fraction))
                    }
                }
                .frame(height: 6)
                .animation(Theme.spring, value: fraction)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

struct CloudLinkSettingsView: View {
    let capture: URL
    @State private var link: CloudLink
    @State private var choice: CloudExpiry
    @State private var password = ""
    @State private var isSaving = false
    @State private var error: String?

    init(capture: URL, link: CloudLink) {
        self.capture = capture
        _link = State(initialValue: link)
        _choice = State(initialValue: CloudExpiry.closest(to: link.expiresAt))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.tr("cloud.link.title"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            HStack(spacing: 6) {
                Text(link.shareUrl)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button { Cloud.shared.open(link) } label: {
                    Image(systemName: "safari").font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(ToolButtonStyle(isActive: false))
                .help(L10n.tr("cloud.action.open_link"))
                .accessibilityLabel(L10n.tr("cloud.action.open_link"))
                Button { Cloud.copy(link.shareUrl) } label: {
                    Image(systemName: "doc.on.doc").font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(ToolButtonStyle(isActive: false))
                .help(L10n.tr("cloud.action.copy_link"))
                .accessibilityLabel(L10n.tr("cloud.action.copy_link"))
            }
            .padding(.leading, 10)
            .padding(.trailing, 2)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
            VStack(alignment: .leading, spacing: 6) {
                ComposeTitle(text: L10n.tr("cloud.link.password"))
                HStack(spacing: 8) {
                    SecureField(L10n.tr(link.hasPassword ? "cloud.link.password.change" : "cloud.link.password.placeholder"), text: $password)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Theme.control))
                        .onSubmit(savePassword)
                    Button(L10n.tr("cloud.link.password.set"), action: savePassword)
                        .buttonStyle(PillButtonStyle(height: 28, fontSize: 12))
                        .disabled(password.isEmpty)
                }
                if link.hasPassword {
                    HStack(spacing: 6) {
                        Label(L10n.tr("cloud.link.password.on"), systemImage: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondaryText)
                        Spacer(minLength: 4)
                        Button(L10n.tr("cloud.link.password.remove")) {
                            apply { try await Cloud.shared.setPassword(nil, for: capture, link: $0) }
                        }
                        .buttonStyle(ClickableButtonStyle())
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.emphasis)
                    }
                    .transition(.opacity)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ComposeTitle(text: L10n.tr("cloud.link.expiry"))
                SegmentedChoice(options: CloudExpiry.allCases, selection: choice, title: \.title) { expiry in
                    choice = expiry
                    apply { try await Cloud.shared.setExpiry(expiry, for: capture, link: $0) }
                }
                if let expires = link.expiresAt {
                    Text(L10n.tr("cloud.link.expires_on", Format.date(expires)))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.dimText)
                        .transition(.opacity)
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(16)
        .frame(width: 320)
        .disabled(isSaving)
        .opacity(isSaving ? 0.7 : 1)
        .animation(Theme.spring, value: link)
        .animation(Theme.spring, value: error)
        .animation(Theme.spring, value: isSaving)
    }

    private func savePassword() {
        let value = password
        guard !value.isEmpty else { return }
        password = ""
        apply { try await Cloud.shared.setPassword(value, for: capture, link: $0) }
    }

    private func apply(_ work: @escaping @MainActor (CloudLink) async throws -> CloudLink) {
        let current = link
        isSaving = true
        error = nil
        Task { @MainActor in
            do {
                link = try await work(current)
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
            }
            isSaving = false
        }
    }
}

@MainActor
enum CloudLinkPopover {
    private static var current: NSPopover?

    static func show(capture: URL, link: CloudLink, relativeTo view: NSView) {
        current?.close()
        let controller = NSHostingController(rootView: CloudLinkSettingsView(capture: capture, link: link).localizedRoot())
        controller.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = controller
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .maxY)
        current = popover
    }
}

final class CloudBadgeView: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let overlay: Bool

    var badge: CloudBadge? {
        didSet {
            guard badge != oldValue else { return }
            update()
        }
    }

    init(overlay: Bool) {
        self.overlay = overlay
        super.init(frame: .zero)
        wantsLayer = true
        if overlay {
            layer?.backgroundColor = NSColor(white: 0, alpha: 0.62).cgColor
            layer?.cornerRadius = Radius.xs
            layer?.cornerCurve = .continuous
        }
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        icon.contentTintColor = overlay ? .white : Theme.nsSilver
        label.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = overlay ? .white : Theme.nsSilver
        addSubview(icon)
        addSubview(label)
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError()
    }

    override var isFlipped: Bool { true }

    var fittingWidth: CGFloat {
        guard badge != nil else { return 0 }
        let padding: CGFloat = overlay ? 5 : 0
        let text = label.stringValue.isEmpty ? 0 : ceil(label.intrinsicContentSize.width) + 2
        return padding * 2 + 15 + text
    }

    private func update() {
        isHidden = badge == nil
        switch badge {
        case .uploaded:
            icon.image = NSImage(systemSymbolName: "icloud", accessibilityDescription: nil)
            label.stringValue = ""
            toolTip = L10n.tr("cloud.uploaded")
        case .uploading(let percent):
            icon.image = NSImage(systemSymbolName: "icloud.and.arrow.up", accessibilityDescription: nil)
            label.stringValue = "\(percent)%"
            toolTip = L10n.tr("cloud.uploading", percent)
        case nil:
            label.stringValue = ""
            toolTip = nil
        }
        setAccessibilityElement(badge != nil)
        setAccessibilityLabel(toolTip)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let padding: CGFloat = overlay ? 5 : 0
        icon.frame = NSRect(x: padding, y: (bounds.height - 12) / 2, width: 15, height: 12)
        label.frame = NSRect(x: padding + 16, y: (bounds.height - 14) / 2, width: max(0, bounds.width - padding * 2 - 16), height: 14)
    }
}
