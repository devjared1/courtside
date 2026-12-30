import StatKit
import SwiftUI

/// Both scores, the period and team fouls.
struct Scoreboard: View {
    let game: Game
    /// Nil when somebody is tracking the opponent properly.
    let onOpponentPoints: ((StatKind) -> Void)?
    let onEndPeriod: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            score(.us)
            VStack(spacing: 6) {
                Text(game.periodLabel).font(.title2.bold()).foregroundStyle(.white)
                Button("End \(game.periodLabel)", action: onEndPeriod)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(.white)
                    .accessibilityIdentifier("endPeriod")
            }
            .fixedSize()
            score(.them)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(.black, in: .rect(cornerRadius: 14))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func score(_ side: Side) -> some View {
        let fouls = BoxScore(game: game, side: side, scope: .period(game.info.currentPeriod)).total.fouls
        return VStack(spacing: 2) {
            Text(game.team(side).name).font(.subheadline.weight(.medium)).lineLimit(1)
            if side == .them, let onOpponentPoints {
                Menu {
                    Button("1 point") { onOpponentPoints(.freeThrowMade) }
                    Button("2 points") { onOpponentPoints(.twoMade) }
                    Button("3 points") { onOpponentPoints(.threeMade) }
                } label: {
                    HStack(spacing: 6) {
                        points(side)
                        Image(systemName: "plus.circle.fill").font(.title3)
                    }
                }
                .accessibilityLabel("Add points for \(game.them.name), now \(game.points(.them))")
                .accessibilityIdentifier("opponentPoints")
            } else {
                points(side)
            }
            Text("Fouls \(fouls)").font(.caption).foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }

    private func points(_ side: Side) -> some View {
        Text("\(game.points(side))")
            .font(.system(size: 40, weight: .bold, design: .rounded))
            .monospacedDigit()
            .contentTransition(.numericText())
    }
}

/// One tile per player, plus one for the team and one to add a player.
struct PlayerGrid: View {
    let box: BoxScore
    let players: [Player]
    let color: Color
    let selected: LiveGameScreen.Credit?
    let onTap: (LiveGameScreen.Credit) -> Void
    let onAdd: () -> Void

    @ScaledMetric(relativeTo: .title3) private var tileWidth = 64.0

    var body: some View {
        let lines = Dictionary(uniqueKeysWithValues: box.rows.map { ($0.id, $0.line) })
        LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth), spacing: 8)], spacing: 8) {
            ForEach(players) { player in
                playerTile(player, lines[player.id] ?? StatLine())
            }
            tile(isSelected: selected == .team, action: { onTap(.team) }) {
                Image(systemName: "person.3.fill").font(.title3)
                Text("Team").font(.caption2)
            }
            .accessibilityLabel("Team")
            tile(isSelected: false, action: onAdd) {
                Image(systemName: "plus").font(.title3.bold())
                Text("Add").font(.caption2)
            }
            .accessibilityLabel("Add player")
        }
    }

    private func playerTile(_ player: Player, _ line: StatLine) -> some View {
        let isSelected = selected == .player(player.id)
        let inFoulTrouble = line.fouls >= 4
        return tile(isSelected: isSelected, action: { onTap(.player(player.id)) }) {
            Text(player.number.isEmpty ? "–" : player.number)
                .font(.title3.bold())
                .monospacedDigit()
            Text(player.name.split(separator: " ").last.map(String.init) ?? " ").font(.caption2)
            HStack(spacing: 4) {
                Text("\(line.points)p")
                Text("\(line.fouls)f")
                    .fontWeight(inFoulTrouble ? .bold : .regular)
                    .foregroundStyle(inFoulTrouble && !isSelected ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            }
            .font(.caption2)
            .monospacedDigit()
        }
        .accessibilityLabel("\(player.number) \(player.name), \(line.points) points, \(line.fouls) fouls")
        .accessibilityIdentifier("player-\(player.number)")
    }

    private func tile<Label: View>(
        isSelected: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 1, content: label)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 62)
                .foregroundStyle(isSelected ? .white : .primary)
                .background(
                    isSelected ? color : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 10)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The twelve stats. Makes are solid and misses are outlined, so they differ by more than colour.
struct StatPad: View {
    let color: Color
    let armed: StatKind?
    let onTap: (StatKind) -> Void

    private static let rows: [[StatKind]] = [
        [.twoMade, .threeMade, .freeThrowMade],
        [.twoMissed, .threeMissed, .freeThrowMissed],
        [.offensiveRebound, .defensiveRebound, .assist],
        [.steal, .turnover, .foul],
    ]

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(StatPad.rows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { button($0) }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func button(_ kind: StatKind) -> some View {
        let isArmed = armed == kind
        let isMade = kind.points > 0
        let isMissed = Self.rows[1].contains(kind)
        return Button { onTap(kind) } label: {
            Text(StatPad.title(kind))
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(isMade ? Color.white : isMissed ? color : .primary)
                .background(
                    isMade ? color : Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 10)
                )
                .overlay {
                    if isMissed { RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 1.5) }
                    if isArmed { RoundedRectangle(cornerRadius: 10).strokeBorder(.primary, lineWidth: 4) }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.label)
        .accessibilityAddTraits(isArmed ? .isSelected : [])
        .accessibilityIdentifier("stat-\(kind.rawValue)")
    }

    private static func title(_ kind: StatKind) -> String {
        switch kind {
        case .twoMade: return "2PT\nMade"
        case .twoMissed: return "2PT\nMissed"
        case .threeMade: return "3PT\nMade"
        case .threeMissed: return "3PT\nMissed"
        case .freeThrowMade: return "FT\nMade"
        case .freeThrowMissed: return "FT\nMissed"
        case .offensiveRebound: return "Offensive\nRebound"
        case .defensiveRebound: return "Defensive\nRebound"
        default: return kind.label
        }
    }
}

/// The last stat recorded on this phone with Undo, or what to tap next.
struct LastPlayBar: View {
    let prompt: String?
    let last: StatEvent?
    let game: Game
    let onUndo: () -> Void

    var body: some View {
        HStack {
            Text(prompt ?? last.map(describe) ?? "Tap a player, then a stat")
                .font(.subheadline)
                .fontWeight(prompt == nil ? .regular : .semibold)
                .lineLimit(2)
                .accessibilityIdentifier("lastPlay")
            Spacer()
            Button(action: onUndo) { Label("Undo", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.bordered)
                .disabled(last == nil)
                .accessibilityIdentifier("undo")
        }
        .frame(minHeight: 44)
    }

    private func describe(_ event: StatEvent) -> String {
        let team = game.team(event.side)
        let who = team.player(event.playerID)?.displayName ?? team.name
        return "\(game.info.format.label(for: event.period)) · \(who) · \(event.kind.label)"
    }
}
