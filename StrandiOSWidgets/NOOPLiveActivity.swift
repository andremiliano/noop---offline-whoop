import WidgetKit
import SwiftUI
import ActivityKit
import StrandDesign

/// Live Activity for an active live-HR session — shown on the Lock Screen and in the Dynamic Island.
struct NOOPLiveActivity: Widget {
    /// The heart rate to draw: none once iOS has marked the banner stale. Each push is fresh for 30 s
    /// (`LiveActivityController.staleAfter`) and NOOP re-pushes a steady number well inside that, so a stale banner
    /// means the readings stopped — the strap off the wrist, or out of reach — even while NOOP itself is asleep and
    /// cannot say so: iOS redraws the banner at the stale date on its own.
    static func shownBpm(_ context: ActivityViewContext<NOOPActivityAttributes>) -> Int? {
        context.isStale ? nil : context.state.bpm
    }

    /// The zone for the shown bpm, or nil once stale / without one.
    static func shownZone(_ context: ActivityViewContext<NOOPActivityAttributes>) -> Int? {
        context.isStale ? nil : context.state.zone
    }

    /// The heart's colour: its zone's, else the neutral heart red.
    static func heartTint(_ context: ActivityViewContext<NOOPActivityAttributes>) -> Color {
        shownZone(context).map(StrandPalette.hrZoneColor) ?? StrandPalette.statusCritical
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NOOPActivityAttributes.self) { context in
            // Lock Screen / banner presentation.
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    if let sport = context.state.workoutSport, let start = context.state.workoutStart {
                        // A workout started in the app: its name and a clock that counts up on its own.
                        workoutLine(sport: sport, start: start, paused: context.state.workoutPaused)
                    } else {
                        Text(context.attributes.title)
                            .font(.caption).foregroundStyle(StrandPalette.textSecondary)
                    }
                    timerLine(context.state)
                    // The live number in its zone's colour, the zone named beside it (the Health card's look).
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "heart.fill")
                            .font(.headline)
                            .foregroundStyle(Self.heartTint(context))
                        Text(Self.shownBpm(context).map(String.init) ?? "–")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Self.shownZone(context).map(StrandPalette.hrZoneColor)
                                             ?? StrandPalette.textPrimary)
                        Text("bpm").font(.caption).foregroundStyle(StrandPalette.textSecondary)
                        if let z = Self.shownZone(context) {
                            Text("Zone \(z)")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Capsule().fill(StrandPalette.hrZoneColor(z).opacity(0.22)))
                                .foregroundStyle(StrandPalette.hrZoneColor(z))
                        }
                    }
                }
                Spacer()
                // Charge + Effort (#446) on the banner, mirroring the Dynamic Island expanded stats.
                HStack(spacing: 12) {
                    if let r = context.state.recovery {
                        bannerStat(label: String(localized: "Charge"), value: "\(r)%", tint: StrandPalette.recoveryColor(Double(r)))
                    }
                    // In a workout the Effort shown is the session's own; the day's otherwise.
                    if let e = context.state.workoutEffort ?? context.state.effort {
                        bannerStat(label: String(localized: "Effort"), value: context.state.effortText ?? "\(e)", tint: StrandPalette.effortColor)
                    }
                }
            }
            .padding()
            .activityBackgroundTint(StrandPalette.surfaceBase)
            .activitySystemActionForegroundColor(StrandPalette.textPrimary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Label("\(Self.shownBpm(context).map(String.init) ?? "–")", systemImage: "heart.fill")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Self.heartTint(context))
                        if let z = Self.shownZone(context) {
                            Text("Zone \(z)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    // Charge + Effort (#446) — one more stat alongside the leading live HR.
                    HStack(spacing: 10) {
                        if let r = context.state.recovery {
                            statColumn(label: String(localized: "Charge"), value: "\(r)%")
                        }
                        if let e = context.state.workoutEffort ?? context.state.effort {
                            statColumn(label: String(localized: "Effort"), value: context.state.effortText ?? "\(e)")
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.timerTitle != nil {
                        timerLine(context.state)
                    } else if let sport = context.state.workoutSport, let start = context.state.workoutStart {
                        workoutLine(sport: sport, start: start, paused: context.state.workoutPaused)
                    } else {
                        Text(context.attributes.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: "heart.fill").foregroundStyle(Self.heartTint(context))
            } compactTrailing: {
                // A running training clock counts down its section; else the workout counts up; else the bpm.
                if let ends = context.state.timerEnds, ends > .now {
                    Text(timerInterval: Date.now...ends, countsDown: true)
                        .monospacedDigit()
                        .foregroundStyle(context.state.timerRest == true ? StrandPalette.textSecondary
                                                                          : StrandPalette.effortColor)
                        .frame(maxWidth: 52)
                } else if let start = context.state.workoutStart, !context.state.workoutPaused {
                    Text(start, style: .timer)
                        .monospacedDigit()
                        .frame(maxWidth: 52)
                } else {
                    Text("\(Self.shownBpm(context).map(String.init) ?? "–")")
                }
            } minimal: {
                Image(systemName: "heart.fill").foregroundStyle(Self.heartTint(context))
            }
        }
    }
}

/// The training clock's section: its name with the time left (counting down by itself, or frozen while
/// paused), and the section after it. Nothing when no clock runs.
@ViewBuilder
private func timerLine(_ state: NOOPActivityAttributes.ContentState) -> some View {
    if let title = state.timerTitle {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: state.timerRest == true ? "pause.circle" : "timer").font(.caption)
                Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if let ends = state.timerEnds, ends > .now {
                    Text(timerInterval: Date.now...ends, countsDown: true)
                        .font(.subheadline.monospacedDigit())
                } else if let left = state.timerPausedLeft {
                    Text(Duration.seconds(left).formatted(.time(pattern: .minuteSecond)))
                        .font(.subheadline.monospacedDigit())
                    Image(systemName: "pause.fill").font(.caption2)
                }
            }
            .foregroundStyle(state.timerRest == true ? StrandPalette.textSecondary : StrandPalette.effortColor)
            if let next = state.timerNext {
                Text("Next: \(next)").font(.caption2).foregroundStyle(StrandPalette.textTertiary).lineLimit(1)
            }
        }
    }
}

