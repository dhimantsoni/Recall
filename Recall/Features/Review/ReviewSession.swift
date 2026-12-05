//
//  ReviewSession.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation
import Observation

/// Drives one study session using Anki's v3 scheduler queue.
@Observable
@MainActor
final class ReviewSession {
    enum Side { case question, answer }

    struct Rendered {
        var questionHTML: String
        var answerHTML: String
        var css: String
        var cardOrdinal: UInt32
        var questionAV: [Anki_CardRendering_AVTag]
        var answerAV: [Anki_CardRendering_AVTag]
    }

    private let store: AnkiStore
    private var backend: AnkiBackend { store.backend }

    private(set) var current: Anki_Scheduler_QueuedCards.QueuedCard?
    private(set) var rendered: Rendered?
    private(set) var side: Side = .question
    private(set) var buttonLabels: [String] = []
    private(set) var counts: (new: UInt32, learn: UInt32, review: UInt32) = (0, 0, 0)
    private(set) var isFinished = false
    private(set) var canUndo = false
    private(set) var congrats: Anki_Scheduler_CongratsInfoResponse?
    var errorMessage: String?

    let audio = AudioPlayer()
    private var shownAt = Date()

    init(store: AnkiStore) {
        self.store = store
        audio.mediaFolder = store.paths.mediaFolder
    }

    var deckName: String { current?.context.deckName ?? "" }

    func start() {
        loadNext()
    }

    func showAnswer() {
        guard rendered != nil, side == .question else { return }
        side = .answer
        playAudio(for: .answer)
    }

    func answer(_ rating: Anki_Scheduler_CardAnswer.Rating) {
        guard let card = current, side == .answer else { return }
        let states = card.states

        var answer = Anki_Scheduler_CardAnswer()
        answer.cardID = card.card.id
        answer.currentState = states.current
        answer.newState = switch rating {
        case .again: states.again
        case .hard: states.hard
        case .good: states.good
        case .easy: states.easy
        case .UNRECOGNIZED: states.good
        }
        answer.rating = rating
        answer.answeredAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
        // Anki caps answer time at 60s by default (deck option "Maximum answer seconds").
        answer.millisecondsTaken = UInt32(min(Date().timeIntervalSince(shownAt), 60) * 1000)

        do {
            _ = try backend.answerCard(answer)
            canUndo = true
            loadNext()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func undo() {
        do {
            _ = try backend.undo()
            loadNext()
            canUndo = (try? backend.getUndoStatus().undo.isEmpty == false) ?? false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func replayAudio() {
        playAudio(for: side)
    }

    func play(tagIndex: Int, onQuestion: Bool) {
        guard let rendered else { return }
        let tags = onQuestion ? rendered.questionAV : rendered.answerAV
        guard tags.indices.contains(tagIndex) else { return }
        audio.play([tags[tagIndex]])
    }

    func stop() {
        audio.stop()
    }

    // MARK: - Private

    private func loadNext() {
        audio.stop()
        do {
            var req = Anki_Scheduler_GetQueuedCardsRequest()
            req.fetchLimit = 1
            let queue = try backend.getQueuedCards(req)
            counts = (queue.newCount, queue.learningCount, queue.reviewCount)

            guard let next = queue.cards.first else {
                current = nil
                rendered = nil
                isFinished = true
                congrats = try? backend.congratsInfo()
                return
            }
            isFinished = false
            current = next
            rendered = try render(next.card)
            buttonLabels = (try? backend.describeNextStates(next.states).vals) ?? []
            side = .question
            shownAt = Date()
            playAudio(for: .question)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func render(_ card: Anki_Cards_Card) throws -> Rendered {
        var req = Anki_CardRendering_RenderExistingCardRequest()
        req.cardID = card.id
        let output = try backend.renderExistingCard(req)

        let question = output.questionNodes.map(\.text).joined()
        let answer = output.answerNodes.map(\.text).joined()

        let q = try extractAV(question, questionSide: true)
        let a = try extractAV(answer, questionSide: false)

        return Rendered(
            questionHTML: q.text,
            answerHTML: a.text,
            css: output.css,
            cardOrdinal: card.templateIdx,
            questionAV: q.avTags,
            answerAV: a.avTags
        )
    }

    /// Replaces [sound:…] and TTS tags with `[anki:play:q:N]` markers.
    private func extractAV(_ text: String, questionSide: Bool) throws -> Anki_CardRendering_ExtractAvTagsResponse {
        var req = Anki_CardRendering_ExtractAvTagsRequest()
        req.text = text
        req.questionSide = questionSide
        return try backend.extractAvTags(req)
    }

    private func playAudio(for side: Side) {
        guard let rendered else { return }
        audio.play(side == .question ? rendered.questionAV : rendered.answerAV)
    }
}
