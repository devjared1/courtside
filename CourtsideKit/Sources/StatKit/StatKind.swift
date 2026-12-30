import Foundation

/// One tap on the stat pad. The raw values match the `stat` column the lcbasketball site uses.
public enum StatKind: String, Codable, CaseIterable, Sendable {
    case twoMade = "fg_made"
    case twoMissed = "fg_miss"
    case threeMade = "three_made"
    case threeMissed = "three_miss"
    case freeThrowMade = "ft_made"
    case freeThrowMissed = "ft_miss"
    case offensiveRebound = "rebound_off"
    case defensiveRebound = "rebound_def"
    case assist
    case steal
    case block
    case turnover
    case foul

    public var points: Int {
        switch self {
        case .twoMade: return 2
        case .threeMade: return 3
        case .freeThrowMade: return 1
        default: return 0
        }
    }

    public var isFreeThrow: Bool { self == .freeThrowMade || self == .freeThrowMissed }

    /// How the stat reads in the play log and in exports.
    public var label: String {
        switch self {
        case .twoMade: return "2PT made"
        case .twoMissed: return "2PT missed"
        case .threeMade: return "3PT made"
        case .threeMissed: return "3PT missed"
        case .freeThrowMade: return "Free throw made"
        case .freeThrowMissed: return "Free throw missed"
        case .offensiveRebound: return "Offensive rebound"
        case .defensiveRebound: return "Defensive rebound"
        case .assist: return "Assist"
        case .steal: return "Steal"
        case .block: return "Block"
        case .turnover: return "Turnover"
        case .foul: return "Foul"
        }
    }
}
