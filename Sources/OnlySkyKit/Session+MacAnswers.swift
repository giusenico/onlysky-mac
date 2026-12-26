// OnlySkyKit — «che ore sono?», «quanta batteria ho?»: answered from the Mac itself, with no model, at rest and beside a task. They are replies like
// any other: spoken, journaled and remembered as talk.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyPlatform

/// What the Mac knows by itself.
struct MacFacts: Sendable {
    /// With the time zone of the moment.
    var calendar: @Sendable () -> Calendar
    var battery: @Sendable () -> MacBattery?

    static let live = MacFacts(calendar: { .current }, battery: { MacBattery.read() })
}

extension Session {
    /// Nil when `utterance` asks something else, or the Mac does not say.
    func macAnswer(_ utterance: String) -> String? {
        guard let facts = deps.macFacts, let question = MacQuestion(utterance), !AlertPhrases.isForLater(utterance) else { return nil }
        switch question {
        case .time: return Messages.time(timing.now(), in: facts.calendar(), locale: Self.ownerLocale(system: .current))
        case .day: return Messages.day(timing.now(), in: facts.calendar(), locale: Self.ownerLocale(system: .current))
        case .battery: return facts.battery().map(Messages.battery)
        case .charging: return facts.battery().map(Messages.charging)
        }
    }
}

extension Messages {
    static func time(_ date: Date, in calendar: Calendar, locale: Locale) -> String {
        let time = shown(date, in: calendar, locale: locale) { $0.hour().minute() }
        // «Sono le 9:05», not «le 09:05»; «è l'1:05».
        let italian = time.hasPrefix("0") && !time.hasPrefix("00") ? String(time.dropFirst()) : time
        return tr(calendar.component(.hour, from: date) == 1 ? "È l'\(italian)." : "Sono le \(italian).", "It’s \(time).")
    }

    static func day(_ date: Date, in calendar: Calendar, locale: Locale) -> String {
        let day = shown(date, in: calendar, locale: locale) { $0.weekday(.wide).day().month(.wide).year() }
        return tr("Oggi è \(day).", "Today is \(day).")
    }

    private static func shown(_ date: Date, in calendar: Calendar, locale: Locale, _ fields: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        date.formatted(fields(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)))
    }

    static func battery(_ battery: MacBattery) -> String {
        guard let percent = battery.percent else { return noBattery }
        if battery.isCharging { return tr("La batteria è al \(percent)%, in carica.", "The battery is at \(percent)%, charging.") }
        return battery.isPluggedIn ? tr("La batteria è al \(percent)%, collegata alla corrente.", "The battery is at \(percent)%, plugged in.")
            : tr("La batteria è al \(percent)%.", "The battery is at \(percent)%.")
    }

    static func charging(_ battery: MacBattery) -> String {
        guard let percent = battery.percent else { return noBattery }
        if battery.isCharging { return tr("Sì, il Mac è in carica: la batteria è al \(percent)%.", "Yes, the Mac is charging: the battery is at \(percent)%.") }
        return battery.isPluggedIn ? tr("Il Mac è collegato alla corrente ma non sta caricando: la batteria è al \(percent)%.", "The Mac is plugged in but not charging: the battery is at \(percent)%.")
            : tr("No, il Mac non è in carica: la batteria è al \(percent)%.", "No, the Mac isn’t charging: the battery is at \(percent)%.")
    }

    private static var noBattery: String { tr("Questo Mac non ha una batteria: è collegato alla corrente.", "This Mac has no battery: it is plugged in.") }
}
