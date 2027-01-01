import SwiftUI
import WhoopStore
import StrandDesign

// MARK: - What the page shows from the wearer's own numbers (no model involved)

/// The day at a glance: today's scores against the wearer's own recent average. Pure and model-free, so the
/// page is useful the moment it opens, with or without a written brief.
struct CoachGlance: Equatable {
    struct Stat: Equatable, Identifiable {
        let id: String
        let label: String
        let value: String
        /// Signed difference from the average of the 14 days before, in the stat's own unit; nil without a baseline.
        let delta: Double?
        let deltaText: String?
        /// Whether a higher number is the good direction (false for resting heart rate).
        let higherIsBetter: Bool
    }

    let day: String
    let charge: Double?
    /// Set when `charge` is an earlier night's: whose it is, and whether it is too old to advise on.
    let chargeCaption: String?
    let chargeStale: Bool
    /// Today's Effort on the wearer's scale, and the band to aim for given today's Charge; nil without Charge.
    let effort: Double?
    let effortTarget: ClosedRange<Double>?
    let effortMax: Double
    let stats: [Stat]
    /// Charge for the last seven days, oldest first; nil where unscored.
    let week: [(day: String, charge: Double?)]

    @MainActor static func make(from days: [DailyMetric], scale: EffortScale = .hundred, now: Date = Date()) -> CoachGlance? {
        guard let last = days.last else { return nil }
        // The night the ring describes: after midnight the newest row is an empty new day. Effort stays today's.
        let night = Repository.widgetAnchor(days: days, now: now) ?? last
        let prior = Array(days.filter { $0.day < night.day }.suffix(14))
        func avg(_ f: (DailyMetric) -> Double?) -> Double? {
            let v = prior.compactMap(f)
            return v.count >= 3 ? v.reduce(0, +) / Double(v.count) : nil
        }
        func stat(_ id: String, _ label: String, _ value: Double?, format: (Double) -> String,
                  baseline: Double?, unit: String, higherIsBetter: Bool = true) -> Stat? {
            guard let value else { return nil }
            let delta = baseline.map { value - $0 }
            let text = delta.map { d -> String in
                let r = Int(d.rounded())
                return r == 0 ? String(localized: "usual") : String(format: "%+d%@", r, unit)
            }
            return Stat(id: id, label: label, value: format(value), delta: delta, deltaText: text,
                        higherIsBetter: higherIsBetter)
        }
        let stats = [
            stat("effort", String(localized: "Effort"), last.strain.map { UnitFormatter.effortValue($0, scale: scale) },
                 format: { String(format: scale == .whoop ? "%.1f" : "%.0f", locale: AppLanguage.activeLocale, $0) },
                 baseline: avg { $0.strain.map { UnitFormatter.effortValue($0, scale: scale) } }, unit: ""),
            stat("rest", String(localized: "Sleep"), night.totalSleepMin.map { $0 / 60 },
                 format: { String(format: "%.1fh", locale: AppLanguage.activeLocale, $0) },
                 baseline: avg { $0.totalSleepMin.map { $0 / 60 } }, unit: "h"),
            stat("hrv", String(localized: "HRV"), night.avgHrv, format: { "\(Int($0.rounded())) ms" },
                 baseline: avg { $0.avgHrv }, unit: ""),
            stat("rhr", String(localized: "Resting HR"), night.restingHr.map(Double.init), format: { "\(Int($0.rounded())) bpm" },
                 baseline: avg { $0.restingHr.map(Double.init) }, unit: "", higherIsBetter: false),
        ].compactMap { $0 }
        let week = days.suffix(7).map { (day: $0.day, charge: $0.recovery) }
        // Charge through the one shared anchor Today, the widgets and the Live Activity use: an unscored
        // today carries the last scored night, so the page never shows "–" beside Today's figure.
        let todayKey = Repository.logicalDayKey(now)
        let anchor = Repository.widgetAnchor(days: days, logicalKey: todayKey, localKey: Repository.localDayKey(now))
        let charge = anchor?.recovery
        let carried = charge == nil ? nil : anchor.flatMap { $0.day < todayKey ? $0.day : nil }
        let stale = carried.map { TodayView.isCarryStale(priorDayKey: $0, todayKey: todayKey) } ?? false
        return CoachGlance(day: last.day, charge: charge,
                           chargeCaption: carried.map { TodayView.carriedCaption(priorDayKey: $0, todayKey: todayKey) },
                           chargeStale: stale,
                           effort: last.strain.map { UnitFormatter.effortValue($0, scale: scale) },
                           effortTarget: stale ? nil : EffortTarget.band(charge: charge, scale: scale, day: todayKey, days: days),
                           effortMax: EffortTarget.axisMax(scale), stats: stats, week: week)
    }

