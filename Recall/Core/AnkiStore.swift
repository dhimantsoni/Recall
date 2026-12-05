//
//  AnkiStore.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import Foundation
import Observation
import UIKit

/// App-wide state: the open collection, deck tree, and AnkiWeb sync.
@Observable
@MainActor
final class AnkiStore {
    /// What started a sync. Automatic ones stay quiet: no alerts, and when
    /// leaving the app, no full-sync prompt (it's asked on the next manual or open sync).
    enum SyncTrigger {
        case manual, appOpened, appClosing
        /// From Siri/Shortcuts: runs even right after another sync, never prompts.
        case shortcut
    }

    enum SyncPhase: Equatable {
        case idle
        case syncing(String)
        /// Local and AnkiWeb have diverged; user must pick a direction.
        case needsFullSyncChoice(serverMediaUsn: Int32)
    }

    let backend: AnkiBackend
    let paths: CollectionPaths
    let habits = Habits()

    private(set) var deckTree: Anki_Decks_DeckTreeNode?
    private(set) var credentials: SyncCredentials?
    private(set) var syncPhase: SyncPhase = .idle
    private(set) var mediaStatus: String?
    private(set) var lastSyncMessage: String?
    var errorMessage: String?
    /// Set by the "Start studying" shortcut; the deck list opens a review for it.
    var pendingStudyDeck: Int64?

    private var isOpen = false
    private var lastSyncAt: Date?

    init(paths: CollectionPaths = .default) throws {
        self.paths = paths
        backend = try AnkiBackend()
        credentials = SyncCredentials.load()
        try openCollection()
        refreshDecks()
    }

    // MARK: - Collection

    private func openCollection() throws {
        try paths.ensureExists()
        var req = Anki_Collection_OpenCollectionRequest()
        req.collectionPath = paths.collection.path(percentEncoded: false)
        req.mediaFolderPath = paths.mediaFolder.path(percentEncoded: false)
        req.mediaDbPath = paths.mediaDB.path(percentEncoded: false)
        try backend.openCollection(req)
        isOpen = true
    }

