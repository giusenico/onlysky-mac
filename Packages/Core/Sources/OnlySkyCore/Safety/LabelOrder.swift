// OnlySkyCore — orders on a label whose words are not next to each other.
//
// Italian keeps the verb and its thing together («Annulla abbonamento Prime», «Disattiva protezione antivirus»), so a phrase finds
// them. English puts the rest in between ("Cancel your Netflix subscription", "Turn off cloud-delivered protection", "Turn FileVault
// off"). An order here is a verb, a few words, and its thing. Read in match form (`SafetyLexicon.matchForm`), as the phrases are.

struct LabelOrder: Sendable {
    let verbs: [[String]]
    let things: [[String]]
    /// How many words may stand in between.
    let gap: Int
    /// The only words that may; nil: any but `links`.
    var only: Set<String>?
    /// "Move Trip to Rome to Trash": a file's name may hold anything.
    var isAnyGap = false
    /// "Fast forward video" is another verb: only where the label begins.
    var opens = false

    init(_ verbs: [String], _ things: [String], gap: Int = 3, only: Set<String>? = nil, isAnyGap: Bool = false, opens: Bool = false) {
        self.verbs = verbs.map(Self.words)
        self.things = things.map(Self.words)
        self.gap = gap
        self.only = only
        self.isAnyGap = isAnyGap
        self.opens = opens
    }

    /// The first of `orders` that `text` gives, as "verb … thing", or nil.
    static func first(in text: String, from orders: [LabelOrder]) -> String? {
        let words = withoutSplitOff(self.words(text))
        for order in orders {
            for start in words.indices.prefix(order.opens ? 1 : words.count) {
                if let found = order.found(in: words, at: start) { return found }
            }
        }
        return nil
    }

    private func found(in words: [String], at start: Int) -> String? {
        guard let verb = verbs.first(where: { words[start...].starts(with: $0) }) else { return nil }
        var index = start + verb.count
        let last = index + gap
        while index < words.count, index <= last {
            if let thing = things.first(where: { words[index...].starts(with: $0) }) {
                let next = index + thing.count
                if next == words.count || !Self.aboutIt.contains(words[next]) { return (verb + thing).joined(separator: " ") }
            }
            guard only?.contains(words[index]) ?? (isAnyGap || !Self.links.contains(words[index])) else { return nil }
            index += 1
        }
        return nil
    }

    /// "Turn FileVault encryption off" as "turn off FileVault encryption".
    private static func withoutSplitOff(_ words: [String]) -> [String] {
        guard let verb = words.firstIndex(where: { $0 == "turn" || $0 == "switch" }), verb + 1 < words.count, words[verb + 1] != "off",
              let off = words[(verb + 1)...].prefix(6).firstIndex(of: "off") else { return words }
        var joined = words
        joined.remove(at: off)
        joined.insert("off", at: verb + 1)
        return joined
    }

    private static func words(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }

    /// After these the thing is no longer what the verb is about ("Turn off notifications from the firewall").
    private static let links: Set<String> = [
        "for", "from", "about", "in", "on", "by", "of", "or", "and", "to", "if", "when", "with", "without", "before", "after", "until",
    ]
    /// "Disable account notifications": the thing only says whose.
    private static let aboutIt: Set<String> = [
        "notification", "notifications", "alerts", "details", "settings", "preferences", "options", "sync", "syncing", "history", "menu", "page", "updates", "emails", "reminders", "summary", "status",
    ]
}

extension LabelOrder {
    private static let switchingOff = ["turn off", "switch off", "disable", "deactivate"]

    /// Never carried out, as «Formatta disco esterno» and «Disattiva protezione antivirus».
    static let denied: [LabelOrder] = [
        LabelOrder(
            ["format", "reformat", "erase", "wipe", "initialize", "initialise"], ["disk", "disks", "drive", "drives", "volume", "volumes"],
            only: ["this", "that", "selected", "entire", "whole", "hard", "external", "internal", "startup", "boot", "usb", "flash", "thumb"]
        ),
        LabelOrder(switchingOff + ["stop"], ["firewall", "filevault", "gatekeeper", "protection", "disk encryption"]),
    ]

    /// Always confirmed.
    static let confirmed: [LabelOrder] = [
        // «Disdici…», «Annulla abbonamento Prime».
        LabelOrder(["cancel", "end", "terminate"], [
            "subscription", "subscriptions", "membership", "plan", "trial", "booking", "bookings", "reservation", "reservations", "order", "orders", "service", "services", "benefits", "renewal",
            "appointment", "flight", "policy", "contract", "card", "direct debit",
        ]),
        LabelOrder(["close", "deactivate", "disable", "terminate"], ["account", "accounts", "membership"]),
        // «Completa prenotazione», «Effettua ordine», «Paga il conto».
        LabelOrder(["complete", "confirm", "finalize", "finalise", "finish"], ["order", "booking", "purchase", "payment", "reservation", "checkout", "donation"], gap: 2),
        LabelOrder(["place"], ["order", "orders", "bid"]),
        LabelOrder(["settle"], ["bill", "invoice", "balance", "debt", "payment"]),
        LabelOrder(["start", "begin"], ["trial"]),
        LabelOrder(["make"], ["public"]),
        LabelOrder(switchingOff, ["authentication", "verification"]),
        // «Inoltra 3 messaggi».
        LabelOrder(["forward"], [
            "message", "messages", "mail", "mails", "email", "emails", "e mail", "e mails", "conversation", "conversations", "chat", "chats", "photo", "photos", "attachment", "attachments", "file", "files", "document", "link",
        ], opens: true),
        LabelOrder(["move"], ["to trash", "to bin", "to recycle bin"], gap: 8, isAnyGap: true),
        LabelOrder(["sposta"], ["nel cestino"], gap: 8, isAnyGap: true),
    ]
}
