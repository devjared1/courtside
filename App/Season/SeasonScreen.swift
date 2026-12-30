import StatKit
import SwiftUI
import UniformTypeIdentifiers

struct SeasonScreen: View {
    @Environment(AppModel.self) private var model
    @State private var chosenTeam: UUID?
    /// Nil for every season.
    @State private var season: String?
    @State private var showsAverages = false
    @State private var isPickingFile = false
    @State private var pickedFile: PickedFile?
    @State private var fileProblem: String?
    @State private var deleting: SeasonImport?

    private struct TeamChoice: Identifiable {
        let id: UUID
        let name: String
    }

    /// The user's teams, then every other team with a finished game or imported totals.
    private var choices: [TeamChoice] {
        var choices = model.myTeams.map { TeamChoice(id: $0.id, name: $0.name) }
        for game in model.games where game.info.isFinal {
            for team in [game.us, game.them] where !choices.contains(where: { $0.id == team.teamID }) {
                choices.append(TeamChoice(id: team.teamID, name: team.name))
            }
        }
        for totals in model.imports where !choices.contains(where: { $0.id == totals.teamID }) {
            choices.append(TeamChoice(id: totals.teamID, name: totals.teamName))
        }
        return choices
    }

    var body: some View {
        let choices = self.choices
        let teamID = choices.first { $0.id == chosenTeam }?.id ?? choices.first?.id
        NavigationStack {
            Group {
                if let teamID {
                    content(choices, teamID)
                } else {
                    ContentUnavailableView(
                        "No season yet", systemImage: "chart.bar",
                        description: Text("Add your team on the Teams tab. Totals appear here once you finish a game or import them.")
                    )
                }
            }
            .navigationTitle("Season")
        }
        .onChange(of: teamID, initial: true) { _, teamID in showLatestSeason(of: teamID) }
        .fileImporter(
            isPresented: $isPickingFile, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]
        ) { result in
            do { pickedFile = try PickedFile(result.get()) } catch { fileProblem = error.localizedDescription }
        }
        .sheet(item: $pickedFile) { file in
            if let team = model.teams.first(where: { $0.id == teamID }) {
                ImportScreen(file: file, team: team) { showLatestSeason(of: team.id) }
            }
        }
        .alert("The file could not be opened", isPresented: isShowing($fileProblem), presenting: fileProblem) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
        .alert("Remove these imported totals?", isPresented: isShowing($deleting), presenting: deleting) { totals in
            Button("Remove", role: .destructive) {
                model.deleteImport(totals.id)
                // That may have been all there was in the season on screen.
                showLatestSeason(of: teamID)
            }
            Button("Cancel", role: .cancel) {}
        } message: { totals in
            Text("The stats from \(totals.fileName) will no longer count toward the season. Players stay on the roster.")
        }
    }

    private func isShowing<Item>(_ item: Binding<Item?>) -> Binding<Bool> {
        Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    }

    private func showLatestSeason(of teamID: UUID?) {
        season = teamID.flatMap { SeasonStats.seasons(for: $0, in: model.games, imports: model.imports).first }
    }

    private func pickFile() {
        #if DEBUG
        if let file = Demo.pickedFile { return pickedFile = file }
        #endif
        isPickingFile = true
    }

    private func content(_ choices: [TeamChoice], _ teamID: UUID) -> some View {
        let stats = SeasonStats(teamID: teamID, games: model.games, imports: model.imports, season: season)
        let name = choices.first { $0.id == teamID }?.name ?? stats.teamName
        let seasons = SeasonStats.seasons(for: teamID, in: model.games, imports: model.imports)
        return ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Picker("Team", selection: Binding(get: { teamID }, set: { chosenTeam = $0 })) {
                        ForEach(choices) { Text($0.name).tag($0.id) }
                    }
                    Spacer()
                    Picker("Season", selection: $season) {
                        ForEach(seasons, id: \.self) { Text($0).tag(Optional($0)) }
                        Text("All seasons").tag(String?.none)
                    }
                }
                if stats.isEmpty {
                    ContentUnavailableView(
                        "No finished games", systemImage: "chart.bar",
                        description: Text(
                            "A game counts toward the season once you finish it. "
                                + "Tap ••• to import stats from before you used the app."
                        )
                    )
                } else {
                    TeamSummary(stats: stats)
                    Picker("Show", selection: $showsAverages) {
                        Text("Totals").tag(false)
                        Text("Per game").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Panel(title: "Players") {
                        table(stats)
                        Text("GP counts games where the player has at least one stat.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !stats.imports.isEmpty { imported(stats.imports) }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .toolbar {
            Menu {
                // Imported players are matched to the roster, so the team has to be in the library.
                if model.teams.contains(where: { $0.id == teamID }) {
                    Button(action: pickFile) { Label("Import totals (CSV)", systemImage: "square.and.arrow.down") }
                }
                if !stats.isEmpty {
                    let label = season ?? "all seasons"
                    ShareCSVButton(
                        title: "Export season (CSV)",
                        file: CSVFile(name: "\(name) \(label)") { [stats] in CSV.season(stats) }
                    )
                }
            } label: {
                Label("Import and export", systemImage: "ellipsis.circle")
            }
            .accessibilityIdentifier("seasonMenu")
        }
        .navigationDestination(for: UUID.self) { playerID in
            if let row = stats.rows.first(where: { $0.id == playerID }) {
                PlayerSeasonScreen(row: row, teamID: teamID)
            }
        }
    }

    private func imported(_ imports: [SeasonImport]) -> some View {
        Panel(title: "Imported totals") {
            ForEach(imports) { totals in
                HStack {
                    VStack(alignment: .leading) {
                        Text(totals.fileName).lineLimit(1)
                        Text("\(totals.games) \(totals.games == 1 ? "game" : "games"), imported \(totals.importedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove", role: .destructive) { deleting = totals }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Remove \(totals.fileName)")
                }
            }
        }
    }

    private func table(_ stats: SeasonStats) -> some View {
        func values(_ line: StatLine, _ games: Int) -> [String] {
            ["\(games)"] + (showsAverages ? StatTable.averages(line, games: games) : StatTable.counts(line))
        }
        var rows = stats.rows.map { row in
            StatTable.Row(
                id: row.id.uuidString, number: row.player.number, name: row.player.displayName,
                values: values(row.line, row.gamesPlayed), link: row.id
            )
        }
        rows.append(.init(id: "total", name: "Team", values: values(stats.total, stats.gamesPlayed), isTotal: true))
        return StatTable(
            columns: ["GP"] + (showsAverages ? StatTable.averageColumns : StatTable.countColumns), rows: rows
        )
    }
}

private struct TeamSummary: View {
    let stats: SeasonStats

    var body: some View {
        let games = Double(max(stats.gamesPlayed, 1))
        let line = stats.total
        let items = [
            ("Record", record),
            ("Points per game", (Double(line.points) / games).oneDecimal),
            ("Rebounds per game", (Double(line.rebounds) / games).oneDecimal),
            ("Field goals", line.fieldGoalPercent.percentText),
            ("3-pointers", line.threePercent.percentText),
            ("Free throws", line.freeThrowPercent.percentText),
        ]
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .topLeading)], spacing: 16) {
            ForEach(items, id: \.0) { title, value in
                VStack(alignment: .leading) {
                    Text(value).font(.title2.bold()).monospacedDigit()
                    Text(title).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var record: String {
        "\(stats.wins)-\(stats.losses)" + (stats.ties > 0 ? "-\(stats.ties)" : "")
    }
}

/// One player's games.
private struct PlayerSeasonScreen: View {
    let row: SeasonStats.Row
    let teamID: UUID

    var body: some View {
        ScrollView {
            if row.gamesPlayed == 0 {
                ContentUnavailableView("No stats yet", systemImage: "chart.bar")
            } else {
                VStack(spacing: 16) {
                    Panel(title: "Game by game") { StatTable(columns: StatTable.countColumns, rows: gameRows) }
                    Panel(title: "Per game") { StatTable(columns: StatTable.averageColumns, rows: [averages]) }
                }
                .padding()
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(row.player.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var gameRows: [StatTable.Row] {
        let games = row.games.map { entry in
            let opponent = entry.game.side(ofTeam: teamID).map { entry.game.team($0.other).name } ?? ""
            let day = entry.game.info.date.formatted(.dateTime.month(.defaultDigits).day())
            return StatTable.Row(
                id: entry.id.uuidString, number: day, name: opponent, values: StatTable.counts(entry.line)
            )
        }
        let imported = row.importedGames == 0 ? [] : [StatTable.Row(
            id: "imported", name: "Imported (\(row.importedGames))", values: StatTable.counts(row.importedLine)
        )]
        return games + imported + [StatTable.Row(id: "total", name: "Total", values: StatTable.counts(row.line), isTotal: true)]
    }

    private var averages: StatTable.Row {
        .init(id: "average", name: "Average", values: StatTable.averages(row.line, games: row.gamesPlayed))
    }
}
