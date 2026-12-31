import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers

extension UTType {
    static let daymarkEmail = UTType(filenameExtension: "eml") ?? .emailMessage
    static let daymarkMarkdown = UTType(filenameExtension: "md") ?? .plainText
}

/// Extract only the local text representation. Never render a remote HTML
/// document, follow email tracking URLs or open attached executable content.
enum IncomingText {
    static func read(_ data: Data, type: UTType) throws -> String {
        guard data.count <= (type.conforms(to: .pdf) ? 32_000_000 : 8_000_000) else { throw InboxError.tooLarge }
        if type.conforms(to: .pdf) {
            guard let pdf = PDFDocument(data: data), !pdf.isLocked else { throw InboxError.noText }
            var output = ""
            for page in 0..<pdf.pageCount {
                try Task.checkCancellation()
                if let line = pdf.page(at: page)?.string { output += line + "\n" }
                if output.utf8.count > 500_000 { break }
            }
            return output
        }
        if type.conforms(to: .rtf) {
            return try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                          documentAttributes: nil).string
        }
        if type.conforms(to: .emailMessage) || type == .daymarkEmail {
            return try message(String(decoding: data, as: UTF8.self), depth: 0)
        }
        let value: String?
        if type.identifier.contains("utf16") || data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) {
            value = String(data: data, encoding: .utf16)
        } else {
            value = String(data: data, encoding: .utf8)
        }
        guard let text = value else { throw InboxError.noText }
        return type.conforms(to: .html) ? stripHTML(text) : text
    }

    /// Omit transport headers such as Date and Received, which describe the
    /// delivery of a message rather than the user's event.
    static func emailForScan(_ data: Data) -> String? {
        let raw = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        guard let split = raw.range(of: "\n\n") else { return nil }
        let lines = raw[..<split.lowerBound].replacingOccurrences(of: #"\n[ \t]+"#, with: " ", options: .regularExpression)
        let subject = lines.split(separator: "\n").first { $0.lowercased().hasPrefix("subject:") }
            .map { decodeSubject(String($0.dropFirst(8)).trimmingCharacters(in: .whitespaces)) } ?? ""
        let body = (try? message(raw, depth: 0)) ?? ""
        let text = [subject, body].filter { !$0.isEmpty }.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }

    private static func decodeSubject(_ input: String) -> String {
        input.split(separator: " ").map { token -> String in
            guard token.hasPrefix("=?"), token.hasSuffix("?=") else { return String(token) }
            let fields = token.dropFirst(2).dropLast(2).split(separator: "?", maxSplits: 2)
            guard fields.count == 3 else { return String(token) }
            let encoding = fields[1].uppercased() == "B" ? "base64" : "quoted-printable"
            let value = fields[2].replacingOccurrences(of: "_", with: " ")
            return (try? message("Content-Transfer-Encoding: \(encoding)\n\n\(value)", depth: 1)) ?? String(token)
        }.joined(separator: " ")
    }

    private static func message(_ source: String, depth: Int) throws -> String {
        guard depth < 8 else { throw InboxError.noText }
        let raw = source.replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let split = raw.range(of: "\n\n") else { throw InboxError.noText }
        let headers = String(raw[..<split.lowerBound])
            .replacingOccurrences(of: #"\n[ \t]+"#, with: " ", options: .regularExpression)
            .split(separator: "\n").map(String.init)
        let body = String(raw[split.upperBound...])
        func header(_ key: String) -> String {
            let prefix = key.lowercased() + ":"
            return headers.first { $0.lowercased().hasPrefix(prefix) }
                .map { String($0.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces) } ?? ""
        }
        let contentType = header("content-type")
        let mime = contentType.lowercased()
        guard !header("content-disposition").lowercased().hasPrefix("attachment") else { throw InboxError.noText }
        if mime.hasPrefix("multipart/") {
            guard let range = contentType.range(of: #"boundary\s*=\s*"#, options: [.regularExpression, .caseInsensitive]) else {
                throw InboxError.noText
            }
            let tail = contentType[range.upperBound...]
            let separator: Substring = tail.first == "\"" ? tail.dropFirst().prefix { $0 != "\"" }
                : tail.prefix { $0 != ";" && !$0.isWhitespace }
            guard !separator.isEmpty else { throw InboxError.noText }
            let sections = body.components(separatedBy: "--" + String(separator)).dropFirst().prefix(60)
            var result: [String] = []
            for section in sections {
                if section.hasPrefix("--") { break }
                if let text = try? message(section, depth: depth + 1), !text.isEmpty {
                    result.append(text)
                    if mime.hasPrefix("multipart/alternative") { break }
                }
            }
            guard !result.isEmpty else { throw InboxError.noText }
            return result.joined(separator: "\n")
        }
        guard mime.isEmpty || mime.hasPrefix("text/") else { throw InboxError.noText }
        var text = body
        switch header("content-transfer-encoding").lowercased() {
        case "base64":
            guard let data = Data(base64Encoded: body, options: .ignoreUnknownCharacters) else { throw InboxError.noText }
            text = String(decoding: data, as: UTF8.self)
        case "quoted-printable":
            let bytes = Array(body.replacingOccurrences(of: "=\n", with: "").utf8)
            var decoded: [UInt8] = []
            var i = 0
            while i < bytes.count {
                if bytes[i] == 61, i + 2 < bytes.count,
                   let byte = UInt8(String(decoding: bytes[(i+1)...(i+2)], as: UTF8.self), radix: 16) {
                    decoded.append(byte)
                    i += 3
                } else {
                    decoded.append(bytes[i])
                    i += 1
                }
            }
            text = String(decoding: decoded, as: UTF8.self)
        default: break
        }
        return mime.hasPrefix("text/html") ? stripHTML(text) : text
    }

    private static func stripHTML(_ value: String) -> String {
        value.replacingOccurrences(of: #"(?is)<(script|style)\b.*?</\1\s*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<(br\b|/p\b|/div\b)[^>]*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
