import Foundation

/// Reads a written workout (typically text recognised from a screenshot of a coach's app or a whiteboard)
/// into a `WorkoutTimerConfig`. Deterministic and offline: it understands the common notations, and returns
/// nil when it finds none, so the caller can hand the text to the on-device model instead of guessing.
///
/// Understood:
///   • EMOM blocks: "EMOM 10'", "E2MOM 12", "Every 2 min for 10 min", each starting a block, with
///     "Odd:" / "Even:" (or "Min 1:", "Min 2:" …) lines naming what alternates inside it;
///   • "Rest 2'" between blocks;
///   • AMRAP / time cap as a countdown;
///   • Tabata, and "N rounds" with "40s on / 20s off" or "40/20" as intervals;
///   • a switch allowance such as "10-15 seconds" (or "segundos", "seg") as the get-ready warning.
/// Lines that are none of these (app chrome, notes, "Last time: …") are ignored.
enum WorkoutTextParser {

    static func parse(_ raw: String) -> WorkoutTimerConfig? {
        let lines = raw
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "′", with: "'")
            .replacingOccurrences(of: "`", with: "'")
            .replacingOccurrences(of: "´", with: "'")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var config = WorkoutTimerConfig()
        config.names = []
        var emomBlocks: [(every: Int, total: Int)] = []
        var blockRests: [Int] = []
        var countdown: Int?
        var rounds: Int?
        var onOff: (Int, Int)?

        for line in lines {
            let lower = line.lowercased()
            if let e = emomHeader(lower) {
                emomBlocks.append(e)
                config.names.append([])
                continue
            }
            if let name = stationName(line), !emomBlocks.isEmpty {
                config.names[config.names.count - 1].append(name)
                continue
            }
            if let r = restMinutesOrSeconds(lower) { blockRests.append(r); continue }
            if let c = amrap(lower) { countdown = c; continue }
            if lower.contains("tabata") { rounds = 8; onOff = (20, 10); continue }
            if let n = firstInt(lower, #"(\d+)\s*(?:rounds?|rondas?|voltas?)"#) { rounds = n }
            if let pair = onOffSeconds(lower) { onOff = pair }
            if let w = switchAllowance(lower) { config.warningSec = w }
        }

        if let first = emomBlocks.first {
            config.mode = .emom
            config.emomEverySec = first.every
            config.emomTotalSec = first.total
            config.blocks = emomBlocks.count
            if let rest = blockRests.first { config.blockRestSec = rest }
            config.names = config.names.filter { !$0.isEmpty }.count == 0 ? [] : config.names
            return config
        }
        if let (on, off) = onOff {
            config.mode = .intervals
            config.workSec = on
            config.restSec = off
            config.rounds = rounds ?? 8
            config.names = []
            return config
        }
        if let countdown {
            config.mode = .countdown
            config.countdownSec = countdown
            config.names = []
            return config
        }
        return nil
    }

    // MARK: - Pieces

    /// "emom 10'", "emom 10 min", "e2mom 12", "every 2 min for 10 min", "every 90s for 12 min".
    static func emomHeader(_ l: String) -> (every: Int, total: Int)? {
        if let m = match(l, #"\be(\d+)?mom\s*(\d+)\s*(?:'|min|minutes?|m\b)?"#) {
            let every = (Int(m[1]) ?? 1) * 60
            guard let mins = Int(m[2]), mins > 0 else { return nil }
            return (every, mins * 60)
        }
        if let m = match(l, #"\bevery\s*(\d+)\s*(s|sec|secs|seconds|'|min|mins|minutes?)\s*(?:for|x)\s*(\d+)\s*(?:'|min|minutes?)?"#),
           let n = Int(m[1]), let total = Int(m[3]) {
            let unitIsSeconds = m[2].hasPrefix("s")
            return (unitIsSeconds ? n : n * 60, total * 60)
        }
        return nil
    }

    /// "Odd: 250/200m Ski" → "250/200m Ski"; also "Even:", "Ímpar:", "Par:", "Min 1:", "Minute 2 -".
    static func stationName(_ line: String) -> String? {
        let pattern = #"^(?:odd|even|ímpar|impar|par|min(?:ute)?\s*\d+)\s*[:\-–)]\s*(.+)$"#
        guard let m = match(line.lowercased(), pattern) else { return nil }
        // Return the original casing: the same tail length from the end of the line.
        let tail = m[1]
        return String(line.suffix(tail.count)).trimmingCharacters(in: .whitespaces)
    }

    /// A rest line on its own: "Rest 2'", "rest 90s", "Descanso 2 min".
    static func restMinutesOrSeconds(_ l: String) -> Int? {
        guard let m = match(l, #"^(?:rest|descanso|pausa)\s*(\d+)\s*(s|sec|secs|seconds|'|min|mins|minutes?)?"#),
              let n = Int(m[1]) else { return nil }
        return m[2].hasPrefix("s") ? n : n * 60
    }

    /// "AMRAP 12", "AMRAP 12'", "time cap 20", "cap 15 min".
    static func amrap(_ l: String) -> Int? {
        guard let m = match(l, #"\b(?:amrap|time\s*cap|cap)\s*(\d+)"#), let n = Int(m[1]) else { return nil }
        return n * 60
    }

    /// "40s on / 20s off", "40 on 20 off", "40/20" (seconds, with an on/off or s marker nearby).
    static func onOffSeconds(_ l: String) -> (Int, Int)? {
        if let m = match(l, #"(\d+)\s*s?\s*on\s*[/,]?\s*(\d+)\s*s?\s*off"#), let a = Int(m[1]), let b = Int(m[2]) {
            return (a, b)
        }
        if let m = match(l, #"\b(\d+)\s*s?\s*/\s*(\d+)\s*s\b"#), let a = Int(m[1]), let b = Int(m[2]) { return (a, b) }
        return nil
    }

    /// "10-15 seconds to switch" → 10, snapped to the warning choices the timer offers.
    static func switchAllowance(_ l: String) -> Int? {
        guard let m = match(l, #"(\d+)\s*(?:-|a|to)\s*\d+\s*(?:s\b|sec|secs|seconds|segundos|seg)"#),
              let n = Int(m[1]), (3...30).contains(n) else { return nil }
        return [3, 5, 10, 15, 20].min { abs($0 - n) < abs($1 - n) }
    }

    private static func firstInt(_ s: String, _ pattern: String) -> Int? {
        match(s, pattern).flatMap { Int($0[1]) }
    }

    /// Capture groups of the first match (index 0 is the whole match; missing groups are "").
    private static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }
}
