import Foundation

/// Things you can say during a sit. Recognised on the phone only; no audio is saved or sent.
enum VoiceCommand: Equatable {
    case slower, faster, deeper, quieter, louder, stopTalking, dislike, like, end
    case more(String), less(String)

    /// What each command does, for the screen that lists them.
    static let help: [(say: String, does: String)] = [
        ("\"Slower\"", "Slows the breath swell by one breath a minute."),
        ("\"Deeper\"", "Makes the swell a little deeper."),
        ("\"Quieter\" or \"louder\"", "Turns the background sound down or up."),
        ("\"More rain\", \"less chord\"", "Turns a sound on or off by name."),
        ("\"Quiet\" or \"stop talking\"", "The guide says nothing more this sit."),
        ("\"I don't want that\"", "Undoes the last thing Orbit changed, and remembers it."),
        ("\"I like that\"", "Remembers the last thing Orbit changed."),
        ("\"End the sit\"", "Ends the sit, as the End button does."),
    ]

    /// Words the recogniser should listen for, which helps it pick them out.
    static let vocabulary = ["slower", "faster", "deeper", "quieter", "louder", "quiet", "stop talking",
                             "I don't want that", "I like that", "end the sit", "more", "less"] + SoundWords.all.map { $0.word }

    /// Reads a short phrase. Anything that isn't clearly a command returns nil, so ordinary talk,
    /// murmurs and half-words do nothing.
    static func parse(_ phrase: String) -> VoiceCommand? {
        let text = phrase.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "' ")).inverted).joined()
        let words = text.split(separator: " ").map(String.init)
        guard !words.isEmpty, words.count <= 7 else { return nil }
        let joined = " " + words.joined(separator: " ") + " "
        func has(_ any: [String]) -> Bool { any.contains { joined.contains(" \($0) ") } }

        if has(["end the sit", "end sit", "end the session", "finish the sit", "i'm done", "im done", "stop the sit"]) { return .end }
        if has(["don't want that", "dont want that", "don't like that", "dont like that", "not that", "undo that", "undo"]) { return .dislike }
        if has(["i like that", "like that", "that's nice", "thats nice", "that's good", "thats good", "keep that"]) { return .like }
        if has(["stop talking", "be quiet", "no talking", "no voice", "silence"]) || words == ["quiet"] { return .stopTalking }

        // "More rain", "less of the chord", "turn off the drops".
        for (lead, make) in [("more", VoiceCommand.more), ("less", VoiceCommand.less),
                             ("add", VoiceCommand.more), ("remove", VoiceCommand.less)] {
            if let i = words.firstIndex(of: lead), let layer = SoundWords.layer(in: Array(words[(i + 1)...])) { return make(layer) }
        }
        if words.contains("off") || words.contains("on"), let layer = SoundWords.layer(in: words) {
            return words.contains("off") ? .less(layer) : .more(layer)
        }

        if has(["slower", "slow down", "slow it down", "more slowly"]) { return .slower }
        if has(["faster", "speed up", "quicker"]) { return .faster }
        if has(["deeper", "more deeply", "go deeper"]) { return .deeper }
        if has(["quieter", "softer", "turn it down", "too loud", "lower the volume", "volume down"]) { return .quieter }
        if has(["louder", "turn it up", "too quiet", "can't hear", "volume up"]) { return .louder }
        return nil
    }
}

/// The names people use for each background sound.
enum SoundWords {
    static let all: [(word: String, layer: String)] = [
        ("chord", "chord"), ("chords", "chord"), ("music", "chord"),
        ("heartbeat", "heartbeat"), ("heart beat", "heartbeat"), ("pulse", "heartbeat"),
        ("swell", "swell"), ("beat", "beat"), ("waves", "waves"), ("wave", "waves"), ("surf", "waves"),
        ("rain", "rain"), ("drops", "drops"), ("drop", "drops"), ("bucket", "drops"),
        ("bowls", "bowls"), ("bowl", "bowls"), ("wind", "wind"), ("hum", "hum"), ("drone", "hum"),
        ("pacer", "breath"),
    ]

    static func layer(in words: [String]) -> String? {
        let joined = " " + words.joined(separator: " ") + " "
        // Longer names first, so "heart beat" wins over "beat".
        for (word, layer) in all.sorted(by: { $0.word.count > $1.word.count }) where joined.contains(" \(word) ") {
            return layer
        }
        return nil
    }
}

/// What was said about a change during a sit, kept for later sits and shown in settings.
struct VoiceFeedback: Codable, Equatable, Identifiable {
    var id: Date { date }
    var date: Date
    /// What Orbit had changed, in words, like "Breath swell slowed to 5 a minute".
    var change: String
    /// The kind of change, like "slower" or "less:rain", so later sits can avoid or prefer it.
    var kind: String
    var liked: Bool
}
