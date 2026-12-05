//
//  NoteEditorView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

/// Add Note / Edit Note sheet.
struct NoteEditorView: View {
    @State private var model: NoteEditorModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Int?
    @State private var showingAdded = false
    /// Called after a successful save (each add, or the edit).
    var onSaved: () -> Void = {}

    init(store: AnkiStore, mode: NoteEditorModel.Mode, onSaved: @escaping () -> Void = {}) {
        _model = State(initialValue: NoteEditorModel(store: store, mode: mode))
        self.onSaved = onSaved
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                if model.isAdding {
                    Section {
                        Picker("Type", selection: Binding(
                            get: { model.notetypeID },
                            set: { model.selectNotetype($0) }
                        )) {
                            ForEach(model.notetypes, id: \.id) { Text($0.name).tag($0.id) }
                        }
                        Picker("Deck", selection: $model.deckID) {
                            ForEach(model.decks, id: \.id) {
                                Text($0.name.replacingOccurrences(of: "::", with: " › ")).tag($0.id)
                            }
                        }
                    }
                }

                ForEach(model.fieldNames.indices, id: \.self) { index in
                    Section {
                        FieldEditor(
                            text: fieldBinding(index),
                            isHTML: model.richFields.contains(index),
                            focus: $focusedField,
                            index: index,
                            clozeNumber: model.isCloze ? { model.nextClozeNumber } : nil
                        )
                    } header: {
                        Text(model.fieldNames[index])
                    } footer: {
                        if model.richFields.contains(index) {
                            Text("This field has formatting, so it's shown as HTML.")
                        } else if model.isCloze, index == 0 {
                            Text("Select text and tap [...] to hide it, or type {{c1::text}}.")
                        }
                    }
                }

                Section("Tags") {
                    TextField("Separated by spaces", text: $model.tags)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let warning = model.warning {
                    Section {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .noTopEdgeEffect()
            .navigationTitle(model.isAdding ? "Add Note" : "Edit Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.isAdding ? "Done" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.isAdding ? "Add" : "Save") { save() }
                        .disabled(!model.canSave)
                }
            }
            .overlay(alignment: .bottom) {
                if showingAdded {
                    Label("Added", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .sensoryFeedback(.success, trigger: model.addedCount)
            .alert("Can't save", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .onAppear {
                if model.isAdding { focusedField = 0 }
            }
        }
    }

    private func fieldBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { model.fields.indices.contains(index) ? model.fields[index] : "" },
            set: { if model.fields.indices.contains(index) { model.fields[index] = $0 } }
        )
    }

    private func save() {
        guard model.save() else { return }
        onSaved()
        if model.isAdding {
            focusedField = 0
            withAnimation(.spring(duration: 0.35)) { showingAdded = true }
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation { showingAdded = false }
            }
        } else {
            dismiss()
        }
    }
}

/// One field: a growing text box, with a cloze button on Cloze note types.
private struct FieldEditor: View {
    @Binding var text: String
    let isHTML: Bool
    var focus: FocusState<Int?>.Binding
    let index: Int
    /// Non-nil on Cloze note types; returns the number for the next deletion.
    let clozeNumber: (() -> Int)?

    var body: some View {
        if #available(iOS 18.0, *) {
            SelectableField(text: $text, isHTML: isHTML, focus: focus, index: index, clozeNumber: clozeNumber)
        } else {
            field(TextField("", text: $text, axis: .vertical))
                .toolbar {
                    if let clozeNumber, focus.wrappedValue == index {
                        ToolbarItem(placement: .keyboard) {
                            Button("[...]") { text += "{{c\(clozeNumber())::}}" }
                        }
                    }
                }
        }
    }

    fileprivate func field(_ base: some View) -> some View {
        base
            .lineLimit(1...12)
            .font(isHTML ? .body.monospaced() : .body)
            .textInputAutocapitalization(isHTML ? .never : .sentences)
            .autocorrectionDisabled(isHTML)
            .focused(focus, equals: index)
    }
}

/// iOS 18+: the cloze button wraps the selected text, like desktop's [...] button.
@available(iOS 18.0, *)
private struct SelectableField: View {
    @Binding var text: String
    let isHTML: Bool
    var focus: FocusState<Int?>.Binding
    let index: Int
    let clozeNumber: (() -> Int)?
    @State private var selection: TextSelection?

    var body: some View {
        TextField("", text: $text, selection: $selection, axis: .vertical)
            .lineLimit(1...12)
            .font(isHTML ? .body.monospaced() : .body)
            .textInputAutocapitalization(isHTML ? .never : .sentences)
            .autocorrectionDisabled(isHTML)
            .focused(focus, equals: index)
            .toolbar {
                if let clozeNumber, focus.wrappedValue == index {
                    ToolbarItem(placement: .keyboard) {
                        HStack {
                            Spacer()
                            Button("[...]") { wrapSelection(number: clozeNumber()) }
                                .accessibilityLabel("Make cloze deletion")
                        }
                    }
                }
            }
    }

    private func wrapSelection(number: Int) {
        let open = "{{c\(number)::"
        let close = "}}"
        guard case .selection(let range)? = selection?.indices,
              range.lowerBound >= text.startIndex, range.upperBound <= text.endIndex else {
            text += open + close
            return
        }
        let selected = String(text[range])
        text.replaceSubrange(range, with: open + selected + close)
        // Put the cursor after the new deletion.
        let offset = text.distance(from: text.startIndex, to: range.lowerBound) + open.count + selected.count + close.count
        let cursor = text.index(text.startIndex, offsetBy: offset)
        selection = TextSelection(insertionPoint: cursor)
    }
}
