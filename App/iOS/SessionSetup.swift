import Foundation

/// Every setting a session ran with, saved with it so History can show it and repeat it.
/// Each field is optional: a session only keeps what its practice uses, and a field added later
/// reads as "not saved" on older sessions.
struct SessionSetup: Codable, Hashable {
    var kind: Practice.Kind
    var pathStage: Int = 0
    var rounds: Int?
    var pace: String?
    var naming: String?
    var standMinutes: Int?
    var sitMinutes: Int?
    var pathMinutes: Int?
    var guidance: String?
    var lyingDown: Bool?
    var sleepOpening: Int?
    var sleepLength: Int?
    var voiceOn: Bool?
    var sleepVoice: Bool?
    var guideVoice: String?
    var bellOn: Bool?
    var tapsOn: Bool?
    var coachOn: Bool?
    var stayAwake: Bool?
    var placement: String?
    var soundLayers: String?
    var soundLevel: Double?

    private var isSit: Bool { kind == .openSit || kind == .path || kind == .sleep }

    /// The settings as saved now, for the practice that's running. Placement and position come
    /// from the session itself, since they're fixed once it starts.
    static func current(kind: Practice.Kind, pathStage: Int, pathMinutes: Int?, lyingDown: Bool,
                        placement: String, defaults d: UserDefaults = .standard) -> SessionSetup {
        func int(_ key: String, _ fallback: Int) -> Int { d.object(forKey: key) == nil ? fallback : d.integer(forKey: key) }
        func bool(_ key: String, _ fallback: Bool) -> Bool { d.object(forKey: key) == nil ? fallback : d.bool(forKey: key) }
        func string(_ key: String, _ fallback: String) -> String { d.string(forKey: key) ?? fallback }
        var s = SessionSetup(kind: kind, pathStage: pathStage)
        s.guideVoice = string(Prefs.guideVoice, "")
        s.soundLayers = string(Prefs.soundLayers, SoundLayer.defaults.saved)
        s.soundLevel = d.object(forKey: Prefs.soundLevel) == nil ? 0.35 : d.double(forKey: Prefs.soundLevel)
        switch kind {
        case .smallCirculation:
            s.rounds = int(Prefs.rounds, 6)
            s.pace = string(Prefs.pace, OrbitPace.steady.rawValue)
            s.naming = string(Prefs.naming, PointNaming.traditional.rawValue)
        case .standingRoot:
            s.standMinutes = int(Prefs.standMinutes, 8)
            s.naming = string(Prefs.naming, PointNaming.traditional.rawValue)
        case .openSit:
            s.sitMinutes = int(Prefs.sitMinutes, 30)
            s.guidance = string(Prefs.guidance, Guidance.asNeeded.rawValue)
        case .path:
            s.pathMinutes = pathMinutes
            s.guidance = string(Prefs.guidance, Guidance.asNeeded.rawValue)
        case .sleep:
            s.sleepOpening = int(Prefs.sleepOpening, 10)
            s.sleepLength = int(Prefs.sleepLength, 60)
            s.sleepVoice = bool(Prefs.sleepVoice, false)
        }
        if s.isSit { s.lyingDown = lyingDown }
        if kind != .sleep {
            if !s.isSit { s.voiceOn = bool(Prefs.voice, true) }
            s.bellOn = bool(Prefs.bell, true)
            s.tapsOn = bool(Prefs.phoneTaps, true)
            s.coachOn = bool(Prefs.coach, true)
            s.stayAwake = bool(Prefs.stayAwake, false)
        }
        if !lyingDown { s.placement = placement }
        return s
    }

    /// Put these settings back as the ones setup starts from, for "Repeat this session".
    /// Only what was saved is written; anything not saved stays as it is now.
    func apply(to d: UserDefaults = .standard) {
        func set(_ value: Any?, _ key: String) { if let value { d.set(value, forKey: key) } }
        set(rounds, Prefs.rounds)
        set(pace, Prefs.pace)
        set(naming, Prefs.naming)
        set(standMinutes, Prefs.standMinutes)
        set(sitMinutes, Prefs.sitMinutes)
        set(guidance, Prefs.guidance)
        set(lyingDown, Prefs.lyingDown)
        set(sleepOpening, Prefs.sleepOpening)
        set(sleepLength, Prefs.sleepLength)
        set(voiceOn, Prefs.voice)
        set(sleepVoice, Prefs.sleepVoice)
        set(guideVoice, Prefs.guideVoice)
        set(bellOn, Prefs.bell)
        set(tapsOn, Prefs.phoneTaps)
        set(coachOn, Prefs.coach)
        set(stayAwake, Prefs.stayAwake)
        set(placement, Prefs.placement)
        set(soundLayers, Prefs.soundLayers)
        set(soundLevel, Prefs.soundLevel)
    }

