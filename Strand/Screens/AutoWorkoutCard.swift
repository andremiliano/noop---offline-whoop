import SwiftUI
import StrandDesign
import WhoopStore

/// The banner for a workout NOOP added by itself: what it thinks it was, when, and the other likely types one tap
/// away. The workout already counts, so nothing here has to be answered; closing the banner keeps it.
struct AutoWorkoutCard: View {
    @EnvironmentObject var repo: Repository
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PuffinExperiment.autoDetectWorkoutsKey) private var enabled = false

    /// On the notification's own sheet: says so when there is nothing left to look at, instead of being empty.
    var alwaysShow = false

    private var entry: AutoWorkoutEntry? { enabled ? repo.waitingAutoWorkout : nil }
    /// Just answered: the banner says what happened (and offers the way back) before it goes.
    @State private var done: Done?
    @State private var detail: Detail?

    private struct Done: Equatable { let entry: AutoWorkoutEntry; let removed: Bool }
    private struct Detail: Identifiable { let row: WorkoutRow; var id: Int { row.startTs } }

    var body: some View {
        Group {
            if let done {
                doneCard(done)
            } else if let entry {
                card(entry)
            } else if alwaysShow {
                Text(enabled ? "No new workouts to look at. Everything NOOP added is in Workouts." : "Auto-detect workouts is switched off.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(reduceMotion ? nil : NoopMotion.card, value: entry)
        .animation(reduceMotion ? nil : NoopMotion.card, value: done)
        .task(id: done) {
            guard let d = done else { return }
            try? await Task.sleep(nanoseconds: d.removed ? 6_000_000_000 : 2_500_000_000)
            if !Task.isCancelled { done = nil }
        }
        .sheet(item: $detail) { WorkoutDetailView(row: $0.row) }
    }

    private func card(_ e: AutoWorkoutEntry) -> some View {
        NoopCard(tint: StrandPalette.effortColor) {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                HStack(alignment: .top, spacing: NoopMetrics.space3) {
                    Button { open(e) } label: {
                        HStack(spacing: NoopMetrics.space3) {
                            icon(sportSymbol(e.sport), tint: StrandPalette.effortColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(WorkoutSource.displaySport(e.sport)) added")
                                    .font(StrandFont.headline)
                                    .foregroundStyle(StrandPalette.textPrimary)
                                Text(verbatim: Self.summary(e))
                                    .font(StrandFont.footnote)
                                    .foregroundStyle(StrandPalette.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(LiquidPressStyle())
                    .accessibilityHint(Text("Opens the workout"))
                    Button { repo.keepAutoWorkout(start: e.start); AutoWorkoutNotifier.clear(start: e.start) } label: {
                        Image(systemName: "xmark")
                            .font(StrandFont.caption.weight(.semibold))
                            .foregroundStyle(StrandPalette.textTertiary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, -NoopMetrics.space2)
                    .padding(.trailing, -NoopMetrics.space3)
                    .accessibilityLabel(Text("Keep the workout and close"))
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoopMetrics.space2) {
                        chip(e.sport, selected: true, e)
                        ForEach(e.alternatives, id: \.self) { chip($0, selected: false, e) }
                        Menu {
                            ForEach(WorkoutCatalog.all.map(\.name), id: \.self) { name in
                                Button { choose(name, e) } label: { Text(verbatim: WorkoutSource.displaySport(name)) }
                            }
                        } label: {
                            chipLabel(Text("More"), selected: false)
                        }
                    }
                }

                Button { remove(e) } label: {
                    Text("Not a workout")
                        .font(StrandFont.footnote.weight(.medium))
                        .foregroundStyle(StrandPalette.textTertiary)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .transition(.opacity)
    }

    private func doneCard(_ d: Done) -> some View {
        NoopCard {
            HStack(spacing: NoopMetrics.space3) {
                icon(d.removed ? "trash" : "checkmark",
                     tint: d.removed ? StrandPalette.textTertiary : StrandPalette.statusPositive)
                Text(d.removed ? "Workout removed" : "Saved as \(WorkoutSource.displaySport(d.entry.sport))")
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer(minLength: 0)
                if d.removed {
                    Button("Undo") {
                        done = nil
                        Task { await repo.restoreAutoWorkout(d.entry) }
                    }
                    .font(StrandFont.subhead.weight(.semibold))
                    .foregroundStyle(StrandPalette.accent)
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                }
            }
        }
        .transition(.opacity)
    }

    private func icon(_ name: String, tint: Color) -> some View {
        Image(systemName: name)
            .font(StrandFont.headline)
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(Circle().fill(tint.opacity(0.16)))
            .accessibilityHidden(true)
    }

    private func chip(_ sport: String, selected: Bool, _ e: AutoWorkoutEntry) -> some View {
        Button { choose(sport, e) } label: {
            chipLabel(Text(verbatim: WorkoutSource.displaySport(sport)), selected: selected)
        }
        .buttonStyle(LiquidPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func chipLabel(_ text: Text, selected: Bool) -> some View {
        text
            .font(StrandFont.subhead.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? StrandPalette.textPrimary : StrandPalette.textSecondary)
            .padding(.horizontal, NoopMetrics.space4)
            .frame(minHeight: 44)
            .background(Capsule().fill(selected ? StrandPalette.effortColor.opacity(0.22) : StrandPalette.surfaceInset))
            .overlay(Capsule().strokeBorder(selected ? StrandPalette.effortColor : .clear, lineWidth: 1.5))
            .contentShape(Capsule())
    }

    /// "12:05-12:58 · 53 min", with the day in front when it was not today.
    static func summary(_ e: AutoWorkoutEntry, calendar: Calendar = .current) -> String {
        let start = Date(timeIntervalSince1970: TimeInterval(e.start))
        let what = String(localized: "\(AutoWorkoutNotifier.timeRange(e)) · \((e.end - e.start) / 60) min")
        if calendar.isDateInToday(start) { return what }
        if calendar.isDateInYesterday(start) { return String(localized: "Yesterday") + " " + what }
        return start.formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.activeLocale)) + " " + what
    }

    private func choose(_ sport: String, _ e: AutoWorkoutEntry) {
        var changed = e
        changed.sport = sport
        done = Done(entry: changed, removed: false)
        AutoWorkoutNotifier.clear(start: e.start)
        Task { await repo.setAutoWorkoutType(start: e.start, sport: sport) }
    }

    private func remove(_ e: AutoWorkoutEntry) {
        done = Done(entry: e, removed: true)
        AutoWorkoutNotifier.clear(start: e.start)
        Task { await repo.removeAutoWorkout(start: e.start) }
    }

    private func open(_ e: AutoWorkoutEntry) {
        Task { if let row = await repo.autoWorkoutRow(e) { detail = Detail(row: row) } }
    }
}
