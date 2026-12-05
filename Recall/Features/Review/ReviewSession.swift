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
    /// What's in the type-in-the-answer box, if the card has one.
    var typedAnswer = ""
    /// Expected text for `{{type:…}}` cards; nil when the card has no answer box.
    private(set) var typeAnswer: TypeAnswer?

    struct TypeAnswer {
        var expected: String
        var combining: Bool
    }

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
        if let typeAnswer, var updated = rendered {
            // Build the new value first: reading `rendered` inside an optional-chained
            // write to it is an exclusivity violation (crashes at runtime).
            updated.answerHTML = Self.replaceTypeMarker(in: updated.answerHTML, with: compare(typeAnswer))
            rendered = updated
        }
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
            store.habits.recordReview()
            canUndo = true
            loadNext()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func undo() {
        do {
            _ = try backend.undo()
            store.habits.undoReview()
            loadNext()
            canUndo = (try? backend.getUndoStatus().undo.isEmpty == false) ?? false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Card actions

    var currentCardID: Int64? { current?.card.id }
    var currentNoteID: Int64? { current?.card.noteID }
    /// 0 = no flag, 1–7 = red, orange, green, blue, pink, turquoise, purple.
    var currentFlag: UInt32 { (current?.card.flags ?? 0) & 0b111 }

    func setFlag(_ flag: UInt32) {
        guard var queued = current else { return }
        var req = Anki_Cards_SetFlagRequest()
        req.cardIds = [queued.card.id]
        req.flag = flag
        do {
            _ = try backend.setFlag(req)
            queued.card.flags = (queued.card.flags & ~0b111) | flag
            current = queued
            canUndo = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func buryCurrent() { hideCurrent(mode: .buryUser) }
    func suspendCurrent() { hideCurrent(mode: .suspend) }

    private func hideCurrent(mode: Anki_Scheduler_BuryOrSuspendCardsRequest.Mode) {
        guard let card = current?.card else { return }
        var req = Anki_Scheduler_BuryOrSuspendCardsRequest()
        req.cardIds = [card.id]
        req.mode = mode
        do {
            _ = try backend.buryOrSuspendCards(req)
            canUndo = true
            loadNext()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteCurrentNote() {
        guard let noteID = currentNoteID else { return }
        var req = Anki_Notes_RemoveNotesRequest()
        req.noteIds = [noteID]
        do {
            _ = try backend.removeNotes(req)
            canUndo = true
            loadNext()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-renders the card on screen after its note was edited, keeping the side shown.
    func reloadCurrent() {
        guard let queued = current else { return }
        let wasAnswer = side == .answer
        do {
            var id = Anki_Cards_CardId()
            id.cid = queued.card.id
            let fresh = try backend.getCard(id)
            var updated = try render(fresh)
            if wasAnswer, let typeAnswer {
                updated.answerHTML = Self.replaceTypeMarker(in: updated.answerHTML, with: compare(typeAnswer))
            }
            rendered = updated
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
            typedAnswer = ""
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

        typeAnswer = typeAnswerInfo(in: q.text, card: card)
        let questionHTML = Self.replaceTypeMarker(in: q.text, with: typeAnswer == nil ? "" : Self.typeAnswerInput)
        // The answer side's marker becomes the comparison once the answer is shown.
        let answerHTML = typeAnswer == nil ? Self.replaceTypeMarker(in: a.text, with: "") : a.text

        return Rendered(
            questionHTML: questionHTML,
            answerHTML: answerHTML,
            css: output.css,
            cardOrdinal: card.templateIdx,
            questionAV: q.avTags,
            answerAV: a.avTags
        )
    }

    // MARK: Type in the answer

    /// `[[type:Field]]`, `[[type:cloze:Text]]`, `[[type:nc:Field]]` (ignore accents).
    private static let typeMarker = /\[\[type:(.+?)\]\]/

    private static func replaceTypeMarker(in html: String, with replacement: String) -> String {
        html.replacing(typeMarker, maxReplacements: 1) { _ in replacement }
            .replacing(typeMarker, with: "")
    }

    private static let typeAnswerInput = """
    <center><input type="text" id="typeans" placeholder="Type the answer" autocapitalize="off" \
    autocorrect="off" autocomplete="off" spellcheck="false" enterkeyhint="done" \
    oninput="window.webkit.messageHandlers.recall.postMessage({type:'typed',text:this.value})" \
    onkeydown="if(event.key==='Enter'){event.preventDefault();window.webkit.messageHandlers.recall.postMessage({type:'submit'})}"></center>
    """

    /// Mirrors desktop Anki's reviewer: find the field the marker names and what the
    /// user is expected to type (for cloze, the text of this card's deletion).
    private func typeAnswerInfo(in question: String, card: Anki_Cards_Card) -> TypeAnswer? {
        guard let match = question.firstMatch(of: Self.typeMarker) else { return nil }
        var name = String(match.output.1)
        var cloze = false
        var combining = true
        if name.hasPrefix("cloze:") {
            cloze = true
            name.removeFirst("cloze:".count)
        }
        if name.hasPrefix("nc:") {
            combining = false
            name.removeFirst("nc:".count)
        }
        do {
            var noteID = Anki_Notes_NoteId()
            noteID.nid = card.noteID
            let note = try backend.getNote(noteID)
            var ntid = Anki_Notetypes_NotetypeId()
            ntid.ntid = note.notetypeID
            let names = try backend.getFieldNames(ntid).vals
            guard let index = names.firstIndex(of: name), note.fields.indices.contains(index) else { return nil }
            var expected = note.fields[index]
            if cloze {
                var req = Anki_CardRendering_ExtractClozeForTypingRequest()
                req.text = expected
                req.ordinal = card.templateIdx + 1
                expected = try backend.extractClozeForTyping(req).val
            }
            return TypeAnswer(expected: expected, combining: combining)
        } catch {
            return nil
        }
    }

    /// Anki's own diff: green where right, red where wrong, grey for what's missing.
    private func compare(_ info: TypeAnswer) -> String {
        var req = Anki_CardRendering_CompareAnswerRequest()
        req.expected = info.expected
        req.provided = typedAnswer
        req.combining = info.combining
        return (try? backend.compareAnswer(req).val) ?? ""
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
