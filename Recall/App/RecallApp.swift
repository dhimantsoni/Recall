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
    /// Shared with Siri/Shortcuts, so the collection is only opened once.
    private let launch = AppModel.launch
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            switch launch {
            case .success(let store):
                RootView()
                    .environment(store)
                    // Auto-sync like desktop Anki: when the app opens and when you leave it.
                    .task {
                        RecallShortcuts.updateAppShortcutParameters()
                        await store.sync(trigger: .appOpened)
                    }
                    .onChange(of: scenePhase) { _, phase in
                        switch phase {
                        case .active:
                            store.refreshDecks()
                            Task { await store.sync(trigger: .appOpened) }
                        case .background:
                            store.syncBeforeSuspend()
                            // Deck names may have changed; Siri phrases use them.
                            RecallShortcuts.updateAppShortcutParameters()
                        default:
                            break
                        }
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
                        // -seedDemo YES adds the decks used for screenshots.
                        if UserDefaults.standard.bool(forKey: "seedDemo") {
                            DebugSamples.addDemo(to: store)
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
