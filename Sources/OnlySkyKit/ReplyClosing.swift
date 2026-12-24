// OnlySkyKit — what a written reply leaves open for the owner: a question («Vuoi che aggiunga un titolo?») or a mere offer («Se
// vuoi, aggiungo un titolo»). The models often close a finished task so, without the tool that asks (`TurnEnding.asked`), and the
// owner answers «sì»: words the filter otherwise drops as an approval that nobody asked for.
//
// For `openMicAnswerWindowMs`, with nothing running and nobody else talking, the answer is taken (`Session.replyAnswer`): to a
// question any short sentence, to an offer only a plain yes. It never touches a confirmation: those are clicked.
import Foundation
import OnlySkyContract
import OnlySkyCore

enum ReplyClosing: Equatable, Sendable {
    case question
    case offer

    /// Of `reply`, whole: only its last sentences count, and nothing in quotes (a message that asks something is somebody else's).
    init?(of reply: String) {
        guard let found = Self.closing(of: reply) else { return nil }
        self = found.kind
    }

    /// The end of `reply` from the sentence that leaves something open; nil when nothing does.
    static func text(of reply: String) -> String? {
        closing(of: reply)?.text
    }

    /// A question may be followed by one sentence that explains it («Basta il titolo»).
    private static let lastSentences = 2

    private static func closing(of reply: String) -> (kind: ReplyClosing, text: String)? {
        let last = sentences(of: reply).suffix(lastSentences)
        if let asked = last.first(where: { $0.said.hasSuffix("?") }) { return (.question, String(reply[asked.start...])) }
        if let offered = last.first(where: { isOffer($0.said) }) { return (.offer, String(reply[offered.start...])) }
        return nil
    }

    private static func isOffer(_ sentence: String) -> Bool {
        let words = " \(TextNormalizer.normalize(sentence)) "
        return offers.contains { words.contains(" \($0) ") } || words.hasPrefix(" happy to ")
    }

    private static let offers = [
        "se vuoi", "se preferisci", "se ti serve", "se ti va", "se intendevi", "fammi sapere", "dimmelo", "dimmi se", "basta dirlo", "basta che me lo dici",
        "posso anche", "if you want", "if you d like", "if you like", "if you d rather", "if you prefer", "if you meant", "if you need", "let me know",
        "just say", "just tell me", "just ask", "tell me if", "say the word", "i can also", "i could also", "i d be happy to", "i m happy to", "feel free to",
    ]

    private struct Sentence {
        let start: String.Index
        /// Its words without what is quoted, up to its closing mark.
        var said = ""
    }

    private static let quotes: [Character: Character] = ["«": "»", "“": "”", "\"": "\""]

    private static func sentences(of reply: String) -> [Sentence] {
        var (all, open, quote) = ([Sentence](), Sentence?.none, Character?.none)
        func close() {
            if let sentence = open, sentence.said.contains(where: { $0.isLetter || $0.isNumber }) { all.append(sentence) }
            open = nil
        }
        for index in reply.indices {
            let character = reply[index]
            if let closing = quote {
                if character == closing { quote = nil }
                continue
            }
            if open == nil {
                if character.isWhitespace { continue }
                open = Sentence(start: index)
            }
            if let closing = quotes[character] {
                quote = closing
                continue
            }
            if character.isNewline { close(); continue }
            open?.said.append(character)
            let next = reply.index(after: index)
            // «3.5», «Node.js»: a mark inside a word ends nothing.
            if ".!?…".contains(character), next == reply.endIndex || reply[next].isWhitespace { close() }
        }
        close()
        return all
    }
}

extension Session {
    /// The longest answer to a reply's question that is taken without asking the addressee judge, in words.
    static let maxPlainAnswerWords = 6

