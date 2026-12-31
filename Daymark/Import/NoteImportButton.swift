import SwiftUI
import UniformTypeIdentifiers

/// Insert selected content into an existing countdown or memory. Keep the
/// user's original text and leave the source item in the inbox for reuse.
struct NoteImportButton: View {
    @Binding var text: String
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "square.and.arrow.down")
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Insert note or email")
        .accessibilityIdentifier("notes.insert")
        .sheet(isPresented: $showing) {
            NoteImportSheet { value in
                if !text.isEmpty { text += "\n\n" }
                text += value
                showing = false
            }
        }
    }
}

private struct NoteImportSheet: View {
    let insert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var items: [InboxItem] = []
    @State private var browsing = false
    @State private var errorMessage: String?
    @State private var preview = ""

    var body: some View {
        NavigationStack {
            Form {
                if !items.isEmpty {
                    Section("Shared with Daymark") {
                        ForEach(items) { item in
                            Button { preview = item.text } label: {
                                Label(item.title, systemImage: "doc.text").lineLimit(2)
                            }
                        }
                    }
                }
                Section {
                    Button { browsing = true } label: {
                        Label("Open Note, Email or PDF", systemImage: "folder")
                    }
                    PasteButton(payloadType: String.self) { values in preview = values.joined(separator: "\n") }
                } footer: {
                    Text("In Apple Notes, use Share → Send a Copy → Daymark. In Mail or Gmail, share selected text or a PDF, or copy the text and paste it here.")
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.secondary) }
                if !preview.isEmpty {
                    Section("Preview") {
                        TextField("Text", text: $preview, axis: .vertical).lineLimit(4...12)
                    }
                }
            }
            .navigationTitle("Insert Note or Email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Insert") { insert(preview) }
                        .disabled(preview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: phase, initial: true) { _, state in
                if state == .active { items = (try? ImportInbox.app.items()) ?? [] }
            }
            .fileImporter(isPresented: $browsing, allowedContentTypes: [
                .daymarkEmail, .pdf, .plainText, .daymarkMarkdown, .rtf, .html
            ]) { result in
                Task {
                    do {
                        preview = try await DateSources.readText(at: result.get())
                        errorMessage = nil
                    } catch { errorMessage = error.localizedDescription }
                }
            }
        }
    }
}
