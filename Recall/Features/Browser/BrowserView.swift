//
//  BrowserView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

/// Search every card with Anki's query syntax; suspend, move or delete.
struct BrowserView: View {
    @Environment(AnkiStore.self) private var store
    @State private var model: BrowserModel
    @State private var selected: Int64?

    init(store: AnkiStore) {
        _model = State(initialValue: BrowserModel(store: store))
    }

    var body: some View {
        @Bindable var model = model
        List {
            if let error = model.searchError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(model.ids, id: \.self) { id in
                    Button {
                        selected = id
                    } label: {
                        HStack {
                            BrowserRowView(row: model.rows[id])
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onAppear { model.loadRow(id) }
                    .swipeActions(edge: .trailing) {
                        let suspended = model.rows[id]?.isSuspended == true
                        Button(suspended ? "Unsuspend" : "Suspend",
                               systemImage: suspended ? "play.circle" : "pause.circle") {
                            model.toggleSuspend(id)
                        }
                        .tint(.orange)
                    }
                }
            } header: {
                if model.searchError == nil {
                    Text(model.ids.count == 1 ? "1 card" : "\(model.ids.count) cards")
                }
            }
        }
        .listStyle(.insetGrouped)
        .noTopEdgeEffect()
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "deck:French is:due tag:verb")
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onSubmit(of: .search) { model.search() }
        .onChange(of: model.query) { _, new in if new.isEmpty { model.search() } }
        .navigationDestination(item: $selected) { id in
            CardPreviewView(model: model, cardID: id)
        }
        .onAppear { if model.ids.isEmpty { model.search() } }
        .onDisappear { store.refreshDecks() }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct BrowserRowView: View {
    let row: BrowserModel.Row?

    var body: some View {
        if let row {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let color = BrowserRowView.flagColor(row.flag) {
                        Image(systemName: "flag.fill").font(.caption2).foregroundStyle(color)
                    }
                    Text(row.question.isEmpty ? " " : row.question)
                        .font(.body)
                        .lineLimit(1)
                }
                Text(row.answer.isEmpty ? " " : row.answer)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack {
                    Text(row.deckName.replacingOccurrences(of: "::", with: " › "))
                        .lineLimit(1)
                    Spacer()
                    Text(row.status)
                        .foregroundStyle(row.isSuspended ? Color.orange : Color.secondary)
                }
                .font(.caption)
                .foregroundStyle(.tertiary)
            }
            .opacity(row.isSuspended ? 0.6 : 1)
            .padding(.vertical, 2)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Text("Loading question").lineLimit(1)
                Text("Loading answer").font(.subheadline).lineLimit(1)
                Text("Deck").font(.caption)
            }
            .redacted(reason: .placeholder)
            .padding(.vertical, 2)
        }
    }

    static func flagColor(_ flag: UInt32) -> Color? {
        CardFlag.color(flag)
    }
}

/// One card, question or answer side, with its actions.
private struct CardPreviewView: View {
    @Environment(AnkiStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let model: BrowserModel
    let cardID: Int64

    @State private var showAnswer = false
    @State private var preview: (question: Anki_CardRendering_ExtractAvTagsResponse,
                                 answer: Anki_CardRendering_ExtractAvTagsResponse,
                                 css: String, ordinal: UInt32)?
    @State private var confirmingDelete = false
    @State private var editingNote = false
    @State private var showingCardInfo = false
    @State private var audio = AudioPlayer()

    var body: some View {
        VStack(spacing: 12) {
            Picker("Side", selection: $showAnswer) {
                Text("Question").tag(false)
                Text("Answer").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            if let preview {
                CardWebView(
                    html: showAnswer ? preview.answer.text : preview.question.text,
                    css: preview.css,
                    cardOrdinal: preview.ordinal,
                    mediaFolder: store.paths.mediaFolder,
                    onPlay: { index, onQuestion in
                        let tags = onQuestion ? preview.question.avTags : preview.answer.avTags
                        if tags.indices.contains(index) { audio.play([tags[index]]) }
                    },
                    onTap: { showAnswer.toggle() }
                )
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.secondary.opacity(0.3), lineWidth: 0.5))
                .padding(.horizontal, 16)
            } else {
                ProgressView().frame(maxHeight: .infinity)
            }

            if let row = model.rows[cardID] {
                HStack {
                    Text(row.deckName.replacingOccurrences(of: "::", with: " › "))
                    Spacer()
                    Text(row.status)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .noTopEdgeEffect()
        .navigationTitle("Card")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { actions }
        .confirmationDialog("Delete this note?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Note", role: .destructive) {
                model.deleteNote(of: cardID)
                dismiss()
            }
        } message: {
            Text("Every card made from this note is deleted. This can’t be undone here.")
        }
        .sheet(isPresented: $editingNote) {
            if let noteID = model.rows[cardID]?.noteID {
                NoteEditorView(store: store, mode: .edit(noteID: noteID)) {
                    model.reloadRow(cardID)
                    loadPreview()
                }
            }
        }
        .sheet(isPresented: $showingCardInfo) {
            CardInfoView(store: store, cardID: cardID)
        }
        .onAppear {
            audio.mediaFolder = store.paths.mediaFolder
            model.loadRow(cardID)
            loadPreview()
        }
        .onDisappear { audio.stop() }
    }

    private func loadPreview() {
        do {
            preview = try model.preview(cardID)
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Edit Note", systemImage: "pencil") { editingNote = true }
                CardFlag.Menu(current: model.rows[cardID]?.flag ?? 0) { model.setFlag(cardID, $0) }
                Button("Card Info", systemImage: "info.circle") { showingCardInfo = true }
                Divider()
                let suspended = model.rows[cardID]?.isSuspended == true
                Button(suspended ? "Unsuspend" : "Suspend",
                       systemImage: suspended ? "play.circle" : "pause.circle") {
                    model.toggleSuspend(cardID)
                }
                Menu("Change Deck", systemImage: "tray.and.arrow.up") {
                    ForEach(model.decks, id: \.id) { deck in
                        Button(deck.name.replacingOccurrences(of: "::", with: " › ")) {
                            model.move(cardID, toDeck: deck.id)
                        }
                        .disabled(deck.id == model.rows[cardID]?.deckID)
                    }
                }
                Divider()
                Button("Delete Note", systemImage: "trash", role: .destructive) {
                    confirmingDelete = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }
}
