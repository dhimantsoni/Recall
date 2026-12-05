//
//  AppModel.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation

/// The one open collection, shared by the UI and App Intents (Siri, Shortcuts),
/// which can run before any window exists.
@MainActor
enum AppModel {
    static let launch: Result<AnkiStore, Error> = Result { try AnkiStore() }

    static var store: AnkiStore? { try? launch.get() }
}
