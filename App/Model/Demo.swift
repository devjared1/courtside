#if DEBUG
import Foundation
import StatKit

/// Made-up teams and games for the UI tests and screenshots, started with the `-demo` argument.
/// Lives in a temporary folder, so it never touches real data.
@MainActor
enum Demo {
    static func model() throws -> AppModel {
        let suite = "demo"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = try AppModel(folder: folder, defaults: defaults)

        let hawks = Team(name: "Hawks", players: RosterParser.players(from: """
            1 Avery Cole
            3 Blake Dunn
            5 Casey Ellis
            10 Devon Frost
            12 Emery Gray
            15 Finley Hart
            21 Harper Lane
            23 Jamie Moss
            32 Kendall Nash
            44 Logan Page
            """))
        let opponents = ["Bears", "Wolves", "Comets", "Pioneers"].map { name in
            Team(name: name, players: ["2", "4", "11", "14", "20", "24", "33"].map { Player(number: $0, name: "") }, isMine: false)
        }
        model.saveTeam(hawks)
        for opponent in opponents { model.saveTeam(opponent) }

        var random = Generator(state: 7)
        for (index, opponent) in opponents.enumerated() {
            let isLive = index == 0
            var game = Game(
                info: GameInfo(date: Date(timeIntervalSinceNow: Double(index) * -4 * 86_400), location: "Main Gym"),
                us: GameTeam(hawks), them: GameTeam(opponent)
            )
            for period in 1...(isLive ? 2 : 4) {
                game.setPeriod(period)
                for _ in 0..<(isLive && period == 2 ? 20 : 45) {
                    let side: Side = Bool.random(using: &random) ? .us : .them
                    let player = game.team(side).activePlayers.randomElement(using: &random)
                    let kind = StatKind.allCases.randomElement(using: &random) ?? .twoMade
                    game.record(
                        kind, side: side, playerID: player?.id, deviceID: model.deviceID,
                        at: game.info.date.addingTimeInterval(Double(game.events.count))
                    )
                }
            }
            if !isLive { game.setFinal(true) }
            model.addGame(game)
        }
        return model
    }

    /// The same numbers on every run, so screenshots can be compared.
    private struct Generator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
#endif
