import Foundation
import StatKit

let phoneA = UUID()
let phoneB = UUID()

let ann = Player(number: "4", name: "Ann")
let bea = Player(number: "11", name: "Bea")
let opponentNine = Player(number: "9", name: "")

func makeGame(format: GameFormat = .quarters, date: Date = Date(timeIntervalSinceReferenceDate: 0)) -> Game {
    Game(
        info: GameInfo(date: date, format: format),
        us: GameTeam(name: "Hawks", players: [ann, bea]),
        them: GameTeam(name: "Bears", players: [opponentNine])
    )
}

extension Game {
    /// Records several stats in the current period, one second apart, after everything so far.
    mutating func play(_ kinds: [StatKind], by player: Player?, side: Side = .us, on device: UUID = phoneA) {
        for kind in kinds {
            let date = Date(timeIntervalSinceReferenceDate: Double(events.count))
            record(kind, side: side, playerID: player?.id, deviceID: device, at: date)
        }
    }
}
