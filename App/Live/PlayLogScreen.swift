import StatKit
import SwiftUI

/// Every stat, newest first, to correct or delete.
struct PlayLogScreen: View {
    let gameID: UUID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let game = model.game(gameID), !game.liveEvents.isEmpty {
                    list(game)
                } else {
                    ContentUnavailableView("No plays yet", systemImage: "list.bullet")
                }
            }
            .navigationTitle("Plays")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: StatEvent.self) { EditPlayScreen(gameID: gameID, event: $0) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func list(_ game: Game) -> some View {
        let byPeriod = Dictionary(grouping: game.liveEvents, by: \.period)
        return List {
            ForEach(byPeriod.keys.sorted(by: >), id: \.self) { period in
                let events = Array((byPeriod[period] ?? []).reversed())
                Section(game.info.format.label(for: period)) {
                    ForEach(events) { event in
                        NavigationLink(value: event) { row(event, game) }
                    }
                    .onDelete { offsets in
                        for id in offsets.map({ events[$0].id }) {
                            model.change(gameID) { $0.deleteEvent(id) }
                        }
                    }
                }
            }
        }
    }

    private func row(_ event: StatEvent, _ game: Game) -> some View {
        let team = game.team(event.side)
        let player = team.player(event.playerID)
        return HStack {
            RoundedRectangle(cornerRadius: 2).fill(event.side.color).frame(width: 4).accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(event.kind.label)
                Text("\(player?.displayName ?? "Team"), \(team.name)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text(event.recordedAt, format: .dateTime.hour().minute()).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

private struct EditPlayScreen: View {
    let gameID: UUID
    let event: StatEvent

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var playerID: UUID?
    @State private var kind: StatKind
    @State private var period: Int

    init(gameID: UUID, event: StatEvent) {
        self.gameID = gameID
        self.event = event
        _playerID = State(initialValue: event.playerID)
        _kind = State(initialValue: event.kind)
        _period = State(initialValue: event.period)
    }

    var body: some View {
        Form {
            if let game = model.game(gameID) {
                Picker("Player", selection: $playerID) {
                    Text("Team").tag(UUID?.none)
                    ForEach(game.team(event.side).players) { player in
                        Text("\(player.number) \(player.name)").tag(Optional(player.id))
                    }
                }
                Picker("Stat", selection: $kind) {
                    ForEach(StatKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("Period", selection: $period) {
                    ForEach(game.periods, id: \.self) { Text(game.info.format.label(for: $0)).tag($0) }
                }
            }
            Button("Delete play", role: .destructive) {
                model.change(gameID) { $0.deleteEvent(event.id) }
                dismiss()
            }
        }
        .navigationTitle("Edit play")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    model.change(gameID) { [playerID, kind, period] in
                        $0.editEvent(event.id, playerID: playerID, kind: kind, period: period)
                    }
                    dismiss()
                }
            }
        }
    }
}
