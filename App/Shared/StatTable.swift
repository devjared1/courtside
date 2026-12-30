import StatKit
import SwiftUI

/// A box score style table. Names stay put while the numbers scroll sideways.
struct StatTable: View {
    struct Row: Identifiable {
        let id: String
        var number = ""
        let name: String
        let values: [String]
        var isTotal = false
        /// Pushed when the name is tapped.
        var link: UUID?
    }

    let columns: [String]
    let rows: [Row]

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight = 36.0
    @ScaledMetric(relativeTo: .subheadline) private var columnWidth = 52.0
    @ScaledMetric(relativeTo: .subheadline) private var digitWidth = 9.5
    @ScaledMetric(relativeTo: .subheadline) private var nameWidth = 128.0

    /// Season totals like "64-142" need more room than one game's numbers.
    private func width(_ column: Int) -> CGFloat {
        let longest = rows.map { column < $0.values.count ? $0.values[column].count : 0 }.max() ?? 0
        return max(columnWidth, Double(longest) * digitWidth + 12)
    }

    var body: some View {
        let widths = columns.indices.map(width)
        return HStack(alignment: .top, spacing: 0) {
            VStack(spacing: 0) {
                cell("Player", isHeader: true)
                    .frame(width: nameWidth, alignment: .leading)
                    .accessibilityHidden(true)
                ForEach(rows) { row in
                    Divider()
                    name(row)
                        .frame(width: nameWidth, height: rowHeight, alignment: .leading)
                        // VoiceOver reads the name with the numbers, so it only stops here for a link.
                        .accessibilityHidden(row.link == nil)
                }
            }
            .frame(width: nameWidth)

            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(columns.indices, id: \.self) { index in
                            cell(columns[index], isHeader: true).frame(width: widths[index])
                        }
                    }
                    .accessibilityHidden(true)
                    ForEach(rows) { row in
                        Divider()
                        HStack(spacing: 0) {
                            ForEach(columns.indices, id: \.self) { index in
                                cell(row.values[index], isBold: row.isTotal).frame(width: widths[index])
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(spoken(row))
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .font(.subheadline)
        .lineLimit(1)
    }

    @ViewBuilder
    private func name(_ row: Row) -> some View {
        let label = HStack(spacing: 6) {
            if !row.number.isEmpty {
                Text(row.number).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(row.name).fontWeight(row.isTotal ? .semibold : .regular)
        }
        if let link = row.link {
            NavigationLink(value: link) { label }.tint(.primary)
        } else {
            label
        }
    }

    private func cell(_ text: String, isHeader: Bool = false, isBold: Bool = false) -> some View {
        Text(text)
            .font(isHeader ? .caption : .subheadline)
            .fontWeight(isHeader || isBold ? .semibold : .regular)
            .monospacedDigit()
            .foregroundStyle(isHeader ? .secondary : .primary)
            .minimumScaleFactor(0.7)
            .frame(height: rowHeight)
    }

    private func spoken(_ row: Row) -> String {
        ([row.number.isEmpty ? row.name : "\(row.number) \(row.name)"]
            + zip(columns, row.values).map { "\($0) \($1)" }).joined(separator: ", ")
    }
}

extension StatTable {
    static let countColumns = ["PTS", "2PT", "3PT", "FG", "FT", "OR", "DR", "REB", "AST", "STL", "BLK", "TO", "PF"]

    /// Shots read made-attempted.
    static func counts(_ line: StatLine) -> [String] {
        [
            "\(line.points)",
            "\(line.twoMade)-\(line.twoAttempts)",
            "\(line.threeMade)-\(line.threeAttempts)",
            "\(line.fieldGoalsMade)-\(line.fieldGoalAttempts)",
            "\(line.freeThrowsMade)-\(line.freeThrowAttempts)",
            "\(line.offensiveRebounds)", "\(line.defensiveRebounds)", "\(line.rebounds)",
            "\(line.assists)", "\(line.steals)", "\(line.blocks)", "\(line.turnovers)", "\(line.fouls)",
        ]
    }

    static let averageColumns = ["PTS", "REB", "AST", "STL", "BLK", "TO", "PF", "2P%", "3P%", "FG%", "FT%"]

    static func averages(_ line: StatLine, games: Int) -> [String] {
        let counts = [
            line.points, line.rebounds, line.assists, line.steals, line.blocks, line.turnovers, line.fouls,
        ]
        let perGame = counts.map { games == 0 ? "–" : (Double($0) / Double(games)).oneDecimal }
        let percents = [line.twoPercent, line.threePercent, line.fieldGoalPercent, line.freeThrowPercent]
            .map { $0.map(\.oneDecimal) ?? "–" }
        return perGame + percents
    }

    init(_ box: BoxScore) {
        var rows = box.rows.map {
            Row(id: $0.id.uuidString, number: $0.player.number, name: $0.player.displayName, values: StatTable.counts($0.line))
        }
        if let team = box.teamLine { rows.append(Row(id: "team", name: "Team", values: StatTable.counts(team))) }
        rows.append(Row(id: "total", name: "Total", values: StatTable.counts(box.total), isTotal: true))
        self.init(columns: StatTable.countColumns, rows: rows)
    }
}