    static func == (a: CoachGlance, b: CoachGlance) -> Bool {
        a.day == b.day && a.charge == b.charge && a.chargeCaption == b.chargeCaption && a.effort == b.effort && a.effortTarget == b.effortTarget
            && a.stats == b.stats
            && a.week.map(\.day) == b.week.map(\.day) && a.week.map(\.charge) == b.week.map(\.charge)
    }
}

// MARK: - The Coach tab: a brief to read, a chat one tap away

/// Coach opens on today's brief laid out as a page; the conversation is one tap away in the Ask card.
///
/// The brief is written by the model on the device when it has one (no key, nothing leaves it), or by the
/// provider the wearer chose, falling back to the device model if that provider cannot answer.
struct CoachHomeView: View {
    @EnvironmentObject var coach: AICoachEngine
    @EnvironmentObject var repo: Repository

    @State private var showChat = false

    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.hundred.rawValue
    private var glance: CoachGlance? {
        CoachGlance.make(from: repo.days, scale: UnitPrefs.resolveEffortScale(effortScaleRaw))
    }

    var body: some View {
        ScreenScaffold(title: "Coach",
                       subtitle: "Your day at a glance, written from your own numbers.",
                       onRefresh: { await coach.loadPageBrief(force: true) },
                       topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                sourceBar
                if let note = coach.fallbackNote { fallbackBanner(note) }
                hero
                if coach.pageBriefLoading && coach.pageBrief == nil { writing }
                if let error = coach.pageBriefError, coach.pageBrief == nil { problem(error) }
                if let brief = coach.pageBrief {
                    // Written from the last night it had; with that night days old it is advice for another day.
                    if glance?.chargeStale != true, !brief.today.isEmpty || coach.tonight != nil { todayCard(brief) }
                }
                askCard
                footer
            }
        }
        .sheet(isPresented: $showChat) { chatSheet }
        .task {
            // What opening the old chat did: restore the saved conversation, surface a brief the morning
            // notification already wrote, and arm the next scheduled one.
            await coach.loadPersistedMessagesIfNeeded()
            coach.retireStaleConversationIfNeeded()
            if coach.messages.isEmpty, let stored = CoachBriefScheduler.consumeStoredBrief() {
                coach.surfaceScheduledBrief(stored)
            }
            coach.dropOutdatedBrief()
            CoachBriefScheduler.activateIfEnabled { await coach.generateBrief() }
        }
        // On opening, and again whenever data lands: opened early, the page has no nights to write from. The
        // brief is rewritten only if its numbers changed, in its own task so a later refresh cannot cancel it.
        .task(id: repo.refreshSeq) {
            coach.dropOutdatedBrief()
            Task { await coach.loadPageBrief() }
            coach.tonight = await TonightPlan.current(repo: repo)
        }
        // A question handed over by the Today launcher: the chat is where it is sent.
        .task(id: coach.pendingPrompt) {
            if coach.pendingPrompt?.isEmpty == false { showChat = true }
        }
        .onChangeCompat(of: coach.provider) { _ in
            Task { await coach.loadPageBrief() }
        }
    }

    // MARK: Source + provider

    private var sourceBar: some View {
        HStack(spacing: NoopMetrics.space2) {
            Image(systemName: coach.pageBriefSource == "On this device" ? "iphone" : "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(StrandPalette.accent)
            Text(verbatim: sourceText)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textSecondary)
            if let date = coach.pageBriefDate {
                Text(date, style: .time)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer()
            if coach.pageBriefLoading { ProgressView().controlSize(.small) }
            Button {
                Task { await coach.loadPageBrief(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            .buttonStyle(.plain)
            .disabled(coach.pageBriefLoading)
            .accessibilityLabel(String(localized: "Write a new brief"))
            providerMenu
        }
    }

    private var sourceText: String {
        guard let source = coach.pageBriefSource else { return String(localized: "Coach") }
        return source == "On this device" ? String(localized: "Written on this device")
                                          : String(localized: "Written by \(source)")
    }

    /// Choosing what writes the brief: the model on this device, or a provider with the wearer's own key.
    private var providerMenu: some View {
        Menu {
            Section(String(localized: "Written by")) {
                ForEach(AIProvider.allCases) { p in
                    Button {
                        coach.provider = p
                        // A provider with no key yet needs one: the chat's setup card is where it goes.
                        if p != .onDevice, !coach.isConfigured { showChat = true }
                    } label: {
                        if coach.provider == p {
                            Label(p.displayName, systemImage: "checkmark")
                        } else {
                            Text(p.displayName)
                        }
                    }
                    .disabled(p == .onDevice && !OnDeviceAI.isAvailable)
                }
            }
            Toggle(String(localized: "Use this device if the provider fails"), isOn: $coach.fallbackToDevice)
            if case .unavailable(let why) = OnDeviceAI.status {
                Text(verbatim: why)
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(StrandPalette.textSecondary)
        }
        .accessibilityLabel(String(localized: "Choose what writes the brief"))
    }

    // MARK: Hero

    private var hero: some View {
        StrandCard(padding: NoopMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                HStack(alignment: .center, spacing: NoopMetrics.space3) {
                    ChargeRing(value: glance?.charge)
                        .frame(width: 84, height: 84)
                    VStack(alignment: .leading, spacing: 6) {
                        // The verdict is the Charge band's, as on Today: a model headline once called a 63
                        // "low readiness" beside the very ring that said otherwise.
                        Text(verbatim: glance?.charge == nil
                             ? coach.pageBrief?.headline.coachPlain.nonEmpty ?? Self.dayTitle(nil)
                             : glance?.chargeStale == true
                             ? String(localized: "No recent night to go on. Sync your strap to get today's advice.")
                             : Self.dayTitle(glance?.charge))
                            .font(StrandFont.headline)
                            .foregroundStyle(StrandPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let caption = glance?.chargeCaption {
                            Text(verbatim: caption)
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                        if glance?.chargeStale != true, let r = coach.pageBrief?.readiness, !r.isEmpty {
                            Text(r.coachInline)
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let stats = glance?.stats.filter({ $0.id != "effort" }), !stats.isEmpty {
                    Divider().overlay(StrandPalette.hairline)
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(stats) { StatColumn(stat: $0) }
                    }
                    Text("Compared with your usual over the last 14 days")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
        }
    }

    /// A plain headline for the page before (or without) a written one.
    static func dayTitle(_ charge: Double?) -> String {
        guard let c = charge else { return String(localized: "Waiting for today's numbers") }
        switch c {
        case 67...: return String(localized: "Green light today")
        case 34..<67: return String(localized: "Steady day")
        default: return String(localized: "Recovery day")
        }
    }

    // MARK: Sections

    /// One card, not four: what to do today and tonight, a line each with an icon to scan by.
    private func todayCard(_ brief: CoachBriefContent) -> some View {
        var rows: [(icon: String, title: String, detail: String)] = brief.today.enumerated().map {
            (Self.icon(for: $0.element.title, index: $0.offset), $0.element.title.coachPlain, $0.element.detail)
        }
        if let t = coach.tonight { rows.append(("moon.stars.fill", String(localized: "Tonight"), Self.tonightText(t))) }
        return VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Text("Today").strandOverline()
            StrandCard(padding: NoopMetrics.cardPadding) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                        if i > 0 { Divider().overlay(StrandPalette.hairline) }
                        HStack(alignment: .top, spacing: NoopMetrics.space3) {
                            Image(systemName: r.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(r.icon == "moon.stars.fill" ? StrandPalette.restLine : StrandPalette.accent)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: r.title)
                                    .font(StrandFont.subhead.weight(.semibold))
                                    .foregroundStyle(StrandPalette.textPrimary)
                                Text(r.detail.coachInline)
                                    .font(StrandFont.subhead)
                                    .foregroundStyle(StrandPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// Tonight in one line, from the plan Today shows.
    static func tonightText(_ t: TonightPlan.Plan) -> String {
        let need = GlanceDuration.text(minutes: t.needMin)
        guard let bed = t.asleepBy, let wake = t.wake else { return String(localized: "Aim for \(need) of sleep.") }
        let clock = { (d: Date) in GlanceFormat.time(Int(d.timeIntervalSince1970)) }
        // Says where the wake time comes from: the page cannot know when they will get up.
        return t.wakeSource == .setting
            ? String(localized: "Aim to be asleep around \(clock(bed)). That gives you \(need) before your \(clock(wake)) wake time.")
            : String(localized: "Aim to be asleep around \(clock(bed)). That gives you \(need) if you get up around \(clock(wake)), as you usually do.")
    }

    static func icon(for title: String, index: Int) -> String {
        let t = title.lowercased()
        if t.contains("train") || t.contains("workout") || t.contains("lift") || t.contains("run") { return "figure.run" }
        if t.contains("sleep") || t.contains("bed") || t.contains("rest") { return "bed.double.fill" }
        if t.contains("fuel") || t.contains("eat") || t.contains("food") || t.contains("hydrat") { return "fork.knife" }
        if t.contains("recover") || t.contains("easy") || t.contains("mobility") { return "leaf.fill" }
        return ["bolt.fill", "heart.fill", "star.fill"][index % 3]
    }

    // MARK: States

    private var writing: some View {
        StrandCard(padding: NoopMetrics.cardPadding) {
            HStack(spacing: NoopMetrics.space3) {
                ProgressView()
                Text("Writing today's brief…")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
        }
    }

    private func problem(_ message: String) -> some View {
        StrandCard(padding: NoopMetrics.cardPadding) {
            VStack(alignment: .leading, spacing: NoopMetrics.space2) {
                Text(verbatim: message)
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await coach.loadPageBrief(force: true) } }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func fallbackBanner(_ note: String) -> some View {
        Label {
            Text(verbatim: note).font(StrandFont.caption)
        } icon: {
            Image(systemName: "iphone")
        }
        .foregroundStyle(StrandPalette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The questions people actually ask, one tap from an answer: each opens the chat and sends.
    private var askCard: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Text("Ask").strandOverline()
            VStack(spacing: NoopMetrics.space2) {
                ForEach([nil] + CoachPrompts.suggestions.map(Optional.some), id: \.self) { q in
                    Button { if let q { coach.pendingPrompt = q } else { showChat = true } } label: {
                        HStack {
                            Text(verbatim: q ?? String(localized: "Ask the coach a question"))
                                .font(StrandFont.subhead.weight(q == nil ? .semibold : .regular))
                                .foregroundStyle(q == nil ? StrandPalette.accent : StrandPalette.textPrimary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: q == nil ? "bubble.left.and.text.bubble.right.fill" : "arrow.up.right")
                                .font(StrandFont.caption)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                        .padding(.horizontal, NoopMetrics.space3)
                        .padding(.vertical, NoopMetrics.space2 + 2)
                        .background(RoundedRectangle(cornerRadius: NoopVisualStyle.compactRadius, style: .continuous)
                            .fill(StrandPalette.surfaceRaised))
                    }
                    .buttonStyle(LiquidPressStyle())
                }
            }
        }
    }

    private var footer: some View {
        Text("Coaching from your own data, not medical advice.")
            .font(StrandFont.caption)
            .foregroundStyle(StrandPalette.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Chat sheet

    private var chatSheet: some View {
        Group {
            if coach.isConfigured {
                CoachChatView(onDone: { showChat = false })
            } else {
                // Not set up: the original screen carries the provider and key setup.
                NavigationStack {
                    CoachView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showChat = false }
                            }
                        }
                }
            }
        }
        .environmentObject(coach)
        .environmentObject(repo)
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 680)
        #endif
    }
}

// MARK: - Pieces

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// The day's Charge as a ring, the number in the middle; a dash while there is none.
private struct ChargeRing: View {
    let value: Double?

    var body: some View {
        ZStack {
            Circle().stroke(StrandPalette.surfaceInset, lineWidth: 9)
            if let value {
                Circle()
                    .trim(from: 0, to: min(max(value, 0), 100) / 100)
                    // The same colour as Today's Charge ring for this value.
                    .stroke(StrandPalette.recoveryColor(value), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(verbatim: value.map { "\(Int($0.rounded()))" } ?? "–")
                    .font(StrandFont.number(26))
                    .foregroundStyle(StrandPalette.textPrimary)
                Text("Charge").font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Charge"))
        .accessibilityValue(Text(verbatim: value.map { "\(Int($0.rounded())) percent" } ?? "none"))
    }
}

private struct StatColumn: View {
    let stat: CoachGlance.Stat

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: stat.value)
                .font(StrandFont.number(17))
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(verbatim: stat.label)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textSecondary)
            if let t = stat.deltaText {
                Text(verbatim: Self.arrow(stat.delta) + t.trimmingCharacters(in: CharacterSet(charactersIn: "+-−")))
                    .font(StrandFont.caption.weight(.medium))
                    .foregroundStyle(color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// ▲ above usual, ▼ below, nothing when it is the usual.
    private static func arrow(_ d: Double?) -> String {
        guard let d, abs(d) >= 0.5 else { return "" }
        return d > 0 ? "▲ " : "▼ "
    }

    private var color: Color {
        guard let d = stat.delta, abs(d) >= 0.5 else { return StrandPalette.textTertiary }
        return (d > 0) == stat.higherIsBetter ? StrandPalette.statusPositive : StrandPalette.metricAmber
    }
}
