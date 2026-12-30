import StatKit
import SwiftUI

/// Courtside entry. Tap a player and a stat, in either order.
struct LiveGameScreen: View {
    let gameID: UUID
    /// The game was finished, here or on the other phone.
    let onFinish: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var selected: Credit?
    @State private var armed: StatKind?
    /// Counts recorded stats, to trigger the haptic.
    @State private var taps = 0
    @State private var sheet: Sheet?
    @State private var isEndingPeriod = false

    /// Who a stat is credited to.
    enum Credit: Hashable {
        case team
        case player(UUID)

        var playerID: UUID? {
            if case .player(let id) = self { return id }
            return nil
        }
    }

    private enum Sheet: Identifiable {
        case recap(StatScope)
        case plays
        case secondTracker
        case addPlayer
        var id: String { "\(self)" }
    }

    var body: some View {
        if let game = model.game(gameID) {
            content(game)
        } else {
            ContentUnavailableView("This game was deleted", systemImage: "trash")
        }
    }

    private func content(_ game: Game) -> some View {
        let side = model.trackedSide(gameID)
        let peerSide = model.sync.peerSide(in: gameID)
        return GeometryReader { space in
            let isWide = space.size.width > space.size.height
            Group {
                if isWide {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 10) { scoresAndPlayers(game, side, peerSide) }
                        VStack(spacing: 8) { padAndLastPlay(game, side, tallestButton: 100) }
                            .frame(width: space.size.width * 0.46)
                    }
                } else {
                    VStack(spacing: 10) {
                        scoresAndPlayers(game, side, peerSide)
                        padAndLastPlay(game, side, tallestButton: isRoomy ? 84 : 50)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(game.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar(game) }
        .sensoryFeedback(.impact, trigger: taps)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .recap(let scope): RecapSheet(gameID: gameID, scope: scope)
            case .plays: PlayLogScreen(gameID: gameID)
            case .secondTracker: SecondTrackerScreen(gameID: gameID)
            case .addPlayer:
                PlayerForm(title: "Add player") { model.addPlayer($0, side: side, in: gameID) }
            }
        }
        .confirmationDialog(
            "End \(game.periodLabel)?", isPresented: $isEndingPeriod, titleVisibility: .visible
        ) { endPeriodButtons(game) }
        .onChange(of: side) { clear() }
        .onChange(of: game.info.isFinal) { _, isFinal in if isFinal { onFinish() } }
        .onAppear {
            // The screen must not lock in the middle of a possession.
            UIApplication.shared.isIdleTimerDisabled = true
            model.sync.resume(gameID)
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// An iPad, whichever way up.
    private var isRoomy: Bool { horizontalSize == .regular && verticalSize == .regular }

    @ViewBuilder
    private func scoresAndPlayers(_ game: Game, _ side: Side, _ peerSide: Side?) -> some View {
        Scoreboard(
            game: game,
            // A phone on its side has little height to spare.
            isCompact: verticalSize == .compact,
            // With nobody tracking the opponent, their score can still be kept from here.
            onOpponentPoints: side == .us && peerSide != .them ? { addOpponentPoints($0) } : nil,
            onEndPeriod: { isEndingPeriod = true }
        )
        if peerSide != side.other { sidePicker(game) }
        ScrollView {
            PlayerGrid(
                box: BoxScore(game: game, side: side), players: game.team(side).activePlayers,
                color: side.color, isRoomy: isRoomy, selected: selected,
                onTap: tapPlayer, onAdd: { sheet = .addPlayer }
            )
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private func padAndLastPlay(_ game: Game, _ side: Side, tallestButton: CGFloat) -> some View {
        StatPad(color: side.color, tallestButton: tallestButton, armed: armed, onTap: tapStat)
        LastPlayBar(prompt: prompt(game, side), last: game.lastEvent(by: model.deviceID), game: game) {
            model.change(gameID) { [deviceID = model.deviceID] in $0.undoLast(by: deviceID) }
        }
    }

    private func sidePicker(_ game: Game) -> some View {
        let side = Binding(get: { model.trackedSide(gameID) }, set: { model.setTrackedSide($0, for: gameID) })
        return Picker("Team to track", selection: side) {
            Text(game.us.name).tag(Side.us)
            Text(game.them.name).tag(Side.them)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("sidePicker")
    }

    @ToolbarContentBuilder
    private func toolbar(_ game: Game) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { sheet = .recap(.game) } label: { Label("Stats", systemImage: "tablecells") }
            Menu {
                Button { sheet = .plays } label: { Label("Edit plays", systemImage: "list.bullet") }
                Button { sheet = .secondTracker } label: {
                    Label("Second tracker", systemImage: "antenna.radiowaves.left.and.right")
                }
                if game.info.currentPeriod > 1 {
                    let previous = game.info.currentPeriod - 1
                    Button { goTo(period: previous) } label: {
                        Label("Back to \(game.info.format.label(for: previous))", systemImage: "arrow.uturn.backward")
                    }
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
    }

    @ViewBuilder
    private func endPeriodButtons(_ game: Game) -> some View {
        let period = game.info.currentPeriod
        let format = game.info.format
        let next = format.label(for: period + 1)
        if period < format.regulationPeriods {
            Button("Start \(next)") {
                goTo(period: period + 1)
                if period == format.halftimePeriod { sheet = .recap(.halftime(format)) }
            }
        } else {
            Button("Finish game") { model.change(gameID) { $0.setFinal(true) } }
            Button("Play \(next)") { goTo(period: period + 1) }
        }
        Button("Cancel", role: .cancel) {}
    }

    // MARK: Recording

    private func tapPlayer(_ credit: Credit) {
        if let armed {
            record(armed, for: credit)
        } else {
            selected = selected == credit ? nil : credit
        }
    }

    private func tapStat(_ kind: StatKind) {
        if let selected {
            record(kind, for: selected)
        } else {
            armed = armed == kind ? nil : kind
        }
    }

    private func record(_ kind: StatKind, for credit: Credit) {
        model.record(kind, side: model.trackedSide(gameID), playerID: credit.playerID, in: gameID)
        taps += 1
        armed = nil
        // Free throws come in twos and threes, so the shooter stays selected. Otherwise start clean,
        // or the next stat could go to the wrong player.
        selected = kind.isFreeThrow ? credit : nil
    }

    private func addOpponentPoints(_ kind: StatKind) {
        model.record(kind, side: .them, playerID: nil, in: gameID)
        taps += 1
    }

    private func goTo(period: Int) {
        model.change(gameID) { $0.setPeriod(period) }
        clear()
    }

    private func clear() {
        selected = nil
        armed = nil
    }

    /// What the next tap does, while a tap is half finished.
    private func prompt(_ game: Game, _ side: Side) -> String? {
        if let armed { return "\(armed.label): tap a player" }
        switch selected {
        case .team: return "Team: tap a stat"
        case .player(let id): return "\(game.team(side).player(id)?.displayName ?? "Player"): tap a stat"
        case nil: return nil
        }
    }
}
