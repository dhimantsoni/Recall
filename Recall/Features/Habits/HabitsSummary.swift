//
//  HabitsSummary.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

/// Streak, today's goal ring and the review heatmap, at the top of the deck list.
struct HabitsSummary: View {
    let habits: Habits
    let openSettings: () -> Void
    @State private var selectedDay: Int32?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: openSettings) {
                HStack(spacing: 14) {
                    GoalRing(progress: habits.goalProgress, today: habits.today)
                    VStack(alignment: .leading, spacing: 3) {
                        streakLabel
                        Text(goalText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Daily goal and reminder settings")

            ReviewHeatmap(counts: habits.counts, selectedDay: $selectedDay)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
        .padding(.vertical, 6)
    }

    private var streakLabel: some View {
        let streak = habits.streak
        return HStack(spacing: 6) {
            Image(systemName: "flame.fill")
                .foregroundStyle(streak > 0 ? .orange : .secondary)
                .symbolEffect(.bounce, value: streak)
            Text(streak == 1 ? "1-day streak" : "\(streak)-day streak")
        }
        .font(.headline)
    }

    private var goalText: String {
        if habits.goal > 0, habits.today >= habits.goal {
            return "Daily goal reached · \(habits.today) cards"
        }
        if habits.today == 0, habits.streak > 0 {
            return "Study today to keep it going"
        }
        return "\(habits.today) of \(habits.goal) cards today"
    }

    private var caption: String {
        if let day = selectedDay {
            let n = habits.counts[day] ?? 0
            let date = ReviewHeatmap.date(forDay: day).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            return "\(date): \(n == 1 ? "1 review" : "\(n) reviews")"
        }
        let year = habits.counts.filter { $0.key > -365 }.values.reduce(0, +)
        return "\(year.formatted()) reviews in the past year · best streak \(habits.longestStreak)d"
    }
}

private struct GoalRing: View {
    let progress: Double
    let today: Int

    var body: some View {
        ZStack {
            Circle().stroke(Color.green.opacity(0.18), lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(duration: 0.6), value: progress)
            if progress >= 1 {
                Image(systemName: "checkmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.green)
            } else {
                Text("\(today)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText())
            }
        }
        .frame(width: 46, height: 46)
        .accessibilityElement()
        .accessibilityLabel("Today's goal")
        .accessibilityValue("\(Int(progress * 100)) percent")
    }
}

/// A year of reviews, one square per day, weeks as columns, today bottom-right.
struct ReviewHeatmap: View {
    let counts: [Int32: Int]
    @Binding var selectedDay: Int32?

    private static let weeks = 53
    private static let cell: CGFloat = 12
    private static let gap: CGFloat = 3

    var body: some View {
        let todayRow = Self.todayRow
        let busiest = max(1, counts.filter { $0.key > -371 }.values.max() ?? 1)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Self.gap) {
                ForEach(0..<Self.weeks, id: \.self) { column in
                    VStack(spacing: Self.gap) {
                        ForEach(0..<7, id: \.self) { row in
                            let day = Int32((column - (Self.weeks - 1)) * 7 + (row - todayRow))
                            square(day: day, busiest: busiest)
                        }
                    }
                }
            }
        }
        .defaultScrollAnchor(.trailing)
        .accessibilityElement()
        .accessibilityLabel("Review history")
    }

    @ViewBuilder
    private func square(day: Int32, busiest: Int) -> some View {
        let n = counts[day] ?? 0
        RoundedRectangle(cornerRadius: 2.5)
            .fill(day > 0 ? Color.clear : color(n, busiest: busiest))
            .frame(width: Self.cell, height: Self.cell)
            .overlay {
                if selectedDay == day {
                    RoundedRectangle(cornerRadius: 2.5).stroke(Color.primary, lineWidth: 1.5)
                }
            }
            .onTapGesture {
                guard day <= 0 else { return }
                selectedDay = selectedDay == day ? nil : day
            }
    }

    private func color(_ n: Int, busiest: Int) -> Color {
        guard n > 0 else { return Color.secondary.opacity(0.15) }
        // Four shades, relative to your busiest day.
        let level = min(4, max(1, Int((Double(n) / Double(busiest) * 4).rounded(.up))))
        return Color.green.opacity([0.3, 0.5, 0.75, 1.0][level - 1])
    }

    /// Row of today within its week, honoring the locale's first weekday.
    private static var todayRow: Int {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: .now)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    static func date(forDay day: Int32) -> Date {
        Calendar.current.date(byAdding: .day, value: Int(day), to: .now) ?? .now
    }
}
