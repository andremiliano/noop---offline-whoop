import SwiftUI
import StrandDesign

/// Tells someone who already had the app, once, that NOOP is now called Yoop.
enum RenameNotice {
    static let pendingKey = "noop.renameNoticePending"

    /// Decided at the first launch of a build that carries the notice: only an install that had already
    /// finished onboarding gets it, since a new one never knew the old name. Later launches change nothing.
    static func prepare(_ defaults: UserDefaults = .standard) {
        guard defaults.object(forKey: pendingKey) == nil else { return }
        defaults.set(defaults.bool(forKey: "noop.onboarded"), forKey: pendingKey)
    }
}

/// Goes for good on "Got it", or when the app is left after showing it.
struct RenameNoticeCard: View {
    @AppStorage(RenameNotice.pendingKey) private var pending = false
    /// What's New covers Today after an update, so until it has been read nobody has seen this card.
    @AppStorage("noop.lastSeenChangelogVersion") private var lastSeenChangelog = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasOnScreen = false

    var body: some View {
        if pending {
            NoopCard {
                HStack(spacing: NoopMetrics.space3) {
                    BrandMark(size: 44).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NOOP is now Yoop")
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text("Same app, new name. Your data and settings are all still here.")
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button("Got it") { pending = false }
                        .font(StrandFont.subhead.weight(.semibold))
                        .foregroundStyle(StrandPalette.accent)
                        .buttonStyle(.plain)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .accessibilityElement(children: .contain)
            .onAppear { if scenePhase == .active { wasOnScreen = true } }
            .onChangeCompat(of: scenePhase) { phase in
                // A launch in the background (a strap sync) shows nobody anything, so it does not count.
                if phase == .active { wasOnScreen = true }
                if phase == .background, wasOnScreen, lastSeenChangelog == AppChangelog.currentVersion {
                    pending = false
                }
            }
        }
    }
}
