import Foundation
import Network

/// Mail clients do not expose their local database. Talk to the selected
/// provider directly, using its fixed TLS endpoint and a session-only password.
enum MailProvider: String, CaseIterable, Identifiable, Sendable {
    case iCloud = "iCloud Mail"
    case gmail = "Gmail"
    case yahoo = "Yahoo Mail"
    case fastmail = "Fastmail"
    var id: String { rawValue }

    var host: String {
        switch self {
        case .iCloud: "imap.mail.me.com"
        case .gmail: "imap.gmail.com"
        case .yahoo: "imap.mail.yahoo.com"
        case .fastmail: "imap.fastmail.com"
        }
    }

    var help: URL {
        switch self {
        case .iCloud: URL(string: "https://support.apple.com/102654")!
        case .gmail: URL(string: "https://support.google.com/accounts/answer/185833")!
        case .yahoo: URL(string: "https://help.yahoo.com/kb/SLN15241.html")!
        case .fastmail: URL(string: "https://www.fastmail.help/hc/en-us/articles/360058752854-App-passwords")!
        }
    }
}

enum MailReadError: LocalizedError {
    case invalidAccount, login, disconnected, invalidResponse, unavailable, incomplete

    var errorDescription: String? {
        switch self {
        case .invalidAccount: "Enter an email address and a separate app password for the selected provider."
        case .login: "Sign-in failed. Check the provider, email address and app password. Your account must allow IMAP and app passwords."
        case .disconnected: "The secure mail connection closed. Check your connection and try again."
        case .invalidResponse: "The mail server returned an unexpected response."
        case .unavailable: "The mail server couldn’t open this mailbox."
        case .incomplete: "Some folders could not be read."
        }
    }
}

struct MailFolder: Equatable {
    let name: String
    let allMail: Bool

    init?(line: String) {
        guard line.uppercased().hasPrefix("* LIST ("),
              let end = line.firstIndex(of: ")") else { return nil }
        let flags = line[..<end].lowercased()
        guard !flags.contains("\\noselect") else { return nil }
        let parts = line[line.index(after: end)...].split(separator: " ", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let raw = String(parts[1])
        guard !raw.hasPrefix("{"), !raw.contains("\n"), !raw.contains("\r") else { return nil }
        if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
            name = String(raw.dropFirst().dropLast())
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
        } else {
            name = raw
        }
        allMail = flags.contains("\\all")
    }

    static func selected(_ lines: [String]) -> [String] {
        let folders = lines.compactMap { MailFolder(line: $0) }
        // Gmail and some other providers expose the same messages through
        // many labels. Scan All Mail once instead of scanning every label.
        if let all = folders.first(where: \.allMail) { return [all.name] }
        var names = Set<String>()
        return (["INBOX"] + folders.map(\.name)).filter { names.insert($0.lowercased()).inserted }
    }
}

struct MailReadReport: Sendable {
    var messages = 0
    var unreadableFolders = 0
    var suggestions: [ImportedDate] = []
}

