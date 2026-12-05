//
//  CardInfoView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

/// Anki's flags: 1–7 with fixed colors, shared by review, browser and editor.
enum CardFlag {
    static let all: [(value: UInt32, name: String, color: Color)] = [
        (1, "Red", .red), (2, "Orange", .orange), (3, "Green", .green), (4, "Blue", .blue),
        (5, "Pink", .pink), (6, "Turquoise", .teal), (7, "Purple", .purple),
    ]

    static func color(_ flag: UInt32) -> Color? {
        all.first { $0.value == flag }?.color
    }

    /// A filled flag in the flag's color. Menus draw SF Symbols in one color,
    /// so the tint is baked into the image.
    static func icon(_ color: Color) -> Image {
        let symbol = UIImage(systemName: "flag.fill") ?? UIImage()
        return Image(uiImage: symbol.withTintColor(UIColor(color), renderingMode: .alwaysOriginal))
    }

    /// Flag picker for a ⋯ menu: each flag with its colored icon, the current one checked.
    struct Menu: View {
        let current: UInt32
        let set: (UInt32) -> Void

        var body: some View {
            SwiftUI.Menu {
                Picker("Flag", selection: Binding(get: { current }, set: { set($0) })) {
                    ForEach(CardFlag.all, id: \.value) { flag in
                        Label { Text(flag.name) } icon: { CardFlag.icon(flag.color) }
                            .tag(flag.value)
                    }
                }
                .pickerStyle(.inline)
                if current != 0 {
                    Divider()
                    Button("Remove Flag", systemImage: "flag.slash") { set(0) }
                }
            } label: {
                if let color = CardFlag.color(current) {
                    Label { Text("Flag") } icon: { CardFlag.icon(color) }
                } else {
                    Label("Flag", systemImage: "flag")
                }
            }
        }
    }
}

/// Desktop's Card Info: dates, interval, ease or FSRS memory, and every review.
struct CardInfoView: View {
    let store: AnkiStore
    let cardID: Int64
    @Environment(\.dismiss) private var dismiss
    @State private var stats: Anki_Stats_CardStatsResponse?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let stats {
                    list(stats)
                } else if let error {
                    ContentUnavailableView("No card info", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    ProgressView()
                }
            }
            .noTopEdgeEffect()
            .navigationTitle("Card Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task {
            var id = Anki_Cards_CardId()
            id.cid = cardID
            do {
                stats = try store.backend.cardStats(id)
            } catch {
                self.error = (error as? AnkiError)?.message ?? error.localizedDescription
            }
        }
    }

    private func list(_ s: Anki_Stats_CardStatsResponse) -> some View {
        List {
            Section {
                row("Deck", s.deck.replacingOccurrences(of: "::", with: " › "))
                row("Note type", "\(s.notetype) · \(s.cardType)")
                row("Added", date(s.added))
                if s.hasFirstReview { row("First review", date(s.firstReview)) }
                if s.hasLatestReview { row("Latest review", date(s.latestReview)) }
                if s.hasDueDate { row("Due", date(s.dueDate)) }
                if s.hasDuePosition { row("New card position", "#\(s.duePosition)") }
            }
            Section {
                if s.interval > 0 { row("Interval", Self.days(s.interval)) }
                if s.hasMemoryState {
                    row("Stability", Self.days(UInt32(s.memoryState.stability.rounded())))
                    row("Difficulty", "\(Int((s.memoryState.difficulty - 1) / 9 * 100))%")
                    if s.hasFsrsRetrievability {
                        row("Retrievability", "\(Int(s.fsrsRetrievability * 100))%")
                    }
                } else if s.ease > 0 {
                    row("Ease", "\(s.ease / 10)%")
                }
                row("Reviews", "\(s.reviews)")
                row("Lapses", "\(s.lapses)")
                if s.reviews > 0 {
                    row("Average time", String(format: "%.1fs", s.averageSecs))
                    row("Total time", Self.duration(s.totalSecs))
                }
            }
            if !s.revlog.isEmpty {
                Section("History") {
                    ForEach(Array(s.revlog.enumerated()), id: \.offset) { _, entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(date(entry.time)).font(.subheadline)
                                Text(Self.kind(entry.reviewKind)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Self.button(entry.buttonChosen))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Self.buttonColor(entry.buttonChosen))
                            Text(entry.interval > 0 ? Self.days(entry.interval) : "–")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 56, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value)
    }

    private func date(_ secs: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(secs)).formatted(date: .abbreviated, time: .omitted)
    }

    static func days(_ d: UInt32) -> String {
        if d < 30 { return d == 1 ? "1 day" : "\(d) days" }
        if d < 365 { return String(format: "%.1f months", Double(d) / 30) }
        return String(format: "%.1f years", Double(d) / 365)
    }

    private static func duration(_ secs: Float) -> String {
        Duration.seconds(Double(secs)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    private static func kind(_ k: Anki_Stats_RevlogEntry.ReviewKind) -> String {
        switch k {
        case .learning: "Learning"
        case .review: "Review"
        case .relearning: "Relearning"
        case .filtered: "Filtered"
        case .manual: "Manual"
        case .rescheduled: "Rescheduled"
        default: "Review"
        }
    }

    private static func button(_ b: UInt32) -> String {
        switch b {
        case 1: "Again"
        case 2: "Hard"
        case 3: "Good"
        case 4: "Easy"
        default: "–"
        }
    }

    private static func buttonColor(_ b: UInt32) -> Color {
        switch b {
        case 1: .red
        case 2: .orange
        case 3: .green
        case 4: .blue
        default: .secondary
        }
    }
}
