//
//  NoteEditorModel.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation
import Observation

/// Adds a new note or edits an existing one, using Anki's note types and checks.
@Observable
@MainActor
final class NoteEditorModel {
    enum Mode: Equatable {
        case add
        case edit(noteID: Int64)
    }

    let mode: Mode
    private let store: AnkiStore
    private var backend: AnkiBackend { store.backend }

    private(set) var notetypes: [Anki_Notetypes_NotetypeNameId] = []
    private(set) var decks: [Anki_Decks_DeckNameId] = []
    private(set) var fieldNames: [String] = []
    /// What the user edits. Plain fields show as text; fields with formatting as raw HTML.
    var fields: [String] = []
    private(set) var richFields: Set<Int> = []
    var tags = ""
    var deckID: Int64 = 1
    private(set) var notetypeID: Int64 = 0
    private(set) var isCloze = false
    private(set) var warning: String?
    /// Bumped after each add, so the view can flash a confirmation.
    private(set) var addedCount = 0
    var errorMessage: String?

    private var note = Anki_Notes_Note()

    init(store: AnkiStore, mode: Mode) {
        self.store = store
        self.mode = mode
        load()
    }

    var isAdding: Bool { mode == .add }

    var canSave: Bool {
        fields.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: - Loading

    private func load() {
        do {
            notetypes = try backend.getNotetypeNames().entries
            var deckReq = Anki_Decks_GetDeckNamesRequest()
            deckReq.skipEmptyDefault = true
            decks = try backend.getDeckNames(deckReq).entries

            switch mode {
            case .add:
                // Same defaults as desktop: the current deck and the last-used note type.
                let defaults = try backend.defaultsForAdding(Anki_Notes_DefaultsForAddingRequest())
                deckID = defaults.deckID
                if !decks.contains(where: { $0.id == deckID }), let first = decks.first {
                    deckID = first.id
                }
                try startNewNote(notetypeID: defaults.notetypeID, carrying: [])
            case .edit(let noteID):
                var id = Anki_Notes_NoteId()
                id.nid = noteID
                note = try backend.getNote(id)
                try loadNotetype(note.notetypeID)
                tags = note.tags.joined(separator: " ")
                setFields(from: note.fields)
            }
        } catch {
            errorMessage = (error as? AnkiError)?.message ?? error.localizedDescription
        }
    }

    func selectNotetype(_ id: Int64) {
        guard id != notetypeID else { return }
        do {
            try startNewNote(notetypeID: id, carrying: fields)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startNewNote(notetypeID id: Int64, carrying old: [String]) throws {
        var ntid = Anki_Notetypes_NotetypeId()
        ntid.ntid = id
        note = try backend.newNote(ntid)
        try loadNotetype(id)
        setFields(from: note.fields)
        // Keep what was typed when switching type, field by field.
        for (i, text) in old.enumerated() where fields.indices.contains(i) {
            fields[i] = text
        }
        warning = nil
    }

    private func loadNotetype(_ id: Int64) throws {
        var ntid = Anki_Notetypes_NotetypeId()
        ntid.ntid = id
        let notetype = try backend.getNotetype(ntid)
        notetypeID = id
        fieldNames = notetype.fields.map(\.name)
        isCloze = notetype.config.kind == .cloze
    }

    private func setFields(from html: [String]) {
        richFields = Set(html.indices.filter { !Self.isPlain(html[$0]) })
        fields = html.enumerated().map { richFields.contains($0) ? $1 : Self.text(fromHTML: $1) }
    }

    // MARK: - Saving

    /// Returns true when the note was saved. Adding keeps the editor open for the next note.
    @discardableResult
    func save() -> Bool {
        var updated = note
        updated.fields = fields.enumerated().map { richFields.contains($0) ? $1 : Self.html(fromText: $1) }
        updated.tags = tags.split(whereSeparator: \.isWhitespace).map(String.init)
        do {
            switch try backend.noteFieldsCheck(updated).state {
            case .empty:
                errorMessage = "The first field can't be empty."
                return false
            case .missingCloze:
                errorMessage = "Add a cloze deletion, like {{c1::text}}."
                return false
            case .duplicate:
                warning = "Another note already has this first field."
            case .notetypeNotCloze:
                warning = "Cloze markers only hide text on a Cloze note type."
            case .fieldNotCloze:
                warning = "Cloze markers only work in the note type's cloze field."
            case .normal, .UNRECOGNIZED:
                warning = nil
            }

            switch mode {
            case .add:
                var req = Anki_Notes_AddNoteRequest()
                req.note = updated
                req.deckID = deckID
                _ = try backend.addNote(req)
                // Ready for the next one: same type, deck and tags.
                try startNewNote(notetypeID: notetypeID, carrying: [])
                addedCount += 1
            case .edit:
                var req = Anki_Notes_UpdateNotesRequest()
                req.notes = [updated]
                _ = try backend.updateNotes(req)
                note = updated
            }
            store.refreshDecks()
            return true
        } catch {
            errorMessage = (error as? AnkiError)?.message ?? error.localizedDescription
            return false
        }
    }

    /// The next cloze number across all fields: {{c1::…}} → 2.
    var nextClozeNumber: Int {
        let numbers = fields.flatMap { $0.matches(of: /\{\{c(\d+)::/).compactMap { Int($0.output.1) } }
        return (numbers.max() ?? 0) + 1
    }

    // MARK: - Plain text ⇄ HTML

    /// Fields with nothing but line breaks can be edited as plain text.
    static func isPlain(_ html: String) -> Bool {
        let stripped = html.replacing(/(?i)<br\s*\/?>|<\/?div>/, with: "")
        return stripped.firstMatch(of: /<[a-zA-Z\/!]/) == nil
    }

    static func text(fromHTML html: String) -> String {
        var text = html
            .replacing(/(?i)<br\s*\/?>/, with: "\n")
            .replacing(/(?i)<div>/, with: "\n")
            .replacing(/(?i)<\/div>/, with: "")
        if html.lowercased().hasPrefix("<div>"), text.hasPrefix("\n") { text.removeFirst() }
        return text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func html(fromText text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
}
