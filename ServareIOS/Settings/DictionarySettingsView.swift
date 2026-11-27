import ServāreCore
import SwiftUI

struct DictionarySettingsView: View {
    @Environment(\.appPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var words: [String] = []
    @State private var query = ""
    @State private var newWord = ""
    @State private var isAddingWord = false

    private let dictionary = PersonalDictionary()

    private var filteredWords: [String] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty ? words : words.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    private var validNewWord: Bool {
        dictionary.canAdd(newWord)
    }

    var body: some View {
        let matches = filteredWords
        ZStack {
            palette.background.ignoresSafeArea()
            List {
                Section {
                    ForEach(matches, id: \.self) { word in
                        Text(word)
                    }
                    .onDelete { offsets in
                        removeWords(offsets.map { matches[$0] })
                    }
                } header: {
                    Text("Saved Words (\(words.count))").foregroundStyle(palette.secondary)
                } footer: {
                    Text(
                        "These words are used by Servāre’s keyboard for spelling and completions. Swipe left to remove a word. Apple’s built-in dictionary is unchanged."
                    ).foregroundStyle(palette.secondary)
                }
                .listRowBackground(palette.card)
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if matches.isEmpty {
                    ContentUnavailableView(
                        words.isEmpty ? "No Saved Words" : "No Matching Words",
                        systemImage: "book.closed",
                        description: Text(
                            words.isEmpty
                                ? "Add a word here or long-press a suggestion in the keyboard."
                                : "Try a different search.")
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .navigationTitle("Dictionary")
        .foregroundStyle(palette.primary)
        .toolbarBackground(palette.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .searchable(text: $query, prompt: "Search words")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newWord = ""
                    isAddingWord = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add word to dictionary")
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
                    .disabled(words.isEmpty)
            }
        }
        .alert("Add to Dictionary", isPresented: $isAddingWord) {
            TextField("Word", text: $newWord)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Add") { addWord() }
                .disabled(!validNewWord)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a single word. Saved words won’t be autocorrected away by Servāre.")
        }
        .onAppear(perform: reloadWords)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reloadWords() }
        }
    }

    private func reloadWords() { words = dictionary.words }

    private func addWord() {
        dictionary.add(newWord)
        reloadWords()
    }

    private func removeWords(_ removed: [String]) {
        dictionary.remove(removed)
        reloadWords()
    }

}
