//
//  Habits.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation
import Observation
import UserNotifications

/// Streak, daily goal and reminder, built from Anki's own review log, so reviews
/// done on desktop or AnkiWeb count too once they've synced.
@Observable
@MainActor
final class Habits {
    /// Reviews per day. Key 0 is today, -1 yesterday, using Anki's day boundaries.
    private(set) var counts: [Int32: Int] = [:]
    private(set) var isLoaded = false
    /// Cards due today across all decks, for the reminder text.
    private(set) var dueToday = 0
    /// Set when today's count crosses the goal during a review; the review screen clears it.
    var goalJustReached = false

    var goal: Int {
        didSet { defaults.set(goal, forKey: Keys.goal) }
    }

    var reminderEnabled: Bool {
        didSet {
            defaults.set(reminderEnabled, forKey: Keys.reminderEnabled)
            rescheduleReminders()
        }
    }

    /// Minutes after midnight, local time.
    var reminderMinutes: Int {
        didSet {
            defaults.set(reminderMinutes, forKey: Keys.reminderMinutes)
            rescheduleReminders()
        }
    }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let goal = "habits.goal"
        static let reminderEnabled = "habits.reminderEnabled"
        static let reminderMinutes = "habits.reminderMinutes"
    }

    init() {
        // integer(forKey:) also reads values passed as launch arguments (strings).
        goal = defaults.object(forKey: Keys.goal) == nil ? 50 : defaults.integer(forKey: Keys.goal)
        reminderEnabled = defaults.bool(forKey: Keys.reminderEnabled)
        reminderMinutes = defaults.object(forKey: Keys.reminderMinutes) == nil
            ? 20 * 60 : defaults.integer(forKey: Keys.reminderMinutes)
    }

    // MARK: - Numbers

    var today: Int { counts[0] ?? 0 }

    /// Days in a row with at least one review. Today doesn't break it until it's over.
    var streak: Int {
        var day: Int32 = today > 0 ? 0 : -1
        var n = 0
        while (counts[day] ?? 0) > 0 {
            n += 1
            day -= 1
        }
        return n
    }

    var longestStreak: Int {
        var best = 0
        var run = 0
        var previous: Int32?
        for day in counts.filter({ $0.value > 0 }).keys.sorted() {
            run = previous == day - 1 ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        return best
    }

    var goalProgress: Double {
        goal > 0 ? min(1, Double(today) / Double(goal)) : 0
    }

    // MARK: - Updates

    /// Re-reads the review log. Called whenever the deck list refreshes.
    func reload(from backend: AnkiBackend, dueToday: Int) {
        Task { await refresh(from: backend, dueToday: dueToday) }
    }

    /// Same as reload, but waits for the numbers (used by Siri/Shortcuts).
    func refresh(from backend: AnkiBackend, dueToday: Int) async {
        self.dueToday = dueToday
        let loaded = try? await Task.detached {
            var req = Anki_Stats_GraphsRequest()
            req.search = "deck:*"
            req.days = 0 // all history, so long streaks aren't cut off
            return try backend.graphs(req).reviews.count.mapValues {
                Int($0.learn + $0.relearn + $0.young + $0.mature + $0.filtered)
            }
        }.value
        if let loaded {
            counts = loaded
            #if DEBUG
            if defaults.bool(forKey: "fakeHabitHistory") { counts = Self.fakeHistory() }
            #endif
            isLoaded = true
        }
        rescheduleReminders()
    }

    /// Counts an answer right away, without waiting for the next reload.
    func recordReview() {
        let before = today
        counts[0, default: 0] += 1
        if goal > 0, before < goal, today >= goal {
            goalJustReached = true
        }
        // First review of the day: today's reminder is no longer needed.
        if before == 0 { rescheduleReminders() }
    }

    func undoReview() {
        if today > 0 { counts[0] = today - 1 }
    }

    // MARK: - Reminders

    /// Asks for notification permission. Returns false if the user said no.
    func requestReminderPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    private static let reminderDays = 14

    /// One-off notifications for the next two weeks at the chosen time, skipping
    /// today if you've already studied. Rebuilt every time the app refreshes, so
    /// a repeating trigger (which can't skip days) isn't needed.
    private func rescheduleReminders() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(
            withIdentifiers: (0..<Self.reminderDays).map { "reminder-\($0)" }
        )
        guard reminderEnabled else { return }

        let calendar = Calendar.current
        let now = Date()
        for offset in 0..<Self.reminderDays {
            if offset == 0, today > 0 { continue }
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            var when = calendar.dateComponents([.year, .month, .day], from: day)
            when.hour = reminderMinutes / 60
            when.minute = reminderMinutes % 60
            guard let fire = calendar.date(from: when), fire > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = "Time to review"
            content.body = reminderBody(daysAhead: offset)
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            center.add(UNNotificationRequest(identifier: "reminder-\(offset)", content: content, trigger: trigger))
        }
    }

    private func reminderBody(daysAhead: Int) -> String {
        // Only today's numbers are known; later days get a general nudge.
        guard daysAhead == 0 else { return "A few minutes keeps your streak going." }
        var parts: [String] = []
        if dueToday > 0 {
            parts.append(dueToday == 1 ? "1 card is waiting." : "\(dueToday) cards are waiting.")
        }
        if streak > 0 {
            parts.append("Study today to keep your \(streak)-day streak.")
        }
        return parts.isEmpty ? "A few minutes keeps your streak going." : parts.joined(separator: " ")
    }

    #if DEBUG
    /// -fakeHabitHistory YES: a believable year of reviews, for checking the heatmap.
    private static func fakeHistory() -> [Int32: Int] {
        var generator = SystemRandomNumberGenerator()
        var result: [Int32: Int] = [:]
        for day in Int32(-364)...0 {
            let skip = day < -20 && Int.random(in: 0..<5, using: &generator) == 0
            if !skip { result[day] = Int.random(in: 5...120, using: &generator) }
        }
        return result
    }
    #endif
}
