//
//  RecallIntents.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import AppIntents
import Foundation

// MARK: - Deck entity

struct DeckEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Deck"
    static let defaultQuery = DeckQuery()

    let id: Int
    /// Full name, with "::" between parent and child decks.
    let name: String

    var shortName: String { name.components(separatedBy: "::").last ?? name }

    var displayRepresentation: DisplayRepresentation {
        let parent = name.components(separatedBy: "::").dropLast().joined(separator: " › ")
        return parent.isEmpty
            ? DisplayRepresentation(title: "\(shortName)")
            : DisplayRepresentation(title: "\(shortName)", subtitle: "\(parent)")
    }
}

struct DeckQuery: EntityStringQuery {
    func entities(for identifiers: [Int]) async throws -> [DeckEntity] {
        try await MainActor.run { try IntentSupport.decks().filter { identifiers.contains($0.id) } }
    }

    func entities(matching string: String) async throws -> [DeckEntity] {
        try await MainActor.run {
            try IntentSupport.decks().filter {
                $0.name.localizedCaseInsensitiveContains(string)
                    || $0.shortName.localizedCaseInsensitiveCompare(string) == .orderedSame
            }
        }
    }

    func suggestedEntities() async throws -> [DeckEntity] {
        try await MainActor.run { try IntentSupport.decks() }
    }
}

// MARK: - Shared helpers

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case collectionUnavailable
    case noNoteType

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .collectionUnavailable: "Recall couldn't open your collection."
        case .noNoteType: "Recall couldn't find a note type to add the card with."
        }
    }
}

@MainActor
enum IntentSupport {
    static func store() throws -> AnkiStore {
        guard let store = AppModel.store else { throw IntentError.collectionUnavailable }
        return store
    }

    static func decks() throws -> [DeckEntity] {
        var req = Anki_Decks_GetDeckNamesRequest()
        req.skipEmptyDefault = true
        return try store().backend.getDeckNames(req).entries.map { DeckEntity(id: Int($0.id), name: $0.name) }
    }

    /// Cards due today (new + learning + review), with each deck's daily limits applied.
    static func dueCount(_ store: AnkiStore, deckID: Int64?) -> Int {
        store.refreshDecks()
        guard let tree = store.deckTree else { return 0 }
        func total(_ node: Anki_Decks_DeckTreeNode) -> Int {
            Int(node.newCount + node.learnCount + node.reviewCount)
        }
        guard let deckID else { return tree.children.map(total).reduce(0, +) }
        func find(_ node: Anki_Decks_DeckTreeNode) -> Anki_Decks_DeckTreeNode? {
            if node.deckID == deckID { return node }
            for child in node.children {
                if let hit = find(child) { return hit }
            }
            return nil
        }
        return find(tree).map(total) ?? 0
    }

    static func dialog(_ text: String) -> IntentDialog {
        IntentDialog(LocalizedStringResource(stringLiteral: text))
    }
}

// MARK: - Cards due

struct CardsDueIntent: AppIntent {
    static let title: LocalizedStringResource = "Cards Due"
    static let description = IntentDescription("How many cards are due today, in all decks or in one deck.")

    @Parameter(title: "Deck", description: "Leave empty for all decks.")
    var deck: DeckEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Cards due in \(\.$deck)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let store = try IntentSupport.store()
        let count = IntentSupport.dueCount(store, deckID: deck.map { Int64($0.id) })
        let place = deck.map { " in \($0.shortName)" } ?? ""
        let text = count == 0
            ? "Nothing due\(place). You're all caught up."
            : "\(count) \(count == 1 ? "card is" : "cards are") due\(place)."
        return .result(value: count, dialog: IntentSupport.dialog(text))
    }
}

// MARK: - Start studying

struct StudyIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Studying"
    static let description = IntentDescription("Opens Recall and starts reviewing a deck.")
    static let openAppWhenRun = true

    @Parameter(title: "Deck", description: "Leave empty for the deck you studied last.")
    var deck: DeckEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Study \(\.$deck)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = try IntentSupport.store()
        let deckID = try deck.map { Int64($0.id) } ?? store.backend.getCurrentDeck().id
        store.pendingStudyDeck = deckID
        return .result()
    }
}

// MARK: - Add a note

struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Note"
    static let description = IntentDescription("Adds a Basic card with a front and a back, without opening Recall.")

    @Parameter(title: "Front", requestValueDialog: "What goes on the front?")
    var front: String

    @Parameter(title: "Back", requestValueDialog: "And on the back?")
    var back: String

    @Parameter(title: "Deck", description: "Leave empty to use the current deck.")
    var deck: DeckEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$front) / \(\.$back) to \(\.$deck)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try IntentSupport.store()
        let backend = store.backend
        let defaults = try backend.defaultsForAdding(Anki_Notes_DefaultsForAddingRequest())

        var basicName = Anki_Generic_String()
        basicName.val = "Basic"
        let notetypeID = (try? backend.getNotetypeIdByName(basicName)) ?? {
            var id = Anki_Notetypes_NotetypeId()
            id.ntid = defaults.notetypeID
            return id
        }()
        guard notetypeID.ntid != 0 else { throw IntentError.noNoteType }

        var note = try backend.newNote(notetypeID)
        if note.fields.indices.contains(0) { note.fields[0] = NoteEditorModel.html(fromText: front) }
        if note.fields.indices.contains(1) { note.fields[1] = NoteEditorModel.html(fromText: back) }

        var req = Anki_Notes_AddNoteRequest()
        req.note = note
        req.deckID = deck.map { Int64($0.id) } ?? defaults.deckID
        _ = try backend.addNote(req)
        store.refreshDecks()

        let deckName = try deck?.shortName ?? {
            var id = Anki_Decks_DeckId()
            id.did = req.deckID
            return try backend.getDeck(id).name.components(separatedBy: "::").last ?? "your deck"
        }()
        return .result(dialog: IntentSupport.dialog("Added to \(deckName)."))
    }
}

// MARK: - Streak

struct StreakIntent: AppIntent {
    static let title: LocalizedStringResource = "Study Streak"
    static let description = IntentDescription("Your current streak and today's progress toward your daily goal.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let store = try IntentSupport.store()
        let habits = store.habits
        await habits.refresh(from: store.backend, dueToday: IntentSupport.dueCount(store, deckID: nil))
        let streak = habits.streak
        var text = streak > 0
            ? "You're on a \(streak)-day streak."
            : "No streak yet. Study today to start one."
        if habits.today >= habits.goal {
            text += " Daily goal done: \(habits.today) cards today."
        } else {
            text += " \(habits.today) of \(habits.goal) cards today."
        }
        return .result(value: streak, dialog: IntentSupport.dialog(text))
    }
}

// MARK: - Sync

struct SyncIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync with AnkiWeb"
    static let description = IntentDescription("Syncs your Recall collection with AnkiWeb.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try IntentSupport.store()
        let text = switch await store.sync(trigger: .shortcut) {
        case .synced: "Synced with AnkiWeb."
        case .notLoggedIn: "Log in to AnkiWeb in Recall first."
        case .skipped: "Recall is already syncing."
        case .needsFullSync: "AnkiWeb and this iPhone have diverged. Open Recall to choose which copy to keep."
        case .failed: store.lastSyncMessage ?? "Couldn't sync. Check your connection and try again."
        }
        return .result(dialog: IntentSupport.dialog(text))
    }
}

// MARK: - Siri phrases

struct RecallShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CardsDueIntent(),
            phrases: [
                "How many cards are due in \(.applicationName)",
                "Cards due in \(.applicationName)",
                "How many \(\.$deck) cards are due in \(.applicationName)",
            ],
            shortTitle: "Cards Due",
            systemImageName: "rectangle.stack"
        )
        AppShortcut(
            intent: StudyIntent(),
            phrases: [
                "Study in \(.applicationName)",
                "Start studying in \(.applicationName)",
                "Study \(\.$deck) in \(.applicationName)",
            ],
            shortTitle: "Study",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: AddNoteIntent(),
            phrases: [
                "Add a card to \(.applicationName)",
                "Add a note to \(.applicationName)",
                "Add a card to \(\.$deck) in \(.applicationName)",
            ],
            shortTitle: "Add Note",
            systemImageName: "plus.rectangle.on.rectangle"
        )
        AppShortcut(
            intent: StreakIntent(),
            phrases: [
                "What's my \(.applicationName) streak",
                "\(.applicationName) streak",
            ],
            shortTitle: "Streak",
            systemImageName: "flame"
        )
        AppShortcut(
            intent: SyncIntent(),
            phrases: [
                "Sync \(.applicationName)",
                "Sync \(.applicationName) with AnkiWeb",
            ],
            shortTitle: "Sync",
            systemImageName: "arrow.triangle.2.circlepath"
        )
    }
}
