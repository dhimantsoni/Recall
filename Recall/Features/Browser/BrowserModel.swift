//
//  BrowserModel.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation
import Observation

/// Card search and per-card actions for the browser, on Anki's own search engine,
/// so the query syntax matches desktop (`deck:French is:due tag:verb "front:*cat*"`).
@Observable
@MainActor
final class BrowserModel {
    struct Row: Equatable {
        var question: String
        var answer: String
        var deckName: String
        var status: String
        var isSuspended: Bool
        var flag: UInt32
        var noteID: Int64
        var deckID: Int64
    }

    private let store: AnkiStore
    private var backend: AnkiBackend { store.backend }

    var query = ""
    private(set) var ids: [Int64] = []
    private(set) var rows: [Int64: Row] = [:]
    private(set) var decks: [Anki_Decks_DeckNameId] = []
    private(set) var searchError: String?
    /// Anki's day boundaries, for turning "due on day N" into a date.
    private var timing: Anki_Scheduler_SchedTimingTodayResponse?
    var errorMessage: String?

    init(store: AnkiStore) {
        self.store = store
    }

    func search() {
        do {
            var req = Anki_Search_SearchRequest()
            req.search = query.trimmingCharacters(in: .whitespaces).isEmpty ? "deck:*" : query
            var order = Anki_Search_SortOrder.Builtin()
            order.column = "noteCrt"
            order.reverse = true
            req.order.builtin = order
            ids = try backend.searchCards(req).ids
            rows = [:]
            searchError = nil
            timing = try? backend.schedTimingToday()
            loadDecks()
        } catch {
            ids = []
            searchError = (error as? AnkiError)?.message ?? error.localizedDescription
        }
    }

    /// Rows render lazily as they scroll into view.
    func loadRow(_ id: Int64) {
        guard rows[id] == nil else { return }
        rows[id] = try? makeRow(id)
    }

    // MARK: - Actions

    func toggleSuspend(_ id: Int64) {
        guard let row = rows[id] else { return }
        run {
            if row.isSuspended {
                var ids = Anki_Cards_CardIds()
                ids.cids = [id]
                _ = try backend.restoreBuriedAndSuspendedCards(ids)
            } else {
                var req = Anki_Scheduler_BuryOrSuspendCardsRequest()
                req.cardIds = [id]
                req.mode = .suspend
                _ = try backend.buryOrSuspendCards(req)
            }
        }
        reload(id)
    }

    func setFlag(_ id: Int64, _ flag: UInt32) {
        run {
            var req = Anki_Cards_SetFlagRequest()
            req.cardIds = [id]
            req.flag = flag
            _ = try backend.setFlag(req)
        }
        reload(id)
    }

    /// After the note was edited elsewhere.
    func reloadRow(_ id: Int64) {
        reload(id)
    }

    func move(_ id: Int64, toDeck deckID: Int64) {
        run {
            var req = Anki_Cards_SetDeckRequest()
            req.cardIds = [id]
            req.deckID = deckID
            _ = try backend.setDeck(req)
        }
        reload(id)
    }

    /// Deletes the whole note (all its cards), like desktop's Delete.
    func deleteNote(of id: Int64) {
        guard let noteID = rows[id]?.noteID ?? (try? backend.getCard(cardID(id)).noteID) else { return }
        run {
            var req = Anki_Notes_RemoveNotesRequest()
            req.noteIds = [noteID]
            _ = try backend.removeNotes(req)
        }
        // Re-run the search: sibling cards of the note are gone too.
        search()
    }

    /// Question and answer HTML for the preview, with audio markers.
    func preview(_ id: Int64) throws -> (question: Anki_CardRendering_ExtractAvTagsResponse,
                                         answer: Anki_CardRendering_ExtractAvTagsResponse,
                                         css: String, ordinal: UInt32) {
        let card = try backend.getCard(cardID(id))
        var req = Anki_CardRendering_RenderExistingCardRequest()
        req.cardID = id
        let out = try backend.renderExistingCard(req)
        func av(_ html: String, _ q: Bool) throws -> Anki_CardRendering_ExtractAvTagsResponse {
            var r = Anki_CardRendering_ExtractAvTagsRequest()
            r.text = html.replacing(/\[\[type:.+?\]\]/, with: "")
            r.questionSide = q
            return try backend.extractAvTags(r)
        }
        return (try av(out.questionNodes.map(\.text).joined(), true),
                try av(out.answerNodes.map(\.text).joined(), false),
                out.css, card.templateIdx)
    }

