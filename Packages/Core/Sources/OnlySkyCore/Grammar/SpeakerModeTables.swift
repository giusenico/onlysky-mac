// OnlySkyCore — the phrases that say who may command, normalised. Built from their pieces, so that every form of one
// phrase ("ascolta", "devi ascoltare", "non ascoltare più") takes the same people.
//
// Left out on purpose: «rispondi a tutti» is Mail's own command, «non rispondere agli altri» may be about messages, «dai retta a
// tutti» is a reproach, «ignora gli altri» may be about files, «gli altri non possono parlare» about people.
import Foundation

enum SpeakerModeTables {
    static let onlyOwner = Set(Italian.onlyOwner + withLostApostrophes(English.onlyOwner))
    static let everyone = Set(Italian.everyone + withLostApostrophes(English.everyone))

    /// Speech recognition writes "dont", "cant", "id like" as often as not.
    private static func withLostApostrophes(_ phrases: [String]) -> [String] {
        phrases + phrases.compactMap { phrase in
            let lost = [("don t", "dont"), ("can t", "cant"), ("mustn t", "mustnt"), ("i d like", "id like")].reduce(" \(phrase) ") { $0.replacingOccurrences(of: " \($1.0) ", with: " \($1.1) ") }
            return lost == " \(phrase) " ? nil : String(lost.dropFirst().dropLast())
        }
    }

    // MARK: Around the phrase

    /// Before it. Not "e", "poi", "quindi": "e gli altri possono darti comandi" asks, or goes on from something else.
    static let leads: Set<String> = plainLeads.union(stops).union(each(Array(stops), Array(joiners)))
    /// "Basta, ascolta solo me", "fermati e…": the session has already stopped. Not "annulla", which is Undo when nothing runs.
    static let stops: Set<String> = GrammarTables.stopWords.union(GrammarTables.stopPhrases)
    /// "Sì" as it is written: "si" is a pronoun ("si ascolta solo me").
    static let yes = "sì"
    private static let plainLeads: Set<String> = Set(OpenMicTables.requestPrefixes.filter { prefix in
        [.soft, .polite, .named, .greeting].contains(prefix.kind) && !EverydayTables.sequels.contains(prefix.words[0]) && prefix.words != ["quindi"]
    }.map { $0.words.joined(separator: " ") }).union(["anzi", "tu", "mi raccomando", yes, "yes"])
    /// After it.
    static let trails: Set<String> = Set((GrammarTables.trailingFillers + OpenMicTables.stopListeningLeading).map { $0.joined(separator: " ") })
        .union(["dai", "grazie mille", "mi raccomando"])
    /// The same choice, said again in fewer words.
    static let ownerTails: Set<String> = [
        "e basta", "nessun altro", "e nessun altro", "non gli altri", "e non gli altri", "non tutti", "solo io", "and no one else", "and nobody else", "not the others",
    ]
    static let everyoneTails: Set<String> = [
        "anche gli altri", "e anche gli altri", "non solo me", "e non solo me", "non solo io", "e non solo io", "not only me", "not just me",
    ]
    /// Between two phrases that say the same.
    static let joiners: Set<String> = ["e", "ed", "and"]
    /// A pause may come before these inside a phrase ("ascolta me, non gli altri"); before any other word it splits it ("ascolta, tutti").
    static let afterPause: Set<String> = joiners.union(["non", "nessun", "not"])

    /// Ignored wherever they stand. Not "un attimo": "ascolta un attimo solo me" asks for attention. No other time: "da domani" is not now.
    static let times: [[String]] = OpenMicTables.longestFirst(
        each(["da ora", "d ora", "da adesso", "da questo momento", "da qui", "da oggi"], ["in poi", "in avanti"])
            + ["da ora", "da adesso", "da questo momento", "da oggi", "ora", "adesso", "subito", "per ora", "per adesso", "per il momento", "di nuovo"]
            + ["from now on", "from now", "starting now", "as of now", "right now", "for now", "now", "again"]
    )

    // MARK: - Pieces

