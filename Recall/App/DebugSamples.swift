//
//  DebugSamples.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

#if DEBUG
import Foundation

/// Sample notes for exercising MathJax and type-in-the-answer in the simulator.
/// Uses the stock note types every Anki collection starts with.
enum DebugSamples {
    @MainActor
    static func add(to store: AnkiStore) {
        let samples: [(notetype: String, fields: [String])] = [
            ("Basic", [#"Quadratic formula for \(ax^2+bx+c=0\)"#,
                       #"\[x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}\]"#]),
            ("Basic (type in the answer)", ["Capital of France", "Paris"]),
            ("Cloze", [#"The {{c1::mitochondria}} is the powerhouse of the cell."#, ""]),
        ]
        for sample in samples {
            do {
                var name = Anki_Generic_String()
                name.val = sample.notetype
                let ntid = try store.backend.getNotetypeIdByName(name)
                var note = try store.backend.newNote(ntid)
                for (i, value) in sample.fields.enumerated() where note.fields.indices.contains(i) {
                    note.fields[i] = value
                }
                var req = Anki_Notes_AddNoteRequest()
                req.note = note
                req.deckID = 1
                _ = try store.backend.addNote(req)
            } catch {
                print("seedSamples: \(sample.notetype): \(error)")
            }
        }
        store.refreshDecks()
    }

    /// -seedDemo YES: a few believable decks for App Store / AltStore screenshots.
    /// scripts/demo-history.py then backdates review history so Stats has charts.
    @MainActor
    static func addDemo(to store: AnkiStore) {
        let decks: [(name: String, notes: [(String, String)])] = [
            ("Spanish::Vocabulary", [
                ("la biblioteca", "the library"), ("el desayuno", "breakfast"), ("la ventana", "the window"),
                ("el árbol", "the tree"), ("la llave", "the key"), ("el reloj", "the clock"),
                ("la mariposa", "the butterfly"), ("el puente", "the bridge"), ("la nube", "the cloud"),
                ("el cuchillo", "the knife"), ("la almohada", "the pillow"), ("el lápiz", "the pencil"),
                ("la cuchara", "the spoon"), ("el espejo", "the mirror"), ("la tormenta", "the storm"),
            ]),
            ("Spanish::Phrases", [
                ("¿Dónde está la estación?", "Where is the station?"), ("Tengo hambre.", "I'm hungry."),
                ("¿Cuánto cuesta?", "How much does it cost?"), ("Mucho gusto.", "Nice to meet you."),
                ("No pasa nada.", "No worries."), ("¿Qué hora es?", "What time is it?"),
            ]),
            ("World Capitals", [
                ("Capital of Japan", "Tokyo"), ("Capital of Canada", "Ottawa"), ("Capital of Australia", "Canberra"),
                ("Capital of Kenya", "Nairobi"), ("Capital of Peru", "Lima"), ("Capital of Norway", "Oslo"),
                ("Capital of Egypt", "Cairo"), ("Capital of Vietnam", "Hanoi"), ("Capital of Chile", "Santiago"),
                ("Capital of Portugal", "Lisbon"), ("Capital of Mongolia", "Ulaanbaatar"), ("Capital of Morocco", "Rabat"),
            ]),
            ("Biology", [
                ("Organelle that makes ATP", "Mitochondrion"), ("Molecule that carries genetic information", "DNA"),
                ("Process plants use to make glucose", "Photosynthesis"), ("Basic unit of life", "The cell"),
                ("Cell division that makes gametes", "Meiosis"), ("Protein that speeds up a reaction", "An enzyme"),
                ("Largest organ of the human body", "The skin"), ("Site of protein synthesis", "The ribosome"),
            ]),
        ]
        do {
            var basic = Anki_Generic_String()
            basic.val = "Basic"
            let ntid = try store.backend.getNotetypeIdByName(basic)
            for deck in decks {
                var newDeck = try store.backend.newDeck()
                newDeck.name = deck.name
                let deckID = try store.backend.addDeck(newDeck).id
                for (front, back) in deck.notes {
                    var note = try store.backend.newNote(ntid)
                    note.fields[0] = front
                    note.fields[1] = back
                    var req = Anki_Notes_AddNoteRequest()
                    req.note = note
                    req.deckID = deckID
                    _ = try store.backend.addNote(req)
                }
            }
        } catch {
            print("seedDemo: \(error)")
        }
        store.refreshDecks()
    }
}
#endif