    /// The settings in plain words, in the order setup shows them.
    var rows: [(label: String, value: String)] {
        var r: [(String, String)] = []
        func onOff(_ b: Bool?) -> String? { b.map { $0 ? "On" : "Off" } }
        func add(_ label: String, _ value: String?) { if let value { r.append((label, value)) } }
        add("Rounds", rounds.map(String.init))
        add("Pace", pace.flatMap(OrbitPace.init(rawValue:))?.label)
        add("Minutes", standMinutes.map { "\($0) min" })
        add("Length", (sitMinutes ?? pathMinutes).map { "\($0) min" })
        add("Meditation", sleepOpening.map { "About \($0) min" })
        add("Then sleep sound", sleepLength.map(Self.hours))
        add("Position", lyingDown.map { $0 ? "Lying down" : "Sitting" })
        add("Guidance", guidance.flatMap(Guidance.init(rawValue:))?.label)
        add("Point names", naming.flatMap(PointNaming.init(rawValue:))?.label)
        add("Voice", onOff(voiceOn))
        add("Voice", onOff(sleepVoice))
        let speaks = kind == .sleep ? (sleepVoice ?? false)
            : isSit ? guidance.flatMap(Guidance.init(rawValue:)) != .silent : (voiceOn ?? true)
        if speaks { add("Guide voice", guideVoice.map { VoicePickerView.label(for: $0) }) }
        add("Bells", onOff(bellOn))
        add("Taps on the phone", onOff(tapsOn))
        add("Gentle coaching", onOff(coachOn))
        add("Stay-awake taps", onOff(stayAwake))
        add("Phone", placement.flatMap(BodySensor.Placement.init(rawValue:))?.label)
        add("Background sound", soundLayers.map(SoundSettingsView.summary))
        add("Sound level", soundLevel.map { "\(Int(($0 * 100).rounded()))%" })
        return r
    }

    /// What was changed during the session, as "Length: 30 min to 45 min".
    static func changes(from start: SessionSetup, to end: SessionSetup) -> [String] {
        let before = Dictionary(start.rows.map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a })
        return end.rows.compactMap { row in
            guard let was = before[row.label], was != row.value else { return nil }
            return "\(row.label): \(was) to \(row.value)"
        }
    }

    static func hours(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    var json: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    init(kind: Practice.Kind, pathStage: Int = 0) {
        self.kind = kind
        self.pathStage = pathStage
    }

    /// A saved session's settings; nil for sessions saved before settings were kept.
    init?(json: String) {
        guard !json.isEmpty, let data = json.data(using: .utf8),
              let s = try? JSONDecoder().decode(SessionSetup.self, from: data) else { return nil }
        self = s
    }

    /// For a session saved before settings were kept: what its record does say, and which practice
    /// it was, from its title. Nil when the practice can't be told.
    static func fromOlder(title: String, sleep: Bool, pathStage: Int, guidance: String, sound: String,
                          lyingDown: Bool, setSeconds: Double) -> SessionSetup? {
        let kind: Practice.Kind
        if sleep { kind = .sleep }
        else if pathStage > 0 { kind = .path }
        else if title == "Small Circulation" { kind = .smallCirculation }
        else if title == "Standing Root" { kind = .standingRoot }
        else if title == "Open Sit" { kind = .openSit }
        else { return nil }
        var s = SessionSetup(kind: kind, pathStage: pathStage)
        if !guidance.isEmpty, kind == .openSit || kind == .path { s.guidance = guidance }
        if !sound.isEmpty { s.soundLayers = sound }
        if kind != .smallCirculation && kind != .standingRoot { s.lyingDown = lyingDown }
        let minutes = Int((setSeconds / 60).rounded())
        if minutes > 0 {
            switch kind {
            case .standingRoot: s.standMinutes = minutes
            case .openSit: s.sitMinutes = minutes
            case .path: s.pathMinutes = minutes
            default: break
            }
        }
        return s
    }
}

/// Remembers which tips were shown lately, and makes a tip's change for next time.
enum TipMemory {
    static let quietDays = 3.0

    static func recentlyShown(defaults d: UserDefaults = .standard, now: Date = .now) -> Set<String> {
        let shown = load(d)
        return Set(shown.filter { now.timeIntervalSince1970 - $0.value < quietDays * 86_400 }.keys)
    }

    static func markShown(_ id: String, defaults d: UserDefaults = .standard, now: Date = .now) {
        var shown = load(d)
        shown[id] = now.timeIntervalSince1970
        if let data = try? JSONEncoder().encode(shown) { d.set(String(data: data, encoding: .utf8), forKey: Prefs.tipsShown) }
    }

    /// "Try it next time": change that one setting, as setup will start from it.
    static func apply(_ change: SessionTip.Change, defaults d: UserDefaults = .standard) {
        switch change {
        case .layer(let id, let on):
            var layers = Set<SoundLayer>(saved: d.string(forKey: Prefs.soundLayers) ?? SoundLayer.defaults.saved)
            guard let layer = SoundLayer(rawValue: id) else { return }
            if on { layers.insert(layer) } else { layers.remove(layer) }
            d.set(layers.saved, forKey: Prefs.soundLayers)
        case .lyingDown(let lying):
            d.set(lying, forKey: Prefs.lyingDown)
        case .guidance(let level):
            d.set(level, forKey: Prefs.guidance)
        }
    }

    private static func load(_ d: UserDefaults) -> [String: Double] {
        guard let s = d.string(forKey: Prefs.tipsShown), let data = s.data(using: .utf8),
              let m = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
        return m
    }
}
