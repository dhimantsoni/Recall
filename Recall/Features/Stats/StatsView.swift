//
//  StatsView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Charts
import SwiftUI

/// Anki's statistics (today, forecast, reviews, card counts, retention, buttons),
/// computed by the Rust core and drawn with Swift Charts.
@Observable
@MainActor
final class StatsModel {
    enum Period: Int, CaseIterable, Identifiable {
        case month = 30, quarter = 90, year = 365
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .month: "1 month"
            case .quarter: "3 months"
            case .year: "1 year"
            }
        }
    }

    private let store: AnkiStore
    var period: Period = .month
    /// nil = all decks.
    var deckName: String?
    private(set) var decks: [String] = []
    private(set) var data: Anki_Stats_GraphsResponse?
    private(set) var isLoading = false
    var errorMessage: String?

    init(store: AnkiStore) {
        self.store = store
        var req = Anki_Decks_GetDeckNamesRequest()
        req.skipEmptyDefault = true
        decks = ((try? store.backend.getDeckNames(req).entries) ?? []).map(\.name)
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        let backend = store.backend
        var req = Anki_Stats_GraphsRequest()
        req.search = deckName.map { "deck:\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" } ?? "deck:*"
        req.days = UInt32(period.rawValue)
        do {
            data = try await Task.detached { try backend.graphs(req) }.value
        } catch {
            errorMessage = (error as? AnkiError)?.message ?? error.localizedDescription
        }
    }
}

struct StatsView: View {
    @State private var model: StatsModel

