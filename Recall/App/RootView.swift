//
//  RootView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

/// The bottom tab bar: Decks, Stats and Search.
struct RootView: View {
    enum TabID: Hashable { case decks, stats, search }

    @Environment(AnkiStore.self) private var store
    @State private var tab: TabID = .decks

    var body: some View {
        tabs
            // "Study French in Recall" opens the deck from whichever tab is showing.
            .onChange(of: store.pendingStudyDeck, initial: true) { _, deck in
                if deck != nil { tab = .decks }
            }
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: $tab) {
                Tab("Decks", systemImage: "rectangle.stack", value: TabID.decks) { decks }
                Tab("Stats", systemImage: "chart.bar", value: TabID.stats) { stats }
                // The search role gets its own spot in the tab bar.
                Tab(value: TabID.search, role: .search) { search }
            }
        } else {
            TabView(selection: $tab) {
                decks
                    .tabItem { Label("Decks", systemImage: "rectangle.stack") }
                    .tag(TabID.decks)
                stats
                    .tabItem { Label("Stats", systemImage: "chart.bar") }
                    .tag(TabID.stats)
                search
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }
                    .tag(TabID.search)
            }
        }
    }

    private var decks: some View { DeckListView() }

    private var stats: some View {
        NavigationStack { StatsView(store: store) }
    }

    private var search: some View {
        NavigationStack { BrowserView(store: store) }
    }
}
