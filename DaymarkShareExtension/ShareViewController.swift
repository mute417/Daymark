import SwiftUI
import UniformTypeIdentifiers

/// The extension previews only the input selected in the source app. It never
/// displays existing Daymark data or writes to the countdown database.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let host = UIHostingController(rootView: ShareImportView(items: items) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
        })
        addChild(host)
        view.addSubview(host.view)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
    }
}

private struct ShareImportView: View {
    let items: [NSExtensionItem]
    let close: () -> Void
    @State private var text = ""
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if loading { ProgressView("Reading selection…") }
                if let error { Text(error).foregroundStyle(.secondary) }
                if !loading && (error == nil || !text.isEmpty) {
                    Section {
                        TextEditor(text: $text).frame(minHeight: 180).font(.body)
                    } header: { Text("Shared text") } footer: {
                        Text("Open Daymark to review this selection in Import. Choose a date or use it as a note. Nothing will be added to your countdowns until you save it.")
                    }
                }
            }
            .navigationTitle("Send to Daymark")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try ImportInbox.forExtension().save(InboxItem(text: text))
                            close()
                        } catch { self.error = error.localizedDescription }
                    }
                    .disabled(loading || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .task {
                defer { loading = false }
                do {
                    _ = try ImportInbox.forExtension()
                    text = try await read()
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func read() async throws -> String {
        var sections: [String] = []
        for item in items.prefix(8) {
            if let content = item.attributedContentText?.string, !content.isEmpty {
                sections.append(content)
            }
            for provider in (item.attachments ?? []).prefix(8) {
                let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
                let textTypes: [UTType] = [.plainText, .rtf, .html, .pdf, .daymarkEmail, .emailMessage, .calendarEvent, .text]
                for family in textTypes {
                    guard let type = types.first(where: { $0.conforms(to: family) }) else { continue }
                    do {
                        let data: Data = try await withCheckedThrowingContinuation { continuation in
                            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, error in
                                if let data { continuation.resume(returning: data) }
                                else { continuation.resume(throwing: error ?? InboxError.noText) }
                            }
                        }
                        let value = try IncomingText.read(data, type: type)
                        if !sections.contains(value) { sections.append(value) }
                        break
                    } catch InboxError.tooLarge { throw InboxError.tooLarge }
                    catch { continue }
                }
                if sections.reduce(0, { $0 + $1.utf8.count }) > 1_000_000 { throw InboxError.tooLarge }
            }
        }
        return try InboxItem(text: sections.joined(separator: "\n\n")).text
    }
}
