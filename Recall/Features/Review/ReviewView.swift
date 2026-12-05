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
    @State private var drag: CGSize = .zero
    @State private var isFlyingOff = false

    init(store: AnkiStore) {
        _session = State(initialValue: ReviewSession(store: store))
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.isFinished {
                CongratsView(info: session.congrats) { dismiss() }
            } else if let rendered = session.rendered {
                card(rendered)
                answerBar
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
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

    // MARK: - Swipeable card

    private static let swipeThreshold: CGFloat = 90

    private func card(_ rendered: ReviewSession.Rendered) -> some View {
        let active = swipeRating(for: drag)
        return CardWebView(
            html: session.side == .question ? rendered.questionHTML : rendered.answerHTML,
            css: rendered.css,
            cardOrdinal: rendered.cardOrdinal,
            mediaFolder: store.paths.mediaFolder,
            onPlay: { index, questionSide in session.play(tagIndex: index, onQuestion: questionSide) },
            onTap: { if session.side == .question { session.showAnswer() } },
            swipeEnabled: session.side == .answer && !isFlyingOff,
            onDrag: { drag = $0 },
            onDragEnded: endDrag
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.secondary.opacity(0.3), lineWidth: 0.5)
        )
        .overlay { if session.side == .answer && drag != .zero { swipeHints(active: active) } }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .offset(drag)
        .rotationEffect(.degrees(Double(drag.width / 25)), anchor: .bottom)
        .sensoryFeedback(.impact(weight: .light), trigger: active) { _, new in new != nil }
    }

    /// Word + interval at each edge; the one you're swiping toward lights up.
    private func swipeHints(active: Anki_Scheduler_CardAnswer.Rating?) -> some View {
        ZStack {
            hint("Easy", .easy, index: 3, active: active).frame(maxHeight: .infinity, alignment: .top)
            hint("Hard", .hard, index: 1, active: active).frame(maxHeight: .infinity, alignment: .bottom)
            hint("Again", .again, index: 0, active: active).frame(maxWidth: .infinity, alignment: .leading)
            hint("Good", .good, index: 2, active: active).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func hint(_ word: String, _ rating: Anki_Scheduler_CardAnswer.Rating, index: Int, active: Anki_Scheduler_CardAnswer.Rating?) -> some View {
        let isActive = active == rating
        let interval = session.buttonLabels.indices.contains(index) ? session.buttonLabels[index] : ""
        return VStack(spacing: 1) {
            Text(word).font(isActive ? .headline : .caption.weight(.medium))
            Text(interval).font(.caption2.monospacedDigit())
        }
        .foregroundStyle(isActive ? Color.primary : Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isActive ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.clear), in: Capsule())
        .opacity(active == nil || isActive ? 1 : 0.35)
        .animation(.snappy(duration: 0.15), value: isActive)
    }

    private func swipeRating(for d: CGSize) -> Anki_Scheduler_CardAnswer.Rating? {
        let t = Self.swipeThreshold
        if abs(d.width) >= abs(d.height) {
            if d.width > t { return .good }
            if d.width < -t { return .again }
        } else {
            if d.height < -t { return .easy }
            if d.height > t { return .hard }
        }
        return nil
    }

    private func endDrag(_ translation: CGSize, _ velocity: CGSize) {
        // A quick flick counts even if the finger didn't travel far.
        let projected = CGSize(width: translation.width + velocity.width * 0.15,
                               height: translation.height + velocity.height * 0.15)
        guard let rating = swipeRating(for: projected) else {
            withAnimation(.spring(duration: 0.3, bounce: 0.3)) { drag = .zero }
            return
        }
        let off: CGSize = switch rating {
        case .again: CGSize(width: -700, height: translation.height)
        case .good: CGSize(width: 700, height: translation.height)
        case .easy: CGSize(width: translation.width, height: -1000)
        default: CGSize(width: translation.width, height: 1000)
        }
        isFlyingOff = true
        withAnimation(.easeIn(duration: 0.18)) { drag = off } completion: {
            session.answer(rating)
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { drag = .zero }
            isFlyingOff = false
        }
    }

    // MARK: - Top bar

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
                    Text("Show Answer")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                }
                .buttonStyle(StripButtonStyle())
                .background(stripShape.stroke(Color.secondary.opacity(0.35), lineWidth: 0.5))
            } else {
                HStack(spacing: 0) {
                    ease("Again", .again, index: 0)
                    divider
                    ease("Hard", .hard, index: 1)
                    divider
                    ease("Good", .good, index: 2)
                    divider
                    ease("Easy", .easy, index: 3)
                }
                .fixedSize(horizontal: false, vertical: true)
                .clipShape(stripShape)
                .background(stripShape.stroke(Color.secondary.opacity(0.35), lineWidth: 0.5))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        // Same inset from the bottom edge as from the sides, so the corners nest.
        .padding(.bottom, Self.edgeInset)
        .sensoryFeedback(.selection, trigger: session.side)
    }

    private static let edgeInset: CGFloat = 16

    /// Bottom corners follow the screen's corner curve; top corners stay tight.
    private var stripShape: AnyShape {
        if #available(iOS 26.0, *) {
            AnyShape(ConcentricRectangle(corners: .concentric(minimum: 16), isUniform: false))
        } else {
            AnyShape(UnevenRoundedRectangle(
                topLeadingRadius: 16, bottomLeadingRadius: 38,
                bottomTrailingRadius: 38, topTrailingRadius: 16, style: .continuous
            ))
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.25))
            .frame(width: 0.5)
            .padding(.vertical, 10)
    }

    private func ease(_ title: String, _ rating: Anki_Scheduler_CardAnswer.Rating, index: Int) -> some View {
        Button {
            session.answer(rating)
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(session.buttonLabels.indices.contains(index) ? session.buttonLabels[index] : " ")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(StripButtonStyle())
    }
}

/// Flat segment: no fill at rest, a light wash while pressed.
private struct StripButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.secondary.opacity(0.15) : .clear)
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