    /// `text` answers what the latest reply left open: how it is admitted (the answer to talk is talk); nil: it is judged like any
    /// other sentence. `verdict`: the filter's, which goes first: a command is one whatever was asked.
    func replyAnswer(_ text: String, verdict: OpenMicVerdict, now: Date) -> Admission? {
        guard verdict != .command, verdict != .ignore(.empty), !Conversation.isRefusal(text) else { return nil }
        let last = shared.withLock { state -> TurnNote? in
            guard !Self.turnRunning(state), state.confirmationPending == nil, !peopleTalking(state, now: now) else { return nil }
            return state.memory.recent(now: now).last
        }
        guard let last, let closing = last.closing,
              now.timeIntervalSince(last.endedAt) <= Double(timing.openMicAnswerWindowMs) / 1_000 else { return nil }
        switch closing {
        case .offer:
            guard Conversation.acceptsOffer(text) else { return nil }
        case .question:
            guard TextNormalizer.normalize(text).split(separator: " ").count <= Self.maxPlainAnswerWords, Conversation.saysSomething(text) else { return nil }
        }
        // What was only talk, or a look for it, stays so: nobody in the room turns it into an action with a «sì».
        guard last.route == Self.talkRouteName || !last.isRequest else { return .request }
        // In talk a sentence that may be an order is for the judge: the answer to talk can do nothing.
        return verdict == .likelyCommand ? nil : .talkOrLook
    }

    enum LeftOpen { case byTask, byTalk }

    /// `utterance`, surely said to OnlySky, takes up what the latest reply left open: nobody but the planner, or the responder after
    /// talk, knows what it refers to.
    func takesUpReply(_ utterance: String, now: Date) -> LeftOpen? {
        guard let last = shared.withLock({ $0.memory.recent(now: now).last }), let closing = last.closing,
              now.timeIntervalSince(last.endedAt) <= Double(timing.openMicAnswerWindowMs) / 1_000 else { return nil }
        let accepts = Conversation.acceptsOffer(utterance) || Conversation.isPlainYes(utterance)
        if last.route == Self.talkRouteName { return accepts ? .byTalk : nil }
        return accepts || closing == .question || Conversation.opensWithYes(utterance) ? .byTask : nil
    }
}

extension Conversation {
    /// «Sì», «sì, grazie», «procedi pure», «volentieri» to a mere offer. An «ok» or a «va bene» alone only says that it was read.
    static func acceptsOffer(_ utterance: String) -> Bool {
        var words = plainWords(utterance)
        let saidYes = opensWithYes(utterance)
        while let first = words.first, yes.contains(first) { words.removeFirst() }
        let rest = words.joined(separator: " ")
        return goAheads.contains(rest) || EnglishPhrases.goAheads.contains(rest) || EnglishPhrases.isPleaseDo(rest, in: utterance)
            || (saidYes && (rest.isEmpty || courtesies.contains(rest) || EnglishPhrases.warmth.contains(rest)))
    }

    /// «Sì, aggiungilo». The unaccented «si» only before a pause: «si salva da solo» is no yes; nor is «sure enough…».
    static func opensWithYes(_ utterance: String) -> Bool {
        guard let first = plainWords(utterance).first, yes.contains(first) else { return false }
        return !["si", "sure"].contains(first)
            || utterance.range(of: #"(?i)(^|\W)(sì|(si|sure)(\s+(please|thanks|thank you))?\s*([,.;:!]|$))"#, options: .regularExpression) != nil
    }

    /// Neither a no, nor noise, nor a thank you, nor «capito»: something that can be the answer to a question.
    static func saysSomething(_ utterance: String) -> Bool {
        if isPlainYes(utterance) { return true }
        let filter = OpenMicFilter()
        if case .ignore = filter.judge(utterance, context: OpenMicContext(awaitingAnswer: true)) { return false }
        if filter.judge(utterance, context: OpenMicContext(inConversation: true)) == .ignore(.acknowledgement) { return false }
        let refuses = plainWords(utterance).first.map(["no", "non", "nope", "nah", "not", "don"].contains) ?? false
        return !(refuses && filter.judge(utterance, context: OpenMicContext()) == .ignore(.approvalLike))
    }

    private static func plainWords(_ utterance: String) -> [String] {
        var said = " \(TextNormalizer.normalize(utterance)) "
        for extra in ["only sky", "open sky", "onlysky", "per favore", "per piacere", "grazie"] + EnglishPhrases.courtesies {
            said = said.replacingOccurrences(of: " \(extra) ", with: " ")
        }
        return said.split(separator: " ").map(String.init)
    }

    private static let yes: Set<String> = ["si", "yes", "yeah", "yep", "yup", "sure"]
    private static let courtesies: Set<String> = ["certo", "dai", "ok", "va bene", "perfetto", "assolutamente"]
    private static let goAheads: Set<String> = [
        "procedi", "procedi pure", "vai", "vai pure", "fallo", "fallo pure", "fai pure", "falla", "volentieri", "magari",
    ]
}