/// A workout's name beside its running clock, or a pause mark in place of the clock while it is paused.
/// File-scope for the same reason as `bannerStat`.
@ViewBuilder
private func workoutLine(sport: String, start: Date, paused: Bool) -> some View {
    HStack(spacing: 6) {
        Image(systemName: "figure.run").font(.caption)
        Text(verbatim: sport).font(.caption.weight(.semibold))
        if paused {
            Image(systemName: "pause.fill").font(.caption2)
        } else {
            Text(start, style: .timer).font(.caption.monospacedDigit())
        }
    }
    .foregroundStyle(StrandPalette.textSecondary)
}

/// Lock-Screen banner stat column (label over value). File-scope because the `ActivityConfiguration`
/// content closure isn't a method of `NOOPLiveActivity`.
///
/// #759 - the label and value are CENTRE-aligned so each value sits directly under its own label. The
/// old `.trailing` alignment right-pinned both to the column's edge: when the value was narrower than
/// the label (e.g. "12" under "Effort") it drifted to the label's right edge instead of under it, which
/// read as "the number doesn't line up with its label". `fixedSize` stops either line truncating so the
/// pairing is never clipped at narrow widths.
@ViewBuilder
private func bannerStat(label: String, value: String, tint: Color = StrandPalette.textPrimary) -> some View {
    VStack(alignment: .center, spacing: 2) {
        Text(label).font(.caption2).foregroundStyle(StrandPalette.textSecondary)
        Text(value).font(.headline).foregroundStyle(tint)
    }
    .multilineTextAlignment(.center)
    .fixedSize()
}

/// Dynamic Island expanded-region stat column (label over value). File-scope for the same reason as
/// `bannerStat`. #759 - centre-aligned + `fixedSize` for the same value-under-its-label fix as the banner.
@ViewBuilder
private func statColumn(label: String, value: String) -> some View {
    VStack(alignment: .center, spacing: 1) {
        Text(label).font(.caption2).foregroundStyle(.secondary)
        Text(value).font(.headline)
    }
    .multilineTextAlignment(.center)
    .fixedSize()
}
