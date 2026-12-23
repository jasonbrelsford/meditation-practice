import Foundation

/// The points used in the small circulation (often called the microcosmic orbit).
///
/// Nine points sit on the loop itself. Laogong (the palms) and Yongquan (the soles)
/// are used to open and close a session rather than on the loop.
enum FocusPoint: String, CaseIterable, Codable, Identifiable, Hashable {
    case xiaDantian
    case huiyin
    case weilu
    case mingmen
    case dazhui
    case yuzhen
    case baihui
    case shangDantian
    case zhongDantian
    case laogong
    case yongquan

    var id: String { rawValue }

    /// The order a round travels: down from the lower belly, up the back, over the crown,
    /// down the front and back to the lower belly.
    static let orbit: [FocusPoint] = [
        .xiaDantian, .huiyin, .weilu, .mingmen, .dazhui, .yuzhen, .baihui, .shangDantian, .zhongDantian,
    ]

    /// Traditional name, as most teachers write it.
    var name: String {
        switch self {
        case .xiaDantian: return "Xia Dantian"
        case .huiyin: return "Huiyin"
        case .weilu: return "Weilu"
        case .mingmen: return "Mingmen"
        case .dazhui: return "Dazhui"
        case .yuzhen: return "Yuzhen"
        case .baihui: return "Baihui"
        case .shangDantian: return "Shang Dantian"
        case .zhongDantian: return "Zhong Dantian"
        case .laogong: return "Laogong"
        case .yongquan: return "Yongquan"
        }
    }

    /// A plain-language name, for people who'd rather not learn the Chinese names yet.
    var plainName: String {
        switch self {
        case .xiaDantian: return "Lower belly"
        case .huiyin: return "Perineum"
        case .weilu: return "Tailbone"
        case .mingmen: return "Lower back"
        case .dazhui: return "Base of the neck"
        case .yuzhen: return "Back of the head"
        case .baihui: return "Crown"
        case .shangDantian: return "Between the eyebrows"
        case .zhongDantian: return "Center of the chest"
        case .laogong: return "Center of the palms"
        case .yongquan: return "Soles of the feet"
        }
    }

    /// Spelled so the built-in voice says it close to the Mandarin.
    var spokenName: String {
        switch self {
        case .xiaDantian: return "shyah dahn tyen"
        case .huiyin: return "hway yin"
        case .weilu: return "way loo"
        case .mingmen: return "ming men"
        case .dazhui: return "dah jway"
        case .yuzhen: return "yoo jen"
        case .baihui: return "bye hway"
        case .shangDantian: return "shahng dahn tyen"
        case .zhongDantian: return "jong dahn tyen"
        case .laogong: return "lao gong"
        case .yongquan: return "yong chwen"
        }
    }

    /// Where to find it, in one line.
    var location: String {
        switch self {
        case .xiaDantian: return "About three finger-widths below the navel, and a little inward."
        case .huiyin: return "The floor of the pelvis, between the legs."
        case .weilu: return "The tip of the tailbone."
        case .mingmen: return "The spine, directly behind the navel."
        case .dazhui: return "The bony bump where the neck meets the shoulders."
        case .yuzhen: return "The base of the skull, at the back of the head."
        case .baihui: return "The very top of the head."
        case .shangDantian: return "Between the eyebrows, and a little inside."
        case .zhongDantian: return "The middle of the breastbone, level with the heart."
        case .laogong: return "The center of each palm."
        case .yongquan: return "The front third of each sole, in the hollow behind the ball of the foot."
        }
    }

    var isOnOrbit: Bool { FocusPoint.orbit.contains(self) }

    /// Front, back or neither, for the diagram's labels.
    var side: Side {
        switch self {
        case .xiaDantian, .shangDantian, .zhongDantian, .laogong: return .front
        case .weilu, .mingmen, .dazhui, .yuzhen: return .back
        case .huiyin, .baihui, .yongquan: return .center
        }
    }

    enum Side { case front, back, center }

    /// Position on the orbit diagram, 0...1 on both axes. The figure faces left:
    /// the front of the body is on the left, the back on the right.
    var diagramPosition: (x: Double, y: Double) {
        switch self {
        case .baihui: return (0.52, 0.04)
        case .shangDantian: return (0.24, 0.15)
        case .yuzhen: return (0.78, 0.15)
        case .dazhui: return (0.80, 0.30)
        case .zhongDantian: return (0.20, 0.44)
        case .mingmen: return (0.82, 0.60)
        case .xiaDantian: return (0.22, 0.66)
        case .weilu: return (0.74, 0.81)
        case .huiyin: return (0.48, 0.87)
        case .laogong: return (0.08, 0.66)
        case .yongquan: return (0.48, 0.98)
        }
    }

    /// The next point on the loop, wrapping back to the lower belly.
    var nextOnOrbit: FocusPoint {
        guard let index = FocusPoint.orbit.firstIndex(of: self) else { return .xiaDantian }
        return FocusPoint.orbit[(index + 1) % FocusPoint.orbit.count]
    }
}