    /// Every choice of one piece from each list, in order; an empty piece is left out.
    private static func each(_ lists: [String]...) -> [String] {
        lists.reduce([""]) { starts, pieces in
            starts.flatMap { start in pieces.map { start.isEmpty ? $0 : $0.isEmpty ? start : start + " " + $0 } }
        }
    }

    /// A verb of listening or obeying, and how it names the people.
    private struct Verb {
        /// Imperative and infinitive; in English base form and "-ing".
        let order: String
        let other: String
        /// After "voglio che". Alone only where the form is not somebody else's ("tu risponda").
        var wished: [String] = []
        /// "Comandi", "retta": between the verb and the people.
        var objects = [""]
        let me: [String]
        /// Whom not to listen to, and whom to listen to as well. Empty: with this verb the phrase means something else.
        var others: [String] = []
        var all: [String] = []
    }

    // MARK: Italian

    private enum Italian {
        static let only = ["solo", "soltanto", "solamente", "unicamente", "esclusivamente", "sempre solo", "sempre e solo", "solo e soltanto", "solo ed esclusivamente"]
        /// Alone, after "a", after "da".
        static let people = [
            ("gli altri", "agli altri", "dagli altri"), ("altri", "ad altri", "da altri"), ("tutti gli altri", "a tutti gli altri", "da tutti gli altri"),
            ("le altre persone", "alle altre persone", "dalle altre persone"), ("altre persone", "ad altre persone", "da altre persone"),
            ("le altre voci", "alle altre voci", "dalle altre voci"), ("altre voci", "ad altre voci", "da altre voci"),
        ]
        static let nobodyElse = ["nessun altro", "nessun altra persona"] + each(["nessuno"], ["tranne", "eccetto", "a parte", "oltre", "oltre a", "all infuori di"], ["me"])
        static let everybody = ["tutti", "tutti quanti", "chiunque", "chiunque parli"]
        /// Not "ordini": "segui solo i miei ordini" may be about a shop.
        static let myCommands = ["i miei comandi"]
        static let theirCommands = each(["i comandi", "comandi"], ["degli altri", "di altri", "delle altre persone", "di altre persone", "di nessun altro"])
        static let allCommands = each(["i comandi"], ["di tutti", "di chiunque"]) + each(["anche i comandi"], ["degli altri", "delle altre persone"])
        static func also(_ people: [String]) -> [String] { each(["anche", "pure"], people) }

        static let verbs: [Verb] = {
            let to = ["a me", "alla mia voce", "ai miei comandi", "ai miei ordini"]
            let others = people.map(\.0) + nobodyElse
            let toOthers = people.map(\.1) + each(["a"], nobodyElse)
            let fromOthers = people.map(\.2) + each(["da"], nobodyElse)
            let toAll = each(["", "pure"], ["a"], everybody) + also(people.map(\.1))
            let fromAll = each(["", "pure"], ["da"], everybody) + also(people.map(\.2))
            return [
                Verb(order: "ascolta", other: "ascoltare", wished: ["ascolti", "tu ascolti", "ascoltassi", "tu ascoltassi"],
                     me: ["me", "la mia voce"] + myCommands, others: others + theirCommands,
                     all: each(["", "pure"], everybody) + ["tutte le persone", "tutte le voci"] + also(people.map(\.0)) + allCommands),
                Verb(order: "rispondi", other: "rispondere", wished: ["rispondi", "tu risponda", "rispondessi", "tu rispondessi"], me: to),
                Verb(order: "obbedisci", other: "obbedire", me: to, others: toOthers, all: toAll),
                Verb(order: "ubbidisci", other: "ubbidire", me: to, others: toOthers, all: toAll),
                Verb(order: "dai", other: "dare", objects: ["retta"], me: to, others: toOthers),
                Verb(order: "da", other: "dar", objects: ["retta"], me: to, others: toOthers),
                Verb(order: "accetta", other: "accettare", wished: ["accetti", "tu accetti", "accettassi", "tu accettassi"],
                     objects: ["comandi", "ordini"], me: ["da me"], others: fromOthers, all: fromAll),
                Verb(order: "prendi", other: "prendere", objects: ["comandi", "ordini"], me: ["da me"], others: fromOthers, all: fromAll),
            ] + [("accetta", "accettare"), ("esegui", "eseguire"), ("segui", "seguire")].map {
                Verb(order: $0.0, other: $0.1, me: myCommands, others: theirCommands, all: allCommands)
            }
        }()

