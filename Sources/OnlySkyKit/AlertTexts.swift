// OnlySkyKit — what the standing alerts say (`Session+Alerts`). Written by the Mac from the check, never by the model.
import Foundation
import OnlySkyContract
import OnlySkyCore

extension Messages {
    /// «Ti avviso quando finisce il download.» `timesLeft`: for one that goes off every time.
    static func alertSet(_ check: AlertCheck, purpose: AlertPurpose, timesLeft: Int?, now: Date) -> String {
        let once = alertClause(check, now: now), opener = tr("quando ", "when ")
        let clause = timesLeft != nil && once.hasPrefix(opener) ? tr("ogni volta che ", "every time ") + once.dropFirst(opener.count) : once
        let times = timesLeft.map(alertTimes) ?? ""
        switch purpose {
        case .tell: return tr("Ti avviso \(clause)\(times).", "I’ll tell you \(clause)\(times).")
        case .act: return clause.prefix(1).uppercased() + clause.dropFirst() + tr(" faccio quello che mi hai chiesto\(times).", " I’ll do what you asked\(times).")
        case .timer: return timerName(purpose) + tr(": finisce \(clause).", ": it ends \(clause).")
        case .reminder(let what): return tr("Te lo ricordo \(clause)\(times): ", "I’ll remind you \(clause)\(times): ") + scrub(what, maxLength: 120) + "."
        // Nothing wakes a Mac that sleeps.
        case .wake: return tr("Ti sveglio \(clause), se il Mac non va in stop.", "I’ll wake you \(clause), if the Mac stays awake.")
        }
    }

    static func alertTimes(_ left: Int) -> String { left == 1 ? tr(" (ancora una volta)", " (once more)") : tr(" (fino a \(left) volte)", " (up to \(left) times)") }

    private static func alertClause(_ check: AlertCheck, now: Date) -> String {
        switch check {
        case .textAppears(let text, let app): tr("quando in \(name(app)) compare \(quoted(text))", "when \(quoted(text)) appears in \(name(app))")
        case .textDisappears(let text, let app): tr("quando in \(name(app)) non c'è più \(quoted(text))", "when \(quoted(text)) is gone from \(name(app))")
        case .appOpens(let app): tr("quando si apre \(name(app))", "when \(name(app)) opens")
        case .appQuits(let app): tr("quando si chiude \(name(app))", "when \(name(app)) closes")
        case .downloadFinishes(nil): tr("quando finisce il download", "when the download finishes")
        case .downloadFinishes(let file?): tr("quando finisce il download di \(quoted(file))", "when \(quoted(file)) finishes downloading")
        case .time(let date): alertTime(date, now: now)
        case .sound(let sound): tr("quando sento \(soundName(sound))", "when I hear \(soundName(sound))")
        // Pictures of the screen leave the Mac with nobody asking each time: said beforehand.
        case .screen(let condition, _):
            tr("quando succede questo: \(quoted(condition)) (guardo ogni tanto lo schermo tramite Claude)", "when this happens: \(quoted(condition)) (I look at the screen now and then through Claude)")
        }
    }

    private static func alertTime(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let time = clockTime(date)
        if calendar.isDate(date, inSameDayAs: now) { return tr("alle \(time)", "at \(time)") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return tr("domani alle \(time)", "tomorrow at \(time)")
        }
        let day = date.formatted(Date.FormatStyle(locale: Session.ownerLocale(system: .current)).weekday(.wide).day().month(.wide))
        return tr("\(day) alle \(time)", "on \(day) at \(time)")
    }