    init(store: AnkiStore) {
        _model = State(initialValue: StatsModel(store: store))
    }

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                Picker("Period", selection: $model.period) {
                    ForEach(StatsModel.Period.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if let data = model.data {
                todaySection(data.today)
                forecastSection(data.futureDue)
                reviewsSection(data.reviews)
                countsSection(data.cardCounts.excludingInactive)
                retentionSection(data.trueRetention)
                buttonsSection(data.buttons)
            } else if model.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .noTopEdgeEffect()
        .navigationTitle("Statistics")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Deck", selection: $model.deckName) {
                        Text("All Decks").tag(String?.none)
                        ForEach(model.decks, id: \.self) {
                            Text($0.replacingOccurrences(of: "::", with: " › ")).tag(String?.some($0))
                        }
                    }
                } label: {
                    Label(model.deckName.map { $0.components(separatedBy: "::").last ?? $0 } ?? "All Decks",
                          systemImage: "line.3.horizontal.decrease.circle")
                        .labelStyle(.titleAndIcon)
                }
            }
        }
        .task(id: "\(model.period.rawValue)|\(model.deckName ?? "")") { await model.load() }
        .alert("Couldn't load statistics", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Today

    private func todaySection(_ t: Anki_Stats_GraphsResponse.Today) -> some View {
        Section("Today") {
            if t.answerCount == 0 {
                Text("No cards studied today yet.").foregroundStyle(.secondary)
            } else {
                HStack {
                    stat("\(t.answerCount)", "cards")
                    Divider()
                    stat(Duration.milliseconds(Int64(t.answerMillis))
                        .formatted(.units(allowed: [.hours, .minutes], width: .narrow)), "studied")
                    Divider()
                    stat(percent(t.correctCount, of: t.answerCount), "correct")
                }
                .frame(maxWidth: .infinity)
                Text("Learn \(t.learnCount) · Review \(t.reviewCount) · Relearn \(t.relearnCount)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Forecast

    private func forecastSection(_ f: Anki_Stats_GraphsResponse.FutureDue) -> some View {
        let days = model.period.rawValue
        let points = (1...days).map { (day: $0, count: Int(f.futureDue[Int32($0)] ?? 0)) }
        let overdue = f.futureDue.filter { $0.key < 0 }.values.reduce(0, +)
        let today = f.futureDue[0] ?? 0
        let total = points.map(\.count).reduce(0, +)
        return Section {
            Chart(points, id: \.day) { point in
                BarMark(x: .value("Day", point.day), y: .value("Cards", point.count))
                    .foregroundStyle(Color.green.gradient)
            }
            .chartXAxisLabel("Days from now")
            .frame(height: 160)
            .padding(.vertical, 6)
            Text("Due today \(today + overdue)\(overdue > 0 ? " (\(overdue) overdue)" : "") · tomorrow \(points.first?.count ?? 0) · \(total) in the next \(days) days · daily load ~\(f.dailyLoad)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("Forecast")
        }
    }

    // MARK: - Reviews

    private struct ReviewPoint: Identifiable {
        let day: Int
        let kind: String
        let count: Int
        var id: String { "\(day)-\(kind)" }
    }

    private static let kindColors: KeyValuePairs<String, Color> = [
        "Learn": .orange, "Relearn": .red, "Young": .mint, "Mature": .green, "Filtered": .purple,
    ]

    private func reviewsSection(_ r: Anki_Stats_GraphsResponse.ReviewCountsAndTimes) -> some View {
        let days = model.period.rawValue
        var points: [ReviewPoint] = []
        var studied = 0
        var total = 0
        for day in (1 - days)...0 {
            guard let c = r.count[Int32(day)] else { continue }
            let parts = [("Learn", c.learn), ("Relearn", c.relearn), ("Young", c.young), ("Mature", c.mature), ("Filtered", c.filtered)]
            let sum = parts.map { Int($0.1) }.reduce(0, +)
            if sum > 0 { studied += 1 }
            total += sum
            points += parts.filter { $0.1 > 0 }.map { ReviewPoint(day: day, kind: $0.0, count: Int($0.1)) }
        }
        return Section {
            Chart(points) { point in
                BarMark(x: .value("Day", point.day), y: .value("Reviews", point.count))
                    .foregroundStyle(by: .value("Kind", point.kind))
            }
            .chartForegroundStyleScale(Self.kindColors)
            .chartXAxisLabel("Days ago")
            .frame(height: 180)
            .padding(.vertical, 6)
            Text("Studied \(studied) of \(days) days · \(total) reviews · \(studied > 0 ? total / studied : 0) a day on days studied")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("Reviews")
        }
    }

    // MARK: - Card counts

    private func countsSection(_ c: Anki_Stats_GraphsResponse.CardCounts.Counts) -> some View {
        let parts: [(String, UInt32, Color)] = [
            ("New", c.newCards, .blue), ("Learning", c.learn + c.relearn, .orange),
            ("Young", c.young, .mint), ("Mature", c.mature, .green),
            ("Suspended", c.suspended, .yellow), ("Buried", c.buried, .gray),
        ].filter { $0.1 > 0 }
        let total = parts.map { Int($0.1) }.reduce(0, +)
        return Section("Card Counts") {
            if total == 0 {
                Text("No cards.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 20) {
                    Chart(parts, id: \.0) { part in
                        SectorMark(angle: .value("Cards", part.1), innerRadius: .ratio(0.6), angularInset: 1)
                            .foregroundStyle(part.2)
                    }
                    .frame(width: 120, height: 120)
                    .overlay {
                        VStack(spacing: 0) {
                            Text("\(total)").font(.headline.monospacedDigit())
                            Text("cards").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(parts, id: \.0) { part in
                            HStack(spacing: 6) {
                                Circle().fill(part.2).frame(width: 8, height: 8)
                                Text(part.0).font(.subheadline)
                                Spacer()
                                Text("\(part.1)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Retention

    private func retentionSection(_ r: Anki_Stats_GraphsResponse.TrueRetentionStats) -> some View {
        let rows: [(String, Anki_Stats_GraphsResponse.TrueRetentionStats.TrueRetention)] = [
            ("Today", r.today), ("Yesterday", r.yesterday), ("Last week", r.week),
            ("Last month", r.month), ("Last year", r.year), ("All time", r.allTime),
        ]
        return Section {
            Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    Text("Young")
                    Text("Mature")
                    Text("Total")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                ForEach(rows, id: \.0) { name, t in
                    GridRow {
                        Text(name)
                        Text(percent(t.youngPassed, of: t.youngPassed + t.youngFailed))
                        Text(percent(t.maturePassed, of: t.maturePassed + t.matureFailed))
                        Text(percent(t.youngPassed + t.maturePassed,
                                     of: t.youngPassed + t.youngFailed + t.maturePassed + t.matureFailed))
                            .fontWeight(.semibold)
                    }
                    .font(.subheadline.monospacedDigit())
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("True Retention")
        } footer: {
            Text("Share of reviews (not learning steps) answered Hard, Good or Easy. Mature cards have intervals of 21 days or more.")
        }
    }

    // MARK: - Answer buttons

    private struct ButtonPoint: Identifiable {
        let group: String
        let button: String
        let count: Int
        var id: String { group + button }
    }

    private func buttonsSection(_ b: Anki_Stats_GraphsResponse.Buttons) -> some View {
        let counts = switch model.period {
        case .month: b.oneMonth
        case .quarter: b.threeMonths
        case .year: b.oneYear
        }
        let names = ["Again", "Hard", "Good", "Easy"]
        var points: [ButtonPoint] = []
        for (group, values) in [("Learning", counts.learning), ("Young", counts.young), ("Mature", counts.mature)] {
            for (i, v) in values.prefix(4).enumerated() {
                points.append(ButtonPoint(group: group, button: names[i], count: Int(v)))
            }
        }
        return Section("Answer Buttons") {
            Chart(points) { point in
                BarMark(x: .value("Group", point.group), y: .value("Count", point.count))
                    .foregroundStyle(by: .value("Button", point.button))
                    .position(by: .value("Button", point.button))
            }
            .chartForegroundStyleScale(["Again": Color.red, "Hard": .orange, "Good": .green, "Easy": .blue])
            .frame(height: 170)
            .padding(.vertical, 6)
        }
    }

    private func percent(_ part: UInt32, of whole: UInt32) -> String {
        whole == 0 ? "–" : "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
    }
}
