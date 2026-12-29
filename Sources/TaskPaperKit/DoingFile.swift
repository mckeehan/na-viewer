import Foundation

/// Reads a `doing` log without running `doing`, which takes most of a second just to start.
public enum DoingFile {
    /// What was logged on a day, given as `2026-12-20`, in the order `doing on` lists it. That also lists what starts as the day ends; this doesn't.
    public static func entries(_ text: String, on day: String) -> [DoingEntry] {
        var found: [(date: String, title: String, section: String, note: [String])] = []
        var section = "Uncategorized"
        // Whether the entry that a note would belong to is one of those found.
        var isWanted = false
        let entry = Array("- \(day) ".utf8)
        for bytes in Array(text.utf8).split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            // Most lines are indented and belong to other days. Patterns are slow, so those lines are passed over first.
            let isIndented = bytes.first == 9 || bytes.first == 32
            if isIndented, !isWanted, !bytes.drop(while: { $0 == 9 || $0 == 32 }).starts(with: entry) { continue }
            let line = String(decoding: bytes, as: UTF8.self)
            // The same tests in the same order as in `doing`: an entry at the margin that ends in a colon is a section to it.
            if !isIndented, let match = line.wholeMatch(of: #/(\S[\S ]+):\s*(?:@[\w\-.]+\s*)*/#) {
                section = String(match.output.1)
            } else if let match = line.wholeMatch(of: #/\s*- (\d{4}-\d\d-\d\d \d\d:\d\d) \| (.*?)(?: +<[a-z0-9]{32}>)? */#) {
                isWanted = match.output.1.hasPrefix(day + " ")
                if isWanted { found.append((String(match.output.1), match.output.2.trimmingCharacters(in: .whitespaces), section, [])) }
            } else if isWanted, isIndented {
                let note = line.trimmingCharacters(in: .whitespaces)
                if !note.isEmpty, !note.hasPrefix("#") { found[found.count - 1].note.append(note) }
            }
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return found.sorted { ($0.date, $0.title.lowercased()) < ($1.date, $1.title.lowercased()) }.compactMap { entry -> DoingEntry? in
            guard let start = format.date(from: entry.date + ":00") else { return nil }
            let end = entry.title.firstMatch(of: #/@done\((\d{4}-\d\d-\d\d \d\d:\d\d)(:\d\d)?.*?\)/#).flatMap { format.date(from: String($0.output.1 + ($0.output.2 ?? ":00"))) }
            return DoingEntry(loggedAs: entry.title, start: start, end: end, section: entry.section, note: entry.note)
        }
    }
}
