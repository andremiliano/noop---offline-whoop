import SwiftUI
import StrandDesign

/// Finds a setting by name. Settings live on twelve pages here and on a few screens under More, and the name is
/// what people remember, not the page. Every name is the one shown beside the control, already translated.
enum SettingsSearch {
    enum Place: Hashable {
        case page(SettingsPage)
        case alarms, automations, powerSaving, backupSync, dataSources
        #if os(iOS)
        case siri
        #endif

        var name: String {
            switch self {
            case .page(let page): return page.name
            case .alarms:         return String(localized: "Alarms")
            case .automations:    return String(localized: "Automations")
            case .powerSaving:    return String(localized: "Power saving")
            case .backupSync:     return String(localized: "Backup & Sync")
            case .dataSources:    return String(localized: "Data Sources")
            #if os(iOS)
            case .siri:           return String(localized: "Siri & Shortcuts")
            #endif
            }
        }
    }

    struct Hit: Hashable, Identifiable {
        let name: String
        let place: Place
        var id: Self { self }
    }

    static var all: [Hit] {
        func on(_ page: SettingsPage, _ names: [String]) -> [Hit] {
            ([page.name] + names).map { Hit(name: $0, place: .page(page)) }
        }
        var hits = on(.profile, [String(localized: "Date of birth"), String(localized: "Sex"),
                                 String(localized: "Weight"), String(localized: "Height"),
                                 String(localized: "Waist (optional)"), String(localized: "Max heart rate"),
                                 String(localized: "Custom HR zones")])
        hits += on(.language, [String(localized: "Language"), String(localized: "Clock"),
                               String(localized: "Units"), String(localized: "Body measurements"),
                               String(localized: "Exercise distance & pace"), String(localized: "Temperature"),
                               String(localized: "Skin temperature"), String(localized: "Effort scale")])
        hits += on(.appearance, [String(localized: "Theme"), String(localized: "Chart colours"),
                                 String(localized: "Accent"), String(localized: "Today screen"),
                                 String(localized: "Glance layout"), String(localized: "Preset"),
                                 String(localized: "Sleep chart"), String(localized: "Trend charts"),
                                 String(localized: "Reduce motion in NOOP"),
                                 String(localized: "Day-cycle background"), String(localized: "Card transparency")])
        hits += on(.scores, [String(localized: "Continuous HRV capture"), String(localized: "HRV window"),
                             String(localized: "Sleep staging"), String(localized: "Motion-aware wake refinement"),
                             String(localized: "Recovery")])
        hits += on(.strap, [])
        hits += on(.backup, [String(localized: "Storage")])
        hits += on(.features, [String(localized: "Hydration tracking"), String(localized: "Auto-detect workouts"),
                               String(localized: "Journal reminder"),
                               String(localized: "Keep screen on during a workout")])
        hits += on(.coach, [])
        hits += on(.advanced, [String(localized: "Test Centre"), String(localized: "Day cycle"),
                               String(localized: "Step calibration")])
        hits += on(.about, [String(localized: "How your scores work")])
        #if os(iOS)
        hits += on(.notifications, [])
        hits.append(Hit(name: String(localized: "App icon"), place: .page(.appearance)))
        hits.append(Hit(name: String(localized: "Keep screen on while syncing"), place: .page(.strap)))
        hits.append(Hit(name: Place.siri.name, place: .siri))
        #endif
        hits += [Place.alarms, .automations, .powerSaving, .backupSync, .dataSources]
            .map { Hit(name: $0.name, place: $0) }
        return hits
    }

    /// Names containing every word typed, ignoring case and accents; names that start with the text come first.
    static func matches(_ text: String, in hits: [Hit] = all) -> [Hit] {
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let found = hits.filter { hit in
            words.allSatisfy { hit.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        func leads(_ hit: Hit) -> Bool {
            hit.name.range(of: words[0], options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
        }
        return found.filter(leads) + found.filter { !leads($0) }
    }
}

struct SettingsSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(StrandPalette.textTertiary)
                .accessibilityHidden(true)
            TextField("Search settings", text: $text)
                .textFieldStyle(.plain)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(StrandPalette.textTertiary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, NoopMetrics.space4)
        .padding(.trailing, text.isEmpty ? NoopMetrics.space4 : 0)
        .frame(minHeight: 44)
        .background(StrandPalette.surfaceRaised,
                    in: RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
    }
}

struct SettingsSearchResults: View {
    let hits: [SettingsSearch.Hit]

    var body: some View {
        NoopCard(padding: 0) {
            if hits.isEmpty {
                Text("No setting with that name.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(NoopMetrics.space4)
            } else {
                VStack(spacing: 0) {
                    ForEach(hits) { hit in row(hit, isLast: hit == hits.last) }
                }
            }
        }
    }

    private func row(_ hit: SettingsSearch.Hit, isLast: Bool) -> some View {
        NavigationLink {
            destination(hit.place)
        } label: {
            HStack(spacing: NoopMetrics.space3) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.name)
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                    if hit.name != hit.place.name {
                        Text(hit.place.name)
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                }
                Spacer(minLength: NoopMetrics.space2)
                Image(systemName: "chevron.right")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, NoopMetrics.space4)
            .padding(.vertical, NoopMetrics.space3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if !isLast {
                    Rectangle().fill(StrandPalette.hairline).frame(height: 1)
                        .padding(.leading, NoopMetrics.space4)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func destination(_ place: SettingsSearch.Place) -> some View {
        switch place {
        case .page(let page): SettingsView(page: page, showingMore: true)
        case .alarms:         SmartAlarmView()
        case .automations:    AutomationsView()
        case .powerSaving:    PowerSavingView()
        case .backupSync:     BackupSyncView()
        case .dataSources:    DataSourcesView()
        #if os(iOS)
        case .siri:           SiriShortcutsSettingsView()
        #endif
        }
    }
}
