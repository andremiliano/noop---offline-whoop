import SwiftUI
import StrandDesign
import WhoopStore

// MARK: - Names and symbols

extension TrainTag {
    var title: String {
        switch self {
        case .chest: return String(localized: "Chest")
        case .back: return String(localized: "Back")
        case .shoulders: return String(localized: "Shoulders")
        case .biceps: return String(localized: "Biceps")
        case .triceps: return String(localized: "Triceps")
        case .legs: return String(localized: "Legs")
        case .glutes: return String(localized: "Glutes")
        case .core: return String(localized: "Core")
        case .fullBody: return String(localized: "Full body")
        case .run: return String(localized: "Running")
        case .walk: return String(localized: "Walking")
        case .bike: return String(localized: "Bike")
        case .row: return String(localized: "Row")
        case .skiErg: return String(localized: "SkiErg")
        case .swim: return String(localized: "Swim")
        case .jumpRope: return String(localized: "Jump rope")
        case .sledPush: return String(localized: "Sled push")
        case .sledPull: return String(localized: "Sled pull")
        case .burpees: return String(localized: "Burpees")
        case .wallBalls: return String(localized: "Wall balls")
        case .lunges: return String(localized: "Lunges")
        case .farmersCarry: return String(localized: "Farmers carry")
        case .boxJumps: return String(localized: "Box jumps")
        case .kettlebell: return String(localized: "Kettlebell")
        }
    }

    var symbol: String {
        switch group {
        case .muscle: return "figure.strengthtraining.traditional"
        case .cardio:
            switch self {
            case .run: return "figure.run"
            case .walk: return "figure.walk"
            case .bike: return "figure.outdoor.cycle"
            case .row: return "figure.rower"
            case .skiErg: return "figure.skiing.crosscountry"
            case .swim: return "figure.pool.swim"
            default: return "figure.jumprope"
            }
        case .functional: return "figure.strengthtraining.functional"
        }
    }
}

extension TrainTag.Group {
    var title: String {
        switch self {
        case .muscle: return String(localized: "Muscles")
        case .cardio: return String(localized: "Cardio")
        case .functional: return String(localized: "Stations and functional")
        }
    }
}

// MARK: - Chips

/// Lays chips out left to right, wrapping onto new lines.
struct ChipFlow: Layout {
    var spacing: CGFloat = NoopMetrics.space2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}

struct TrainTagChip: View {
    let tag: TrainTag
    let selected: Bool
    var suggested = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: selected ? "checkmark" : (suggested ? "sparkles" : tag.symbol))
                    .font(StrandFont.caption)
                Text(verbatim: tag.title).font(StrandFont.subhead)
            }
            .padding(.horizontal, NoopMetrics.space3)
            .padding(.vertical, NoopMetrics.space2)
            .foregroundStyle(selected ? StrandPalette.surfaceBase : StrandPalette.textPrimary)
            .background(
                Capsule().fill(selected ? StrandPalette.effortColor : StrandPalette.effortColor.opacity(suggested ? 0.16 : 0.06))
            )
            .overlay(Capsule().strokeBorder(StrandPalette.effortColor.opacity(selected ? 0 : (suggested ? 0.55 : 0.18)),
                                            lineWidth: 1))
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Whole workout

/// "What you trained": suggested tags first, the chosen ones filled, and the full list one tap away.
/// Every tap is saved at once.
struct WorkoutTagEditor: View {
    let row: WorkoutRow
    @Binding var entry: WorkoutTagEntry
    let sections: [WorkoutSections.Section]
    let timerNames: [String]
    @State private var showAll = false

