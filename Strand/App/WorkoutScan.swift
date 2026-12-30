import Foundation
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A photo or screenshot of a written workout → a timer, entirely on the device. Vision reads the text; the
/// deterministic `WorkoutTextParser` turns standard notation into a timer; only when it finds none does the
/// on-device model (Apple Intelligence, when on) get the text to fill the same settings. The result is a
/// suggestion the wearer checks in the timer before starting, never started by itself.
enum WorkoutScan {
    enum Source: Equatable { case reader, onDeviceModel }

    enum Outcome: Equatable {
        case timer(WorkoutTimerConfig, Source)
        /// No text in the image at all.
        case noText
        /// Text, but no timing in it the reader understood (and no on-device model, or it could not either).
        case notUnderstood
    }

    static func timer(fromImage data: Data) async -> Outcome {
        guard let text = await recognizeText(data), !text.isEmpty else { return .noText }
        if let config = WorkoutTextParser.parse(text) { return .timer(config, .reader) }
        if let config = await onDeviceModelTimer(text) { return .timer(config, .onDeviceModel) }
        return .notUnderstood
    }

    /// The image's text, top to bottom, one recognised line per line. Run synchronously off the main
    /// thread and read once: a completion handler can be called on failure as well as success, and resuming
    /// a continuation from both would crash.
    static func recognizeText(_ data: Data) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do { try VNImageRequestHandler(data: data).perform([request]) } catch { return nil }
            return (request.results ?? [])
                .sorted { $0.boundingBox.minY > $1.boundingBox.minY }   // Vision's origin is bottom-left
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
        }.value
    }

    /// The on-device model's reading of text the parser could not place. nil without Apple Intelligence,
    /// on any failure, or when what comes back is not a usable timer.
    static func onDeviceModelTimer(_ text: String) async -> WorkoutTimerConfig? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), OnDeviceAI.isAvailable {
            let session = LanguageModelSession(instructions: """
                You read a written workout and set up an interval timer for it. Use only what the text says. \
                Ignore app menus, dates, and notes that are not timing. If it is not a timed workout, use \
                mode "none".
                """)
            guard let reply = try? await session.respond(to: String(text.prefix(3_000)),
                                                         generating: GeneratedTimer.self) else { return nil }
            return reply.content.config
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GeneratedTimerBlock {
    @Guide(description: "The exercises of this block in the order they alternate, written as in the text.")
    var exercises: [String]
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GeneratedTimer {
    @Guide(description: "emom (a new interval every set time), intervals (work then rest, repeated), countdown (one time cap or AMRAP), or none")
    var mode: String
    @Guide(description: "EMOM only: seconds per interval, 60 for every minute")
    var everySeconds: Int
    @Guide(description: "EMOM only: minutes one block lasts")
    var blockMinutes: Int
    @Guide(description: "Intervals only: work seconds per round")
    var workSeconds: Int
    @Guide(description: "Intervals only: rest seconds per round")
    var restSeconds: Int
    @Guide(description: "Intervals only: number of rounds")
    var rounds: Int
    @Guide(description: "Countdown only: minutes in total")
    var capMinutes: Int
    @Guide(description: "How many times the whole thing is done, 1 if once")
    var blocks: Int
    @Guide(description: "Seconds of rest between blocks, 0 if none")
    var restBetweenBlocksSeconds: Int
    @Guide(description: "One entry per block")
    var exerciseBlocks: [GeneratedTimerBlock]

    /// A timer from the model's answer, with every number held to the ranges the timer itself offers;
    /// nil for "none" or an answer with no usable length.
    var config: WorkoutTimerConfig? {
        var c = WorkoutTimerConfig()
        c.blocks = min(max(blocks, 1), 10)
        c.blockRestSec = min(max(restBetweenBlocksSeconds, 0), 900)
        c.names = exerciseBlocks.map { $0.exercises.filter { !$0.isEmpty } }.filter { !$0.isEmpty }
        switch mode.lowercased() {
        case "emom":
            guard everySeconds >= 10, blockMinutes >= 1 else { return nil }
            c.mode = .emom
            c.emomEverySec = min(everySeconds, 600)
            c.emomTotalSec = min(blockMinutes, 60) * 60
        case "intervals":
            guard workSeconds >= 5, rounds >= 1 else { return nil }
            c.mode = .intervals
            c.workSec = min(workSeconds, 1_800)
            c.restSec = min(max(restSeconds, 0), 900)
            c.rounds = min(rounds, 50)
        case "countdown":
            guard capMinutes >= 1 else { return nil }
            c.mode = .countdown
            c.countdownSec = min(capMinutes, 120) * 60
            c.names = []
        default:
            return nil
        }
        return c
    }
}
#endif
