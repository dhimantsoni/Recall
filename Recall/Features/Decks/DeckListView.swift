//
//  DeckListView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

struct DeckListView: View {
    @Environment(AnkiStore.self) private var store
    @State private var reviewing: Int64?
    @State private var showingLogin = false
    @State private var showingImporter = false
    @State private var showingAccount = false
    @State private var expanded: Set<Int64> = []
    @State private var showingHabits = false
    @State private var addingNote = false

    var body: some View {
        NavigationStack {
            List {
                if let tree = store.deckTree, !Self.isEmpty(tree) {
                    Section {
                        ForEach(tree.children, id: \.deckID) { node in
                            DeckRow(node: node, expanded: $expanded) { open($0) }
                        }
                    } footer: {
                        if let today = store.studiedToday {
                            Text(today)
                        }
                    }
                    if store.habits.isLoaded {
                        Section {
                            HabitsSummary(habits: store.habits) { showingHabits = true }
                        }
                    }
                } else {
                    emptyState
                }
            }
            .listStyle(.insetGrouped)
            .noTopEdgeEffect()
            .navigationTitle("Decks")
            .refreshable { await syncOrRefresh() }
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { statusBanner }
            .navigationDestination(item: $reviewing) { _ in
                ReviewView(store: store)
                    .toolbar(.hidden, for: .tabBar)
            }
            .sheet(isPresented: $addingNote) {
                NoteEditorView(store: store, mode: .add)
            }
            // "Study French in Recall" from Siri or Shortcuts.
            .onChange(of: store.pendingStudyDeck, initial: true) { _, deck in
                guard let deck else { return }
                store.pendingStudyDeck = nil
                reviewing = nil
                open(deck)
            }
            .sheet(isPresented: $showingLogin) { LoginView() }
            .sheet(isPresented: $showingHabits) { HabitSettingsView(habits: store.habits) }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.ankiPackage],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await store.importPackage(at: url) }
                }
            }
            .confirmationDialog(
                "AnkiWeb and this device have diverged",
                isPresented: fullSyncChoiceBinding,
                titleVisibility: .visible
            ) {
                if case .needsFullSyncChoice(let usn) = store.syncPhase {
                    Button("Download from AnkiWeb") { Task { await store.fullSync(upload: false, serverMediaUsn: usn) } }
                    Button("Upload to AnkiWeb", role: .destructive) { Task { await store.fullSync(upload: true, serverMediaUsn: usn) } }
                }
                Button("Cancel", role: .cancel) { store.cancelFullSyncChoice() }
            } message: {
                Text("A one-way sync is needed. Download replaces the decks on this iPhone with AnkiWeb's copy. Upload replaces AnkiWeb's copy (and your other devices on their next sync) with this iPhone's.")
            }
            .alert("Something went wrong", isPresented: errorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
            .confirmationDialog("AnkiWeb", isPresented: $showingAccount) {
                Button("Log Out", role: .destructive) { store.logout() }
            } message: {
                Text("Logged in as \(store.credentials?.username ?? "")")
            }
        }
        .onOpenURL { url in
            Task { await store.importPackage(at: url) }
        }
    }

    private func open(_ deckID: Int64) {
        do {
            try store.selectDeck(deckID)
            reviewing = deckID
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private func syncOrRefresh() async {
        if store.credentials != nil {
            await store.sync()
        } else {
            store.refreshDecks()
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button("Import Deck File…", systemImage: "square.and.arrow.down") { showingImporter = true }
                if store.credentials == nil {
                    Button("Log In to AnkiWeb…", systemImage: "person.crop.circle") { showingLogin = true }
                } else {
                    Button("AnkiWeb Account…", systemImage: "person.crop.circle") { showingAccount = true }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add Note", systemImage: "plus") { addingNote = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if store.isSyncing {
                ProgressView()
            } else {
                Button("Sync", systemImage: "arrow.triangle.2.circlepath") {
                    if store.credentials == nil {
                        showingLogin = true
                    } else {
                        Task { await store.sync() }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusBanner: some View {
        let text: String? = switch store.syncPhase {
        case .syncing(let message): message
        default: store.mediaStatus.map { "Media: \($0)" } ?? store.lastSyncMessage
        }
        if let text {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, 8)
                .transition(.opacity)
        }
    }

    private var emptyState: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "rectangle.stack")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No decks yet").font(.headline)
                Text("Log in to AnkiWeb to sync your collection, or import an .apkg file.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack {
                    Button("Log In") { showingLogin = true }
                        .buttonStyle(.borderedProminent)
                    Button("Import") { showingImporter = true }
                        .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    /// A fresh collection still has the built-in, empty "Default" deck.
    private static func isEmpty(_ tree: Anki_Decks_DeckTreeNode) -> Bool {
        tree.children.allSatisfy { $0.deckID == 1 && $0.totalIncludingChildren == 0 }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })
    }

    private var fullSyncChoiceBinding: Binding<Bool> {
        Binding(
            get: { if case .needsFullSyncChoice = store.syncPhase { true } else { false } },
            set: { if !$0, case .needsFullSyncChoice = store.syncPhase { store.cancelFullSyncChoice() } }
        )
    }
}

private struct DeckRow: View {
    let node: Anki_Decks_DeckTreeNode
    @Binding var expanded: Set<Int64>
    let open: (Int64) -> Void

    var body: some View {
        if node.children.isEmpty {
            row
        } else {
            DisclosureGroup(isExpanded: Binding(
                get: { expanded.contains(node.deckID) },
                set: { if $0 { expanded.insert(node.deckID) } else { expanded.remove(node.deckID) } }
            )) {
                ForEach(node.children, id: \.deckID) { child in
                    DeckRow(node: child, expanded: $expanded, open: open)
                }
            } label: {
                row
            }
        }
    }

    private var row: some View {
        Button {
            open(node.deckID)
        } label: {
            HStack {
                Text(node.name)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer()
                HStack(spacing: 12) {
                    count(node.newCount, .blue)
                    count(node.learnCount, .red)
                    count(node.reviewCount, .green)
                }
                .font(.subheadline.monospacedDigit())
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func count(_ n: UInt32, _ color: Color) -> some View {
        Text("\(n)")
            .foregroundStyle(n == 0 ? Color.secondary.opacity(0.4) : color)
            .frame(minWidth: 24, alignment: .trailing)
    }
}