        static func orders(_ verb: Verb) -> [String] {
            [verb.order] + each(["devi"], [verb.other]) + each(["torna", "ricomincia", "continua"], ["a", "ad"], [verb.other])
        }
        static func bans(_ verb: Verb) -> [String] {
            each(["non", "non devi", "non devi piu", "smetti di", "smettila di"], [verb.other]) + each(["non", "non devi"], [verb.other], ["piu"])
        }
        static func onlyMe(_ heads: [String], _ verb: Verb) -> [String] {
            each(heads, verb.objects, only, verb.me) + each(heads, only, verb.objects, verb.me)
        }

        static let wishes = ["voglio che", "vorrei che"]
        static let refusals = ["non voglio che", "non voglio piu che"]
        static let given = ["comandi", "ordini", "dei comandi", "degli ordini", "istruzioni"]
        /// What is done to OnlySky, with "ti" after the verb ("possono darti comandi") and before it ("ti possono dare comandi").
        static func can(_ verb: [String], _ more: [String] = [""]) -> [String] {
            return each(verb, more, each(["darti"], given) + ["comandarti", "parlarti", "parlare con te", "usarti"])
                + each(["ti"], verb, more, each(["dare"], given) + ["comandare", "parlare", "usare"])
        }

        static let onlyOwner: [String] = {
            let several = people.map(\.0)
            let cannot = each(["non"], can(["possono", "devono"], ["", "piu"]))
            return verbs.flatMap { verb in
                let heads = orders(verb) + each(wishes, verb.wished)
                return onlyMe(heads, verb) + each(bans(verb) + each(refusals, verb.wished), verb.objects, verb.others)
                    // With "non" in front the end would belong to the ban ("non ascoltare me e nessun altro").
                    + each(heads, verb.objects, verb.me, ["e basta", "e nessun altro", "nessun altro", "non gli altri", "e non gli altri"])
            }
                + each(several, cannot) + each(cannot, several)
                + each(nobodyElse, can(["puo", "deve"], ["", "piu"])) + each(["non"], can(["puo", "deve"], ["", "piu"]), nobodyElse)
                + each(only, ["io"], can(["posso"]))
                // Only commands: "non voglio che gli altri ti parlino" is said to a person.
                + each(refusals, several, ["ti diano", "possano darti"], given) + each(refusals, nobodyElse, ["ti dia", "possa darti"], given)
                + each(["voglio che"], several, ["non ti diano", "non possano darti"], given)
        }()

        static let everyone: [String] = {
            let several = ["tutti", "tutti quanti"] + also(people.map(\.0))
            let one = ["chiunque"]
            return verbs.flatMap { verb in onlyMe(bans(verb), verb) + each(orders(verb), verb.objects, verb.all) }
                // "Possono darti comandi gli altri", with no "anche", is how it is asked.
                + each(several + people.map(\.0), can(["possono"])) + each(can(["possono"]), several)
                + each(one, can(["puo"])) + each(can(["puo"]), one)
                + each(several, ["possono parlare"]) + each(["possono parlare"], several)
                // A wish lets everybody in only in these words.
                + ["voglio che ascolti tutti", "voglio che ascolti anche gli altri", "voglio che anche gli altri possano darti comandi"]
        }()
    }

    // MARK: English

    private enum English {
        static let only = ["only", "exclusively", "solely"]
        static let others = ["others", "the others", "other people", "other voices"]
        static let butMe = ["but me", "except me", "except for me", "other than me", "apart from me"]
        static let anyoneElse = ["anyone else", "anybody else", "everyone else", "everybody else"] + each(["anyone", "anybody"], butMe)
        static let nobodyElse = ["no one else", "nobody else"] + each(["no one", "nobody"], butMe)
        static let everybody = ["everyone", "everybody", "anyone", "anybody"]
        static let whoever = ["whoever speaks", "whoever is speaking", "whoever talks", "whoever is talking", "anyone who speaks", "anyone who talks"]
        static let too = ["too", "as well"]