    var body: some View {
        let suggestions = WorkoutTagSuggest.forWorkout(
            family: WorkoutFamily.of(row.sport), timerNames: timerNames,
            sectionTags: entry.sections.map(\.tag), sectionMoves: sections.compactMap(\.move),
            history: WorkoutSectionsLoader.tagHistory().filter { $0.ts != row.startTs },
            now: row.startTs,
            sameSport: WorkoutTagStore.sameSport(row.sport, except: row.startTs))
        let shown = entry.tags + suggestions.filter { !entry.tags.contains($0) }
        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
            if shown.isEmpty {
                Text("Tap what you trained. Suggestions appear as you tag workouts and name timer sections.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            } else {
                ChipFlow {
                    ForEach(shown, id: \.self) { t in
                        TrainTagChip(tag: t, selected: entry.tags.contains(t),
                                     suggested: !entry.tags.contains(t)) { toggle(t) }
                    }
                }
            }
            Button {
                withAnimation(StrandMotion.interactive) { showAll.toggle() }
            } label: {
                Label(showAll ? String(localized: "Fewer") : String(localized: "More"),
                      systemImage: showAll ? "chevron.up" : "plus")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.effortColor)
            }
            .buttonStyle(.plain)
            if showAll {
                ForEach(TrainTag.Group.allCases, id: \.self) { g in
                    Text(verbatim: g.title)
                        .font(StrandFont.overline)
                        .foregroundStyle(StrandPalette.textSecondary)
                    ChipFlow {
                        ForEach(TrainTag.allCases.filter { $0.group == g && !shown.contains($0) }, id: \.self) { t in
                            TrainTagChip(tag: t, selected: false) { toggle(t) }
                        }
                    }
                }
            }
        }
    }

    private func toggle(_ t: TrainTag) {
        if let i = entry.tags.firstIndex(of: t) { entry.tags.remove(at: i) } else { entry.tags.append(t) }
        entry.startTs = row.startTs
        WorkoutTagStore.save(entry, sport: row.sport)
    }
}

// MARK: - One section

/// The sections one pick applies to: one, or every section sharing a name.
struct SectionPick: Identifiable {
    let sections: [WorkoutSections.Section]
    var id: Int { sections.first?.start ?? 0 }
}

/// Picks what a section was (or every section sharing its name): suggestions for how it moved first,
/// then everything.
struct SectionTagPicker: View {
    let sections: [WorkoutSections.Section]
    let row: WorkoutRow
    @Binding var entry: WorkoutTagEntry
    /// The sections' average heart rate as a share of the wearer's maximum, when known.
    var intensity: Double? = nil
    @Environment(\.dismiss) private var dismiss

    private var section: WorkoutSections.Section { sections[0] }
    private var starts: Set<Int> { Set(sections.map(\.start)) }

    var body: some View {
        let current = entry.sections.first { $0.start == section.start }?.tag
        let name: String? = { if case .named(let n) = section.label { return n }; return nil }()
        let suggestions = WorkoutTagSuggest.forSection(
            move: section.move, name: name,
            isHyrox: row.sport.caseInsensitiveCompare("Hyrox") == .orderedSame,
            isRest: section.label == .rest,
            taggedInWorkout: entry.sections.filter { !starts.contains($0.start) }.sorted { $0.start < $1.start }.map(\.tag),
            history: Array(WorkoutTagStore.all().values.filter { $0.startTs != row.startTs }),
            intensity: intensity)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                    if !suggestions.isEmpty {
                        Text("Suggested").font(StrandFont.overline).foregroundStyle(StrandPalette.textSecondary)
                        ChipFlow {
                            ForEach(suggestions, id: \.self) { t in
                                TrainTagChip(tag: t, selected: t == current, suggested: true) { pick(t) }
                            }
                        }
                    }
                    ForEach(TrainTag.Group.allCases, id: \.self) { g in
                        Text(verbatim: g.title).font(StrandFont.overline).foregroundStyle(StrandPalette.textSecondary)
                        ChipFlow {
                            ForEach(TrainTag.allCases.filter { $0.group == g && !suggestions.contains($0) }, id: \.self) { t in
                                TrainTagChip(tag: t, selected: t == current) { pick(t) }
                            }
                        }
                    }
                }
                .padding(NoopMetrics.cardPadding)
            }
            .background(StrandPalette.surfaceBase)
            .navigationTitle(Text("What was this?"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if current != nil {
                    ToolbarItem(placement: .destructiveAction) { Button("Clear") { pick(nil) } }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }

    private func pick(_ t: TrainTag?) {
        entry.sections.removeAll { starts.contains($0.start) }
        if let t {
            for s in sections { entry.sections.append(.init(start: s.start, tag: t, move: s.move.map { "\($0)" })) }
        }
        entry.startTs = row.startTs
        WorkoutTagStore.save(entry, sport: row.sport)
        dismiss()
    }
}

// MARK: - After a workout

/// Shown once a workout is saved: what it looked like, with one-tap suggestions for what was trained.
struct WorkoutTrainedSheet: View {
    let row: WorkoutRow
    @EnvironmentObject private var repo: Repository
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var entry = WorkoutTagEntry(startTs: 0)
    @State private var loaded: WorkoutSectionsLoader.Result?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                    Text("What did you train?")
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("Tap what fits. Suggestions come from your timer, how you moved and what you usually train.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                    if let loaded {
                        WorkoutTagEditor(row: row, entry: $entry, sections: loaded.sections,
                                         timerNames: loaded.timerNames)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(NoopMetrics.cardPadding)
            }
            .background(StrandPalette.surfaceBase)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
        .task {
            entry = WorkoutTagStore.load(startTs: row.startTs, sport: row.sport)
            loaded = await WorkoutSectionsLoader.load(row: row, repo: repo, stepsFromStrap: false,
                                                      ticksPerStep: 1)
            if let loaded { entry = WorkoutTagStore.autofill(entry, sections: loaded.sections, sport: row.sport) }
        }
    }
}

