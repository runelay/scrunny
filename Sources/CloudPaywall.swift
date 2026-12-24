import AppKit
import SwiftUI

struct CloudTag: View {
    var body: some View {
        Text(verbatim: "Cloud")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.badgeText)
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(Capsule().fill(Theme.badgeFill))
            .fixedSize()
    }
}

struct CloudPaywallView: View {
    @ObservedObject private var cloud = Cloud.shared
    @State private var selected = "plus"
    let close: () -> Void

    private static let features = [("auto", "icloud.and.arrow.up"), ("video", "play.rectangle"), ("link", "link")]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "icloud.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityHidden(true)
                Text(L10n.tr("cloud.title"))
                    .font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 0)
                Text(L10n.tr("cloud.paywall.badge"))
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .foregroundStyle(.white)
            Text(L10n.tr("cloud.paywall.headline"))
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.7)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
            Text(L10n.tr("cloud.paywall.tagline"))
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            VStack(alignment: .leading, spacing: 11) {
                ForEach(Self.features, id: \.0) { feature in
                    Label {
                        Text(L10n.tr("cloud.paywall.feature.\(feature.0)")).foregroundStyle(.white)
                    } icon: {
                        Image(systemName: feature.1)
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 20)
                    }
                    .font(.system(size: 13.5))
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 16)
            if let plan = cloud.account?.plan {
                active(plan).transition(.opacity)
            } else {
                purchase.transition(.opacity)
            }
        }
        .animation(Theme.spring, value: cloud.account)
        .animation(Theme.spring, value: cloud.isConnecting)
        .animation(Theme.spring, value: selected)
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(PaywallBackdrop(glow: Color(red: 0.24, green: 0.44, blue: 0.92), core: Color(red: 0.76, green: 0.87, blue: 1)))
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await cloud.refresh() }
        }
    }

    private var purchase: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 6) {
                ForEach(CloudOffer.all) { offer in
                    row(offer)
                }
            }
            action(L10n.tr("cloud.paywall.subscribe", CloudOffer.all.first { $0.id == selected }?.size ?? "")) { cloud.buy(selected) }
            Text(L10n.tr("cloud.paywall.terms"))
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            if cloud.isConnected {
                Text(L10n.tr("cloud.paywall.connected", cloud.account?.email ?? "…"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 5) {
                    Text(L10n.tr(cloud.isConnecting ? "cloud.connecting" : "cloud.paywall.subscribed"))
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    if !cloud.isConnecting {
                        Button(L10n.tr("cloud.paywall.connect")) { cloud.connect() }
                            .buttonStyle(ClickableButtonStyle())
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .font(.system(size: 11.5))
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ offer: CloudOffer) -> some View {
        let isSelected = offer.id == selected
        return Button { selected = offer.id } label: {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(offer.size)
                        .font(.system(size: 16, weight: .bold).monospacedDigit())
                    Text(L10n.tr("cloud.paywall.capacity", offer.name, offer.videoHours))
                        .font(.system(size: 11))
                        .opacity(0.75)
                }
                Spacer(minLength: 8)
                Text(L10n.tr("cloud.plan.price", offer.price))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.black.opacity(isSelected ? 0.5 : 0.25)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .clickableCursor()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func active(_ plan: CloudPlan) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.icloud.fill")
                    .font(.system(size: 18))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("cloud.paywall.active", plan.name))
                        .font(.system(size: 13, weight: .semibold))
                    Text(L10n.tr("cloud.paywall.active.help"))
                        .font(.system(size: 11.5))
                        .opacity(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.black.opacity(0.35)))
            action(L10n.tr("common.done"), run: close)
        }
    }

    private func action(_ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.white))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .clickableCursor()
        .keyboardShortcut(.defaultAction)
    }
}

final class CloudPaywallWindow: PaywallWindow {
    init(onClose: @escaping () -> Void) {
        super.init(titleKey: "cloud.title", size: NSSize(width: 400, height: 620), onClose: onClose)
        host(CloudPaywallView { [weak self] in self?.close() })
    }
}