        static let verbs: [Verb] = {
            func verb(_ order: String, _ other: String, objects: [String] = [""], _ preposition: String, me: [String]) -> Verb {
                Verb(order: order, other: other, objects: objects, me: each([preposition], me), others: each([preposition], others + anyoneElse),
                     all: each([preposition], everybody + (order == "listen" ? whoever : [])) + each([preposition], others, too))
            }
            return [
                verb("listen", "listening", "to", me: ["me", "my voice", "my commands", "my orders"]),
                verb("obey", "obeying", "", me: ["me", "my commands", "my orders"]),
                verb("take", "taking", objects: ["commands", "orders"], "from", me: ["me"]),
                verb("accept", "accepting", objects: ["commands", "orders"], "from", me: ["me"]),
                Verb(order: "accept", other: "accepting", me: ["my commands"]),
                Verb(order: "follow", other: "following", me: ["my commands"]),
                Verb(order: "respond", other: "responding", me: ["to me", "to my voice"]),
                Verb(order: "answer", other: "answering", me: ["to me", "to my voice"]),
            ]
        }()

        static let must = ["", "you must", "you have to", "you need to"]
        static let mustNot = ["don t", "do not", "you must not", "you mustn t"]
        static let wishes = ["i want you to", "i d like you to", "i would like you to"]
        static let refusals = ["i don t want you to", "i do not want you to"]
        static let again = ["keep", "start", "go back to"]
        static func orders(_ verb: Verb) -> [String] { each(must, [verb.order]) + each(again, [verb.other]) }
        static func bans(_ verb: Verb) -> [String] { each(mustNot, [verb.order]) + each(["stop"], [verb.other]) }

        /// "Listen only to me", "only listen to me", "listen to me only".
        static func onlyMe(_ before: [String], _ form: String, _ verb: Verb) -> [String] {
            each(before, [form], verb.objects, only, verb.me) + each(before, only, [form], verb.objects, verb.me) + each(before, [form], verb.objects, verb.me, only)
        }

        static let acts = ["give you commands", "give you orders", "give you instructions", "command you", "talk to you", "speak to you", "use you"]

        static let onlyOwner: [String] = verbs.flatMap { verb in
            onlyMe(must + wishes, verb.order, verb) + onlyMe(again, verb.other, verb)
                + each(orders(verb) + each(wishes, [verb.order]), verb.objects, verb.me, ["and no one else", "and nobody else", "not the others", "and not the others"])
                + each(bans(verb) + each(refusals, [verb.order]), verb.objects, verb.others, ["", "anymore", "any more"])
        }
            + each(others + ["everyone else", "everybody else"], ["can t", "cannot", "can not", "may not", "must not", "mustn t"], acts, ["", "anymore", "any more"])
            + each(nobodyElse, ["can", "may"], acts) + each(["only i"], ["can", "may"], acts)
            + each(["listen to", "obey"], each(["no one", "nobody"], butMe))
            // "Listen to just me"; "just listen to me" only asks for attention, and "ignore everyone else" may be about files.
            + each(["", "always"], ["listen to just me", "listen to just my voice", "obey just me", "take commands from just me", "take orders from just me"])
            + each(["ignore"], ["everyone", "everybody", "anyone", "anybody"], butMe)
            + each(["don t let", "do not let", "never let"], others + anyoneElse, acts)
            + each(["i don t want", "i do not want"], others + anyoneElse, ["to give you"], ["commands", "orders", "instructions"])

        static let everyone: [String] = verbs.flatMap { verb in
            onlyMe(mustNot, verb.order, verb) + onlyMe(["stop"], verb.other, verb) + each(orders(verb), verb.objects, verb.all)
        }
            + each(everybody, ["can", "may"], acts) + each(others, ["can", "may"], acts, [""] + too)
            + each(["let"], everybody, acts) + each(["let"], others, acts, too)
            + each(["everyone", "everybody"], ["can", "may"], ["talk", "speak"]) + each(others, ["can", "may"], ["talk", "speak"], too)
    }
}
