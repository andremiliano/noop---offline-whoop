import SwiftUI
import UIKit
import StrandDesign

/// The Home Screen icons this build carries.
///
/// What is offered comes from the bundle, not from this list: a case shows only when its icon set was
/// compiled in. `custom` is for someone building the app for their own phone with an extra, untracked
/// `AppIcon-Custom` set; no published build contains one, so it never appears there.
enum AppIconChoice: String, CaseIterable, Identifiable {
    case scores = "Scores", hoop = "Hoop", fork = "Fork", links = "Links", line = "Line"
    case navy = "Navy", custom = "Custom"

    var id: String { rawValue }

    /// What iOS calls the icon. The primary one has no name.
    var iconName: String? { self == .scores ? nil : "AppIcon-\(rawValue)" }

    var label: LocalizedStringKey {
        switch self {
        case .scores: return "Three scores"
        case .hoop:   return "Hoop"
        case .fork:   return "Bold Y"
        case .links:  return "Links"
        case .line:   return "Thin Y"
        case .navy:   return "Classic"
        case .custom: return "Custom"
        }
    }

    static func available(alternates: Set<String>) -> [AppIconChoice] {
        allCases.filter { $0.iconName.map(alternates.contains) ?? true }
    }

    static func current(iconName: String?) -> AppIconChoice {
        allCases.first { $0.iconName == iconName } ?? .scores
    }

    /// The alternate icon names in this build's Info.plist, written there by the asset compiler.
    static var bundledAlternates: Set<String> {
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        return Set((icons?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]).keys)
    }
}

/// Settings → Appearance: tap a picture to change the Home Screen icon.
///
/// The selection is read back from iOS rather than stored, so it cannot disagree with the Home Screen.
struct AppIconPicker: View {
    /// Called with the system's own message when iOS refuses the change.
    let onFailure: (String) -> Void

    @State private var selected: AppIconChoice = .scores
    @ScaledMetric(relativeTo: .caption) private var side: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            Text("App icon")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: side + NoopMetrics.space3), alignment: .top)],
                      spacing: NoopMetrics.space3) {
                ForEach(AppIconChoice.available(alternates: AppIconChoice.bundledAlternates)) { choice in
                    Button { apply(choice) } label: { tile(choice) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(choice.label))
                        .accessibilityAddTraits(choice == selected ? .isSelected : [])
                }
            }
        }
        .onAppear { selected = .current(iconName: UIApplication.shared.alternateIconName) }
    }

    private func tile(_ choice: AppIconChoice) -> some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
        return VStack(spacing: NoopMetrics.space1) {
            Image("IconPreview-\(choice.rawValue)")
                .resizable()
                .frame(width: side, height: side)
                .clipShape(shape)
                .overlay(shape.strokeBorder(choice == selected ? StrandPalette.accent : StrandPalette.hairline,
                                            lineWidth: choice == selected ? 3 : 1))
            Text(choice.label)
                .font(StrandFont.caption)
                .foregroundStyle(choice == selected ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .contentShape(Rectangle())
    }

    private func apply(_ choice: AppIconChoice) {
        guard UIApplication.shared.alternateIconName != choice.iconName else { return }
        selected = choice   // at once: iOS only returns after its own alert is closed
        Task { @MainActor in
            do {
                try await UIApplication.shared.setAlternateIconName(choice.iconName)
            } catch {
                onFailure(error.localizedDescription)
            }
            selected = .current(iconName: UIApplication.shared.alternateIconName)
        }
    }
}