    private static func clockTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Session.ownerLocale(system: .current)))
    }

    /// It has happened. `now`, for a Mac that slept, may be long after.
    static func alertHappened(_ check: AlertCheck, purpose: AlertPurpose, words: String, now: Date) -> String {
        if case .time(let date) = check, now.timeIntervalSince(date) >= 60 { return alertPassed(purpose, words: words, at: clockTime(date), now: clockTime(now)) }
        switch purpose {
        case .timer: return tr("\(timerName(purpose)) finito.", "\(timerName(purpose)) done.")
        case .reminder(let what): return tr("Promemoria: ", "Reminder: ") + scrub(what, maxLength: 120) + "."
        case .wake: return tr("Sono le \(clockTime(now)): è ora di svegliarsi.", "It’s \(clockTime(now)): time to wake up.")
        case .tell, .act: break
        }
        return switch check {
        case .textAppears(let text, let app): tr("In \(name(app)) è comparso \(quoted(text)).", "\(quoted(text)) has appeared in \(name(app)).")
        case .textDisappears(let text, let app): tr("In \(name(app)) non c'è più \(quoted(text)).", "\(quoted(text)) is gone from \(name(app)).")
        case .appOpens(let app): tr("Si è aperta l'app \(name(app)).", "\(name(app)) has opened.")
        case .appQuits(let app): tr("L'app \(name(app)) si è chiusa.", "\(name(app)) has closed.")
        case .downloadFinishes(nil): tr("Il download è finito.", "The download has finished.")
        case .downloadFinishes(let file?): tr("Il download di \(quoted(file)) è finito.", "\(quoted(file)) has finished downloading.")
        case .time: tr("Sono le \(clockTime(now)). Mi avevi chiesto: \(quoted(words, 160)).", "It’s \(clockTime(now)). You had asked me: \(quoted(words, 160)).")
        case .sound(let sound): tr("Ho sentito \(soundName(sound)).", "I heard \(soundName(sound)).")
        case .screen(let condition, _): tr("È successo quello che aspettavi: \(quoted(condition)).", "What you were waiting for has happened: \(quoted(condition)).")
        }
    }

    private static func alertPassed(_ purpose: AlertPurpose, words: String, at time: String, now: String) -> String {
        switch purpose {
        case .timer: tr("\(timerName(purpose)) finito alle \(time), adesso sono le \(now).", "\(timerName(purpose)) done at \(time), it’s \(now) now.")
        case .reminder(let what): tr("Promemoria delle \(time), adesso sono le \(now): ", "Reminder for \(time), it’s \(now) now: ") + scrub(what, maxLength: 120) + "."
        case .wake: tr("La sveglia era per le \(time), e sono le \(now).", "Your wake-up call was for \(time), and it’s \(now).")
        case .tell, .act: tr("Sono le \(now), le \(time) sono passate. Mi avevi chiesto: \(quoted(words, 160)).", "It’s \(now), past \(time). You had asked me: \(quoted(words, 160)).")
        }
    }

    /// For the planner of the turn it starts: a fixed sentence, whatever was waited for.
    static var alertNote: String {
        tr("quello che l'utente aspettava è appena successo, l'ha controllato OnlySky: fai adesso solo quello che doveva seguire, senza aspettarlo di nuovo e senza impostare un avviso per questo",
           "what the user was waiting for has just happened, OnlySky has checked it: do now only what was to follow, without waiting for it again and without setting an alert for it")
    }

    /// It was to be done, and for a long time it could not.
    static func alertNotDone(_ words: String, at date: Date? = nil) -> String {
        if let time = date.map(clockTime) {
            return tr("Alle \(time) non ho potuto fare quello che mi avevi chiesto: \(quoted(words, 160)). Dimmelo di nuovo se serve ancora.",
                      "At \(time) I couldn’t do what you had asked: \(quoted(words, 160)). Tell me again if you still need it.")
        }
        return tr("È successo quello che aspettavi, ma non ho potuto fare quello che mi avevi chiesto: \(quoted(words, 160)). Dimmelo di nuovo se serve ancora.",
           "What you were waiting for happened, but I couldn’t do what you had asked: \(quoted(words, 160)). Tell me again if you still need it.")
    }

    /// Its time has come with something else in front than where it was asked (`AlertPlace`).
    static func alertElsewhere(_ words: String) -> String {
        tr("Non l'ho fatto, perché adesso c'è davanti altro rispetto a quando me l'hai chiesto: \(quoted(words, 160)).",
           "I didn’t do it, because what’s in front now isn’t what was there when you asked: \(quoted(words, 160)).")
    }

    static var alertNeedsPlace: String {
        tr("Per farlo dopo devo sapere dove: vai nell'app in cui va fatto e ridimmelo.", "To do it later I need to know where: go to the app it’s for and tell me again.")
    }

    /// Why a click is asked for, each time.
    static var soundAlertAsks: String {
        tr("l'ha fatto partire un suono, che può venire anche da un video", "a sound started it, and that may come from a video too")
    }

    /// Heard near a locked Mac, where nothing is done; it still stands.
    static func alertNotDoneLocked(_ sound: AwaitedSound, words: String) -> String {
        tr("Ho sentito \(soundName(sound)) con il Mac bloccato, e non ho fatto quello che mi avevi chiesto: \(quoted(words, 160)). Lo faccio la prossima volta.",
           "I heard \(soundName(sound)) with the Mac locked, and didn’t do what you had asked: \(quoted(words, 160)). I’ll do it next time.")
    }

    /// It has waited, or looked, long enough.
    static func alertOver(_ words: String) -> String {
        tr("Non è successo, e non aspetto più: \(quoted(words, 160)).", "It hasn’t happened, and I’m not waiting any more: \(quoted(words, 160)).")
    }

    /// It has gone off as many times, or been looked for as long, as it may.
    static func alertUsedUp(_ words: String) -> String {
        tr("Da adesso non lo aspetto più: \(quoted(words, 160)). Dimmelo di nuovo se serve ancora.", "I’m not waiting for it any more: \(quoted(words, 160)). Tell me again if you still need it.")
    }

    static func alertAlreadySo(_ check: AlertCheck, acts: Bool) -> String {
        guard case .screen(let condition, _) = check else { return "" }
        let line = tr("Mi sembra già così: \(quoted(condition)).", "It looks so already: \(quoted(condition)).")
        return acts ? line + tr(" Non ho fatto niente: dimmi se vuoi che lo faccia adesso.", " I haven’t done anything: tell me if you want it done now.") : line
    }

    /// Nothing was set: the sound could not be heard.
    static var soundAlertNeedsListening: String {
        tr("Per sentire un suono mi serve l'ascolto continuo: accendilo e chiedimelo di nuovo.", "To hear a sound I need continuous listening: turn it on and ask me again.")
    }

    /// Set already: it counts again when the listening is back.
    static var soundsNeedListening: String {
        tr("Con l'ascolto spento non sento il suono che aspetti: riaccendilo quando vuoi.", "With listening off I can’t hear the sound you’re waiting for: turn it on again when you like.")
    }

    static var askingForDownloads: String {
        tr("Per vedere quando finisce mi serve la cartella Download: rispondi a macOS, te lo chiede una volta sola.", "To see when it finishes I need the Downloads folder: answer macOS, it asks only once.")
    }

    // MARK: - The ones there are

    static var noAlerts: String { tr("Non c'è nessun avviso.", "There are no alerts.") }

    static func alertList(_ lines: [String]) -> String {
        guard lines.count > 1 else { return tr("Un avviso: ", "One alert: ") + (lines.first ?? "") }
        return tr("\(lines.count) avvisi: ", "\(lines.count) alerts: ") + numbered(lines)
    }

    static func whichAlert(_ lines: [String]) -> String {
        tr("Quale? ", "Which one? ") + numbered(lines) + tr(" Di', per esempio, «annulla il primo avviso».", " Say, for example, “cancel the first alert”.")
    }

    /// `line`: how the alert was listed.
    static func alertRemoved(_ purpose: AlertPurpose, line: String) -> String {
        switch purpose {
        case .timer: timerName(purpose) + tr(" tolto.", " removed.")
        case .wake: tr("Sveglia tolta.", "Wake-up call removed.")
        case .reminder(let what): tr("Promemoria tolto: ", "Reminder removed: ") + scrub(what, maxLength: 120) + "."
        case .tell, .act: tr("Avviso tolto: \(line)", "Alert removed: \(line)")
        }
    }

    /// «Quanto manca?»: each timer, and the seconds it still has.
    static func timeLeft(_ timers: [(purpose: AlertPurpose, seconds: TimeInterval)]) -> String {
        let left = timers.map { (timerName($0.purpose), span(max(1, Int($0.seconds.rounded(.up))))) }
        guard left.count > 1 else { return left.first.map { tr("Al timer \($0.1.hasPrefix("1 ") ? "manca" : "mancano") \($0.1).", "\($0.1) left.") } ?? "" }
        return numbered(left.map { "\($0.0): \($0.1)" })
    }

    /// «Ferma il timer», a moment after it rang.
    static var alertHasRung: String { tr("Ha già suonato: non c'è altro da fermare.", "It has already gone off: there’s nothing left to stop.") }

    static func tooManyAlerts(_ max: Int) -> String {
        tr("Ci sono già \(max) avvisi, di più non ne tengo: toglimene uno, poi chiedimelo di nuovo.", "There are \(max) alerts already, and I keep no more: remove one, then ask me again.")
    }

    static var alertNoDownload: String {
        tr("Adesso non mi sembra che ci sia un download in corso: aspetto il prossimo, per mezz'ora al massimo.", "Nothing seems to be downloading now: I’ll wait for the next download, for half an hour at most.")
    }

    /// For one that is far away.
    static var alertNeedsOpen: String { tr("Vale finché OnlySky resta aperto: se lo chiudi, si perde.", "It holds as long as OnlySky stays open: if you quit it, it’s lost.") }

    /// For one that rings.
    static var alertNeedsSound: String { tr("L'audio del Mac è spento: accendilo, o non mi sentirai.", "The Mac’s sound is off: turn it on, or you won’t hear me.") }
    /// For a wake-up call, with OnlySky's own sounds switched off.
    static var alertNeedsOwnSounds: String {
        tr("I miei suoni sono spenti in Impostazioni › Sicurezza: così non suono.", "My sounds are off in Settings › Safety: like this I won’t ring.")
    }

    /// The app is open already.
    static var alertNextTime: String { tr("Adesso è già aperta: aspetto la prossima volta.", "It’s open already: I’ll wait for the next time.") }

    static func alertsRemoved(_ count: Int) -> String {
        count == 1 ? tr("Ho tolto l'avviso.", "I’ve removed the alert.") : tr("Ho tolto i \(count) avvisi.", "I’ve removed the \(count) alerts.")
    }

    static func alertsRemovedByEscape(_ count: Int) -> String {
        count == 1 ? tr("Ho tolto anche l'avviso.", "I’ve removed the alert too.") : tr("Ho tolto anche i \(count) avvisi.", "I’ve removed the \(count) alerts too.")
    }

    static func alertsGoneWithSettings(_ count: Int) -> String {
        count == 1
            ? tr("Impostazioni cambiate: l'avviso che avevi chiesto non c'è più, chiedimelo di nuovo.", "Settings changed: the alert you had asked for is gone, ask me again.")
            : tr("Impostazioni cambiate: i \(count) avvisi che avevi chiesto non ci sono più, chiedimeli di nuovo.",
                 "Settings changed: the \(count) alerts you had asked for are gone, ask me again.")
    }

    /// The new settings do not allow these.
    static func alertsLostToSettings(_ lines: [String]) -> String {
        tr("Con le nuove impostazioni non posso più aspettare questo: ", "With the new settings I can no longer wait for this: ") + (lines.count == 1 ? lines[0] : numbered(lines))
    }

    // MARK: - Pieces

    /// «Timer di 10 minuti per la pasta»
    private static func timerName(_ purpose: AlertPurpose) -> String {
        guard case .timer(let seconds, let label) = purpose else { return "" }
        return tr("Timer di \(span(seconds))", "Timer for \(span(seconds))") + (label.map { " " + scrub($0, maxLength: 60) } ?? "")
    }

    /// «1 ora e 20 minuti»: the two largest parts of it.
    private static func span(_ seconds: Int) -> String {
        func part(_ count: Int, _ one: String, _ many: String) -> String? { count == 0 ? nil : "\(count) \(count == 1 ? one : many)" }
        let parts = [
            part(seconds / 3_600, tr("ora", "hour"), tr("ore", "hours")), part(seconds % 3_600 / 60, tr("minuto", "minute"), tr("minuti", "minutes")),
            part(seconds % 60, tr("secondo", "second"), tr("secondi", "seconds")),
        ]
        return parts.compactMap(\.self).prefix(2).joined(separator: tr(" e ", " and "))
    }

    private static func numbered(_ lines: [String]) -> String {
        lines.enumerated().map { "\($0.offset + 1). \($0.element.trimmingCharacters(in: ["."]))" }.joined(separator: "; ") + "."
    }

    private static func name(_ app: AlertApp) -> String { scrub(app.name, maxLength: 40) }

    private static func quoted(_ text: String, _ maxLength: Int = 80) -> String {
        let shown = scrub(text, maxLength: maxLength)
        return tr("«\(shown)»", "“\(shown)”")
    }

    private static func soundName(_ sound: AwaitedSound) -> String {
        switch sound {
        case .clap: tr("battere le mani", "a clap")
        case .knock: tr("bussare", "a knock")
        case .doorbell: tr("il campanello", "the doorbell")
        case .phone: tr("il telefono", "the phone")
        case .alarm: tr("una sveglia", "an alarm")
        case .beep: tr("un bip", "a beep")
        case .dog: tr("un cane", "a dog")
        case .cat: tr("un gatto", "a cat")
        case .whistle: tr("un fischio", "a whistle")
        case .fingerSnap: tr("uno schiocco di dita", "a finger snap")
        case .babyCrying: tr("un bambino che piange", "a baby crying")
        case .glassBreaking: tr("un vetro che si rompe", "glass breaking")
        case .carHorn: tr("un clacson", "a car horn")
        }
    }
}
