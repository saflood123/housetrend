import SwiftUI

/// Prompts for a recipe URL, imports its structured data, then hands straight
/// over to the editor pre-filled so the user can review and save.
struct RecipeImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText: String
    @State private var isLoading = false
    @State private var error: String?
    @State private var draft: RecipeDraft?
    /// When opened from a deep link we import straight away instead of waiting
    /// for the user to tap Import.
    private let autoImport: Bool

    init(initialURL: String? = nil) {
        _urlText = State(initialValue: initialURL ?? "")
        autoImport = !(initialURL ?? "").isEmpty
    }

    var body: some View {
        if let draft {
            // Once imported, the editor takes over the sheet; its Save/Cancel
            // dismiss everything.
            RecipeEditorView(draft: draft)
        } else {
            NavigationStack {
                Form {
                    Section {
                        TextField("https://…", text: $urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .onSubmit { Task { await importRecipe() } }
                    } footer: {
                        Text("Paste a link to a recipe page. Works with sites that publish standard recipe data (most major cooking sites do).")
                    }
                    if let error {
                        Text(error).foregroundStyle(.red)
                    }
                }
                .navigationTitle("Import recipe")
                .navigationBarTitleDisplayMode(.inline)
                .task {
                    if autoImport { await importRecipe() }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if isLoading {
                            ProgressView()
                        } else {
                            Button("Import") { Task { await importRecipe() } }
                                .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                }
            }
        }
    }

    private func importRecipe() async {
        error = nil
        let trimmed = urlText.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true else {
            error = "Enter a valid web address."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            draft = try await RecipeImporter().importRecipe(from: url)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't import that recipe."
        }
    }
}
