// The language settings in the app: what a new Mac and an older OnlySky start with, what is stored, and that a change is in force
// before anybody hears of it.
import AppKit
import Foundation
import OnlySkyContract
import OnlySkyKit
import SwiftUI
import Testing
@testable import OnlySkyAppCore

@MainActor
private final class LanguageRig {
    let name = "local.onlysky.tests.language.\(UUID().uuidString)"
    let defaults: UserDefaults
    var used: [AppLanguage] = []

    init() { defaults = UserDefaults(suiteName: name)! }

    func launch(_ preferred: [String]) -> LanguageModel {
        LanguageModel.atLaunch(in: defaults, domain: name, preferred: preferred) { [unowned self] in used.append($0) }
    }

    func stored() -> LanguageSettings { LanguageSettings.load(from: defaults, domain: name) }

    func clean() { defaults.removePersistentDomain(forName: name) }
}

@Suite("Language: launch and choice")
@MainActor
struct LanguageModelTests {
    @Test("A new Mac gets its own language, and follows it from then on", arguments: [
        (["it-IT", "en-US"], AppLanguage.italian), (["en-GB"], .english), (["de-DE", "it-IT"], .english), ([], .english),
    ])
    func newMac(preferred: [String], expected: AppLanguage) {
        let rig = LanguageRig()
        defer { rig.clean() }
        let model = rig.launch(preferred)
        #expect(model.interface == expected)
        #expect(model.settings.chosen == nil)
        #expect(rig.used == [expected])
        // The Mac's language changes: followed at the next launch.
        #expect(rig.launch(["en-US"]).interface == .english)
        #expect(rig.launch(["it-IT"]).interface == .italian)
    }

    @Test("Whoever used OnlySky before keeps Italian, whatever the Mac's language, also at the launches after")
    func olderInstall() {
        let rig = LanguageRig()
        defer { rig.clean() }
        rig.defaults.set("act", forKey: PreferenceKey.mode)
        #expect(rig.launch(["en-US"]).interface == .italian)
        #expect(rig.launch(["en-US"]).settings.chosen == .italian)
        #expect(rig.used == [.italian, .italian])
    }

    @Test("A choice is stored as Kit reads it, and is in force before it is told")
    func choice() {
        let rig = LanguageRig()
        defer { rig.clean() }
        let model = rig.launch(["it-IT"])
        var told: [(AppLanguage, AppLanguage?)] = []
        model.onInterfaceChange = { told.append((model.interface, rig.used.last)) }
        model.choose(.english)
        #expect(rig.stored().chosen == .english)
        #expect(told.count == 1 && told[0] == (.english, .english))
        model.choose(.english)
        #expect(told.count == 1)
        model.choose(nil)
        #expect(rig.stored() == LanguageSettings(chosen: nil))
        #expect(model.interface == .italian && told.count == 2)
        // The language it already is in: nothing to write again.
        model.choose(.italian)
        #expect(rig.stored().chosen == .italian)
        #expect(told.count == 2 && rig.used == [.italian, .english, .italian])
    }

    @Test("What is listened for: told only when it changes, also when it follows the interface")
    func spoken() {
        let rig = LanguageRig()
        defer { rig.clean() }
        let model = rig.launch(["en-US"])
        var heard: [[AppLanguage]] = []
        model.onSpokenChange = { heard.append($0) }
        #expect(model.spoken == [.english])
        model.choose(spoken: .both)
        #expect(rig.stored().spokenChoice == .both)
        model.choose(spoken: .automatic)
        model.choose(.italian)
        model.choose(spoken: .italian)
        #expect(heard == [[.english, .italian], [.english], [.italian]])
        #expect(rig.stored() == LanguageSettings(chosen: .italian, spokenChoice: .italian))
    }

    @Test("Each language is written in its own words, whichever is in force", arguments: AppLanguage.allCases)
    func names(interface: AppLanguage) {
        AppLanguage.$forced.withValue(interface) {
            #expect(AppLanguage.allCases.map { LanguageTexts.name($0) } == ["Italiano", "English"])
            #expect(LanguageTexts.name(SpokenLanguages.both) == "Italiano + English")
            #expect(LanguageTexts.spokenCaption.count <= 120)
        }
    }

    @Test("An open window is in the new language at once")
    func openWindow() {
        let rig = LanguageRig()
        defer { rig.clean() }
        let model = rig.launch(["it-IT"])
        let sample = Sample()
        let host = NSHostingView(rootView: InCurrentLanguage(model, content: sample))
        let italian = AppLanguage.$forced.withValue(.italian) { host.fittingSize }
        AppLanguage.$forced.withValue(.english) {
            model.choose(.english)
            host.layoutSubtreeIfNeeded()
            #expect(host.fittingSize == NSHostingView(rootView: sample).fittingSize)
            #expect(host.fittingSize.width > italian.width)
        }
    }

    private struct Sample: View {
        var body: some View { Text(tr("Ciao", "A much longer text than the other")) }
    }
}
