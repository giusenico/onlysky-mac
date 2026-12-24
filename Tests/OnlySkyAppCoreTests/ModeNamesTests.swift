// The two modes as the owner reads them: «Guida» (OnlySky points and explains, touches nothing; it was
// «dry-run») and «Azione» (it clicks and types; it was «agisci»). Internal names, preference keys and stored
// values are unchanged.
import Foundation
import OnlySkyContract
import OnlySkyPlatform
import Testing
@testable import OnlySkyAppCore

@Suite("Mode names: «Guida» and «Azione»")
@MainActor
struct ModeNamesTests {
    @Test("The names, the menu and settings options, the state line and the bar's note")
    func names() {
        #expect(ModeDisplay.name(of: .dryRun) == "Guida")
        #expect(ModeDisplay.name(of: .act) == "Azione")
        #expect(ItalianText.modeName(.dryRun) == "Guida")
        #expect(ItalianText.modeName(.act) == "Azione")
        #expect(ModeTexts.menuTitle(.dryRun) == "Guida — indica dove cliccare, non tocca nulla")
        #expect(ModeTexts.menuTitle(.act) == "Azione — muove il puntatore, clicca e scrive davvero")
        #expect(SettingsTexts.dryRunOption == "Guida — indica dove cliccare, non tocca nulla")
        #expect(SettingsTexts.actOption == "Azione — muove il tuo puntatore, clicca, scrive e preme tasti")
        #expect(SettingsTexts.rememberAct == "Ricorda «Azione» al prossimo avvio")
        #expect(SettingsTexts.rememberCaption == "Senza «Ricorda», OnlySky riparte in Guida a ogni avvio.")
        #expect(StatusMenuLines.state(.idle, mode: .dryRun) == "OnlySky — pronto · Guida")
        #expect(StatusMenuLines.state(.idle, mode: .act) == "OnlySky — pronto")
        #expect(BarReducer.dryRunNote == "Guida: non tocco nulla")
        #expect(SessionCoordinator.actActivatedNotice == "Modalità Azione attiva")
    }

    @Test("The one-time explanation before «Azione»")
    func explanation() {
        #expect(ModeTexts.explanationTitle == "Passare ad «Azione»?")
        #expect(ModeTexts.explanationBody.hasPrefix("In modalità «Azione» OnlySky usa il Mac al tuo posto: muove il tuo puntatore, clicca, scrive e preme tasti"))
        #expect(ModeTexts.explanationBody.contains("Un tuo clic o un tuo tasto sospende il compito"))
        #expect(ModeTexts.explanationBody.contains("«lascia stare, apri Spotify»"))
        #expect(!ModeTexts.explanationBody.contains("se usi mouse o tastiera"))
        #expect(ModeTexts.explanationBody.contains("• Al prossimo avvio torna in Guida, a meno che tu non scelga «Ricorda» nelle impostazioni."))
        #expect(ModeTexts.stayButton == "Resta in Guida")
        #expect(ModeTexts.activateButton == "Attiva «Azione»")
    }

    @Test("Onboarding: starts in «Guida»; the try-it box is «Prova in Guida»")
    func onboarding() {
        #expect(ModeTexts.onboardingIntro
            == "Parla o scrivi a OnlySky: per chiedergli qualcosa, fare due chiacchiere o fargli usare il Mac. Puoi cambiare idea mentre lavora. "
            + "Si parte in Guida: indica dove cliccare, senza toccare nulla. In Azione muove il tuo puntatore, clicca e scrive.")
        #expect(ModeTexts.onboardingTryTitle == "Prova in Guida")
    }

    @Test("No text the owner reads still says «dry-run» or «agisci»")
    func noOldNames() {
        let shown: [String] = [
            ModeDisplay.name(of: .dryRun), ModeDisplay.name(of: .act),
            ItalianText.modeName(.dryRun), ItalianText.modeName(.act),
            ModeTexts.menuTitle(.dryRun), ModeTexts.menuTitle(.act),
            SettingsTexts.dryRunOption, SettingsTexts.actOption, SettingsTexts.rememberAct, SettingsTexts.rememberCaption,
            StatusMenuLines.state(.listening, mode: .dryRun), BarReducer.dryRunNote, SessionCoordinator.actActivatedNotice,
            ModeTexts.explanationTitle, ModeTexts.explanationBody, ModeTexts.stayButton, ModeTexts.activateButton,
            ModeTexts.onboardingIntro, ModeTexts.onboardingTryTitle,
            ModeDisplay(running: .dryRun, desired: .act, waitingForBackgroundTask: true).pendingTitle(for: .act) ?? "",
            ModeDisplay(running: .act, desired: .dryRun, waitingForBackgroundTask: false).pendingTitle(for: .dryRun) ?? "",
        ]
        for text in shown {
            #expect(text.range(of: "dry-run", options: .caseInsensitive) == nil, "\(text)")
            #expect(text.range(of: "agisci", options: .caseInsensitive) == nil, "\(text)")
        }
    }
}

/// What the owner reads is true now.
@Suite("Texts: chat, change of mind, what goes to Claude, the real pointer")
@MainActor
struct CurrentTextsTests {
    @Test("The menu: a request or a question; the listening hint says what the open microphone is for")
    func menu() {
        #expect(StatusMenuLabels.commandPlaceholder == "Scrivi una richiesta o una domanda e premi Invio")
        #expect(StatusMenuLabels.continuousListeningHint
            == "Microfono sempre aperto: parla con OnlySky quando vuoi, senza premere tasti")
    }

    @Test("The permissions: the microphone also stays open in continuous listening; the screen goes to Claude when a request needs it")
    func permissions() {
        func purpose(_ kind: PermissionKind) -> String { PermissionRow(kind: kind, state: .granted).purpose }
        #expect(purpose(.microphone) == "Per ascoltarti mentre tieni premuto il tasto per parlare, o sempre se attivi l'ascolto continuo.")
        #expect(purpose(.screenRecording)
            == "Per guardare lo schermo quando una richiesta lo richiede (l'immagine va a Claude) e capire quando si è fermato dopo un'azione.")
        #expect(purpose(.accessibility)
            == "Per leggere i pulsanti dell'app in primo piano, muovere il puntatore, cliccare, scrivere e sentire il tasto per parlare.")
    }

    @Test("Without the API key: no chat")
    func apiKey() {
        #expect(SettingsTexts.apiKeyCaption.contains("niente chat"))
    }
}
