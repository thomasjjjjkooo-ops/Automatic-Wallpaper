import AppKit
import AutoWallpaperCore
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var scheduler: WallpaperScheduler
    var onOpenManager: ((OpenWindowAction) -> Void)?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let _ = scheduler.languageRevision
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Label("AutoWallpaper", systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { scheduler.config.isAutomationEnabled },
                    set: { newValue in
                        scheduler.config.isAutomationEnabled = newValue
                        scheduler.saveConfig(reevaluate: true)
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
            }

            // Current wallpaper preview
            if let path = scheduler.currentWallpaperPath {
                ZStack(alignment: .bottomLeading) {
                    WallpaperThumbnailView(path: path, maxPixelSize: 480)
                        .frame(height: 130)
                        .frame(maxWidth: .infinity)

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.68)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(scheduler.isExternallyModified ? L10n.t("menu.externalKept") : scheduler.activeRuleName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(scheduler.isExternallyModified ? Color.orange : .white.opacity(0.9))
                        Text(URL(fileURLWithPath: path).lastPathComponent)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1)
                    }
                    .padding(8)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "photo.badge.plus")
                        .foregroundStyle(.secondary)
                    Text(L10n.t("menu.noWallpaper"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            if scheduler.isExternallyModified {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text(L10n.t("menu.externalNotice"))
                            .font(.caption2)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button(L10n.t("action.resumeRuleWallpaper")) {
                        scheduler.resumeFromExternalOverride()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.mini)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Live environment summary
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    envPill(icon: "clock", text: TimeOfDay.from(date: scheduler.currentSnapshot.date).formatted)
                    envPill(
                        icon: scheduler.currentSnapshot.appearance == .dark ? "moon.fill" : "sun.max.fill",
                        text: scheduler.currentSnapshot.appearance.displayName
                    )
                    envPill(
                        icon: scheduler.currentSnapshot.powerSource == .acPower ? "bolt.fill" : "battery.75",
                        text: scheduler.currentSnapshot.powerSource.displayName
                    )
                }
                if let addr = scheduler.currentSnapshot.addressText, !addr.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: scheduler.config.simulatedLocation.isEnabled ? "mappin.circle.fill" : "location.fill")
                            .font(.caption2)
                            .foregroundStyle(scheduler.config.simulatedLocation.isEnabled ? .orange : .blue)
                        Text(addr)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Text(scheduler.statusMessage)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Divider()

            // Quick Actions
            HStack(spacing: 8) {
                Button {
                    scheduler.switchNextNow()
                } label: {
                    Label(L10n.t("action.next"), systemImage: "forward.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    scheduler.evaluateAndApply(reason: L10n.t("reason.manualRefresh"))
                } label: {
                    Label(L10n.t("action.evaluate"), systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack {
                Button {
                    if let onOpenManager {
                        onOpenManager(openWindow)
                    } else {
                        NSApp.setActivationPolicy(.regular)
                        NSApp.activate()
                        NSApp.activate(ignoringOtherApps: true)
                        openWindow(id: "manager")
                    }
                } label: {
                    Label(L10n.t("action.openManager"), systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.plain)
                .font(.callout)

                Spacer()

                Button(L10n.t("action.quit")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            scheduler.evaluateAndApply(reason: L10n.t("reason.menuBarRefresh"))
        }
    }

    private func envPill(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
            Text(text)
                .font(.caption2)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.secondary.opacity(0.12), in: Capsule())
    }
}