    // MARK: - Private

    private func run(_ body: () throws -> Void) {
        do {
            try body()
        } catch {
            errorMessage = (error as? AnkiError)?.message ?? error.localizedDescription
        }
    }

    private func reload(_ id: Int64) {
        rows[id] = nil
        loadRow(id)
    }

    private func loadDecks() {
        var req = Anki_Decks_GetDeckNamesRequest()
        req.skipEmptyDefault = true
        decks = (try? backend.getDeckNames(req).entries) ?? []
    }

    private func cardID(_ id: Int64) -> Anki_Cards_CardId {
        var cid = Anki_Cards_CardId()
        cid.cid = id
        return cid
    }

    private func makeRow(_ id: Int64) throws -> Row {
        let card = try backend.getCard(cardID(id))
        var req = Anki_CardRendering_RenderExistingCardRequest()
        req.cardID = id
        req.browser = true
        let out = try backend.renderExistingCard(req)
        var answer = out.answerNodes.map(\.text).joined()
        // Like desktop's browser: show only what comes after the question.
        if let range = answer.range(of: "<hr id=answer>", options: .caseInsensitive) {
            answer = String(answer[range.upperBound...])
        }
        return Row(
            question: textLine(out.questionNodes.map(\.text).joined()),
            answer: textLine(answer),
            deckName: decks.first { $0.id == card.deckID }?.name ?? "",
            status: status(of: card),
            isSuspended: card.queue == -1,
            flag: card.flags & 0b111,
            noteID: card.noteID,
            deckID: card.deckID
        )
    }

    private func textLine(_ html: String) -> String {
        var req = Anki_CardRendering_HtmlToTextLineRequest()
        req.text = html.replacing(/\[\[type:.+?\]\]/, with: "")
        // Cards that are only a picture or a sound still show something.
        req.preserveMediaFilenames = true
        return (try? backend.htmlToTextLine(req).val) ?? ""
    }

    private func status(of card: Anki_Cards_Card) -> String {
        // Cards in a filtered deck keep their real due date in originalDue.
        let due = card.originalDeckID != 0 && card.originalDue != 0 ? card.originalDue : card.due
        switch card.queue {
        case -1: return "Suspended"
        case -2, -3: return "Buried"
        case 0: return "New #\(due)"
        case 1: // intraday learning: due is a Unix timestamp
            let date = Date(timeIntervalSince1970: TimeInterval(due))
            return "Learning · due " + date.formatted(date: .omitted, time: .shortened)
        case 2, 3: // review / interday learning: due is a day number
            let when = dueDescription(day: Int64(due))
            return card.queue == 3 ? "Learning · \(when)" : "\(when) · every \(Self.interval(card.interval))"
        default:
            return "Every \(Self.interval(card.interval))"
        }
    }

    /// "Due today", "Due tomorrow", "Due Dec 12", "Overdue 3d".
    private func dueDescription(day: Int64) -> String {
        guard let timing else { return "Due day \(day)" }
        let offset = day - Int64(timing.daysElapsed)
        if offset < 0 { return "Overdue \(-offset)d" }
        if offset == 0 { return "Due today" }
        if offset == 1 { return "Due tomorrow" }
        // nextDayAt is when "tomorrow" starts; day N starts (offset - 1) days after it.
        let start = Date(timeIntervalSince1970: TimeInterval(timing.nextDayAt + (offset - 1) * 86_400))
        let sameYear = Calendar.current.isDate(start, equalTo: .now, toGranularity: .year)
        return "Due " + start.formatted(sameYear ? .dateTime.month(.abbreviated).day()
                                                 : .dateTime.month(.abbreviated).day().year())
    }

    private static func interval(_ days: UInt32) -> String {
        let d = Double(days)
        if d < 30 { return "\(days)d" }
        if d < 365 { return String(format: "%.1fmo", d / 30) }
        return String(format: "%.1fy", d / 365)
    }
}
