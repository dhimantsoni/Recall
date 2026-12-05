//
//  CollectionPaths.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation

/// On-disk layout matching desktop Anki's profile folder.
struct CollectionPaths: Sendable {
    let root: URL

    var collection: URL { root.appending(path: "collection.anki2") }
    var mediaFolder: URL { root.appending(path: "collection.media", directoryHint: .isDirectory) }
    var mediaDB: URL { root.appending(path: "collection.media.db2") }

    static let `default`: CollectionPaths = {
        let support = URL.applicationSupportDirectory.appending(path: "Recall/User 1", directoryHint: .isDirectory)
        return CollectionPaths(root: support)
    }()

    func ensureExists() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: mediaFolder, withIntermediateDirectories: true)
        // Keep the collection out of iCloud backups; AnkiWeb is the backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var rootURL = root
        try? rootURL.setResourceValues(values)
    }
}
