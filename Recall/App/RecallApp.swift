//
//  RecallApp.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI
import UniformTypeIdentifiers

@main
struct RecallApp: App {
    @State private var launch: Result<AnkiStore, Error> = Result { try AnkiStore() }
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .success(let store):
                DeckListView()
                    .environment(store)
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active { store.refreshDecks() }
                    }
                    #if DEBUG
                    .task {
                        // e.g. -importOnLaunch /path/to/deck.apkg (simulator only)
                        for path in UserDefaults.standard.string(forKey: "importOnLaunch")?.split(separator: ",") ?? [] {
                            await store.importPackage(at: URL(filePath: String(path)))
                        }
                        // -seedSamples YES adds math, type-in and cloze notes to Default.
                        if UserDefaults.standard.bool(forKey: "seedSamples") {
                            DebugSamples.add(to: store)
                        }
                    }
                    #endif
            case .failure(let error):
                ContentUnavailableView(
                    "Couldn't open your collection",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription)
                )
            }
        }
    }
}

extension UTType {
    static let ankiPackage = UTType(importedAs: "net.ankiweb.apkg", conformingTo: .data)
}
