//
//  ReviewView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

struct ReviewView: View {
    @Environment(AnkiStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var session: ReviewSession

    init(store: AnkiStore) {
        _session = State(initialValue: ReviewSession(store: store))
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.isFinished {
                CongratsView(info: session.congrats) { dismiss() }
            } else if let rendered = session.rendered {
                CardWebView(
                    html: session.side == .question ? rendered.questionHTML : rendered.answerHTML,
                    css: rendered.css,
                    cardOrdinal: rendered.cardOrdinal,
                    mediaFolder: store.paths.mediaFolder,
                    onPlay: { index, questionSide in session.play(tagIndex: index, onQuestion: questionSide) },
                    onTap: { if session.side == .question { session.showAnswer() } }
                )
                answerBar
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
        }
        .navigationTitle(session.deckName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { countsView }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Replay Audio", systemImage: "speaker.wave.2") { session.replayAudio() }
                    .disabled(session.rendered == nil)
                Button("Undo", systemImage: "arrow.uturn.backward") { session.undo() }
                    .disabled(!session.canUndo)
            }
        }
        .onAppear { session.start() }
        .onDisappear {
            session.stop()
            store.refreshDecks()
        }
        .alert("Error", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.errorMessage ?? "")
        }
    }

    private var countsView: some View {
        HStack(spacing: 10) {
            countLabel(session.counts.new, color: .blue, active: session.current?.queue == .new)
            countLabel(session.counts.learn, color: .red, active: session.current?.queue == .learning)
            countLabel(session.counts.review, color: .green, active: session.current?.queue == .review)
        }
        .font(.subheadline.monospacedDigit())
    }

    private func countLabel(_ n: UInt32, color: Color, active: Bool) -> some View {
        Text("\(n)")
            .foregroundStyle(color)
            .fontWeight(active ? .bold : .regular)
            .underline(active)
    }

    @ViewBuilder
    private var answerBar: some View {
        Group {
            if session.side == .question {
                Button {
                    session.showAnswer()
                } label: {
                    Text("Show Answer").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.gray)
            } else {
                HStack(spacing: 8) {
                    ease("Again", .again, index: 0, color: .red)
                    ease("Hard", .hard, index: 1, color: .orange)
                    ease("Good", .good, index: 2, color: .green)
                    ease("Easy", .easy, index: 3, color: .blue)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.bar)
        .sensoryFeedback(.selection, trigger: session.side)
    }

    private func ease(_ title: String, _ rating: Anki_Scheduler_CardAnswer.Rating, index: Int, color: Color) -> some View {
        Button {
            session.answer(rating)
        } label: {
            VStack(spacing: 2) {
                Text(session.buttonLabels.indices.contains(index) ? session.buttonLabels[index] : " ")
                    .font(.caption2)
                    .opacity(0.85)
                Text(title).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .tint(color)
    }
}

struct CongratsView: View {
    let info: Anki_Scheduler_CongratsInfoResponse?
    let done: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Congratulations!", systemImage: "checkmark.seal")
        } description: {
            Text(message)
        } actions: {
            Button("Back to Decks", action: done)
                .buttonStyle(.borderedProminent)
        }
    }

    private var message: String {
        guard let info else { return "You've finished this deck for now." }
        if info.learnRemaining > 0 {
            let minutes = max(1, Int(info.secsUntilNextLearn) / 60)
            return "You've finished for now. \(info.learnRemaining) learning card(s) will be due in about \(minutes) min."
        }
        return "You've finished this deck for today."
    }
}
