import SwiftUI

extension Color {
    init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(digits, radix: 16) ?? 0x4F46E5
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255
        )
    }
}

extension CountdownEvent {
    var palette: [Color] {
        if backgroundMode == "color" {
            return [Color(hex: accentHex), Color(hex: "0F172A")]
        }
        let match = style
        return [Color(hex: match.start), Color(hex: match.end)]
    }

    var motif: String { style.symbol }

    private var style: (start: String, end: String, symbol: String) {
        // Prefer the user's title when a note mentions an unrelated occasion.
        for context in [title, location, notes] where !context.isEmpty {
            let key = context.lowercased()
            func mentions(_ words: String...) -> Bool {
                words.contains { key.contains($0) }
            }
            if mentions("anniversary", "wedding", "valentine", "engagement", "honeymoon") {
                return ("E11D48", "85305D", "heart.fill")
            }
            if mentions("birthday", "bday", "turning ") {
                return ("F97352", "BC357D", "birthday.cake.fill")
            }
            if mentions("launch", "release", "deadline", "project", "meeting", "conference", "workshop") {
                return ("10B981", "0E7490", "paperplane.fill")
            }
            if mentions("flight", "trip", "vacation", "travel", "airport", "hotel", "station", "boarding", "tokyo") {
                return ("F04A72", "4F56D9", "airplane")
            }
            if mentions("festival", "concert", "gig", "music", "tour") {
                return ("A855F7", "4338CA", "music.note")
            }
            if mentions("weekend", "getaway", "camping", "hike") {
                return ("B45ACC", "5045AB", "mountain.2.fill")
            }
            if mentions("race", "marathon", "run ", "match", "game") {
                return ("119FA8", "1D4ED8", "flag.checkered")
            }
            if mentions("exam", "graduation", "school", "college") {
                return ("3B82F6", "5134A3", "graduationcap.fill")
            }
            if mentions("christmas", "new year", "holiday", "party") {
                return ("EC4899", "7C3AED", "sparkles")
            }
        }
        return ("A855F7", "4346B7", "calendar")
    }
}
