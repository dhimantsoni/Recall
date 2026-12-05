//
//  ReviewView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

struct ReviewView: View {
    private typealias Rating = Anki_Scheduler_CardAnswer.Rating

    @Environment(AnkiStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var session: ReviewSession
    @State private var drag: CGSize = .zero
    @State private var isFlyingOff = false
    /// Set while a swiped card leaves: the rating's color fills the screen.
    @State private var flood: Rating?
    /// True for the instant before the next card springs in.
    @State private var entering = false
    /// Y-axis turn while the card flips from question to answer.
    @State private var flipAngle: Double = 0
    @State private var isFlipping = false
    @State private var showingGoalBanner = false
    @State private var editingNote = false
    @State private var showingCardInfo = false
    @State private var confirmingDelete = false

    init(store: AnkiStore) {
        _session = State(initialValue: ReviewSession(store: store))
    }

    var body: some View {
        ZStack {
            wash.ignoresSafeArea()
            VStack(spacing: 0) {
                if session.isFinished {
                    CongratsView(info: session.congrats) { dismiss() }
                } else if let rendered = session.rendered {
                    card(rendered)
                    footer
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                }
            }
        }
        .navigationTitle(session.deckName)
        .navigationBarTitleDisplayMode(.inline)
        // No bar background: the rating wash should reach the top edge, and a card
        // swiped up shouldn't disappear behind a dark band.
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) { countsView }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Replay Audio", systemImage: "speaker.wave.2") { session.replayAudio() }
                    .disabled(session.rendered == nil)
                Button("Undo", systemImage: "arrow.uturn.backward") { session.undo() }
                    .disabled(!session.canUndo)
                cardMenu
            }
        }
        .sheet(isPresented: $editingNote) {
            if let noteID = session.currentNoteID {
                NoteEditorView(store: store, mode: .edit(noteID: noteID)) { session.reloadCurrent() }
            }
        }
        .sheet(isPresented: $showingCardInfo) {
            if let cardID = session.currentCardID {
                CardInfoView(store: store, cardID: cardID)
            }
        }
        .confirmationDialog("Delete this note?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Note", role: .destructive) { session.deleteCurrentNote() }
        } message: {
            Text("Every card made from this note is deleted. Undo brings it back.")
        }
        .overlay(alignment: .top) { goalBanner }
        .sensoryFeedback(.success, trigger: showingGoalBanner) { _, new in new }
        .onChange(of: store.habits.goalJustReached) { _, reached in
            guard reached else { return }
            store.habits.goalJustReached = false
            withAnimation(.spring(duration: 0.5, bounce: 0.35)) { showingGoalBanner = true }
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                withAnimation(.easeOut(duration: 0.3)) { showingGoalBanner = false }
            }
        }
        .onAppear { session.start() }
        .onDisappear {
            session.stop()
            store.refreshDecks()
        }
        .sensoryFeedback(.selection, trigger: session.side)
        .sensoryFeedback(.impact(weight: .medium), trigger: flood) { _, new in new != nil }
        .alert("Error", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(session.errorMessage ?? "")
        }
    }

    // MARK: - Ratings

    private struct RatingStyle {
        let word: String
        let color: Color
        let index: Int
    }

    private func style(_ rating: Rating) -> RatingStyle {
        switch rating {
        case .again: RatingStyle(word: "Again", color: .red, index: 0)
        case .hard: RatingStyle(word: "Hard", color: .orange, index: 1)
        case .easy: RatingStyle(word: "Easy", color: .blue, index: 3)
        default: RatingStyle(word: "Good", color: .green, index: 2)
        }
    }

    private func interval(_ index: Int) -> String {
        session.buttonLabels.indices.contains(index) ? session.buttonLabels[index] : ""
    }

    // MARK: - Swipe geometry

    private static let swipeThreshold: CGFloat = 90

    /// The rating the drag is heading toward, before it's committed.
    private func direction(for d: CGSize) -> Rating? {
        guard max(abs(d.width), abs(d.height)) > 8 else { return nil }
        if abs(d.width) >= abs(d.height) {
            return d.width > 0 ? .good : .again
        }
        return d.height < 0 ? .easy : .hard
    }

    /// 0 at rest, 1 at the commit threshold.
    private func progress(for d: CGSize) -> CGFloat {
        min(max(abs(d.width), abs(d.height)) / Self.swipeThreshold, 1)
    }

    /// The rating a release here would commit.
    private func swipeRating(for d: CGSize) -> Rating? {
        progress(for: d) >= 1 ? direction(for: d) : nil
    }

    // MARK: - Full-screen wash

    private var wash: some View {
        let rating = flood ?? direction(for: drag)
        let p: CGFloat = flood != nil ? 1 : progress(for: drag)
        return ZStack {
            Color(.systemBackground)
            if let rating {
                style(rating).color.opacity(flood != nil ? 0.45 : 0.3 * p)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Card

    private func card(_ rendered: ReviewSession.Rendered) -> some View {
        let heading = direction(for: drag)
        return CardWebView(
            html: session.side == .question ? rendered.questionHTML : rendered.answerHTML,
            css: rendered.css,
            cardOrdinal: rendered.cardOrdinal,
            mediaFolder: store.paths.mediaFolder,
            onPlay: { index, questionSide in session.play(tagIndex: index, onQuestion: questionSide) },
            onTap: flip,
            // Also on the question side, so a sideways swipe flips the card instead of
            // falling through to iOS's swipe-back and leaving the review.
            swipeEnabled: !isFlyingOff && !isFlipping,
            onDrag: { if session.side == .answer { drag = $0 } },
            onDragEnded: { translation, velocity in
                if session.side == .question {
                    if max(abs(translation.width), abs(translation.height)) > 30 { flip() }
                } else {
                    endDrag(translation, velocity)
                }
            },
            onTyped: { session.typedAnswer = $0 },
            onSubmit: flip
        )
        .background(Color(.systemBackground))
        .noTopEdgeEffect()
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(heading.map { style($0).color } ?? Color.secondary.opacity(0.3),
                        lineWidth: heading == nil ? 0.5 : 1 + 2 * progress(for: drag))
        )
        .overlay { if let heading { stamp(heading) } }
        .overlay(alignment: .topTrailing) {
            if let color = CardFlag.color(session.currentFlag) {
                Image(systemName: "flag.fill")
                    .font(.footnote)
                    .foregroundStyle(color)
                    .padding(14)
                    .accessibilityLabel("Flagged")
            }
        }
        .rotation3DEffect(.degrees(flipAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .scaleEffect(entering ? 0.92 : 1)
        .opacity(entering ? 0 : 1)
        .offset(drag)
        .rotationEffect(.degrees(Double(drag.width / 25)), anchor: .bottom)
        .sensoryFeedback(.impact(weight: .light), trigger: swipeRating(for: drag)) { _, new in new != nil }
        .accessibilityAction(named: "Again") { rateWithoutSwipe(.again) }
        .accessibilityAction(named: "Hard") { rateWithoutSwipe(.hard) }
        .accessibilityAction(named: "Good") { rateWithoutSwipe(.good) }
        .accessibilityAction(named: "Easy") { rateWithoutSwipe(.easy) }
    }

    /// Big rating word + next interval, stamped on the card as it's dragged.
    private func stamp(_ rating: Rating) -> some View {
        let s = style(rating)
        let p = progress(for: drag)
        return VStack(spacing: 2) {
            Text(s.word)
                .font(.system(size: 40, weight: .heavy, design: .rounded))
            Text(interval(s.index))
                .font(.title3.weight(.semibold).monospacedDigit())
        }
        .foregroundStyle(s.color)
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(s.color, lineWidth: 3))
        .rotationEffect(.degrees(-8))
        .scaleEffect(0.8 + 0.2 * p)
        .opacity(Double(p))
        .allowsHitTesting(false)
    }

    /// Turns the card over: the question side rotates away edge-on, the answer
    /// is swapped in while it's invisible, and the card turns back to face you.
    private func flip() {
        guard session.side == .question, !isFlipping else { return }
        isFlipping = true
        withAnimation(.easeIn(duration: 0.16)) { flipAngle = 90 } completion: {
            session.showAnswer()
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { flipAngle = -90 }
            withAnimation(.spring(duration: 0.32, bounce: 0.2)) { flipAngle = 0 } completion: {
                isFlipping = false
            }
        }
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
        commit(rating, flyTo: off)
    }

    private func rateWithoutSwipe(_ rating: Rating) {
        guard session.side == .answer, !isFlyingOff else { return }
        commit(rating, flyTo: .zero)
    }

    /// Card leaves, the screen floods with the rating's color, then the next card springs in.
    private func commit(_ rating: Rating, flyTo off: CGSize) {
        isFlyingOff = true
        withAnimation(.easeIn(duration: 0.2)) {
            drag = off
            flood = rating
        } completion: {
            session.answer(rating)
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                drag = .zero
                entering = true
            }
            withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
                entering = false
                flood = nil
            } completion: {
                isFlyingOff = false
            }
        }
    }

    // MARK: - Card actions

    private var cardMenu: some View {
        Menu {
            Button("Edit Note", systemImage: "pencil") { editingNote = true }
            CardFlag.Menu(current: session.currentFlag) { session.setFlag($0) }
            Button("Card Info", systemImage: "info.circle") { showingCardInfo = true }
            Divider()
            Button("Bury Card", systemImage: "eye.slash") { session.buryCurrent() }
            Button("Suspend Card", systemImage: "pause.circle") { session.suspendCurrent() }
            Button("Delete Note", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .disabled(session.current == nil)
    }

    // MARK: - Daily goal

    @ViewBuilder
    private var goalBanner: some View {
        if showingGoalBanner {
            Label {
                Text("Daily goal reached · \(store.habits.today) cards")
            } icon: {
                Image(systemName: "flame.fill").foregroundStyle(.orange)
            }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.green.opacity(0.6), lineWidth: 1))
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
        }
    }

    // MARK: - Footer hint

    private var footer: some View {
        Group {
            if session.side == .question {
                Text("Tap or swipe the card to see the answer")
            } else {
                Text("\(Image(systemName: "arrow.left")) Again   \(Image(systemName: "arrow.down")) Hard   \(Image(systemName: "arrow.up")) Easy   Good \(Image(systemName: "arrow.right"))")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 44)
        .opacity(drag == .zero && !isFlyingOff ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: drag == .zero)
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