/// The last two weeks from the wearer's own tags: what they trained and how often, and the muscles they
/// usually train that have not come up. Hidden until something has been tagged.
struct TrainingBalanceCard: View {
    /// Changes when the workouts reload, so a tag set on a workout's page shows on return.
    let reloadKey: Int
    @State private var summary: TrainingBalance.Summary?

    var body: some View {
        Group {
            if let summary {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    SectionHeader("Training balance", overline: "Last 14 days · from your tags")
                    NoopCard(tint: StrandPalette.effortColor) {
                        VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                            if summary.trained.isEmpty {
                                Text("Nothing tagged in the last 14 days.")
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            } else {
                                ChipFlow(spacing: NoopMetrics.space2) {
                                    ForEach(summary.trained, id: \.tag) { row in
                                        HStack(spacing: NoopMetrics.space1) {
                                            Image(systemName: row.tag.symbol)
                                            Text(verbatim: row.tag.title)
                                            Text(verbatim: "\(row.times)")
                                                .font(StrandFont.captionNumber)
                                                .foregroundStyle(StrandPalette.effortColor)
                                        }
                                        .font(StrandFont.subhead)
                                        .foregroundStyle(StrandPalette.textPrimary)
                                        .padding(.horizontal, NoopMetrics.space3)
                                        .frame(minHeight: 34)
                                        .background(Capsule().fill(StrandPalette.surfaceInset))
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel(Text(verbatim: [row.tag.title, String(localized: "\(row.times) times"),
                                                                            Self.ago(row.daysAgo)].joined(separator: ", ")))
                                    }
                                }
                            }
                            if !summary.missing.isEmpty {
                                Text(String(localized: "Not in 14 days: \(summary.missing.map(\.title).formatted(.list(type: .and)))"))
                                    .font(StrandFont.footnote)
                                    .foregroundStyle(StrandPalette.statusWarning)
                            }
                        }
                    }
                }
            }
        }
        // On appear too: a tag set on a workout's page shows when the list comes back on screen.
        .onAppear(perform: reload)
        .onChangeCompat(of: reloadKey) { _ in reload() }
    }

    private func reload() {
        summary = TrainingBalance.summary(history: WorkoutSectionsLoader.tagHistory(),
                                          now: Int(Date().timeIntervalSince1970))
    }

    private static func ago(_ days: Int) -> String {
        days == 0 ? String(localized: "today") : String(localized: "\(days) days ago")
    }
}
