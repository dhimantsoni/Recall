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
}
#endif
