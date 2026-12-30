import SwiftUI
import StrandDesign

/// The training clock opened from a live workout: set up an EMOM, intervals or a countdown (repeated as
/// blocks if wanted), choose the strap buzz for each moment, then run it. While it runs, the sheet is a big
/// glanceable clock with what is on now and what is next; the strap does the telling, so the phone can stay
/// in a pocket. The clock itself lives on `AppModel.workoutTimer`, so closing this sheet does not stop it.
struct WorkoutTimerSheet: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var timer: WorkoutTimer
    /// Shown above the settings when they came from a scanned photo.
    var note: String? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var draft = WorkoutTimerConfig()
    @State private var loaded = false
    @State private var presets: [WorkoutTimerPresets.Preset] = []
    @State private var naming = false
    @State private var presetName = ""
    /// An acronym, the same in every language.
    private static let emom = "EMOM"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                    if timer.isActive { running } else { setup }
                }
                .screenPadding()
                .padding(.vertical, NoopMetrics.space4)
            }
            .background(StrandPalette.surfaceBase)
            .navigationTitle(Text("Timer"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            guard !loaded else { return }
            draft = timer.config
            presets = WorkoutTimerPresets.all()
            loaded = true
        }
        .alert(Text("Save timer"), isPresented: $naming) {
            TextField(String(localized: "Name"), text: $presetName)
            Button("Save") {
                WorkoutTimerPresets.save(presetName, draft)
                presets = WorkoutTimerPresets.all()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saved timers load with one tap.")
        }
    }

    // MARK: - Running

    @ViewBuilder private var running: some View {
        let now = timer.now
        let current = timer.current(at: now)
        let seg = current?.segment
        VStack(spacing: NoopMetrics.space3) {
            Text(verbatim: segmentTitle(seg))
                .font(StrandFont.title2)
                .foregroundStyle(segmentColor(seg))
                .multilineTextAlignment(.center)
            Text(verbatim: clock(current?.remaining ?? 0))
                .font(StrandFont.number(88)).monospacedDigit()
                .foregroundStyle(StrandPalette.textPrimary)
                .contentTransition(.numericText())
            if let seg {
                ProgressView(value: Double(seg.seconds - (current?.remaining ?? 0)), total: Double(seg.seconds))
                    .tint(segmentColor(seg))
                Text(verbatim: position(seg))
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
            }
            if let next = nextWork(after: seg) {
                Text(verbatim: String(localized: "Next: \(next)"))
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Text(verbatim: String(localized: "\(clock(max(0, timer.totalSeconds - timer.elapsed(at: now)))) left in total"))
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
            if timer.isPaused {
                StatePill("Paused", tone: .warning)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, NoopMetrics.space4)
        HStack(spacing: NoopMetrics.gap) {
            NoopButton(timer.isPaused ? "Resume" : "Pause",
                       systemImage: timer.isPaused ? "play.fill" : "pause.fill",
                       kind: .primary, fullWidth: true) { timer.togglePause() }
            NoopButton("Stop", systemImage: "stop.fill", kind: .secondary, fullWidth: true) { timer.stop() }
        }
    }

    private func segmentTitle(_ seg: WorkoutTimerPlan.Segment?) -> String {
        guard let seg else { return String(localized: "Done") }
        switch seg.kind {
        case .work: return seg.name ?? String(localized: "Work")
        case .rest: return String(localized: "Rest")
        case .blockRest: return String(localized: "Rest between blocks")
        }
    }

    private func segmentColor(_ seg: WorkoutTimerPlan.Segment?) -> Color {
        switch seg?.kind {
        case .work: return StrandPalette.effortColor
        case .rest, .blockRest: return StrandPalette.restColor
        case nil: return StrandPalette.statusPositive
        }
    }

    /// "Minute 3 of 10 · Block 1 of 3", "Round 3 of 8", or just the block for a countdown.
    private func position(_ seg: WorkoutTimerPlan.Segment) -> String {
        let cfg = timer.config
        var parts: [String] = []
        switch cfg.mode {
        case .emom:
            parts.append(cfg.emomEverySec == 60
                         ? String(localized: "Minute \(seg.step) of \(seg.stepsInBlock)")
                         : String(localized: "Interval \(seg.step) of \(seg.stepsInBlock)"))
        case .intervals: parts.append(String(localized: "Round \(seg.step) of \(seg.stepsInBlock)"))
        case .countdown: break
        }
        if cfg.blocks > 1 { parts.append(String(localized: "Block \(seg.block) of \(cfg.blocks)")) }
        return parts.joined(separator: " · ")
    }

    private func nextWork(after seg: WorkoutTimerPlan.Segment?) -> String? {
        guard let seg else { return nil }
        let segs = WorkoutTimerPlan.segments(timer.config)
        return segs.first(where: { $0.start >= seg.end && $0.kind == .work })?.name
    }

    // MARK: - Setup

    @ViewBuilder private var setup: some View {
        if let note {
            Label { Text(verbatim: note) } icon: { Image(systemName: "text.viewfinder") }
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .padding(NoopMetrics.space3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: NoopVisualStyle.compactRadius, style: .continuous)
                    .fill(StrandPalette.surfaceInset))
        }
        if !presets.isEmpty { presetsRow }
        Picker("", selection: $draft.mode) {
            Text(verbatim: Self.emom).tag(WorkoutTimerConfig.Mode.emom)
            Text("Intervals").tag(WorkoutTimerConfig.Mode.intervals)
            Text("Countdown").tag(WorkoutTimerConfig.Mode.countdown)
        }
        .pickerStyle(.segmented)

        NoopCard {
            VStack(spacing: NoopMetrics.space3) {
                switch draft.mode {
                case .emom:
                    timeRow(String(localized: "Every"), $draft.emomEverySec, range: 10...600, step: 5)
                    timeRow(String(localized: "For"), $draft.emomTotalSec, range: 60...3_600, step: 60)
                case .intervals:
                    timeRow(String(localized: "Work"), $draft.workSec, range: 5...1_800, step: 5)
                    timeRow(String(localized: "Rest"), $draft.restSec, range: 0...900, step: 5)
                    countRow(String(localized: "Rounds"), $draft.rounds, range: 1...50)
                case .countdown:
                    timeRow(String(localized: "Time"), $draft.countdownSec, range: 60...7_200, step: 60)
                }
                Divider().overlay(StrandPalette.hairline)
                countRow(String(localized: "Blocks"), $draft.blocks, range: 1...10)
                if draft.blocks > 1 {
                    timeRow(String(localized: "Rest between blocks"), $draft.blockRestSec, range: 0...900, step: 15)
                }
                Text(verbatim: String(localized: "\(clock(WorkoutTimerPlan.totalSeconds(draft))) in total"))
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }

        if draft.mode != .countdown { namesCard }
        buzzCard

        NoopButton("Start timer", systemImage: "play.fill", kind: .primary, fullWidth: true) {
            timer.start(draft)
        }
        NoopButton("Save timer", systemImage: "bookmark", kind: .secondary, fullWidth: true) {
            presetName = presets.first { $0.config == draft }?.name ?? ""
            naming = true
        }
    }

    /// Saved timers: tap loads one into the settings (never starts it); hold to delete.
    private var presetsRow: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.space2) {
            Text("Saved")
                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                .foregroundStyle(StrandPalette.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: NoopMetrics.space2) {
                    ForEach(presets) { p in
                        Button { draft = p.config } label: {
                            Label { Text(verbatim: p.name) } icon: {
                                Image(systemName: draft == p.config ? "checkmark" : "bookmark")
                            }
                            .font(StrandFont.subhead.weight(.semibold))
                            .foregroundStyle(draft == p.config ? StrandPalette.effortColor : StrandPalette.textPrimary)
                            .padding(.horizontal, NoopMetrics.space3)
                            .frame(minHeight: 36)
                            .background(Capsule().fill(StrandPalette.surfaceInset))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                WorkoutTimerPresets.delete(p.name)
                                presets = WorkoutTimerPresets.all()
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                }
            }
        }
    }

    /// Optional exercise names that alternate odd / even, one pair per block.
    private var namesCard: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Exercises", overline: "Optional")
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    ForEach(0..<max(1, draft.blocks), id: \.self) { b in
                        if draft.blocks > 1 {
                            Text(verbatim: String(localized: "Block \(b + 1)"))
                                .font(StrandFont.overline).tracking(StrandFont.overlineTracking)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                        nameField(String(localized: "Odd: e.g. Ski"), nameBinding(block: b, slot: 0))
                        nameField(String(localized: "Even: e.g. Burpee broad jump"), nameBinding(block: b, slot: 1))
                    }
                    Text("The name on screen alternates each interval, so you know what is next.")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
        }
    }

    private func nameField(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .font(StrandFont.body)
            .foregroundStyle(StrandPalette.textPrimary)
            .padding(.horizontal, NoopMetrics.space3)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: NoopVisualStyle.compactRadius, style: .continuous)
                .fill(StrandPalette.surfaceInset))
    }

    private func nameBinding(block: Int, slot: Int) -> Binding<String> {
        Binding(
            get: {
                guard draft.names.indices.contains(block), draft.names[block].indices.contains(slot) else { return "" }
                return draft.names[block][slot]
            },
            set: { value in
                while draft.names.count <= block { draft.names.append([]) }
                while draft.names[block].count <= slot { draft.names[block].append("") }
                draft.names[block][slot] = value
            })
    }

    /// The strap buzz for each moment, each with a try-it button.
    private var buzzCard: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Strap buzz", overline: "Vibrations")
            NoopCard {
                VStack(spacing: NoopMetrics.space2) {
                    buzzRow(String(localized: "Start"), $draft.startBuzz)
                    buzzRow(String(localized: "Switch exercise"), $draft.switchBuzz)
                    buzzRow(String(localized: "Rest"), $draft.restBuzz)
                    buzzRow(String(localized: "Get ready"), $draft.warningBuzz)
                    if draft.warningBuzz != .off {
                        HStack {
                            Text("Warn before a change")
                                .font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
                            Spacer()
                            Picker("", selection: $draft.warningSec) {
                                ForEach([3, 5, 10, 15, 20], id: \.self) { Text(verbatim: secondsLabel($0)).tag($0) }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                    buzzRow(String(localized: "Finish"), $draft.finishBuzz)
                }
            }
        }
    }

    private func buzzRow(_ title: String, _ value: Binding<WorkoutTimerConfig.Buzz>) -> some View {
        HStack {
            Text(verbatim: title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
            Spacer()
            Picker("", selection: value) {
                ForEach(WorkoutTimerConfig.Buzz.allCases, id: \.self) { Text(verbatim: buzzName($0)).tag($0) }
            }
            .pickerStyle(.menu)
            Button {
                let loops = value.wrappedValue.loops
                if loops > 0 { model.buzz(loops: loops) }
            } label: {
                Image(systemName: "waveform")
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(StrandPalette.accent)
            .disabled(value.wrappedValue == .off)
            .accessibilityLabel(Text("Try this buzz"))
        }
    }

    private func secondsLabel(_ n: Int) -> String { "\(n) s" }

    private func buzzName(_ b: WorkoutTimerConfig.Buzz) -> String {
        switch b {
        case .off: return String(localized: "Off")
        case .tap: return String(localized: "Tap")
        case .double: return String(localized: "Double")
        case .triple: return String(localized: "Triple")
        case .long: return String(localized: "Long")
        }
    }

    // MARK: - Rows

    private func timeRow(_ title: String, _ value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack {
                Text(verbatim: title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                Spacer()
                Text(verbatim: clock(value.wrappedValue)).font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
            }
        }
    }

    private func countRow(_ title: String, _ value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(verbatim: title).font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
                Spacer()
                Text(verbatim: "\(value.wrappedValue)").font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
            }
        }
    }

    private func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The running timer as one line on the live workout screen: what is on, the seconds left, paused or not.
/// Nothing at all when no timer runs. Tapping it reopens the full clock.
struct WorkoutTimerStrip: View {
    @ObservedObject var timer: WorkoutTimer
    let onTap: () -> Void

    static func mmss(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    var body: some View {
        if timer.isActive, let current = timer.current(at: timer.now) {
            let seg = current.segment
            let s = max(0, current.remaining)
            Button(action: onTap) {
                HStack(spacing: NoopMetrics.space3) {
                    Image(systemName: timer.isPaused ? "pause.circle.fill" : "timer")
                        .foregroundStyle(seg.kind == .work ? StrandPalette.effortColor : StrandPalette.restColor)
                    Text(verbatim: seg.kind == .work ? (seg.name ?? String(localized: "Work"))
                                                     : String(localized: "Rest"))
                        .font(StrandFont.subhead.weight(.semibold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text(verbatim: Self.mmss(s))
                        .font(StrandFont.number(24)).monospacedDigit()
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                .padding(.horizontal, NoopMetrics.cardPadding)
                .padding(.vertical, NoopMetrics.space3)
                .background(NoopPanelSurface(cornerRadius: NoopMetrics.cardRadius))
                .contentShape(Rectangle())
            }
            .buttonStyle(LiquidPressStyle())
            .accessibilityHint(Text("Opens the timer"))
        }
    }
}
