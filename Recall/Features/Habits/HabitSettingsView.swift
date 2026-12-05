//
//  HabitSettingsView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

struct HabitSettingsView: View {
    @Bindable var habits: Habits
    @Environment(\.dismiss) private var dismiss
    @State private var permissionDenied = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    stat("Current streak", days: habits.streak)
                    stat("Longest streak", days: habits.longestStreak)
                    LabeledContent("Today", value: "\(habits.today) cards")
                }

                Section {
                    Stepper(value: $habits.goal, in: 5...1000, step: 5) {
                        LabeledContent("Cards a day", value: "\(habits.goal)")
                    }
                } header: {
                    Text("Daily goal")
                } footer: {
                    Text("Counts every review, including ones done on other devices once they sync.")
                }

                Section {
                    Toggle("Daily reminder", isOn: reminderBinding)
                    if habits.reminderEnabled {
                        DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Skipped on days you've already studied.")
                }
            }
            .noTopEdgeEffect()
            .navigationTitle("Study Habits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Notifications are off", isPresented: $permissionDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow notifications for Recall in Settings to get a daily reminder.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func stat(_ title: String, days: Int) -> some View {
        LabeledContent(title, value: days == 1 ? "1 day" : "\(days) days")
    }

    private var reminderBinding: Binding<Bool> {
        Binding(
            get: { habits.reminderEnabled },
            set: { on in
                guard on else {
                    habits.reminderEnabled = false
                    return
                }
                Task {
                    if await habits.requestReminderPermission() {
                        habits.reminderEnabled = true
                    } else {
                        permissionDenied = true
                    }
                }
            }
        )
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: habits.reminderMinutes / 60,
                    minute: habits.reminderMinutes % 60,
                    second: 0,
                    of: .now
                ) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                habits.reminderMinutes = (parts.hour ?? 20) * 60 + (parts.minute ?? 0)
            }
        )
    }
}