actor MailboxReader {
    private let connection: NWConnection
    private var incoming = Data()
    private var sequence = 0
    private static let endOfLine = Data([13, 10])

    init(provider: MailProvider) {
        // Network.framework performs its normal hostname and trust checks.
        connection = NWConnection(host: NWEndpoint.Host(provider.host), port: 993, using: .tls)
    }

    static func quoted(_ string: String) throws -> String {
        guard !string.isEmpty, !string.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            throw MailReadError.invalidAccount
        }
        return "\"" + string.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    func scan(address: String, password: String,
              progress: @escaping @Sendable (Int, Int) async -> Void) async throws -> MailReadReport {
        guard address.contains("@"), !password.isEmpty else { throw MailReadError.invalidAccount }
        let user = try Self.quoted(address)
        let secret = try Self.quoted(password)
        let channel = connection
        return try await withTaskCancellationHandler {
            channel.start(queue: DispatchQueue(label: "Daymark.Mail"))
            defer { channel.cancel() }
            guard try await line().uppercased().hasPrefix("* OK") else { throw MailReadError.disconnected }
            do { _ = try await command("LOGIN \(user) \(secret)") }
            catch MailReadError.unavailable { throw MailReadError.login }
            let folders = try await command("LIST \"\" \"*\"")
            var report = MailReadReport()
            var recommendations = DateRecommendations()
            let names = MailFolder.selected(folders.lines)
            for name in names {
                try Task.checkCancellation()
                do {
                    // EXAMINE is read-only. BODY.PEEK keeps unread messages unread.
                    _ = try await command("EXAMINE \(Self.quoted(name))")
                    let search = try await command("UID SEARCH ALL")
                    let ids = search.lines.filter { $0.hasPrefix("* SEARCH ") }
                        .flatMap { $0.split(separator: " ").dropFirst(2).compactMap { UInt32($0) } }
                        .reversed()
                    let messages = Array(ids)
                    for start in stride(from: 0, to: messages.count, by: 12) {
                        try Task.checkCancellation()
                        let batch = messages[start..<min(start + 12, messages.count)]
                        let list = batch.map { String($0) }.joined(separator: ",")
                        // Bound each transfer and avoid downloading entire media
                        // attachments. Search the beginning of every message.
                        let response = try await command("UID FETCH \(list) (BODY.PEEK[]<0.131072>)")
                        for body in response.literals {
                            try Task.checkCancellation()
                            if let text = IncomingText.emailForScan(body) {
                                try await recommendations.add(text: text)
                            }
                            report.messages += 1
                        }
                        await progress(report.messages, recommendations.items.count)
                    }
                } catch MailReadError.unavailable {
                    report.unreadableFolders += 1
                }
            }
            if report.unreadableFolders == names.count { throw MailReadError.unavailable }
            report.suggestions = recommendations.sorted
            return report
        } onCancel: { channel.cancel() }
    }

    private struct Reply {
        var lines: [String] = []
        var literals: [Data] = []
    }

    private func command(_ value: String) async throws -> Reply {
        try Task.checkCancellation()
        sequence += 1
        let tag = "D\(sequence)"
        try await send(Data("\(tag) \(value)\r\n".utf8))
        var reply = Reply()
        while true {
            let response = try await line()
            if response.hasPrefix(tag + " ") {
                guard response.uppercased().hasPrefix(tag + " OK") else { throw MailReadError.unavailable }
                return reply
            }
            if response.hasPrefix("* BYE") { throw MailReadError.disconnected }
            if response.hasSuffix("}"), let brace = response.lastIndex(of: "{"),
               let length = Int(response[response.index(after: brace)...].dropLast()) {
                guard (0...131_072).contains(length), reply.literals.count < 32 else {
                    throw MailReadError.invalidResponse
                }
                while incoming.count < length { try await receive() }
                reply.literals.append(Data(incoming.prefix(length)))
                incoming.removeFirst(length)
            } else if response.hasPrefix("* ") {
                reply.lines.append(response)
            }
        }
    }

    private func line() async throws -> String {
        while true {
            try Task.checkCancellation()
            if let range = incoming.range(of: Self.endOfLine) {
                let result = String(decoding: incoming[..<range.lowerBound], as: UTF8.self)
                incoming.removeSubrange(incoming.startIndex..<range.upperBound)
                return result
            }
            guard incoming.count < 16_000_000 else { throw MailReadError.invalidResponse }
            try await receive()
        }
    }

    private func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if error != nil { continuation.resume(throwing: MailReadError.disconnected) }
                else { continuation.resume() }
            })
        }
    }

    private func receive() async throws {
        try Task.checkCancellation()
        let channel = connection
        let deadline = Task.detached {
            try await Task.sleep(for: .seconds(45))
            try Task.checkCancellation()
            channel.cancel()
        }
        defer { deadline.cancel() }
        let chunk: Data = try await withCheckedThrowingContinuation { continuation in
            channel.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, _ in
                if let data, !data.isEmpty { continuation.resume(returning: data) }
                else { continuation.resume(throwing: MailReadError.disconnected) }
            }
        }
        incoming.append(chunk)
    }
}