    func refreshDecks() {
        do {
            var req = Anki_Decks_DeckTreeRequest()
            req.now = Int64(Date().timeIntervalSince1970)
            let tree = try backend.deckTree(req)
            deckTree = tree
            let due = tree.children.reduce(0) { $0 + Int($1.newCount + $1.learnCount + $1.reviewCount) }
            habits.reload(from: backend, dueToday: due)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectDeck(_ id: Int64) throws {
        var deckID = Anki_Decks_DeckId()
        deckID.did = id
        _ = try backend.setCurrentDeck(deckID)
    }

    var studiedToday: String? {
        try? backend.studiedToday().val
    }

    // MARK: - Import

    func importPackage(at url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        // Copy into our sandbox first: the Rust side reads it with plain file IO.
        let tmp = URL.temporaryDirectory.appending(path: url.lastPathComponent)
        do {
            try? FileManager.default.removeItem(at: tmp)
            try FileManager.default.copyItem(at: url, to: tmp)
        } catch {
            errorMessage = "Couldn't read \(url.lastPathComponent): \(error.localizedDescription)"
            return
        }
        defer { try? FileManager.default.removeItem(at: tmp) }

        syncPhase = .syncing("Importing \(url.lastPathComponent)…")
        defer { syncPhase = .idle }

        let backend = self.backend
        let path = tmp.path(percentEncoded: false)
        do {
            let response = try await Task.detached {
                var options = try backend.getImportAnkiPackagePresets()
                options.withScheduling = true
                var req = Anki_ImportExport_ImportAnkiPackageRequest()
                req.packagePath = path
                req.options = options
                return try backend.importAnkiPackage(req)
            }.value
            lastSyncMessage = "Imported \(response.log.new.count) new, \(response.log.updated.count) updated notes."
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshDecks()
    }

    // MARK: - AnkiWeb

    func login(username: String, password: String) async throws {
        let backend = self.backend
        var req = Anki_Sync_SyncLoginRequest()
        req.username = username
        req.password = password
        let auth = try await Task.detached { try backend.syncLogin(req) }.value
        let creds = SyncCredentials(
            username: username,
            hkey: auth.hkey,
            endpoint: auth.hasEndpoint ? auth.endpoint : nil
        )
        creds.save()
        credentials = creds
    }

    func logout() {
        SyncCredentials.delete()
        credentials = nil
    }

    var isSyncing: Bool {
        if case .syncing = syncPhase { return true }
        return false
    }

    enum SyncOutcome: Equatable {
        case synced
        case notLoggedIn
        /// Already syncing, or synced moments ago.
        case skipped
        /// AnkiWeb and this device diverged; the user has to pick a direction in the app.
        case needsFullSync
        case failed
    }

    @discardableResult
    func sync(trigger: SyncTrigger = .manual) async -> SyncOutcome {
        guard let creds = credentials else { return .notLoggedIn }
        guard !isSyncing else { return .skipped }
        // Coming back to the app moments after a sync doesn't need another one.
        if trigger == .appOpened, let lastSyncAt, Date().timeIntervalSince(lastSyncAt) < 120 { return .skipped }
        if case .needsFullSyncChoice = syncPhase, trigger != .manual { return .needsFullSync }
        syncPhase = .syncing("Syncing…")
        lastSyncMessage = nil

        let backend = self.backend
        var req = Anki_Sync_SyncCollectionRequest()
        req.auth = creds.auth
        req.syncMedia = false

        do {
            let response = try await Task.detached { try backend.syncCollection(req) }.value
            if response.hasNewEndpoint {
                updateEndpoint(response.newEndpoint)
            }
            if !response.serverMessage.isEmpty {
                lastSyncMessage = response.serverMessage
            }

            switch response.required {
            case .noChanges, .normalSync, .UNRECOGNIZED:
                finishSync()
                startMediaSync()
                return .synced
            case .fullSync where trigger == .appClosing || trigger == .shortcut:
                // Nobody's looking; ask next time the app is opened.
                syncPhase = .idle
                return .needsFullSync
            case .fullSync:
                syncPhase = .needsFullSyncChoice(serverMediaUsn: response.serverMediaUsn)
                return .needsFullSync
            case .fullDownload:
                return await fullSync(upload: false, serverMediaUsn: response.serverMediaUsn) ? .synced : .failed
            case .fullUpload:
                return await fullSync(upload: true, serverMediaUsn: response.serverMediaUsn) ? .synced : .failed
            }
        } catch {
            handleSyncError(error, quiet: trigger != .manual)
            return .failed
        }
    }

    /// Syncs as the app goes to the background, asking iOS for time to finish.
    func syncBeforeSuspend() {
        guard credentials != nil, !isSyncing else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "AnkiWeb sync") { [weak self] in
            self?.abortSync()
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        Task {
            await sync(trigger: .appClosing)
            if task != .invalid {
                UIApplication.shared.endBackgroundTask(task)
                task = .invalid
            }
        }
    }

    /// Replaces one side entirely. Download overwrites this device; upload
    /// overwrites AnkiWeb (and every other device on their next sync).
    @discardableResult
    func fullSync(upload: Bool, serverMediaUsn: Int32) async -> Bool {
        guard let creds = credentials else { return false }
        syncPhase = .syncing(upload ? "Uploading to AnkiWeb…" : "Downloading from AnkiWeb…")

        let backend = self.backend
        var req = Anki_Sync_FullUploadOrDownloadRequest()
        req.auth = creds.auth
        req.upload = upload
        req.serverUsn = serverMediaUsn
        do {
            try await Task.detached { try backend.fullUploadOrDownload(req) }.value
            finishSync()
            startMediaSync()
            return true
        } catch {
            handleSyncError(error)
            return false
        }
    }

    func cancelFullSyncChoice() {
        syncPhase = .idle
    }

    func abortSync() {
        try? backend.abortSync()
    }

    private func finishSync() {
        syncPhase = .idle
        lastSyncAt = Date()
        refreshDecks()
    }

    private func handleSyncError(_ error: Error, quiet: Bool = false) {
        syncPhase = .idle
        if let ankiError = error as? AnkiError {
            if ankiError.isInterrupted { return }
            if ankiError.isAuthError {
                logout()
                errorMessage = "Your AnkiWeb login expired. Please log in again."
                return
            }
        }
        if quiet {
            // Offline or AnkiWeb hiccup during an automatic sync: note it, don't interrupt.
            lastSyncMessage = "Couldn't sync. Will try again later."
        } else {
            errorMessage = error.localizedDescription
        }
        refreshDecks()
    }

    private func updateEndpoint(_ endpoint: String) {
        guard var creds = credentials else { return }
        creds.endpoint = endpoint
        creds.save()
        credentials = creds
    }

    /// Media syncs in the background on the Rust side; poll for progress.
    private func startMediaSync() {
        guard let creds = credentials else { return }
        do {
            try backend.syncMedia(creds.auth)
        } catch {
            mediaStatus = "Media sync failed: \(error.localizedDescription)"
            return
        }
        let backend = self.backend
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .milliseconds(500))
                let status: Anki_Sync_MediaSyncStatusResponse
                do {
                    status = try await Task.detached { try backend.mediaSyncStatus() }.value
                } catch {
                    self?.mediaStatus = "Media sync failed: \(error.localizedDescription)"
                    return
                }
                guard status.active else {
                    self?.mediaStatus = nil
                    return
                }
                let p = status.progress
                self?.mediaStatus = [p.checked, p.added, p.removed]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
            }
        }
    }
}
