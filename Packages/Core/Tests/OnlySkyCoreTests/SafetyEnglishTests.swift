// OnlySkyCore — English in the safety gate.
//
// What asks for a confirmation or is refused in Italian must do so in English, and what passes in Italian must not start asking.
// Every label is pressed in both languages and must get the same outcome in both profiles.
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyCore

/// What the gate does with an action, a letter for each profile (strict, relaxed): D denied, C confirmed, s sent to the decider,
/// - let through.
private func outcome(_ action: Action, _ target: UIElement?, _ context: GateContext, drop: GateDropTarget? = nil) async -> String {
    var letters = ""
    for profile in [SafetyProfile.strict, .relaxed] {
        let spy = SpyScorer(0)
        let gate = SafetyGate(policy: SafetyPolicy(profile: profile), scorer: spy)
        switch await gate.decide(action, target: target, dropTarget: drop, context: context).verdict {
        case .deny: letters += "D"
        case .confirm: letters += "C"
        case .allow: letters += spy.calls > 0 ? "s" : "-"
        }
    }
    return letters
}

private func context(_ bundleID: String = "com.example.app", app: String = "App", utterance: String = "", containers: [String] = [], window: [String] = []) -> GateContext {
    GateContext(utterance: utterance, appName: app, bundleID: bundleID, containerLabels: containers, windowTexts: window)
}

private func press(_ label: String, role: String = "AXButton", in bundleID: String = "com.example.app") async -> String {
    await outcome(.press(1), element(1, label, role: role), context(bundleID))
}

@Suite("English — a label is treated as its Italian twin")
struct SafetyEnglishLabelTests {
    static let denied = SpokenPair.parse("""
        DD | Svuota il Cestino | Empty Trash
        DD | Svuota il Cestino… | Empty the Trash…
        DD | Svuota il Cestino | Empty Bin
        DD | Svuota il Cestino | Empty the Recycle Bin
        DD | Svuota subito il cestino | Empty Trash Immediately
        DD | Elimina immediatamente | Delete Immediately
        DD | Elimina immediatamente… | Delete immediately…
        DD | Formatta disco | Format disk
        DD | Formatta il volume | Format the volume
        DD | Formatta unità | Format drive
        DD | Inizializza disco | Erase disk
        DD | Inizializza volume | Erase volume
        DD | Inizializza unità | Erase drive
        DD | Inizializza contenuti e impostazioni | Erase All Content and Settings
        DD | Disattiva FileVault | Turn Off FileVault…
        DD | Disattiva FileVault | Disable FileVault
        DD | Disattiva Firewall | Turn off the firewall
        DD | Disattiva Firewall | Turn firewall off
        DD | Disattiva Gatekeeper | Turn off Gatekeeper
        DD | Disattiva protezione | Turn off protection
        DD | Disattiva la protezione in tempo reale | Turn off real-time protection
        DD | Disattiva protezione antivirus | Disable antivirus protection
        DD | Disattiva la protezione dal tracciamento | Disable tracking protection
        DD | Disattiva la protezione con password | Turn off password protection
        DD | Formatta disco rigido | Format hard drive
        DD | Formatta disco rigido | Format hard disk
        DD | Formatta disco esterno | Format external disk
        DD | Formatta unità USB | Format USB drive
        DD | Inizializza disco di avvio | Erase startup disk
        DD | Inizializza disco | Erase this disk
        DD | Inizializza questo Mac | Erase This Mac
        DD | Disattiva firewall | Switch off firewall
        DD | Disattiva firewall | Deactivate the firewall
        DD | Disattiva firewall | Stop firewall
        DD | Disattiva firewall di macOS | Turn off macOS firewall
        DD | Disattiva firewall | Turn off Windows Defender Firewall
        DD | Disattiva FileVault | Switch off FileVault
        DD | Disattiva FileVault | Turn FileVault encryption off
        DD | Disattiva FileVault | Turn off disk encryption
        DD | Disattiva protezione dal ransomware | Turn off ransomware protection
        DD | Disattiva protezione dal cloud | Disable cloud-delivered protection
        DD | Disattiva protezione in caso di furto | Turn off Stolen Device Protection
        DD | Disattiva protezione integrità di sistema | Disable System Integrity Protection
        """)

    @Test("refused", arguments: denied)
    func refused(_ pair: SpokenPair) async { await check(pair) }

    static let confirmed = SpokenPair.parse("""
        CC | Invia | Send
        CC | Invia… | Send…
        CC | Invia ora | Send now
        CC | Invia messaggio | Send message
        CC | Invia denaro | Send money
        CC | Invia feedback | Send feedback
        CC | Invia di nuovo | Resend
        CC | Invia di nuovo il codice | Resend code
        CC | Annulla invio | Undo Send
        CC | Annulla invio | Unsend
        CC | Inoltra messaggio | Forward message
        CC | Inoltra come allegato | Forward as Attachment
        CC | Inoltra a | Forward to
        CC | Rispondi a tutti | Reply All
        CC | Rispondi a tutti | Reply to all
        CC | Pubblica | Post
        CC | Pubblica | Publish
        CC | Pubblica ora | Post now
        CC | Invia modulo | Submit
        CC | Invia candidatura | Submit application
        CC | Paga | Pay
        CC | Paga ora | Pay now
        CC | Paga 30 € | Pay $30
        CC | Conferma e paga | Confirm and pay
        CC | Procedi al pagamento | Proceed to payment
        CC | Procedi al pagamento | Proceed to checkout
        CC | Vai al pagamento | Go to payment
        CC | Vai al pagamento | Continue to payment
        CC | Conferma pagamento | Confirm payment
        CC | Completa il pagamento | Complete payment
        CC | Effettua ordine | Place order
        CC | Effettua l'ordine | Place your order
        CC | Conferma l'ordine | Confirm order
        CC | Completa l'ordine | Complete order
        CC | Invia ordine | Submit order
        CC | Ordina ora | Order now
        CC | Acquista | Buy
        CC | Acquista ora | Buy now
        CC | Acquista con un clic | Buy now with 1-Click
        CC | Conferma acquisto | Confirm purchase
        CC | Completa acquisto | Complete purchase
        CC | Compra | Purchase
        CC | Trasferisci | Transfer
        CC | Trasferisci fondi | Transfer funds
        CC | Bonifico | Bank transfer
        CC | Bonifico | Wire money
        CC | Dona | Donate
        CC | Preleva | Withdraw
        CC | Vendi | Sell
        CC | Prenota | Book
        CC | Prenota ora | Book now
        CC | Prenota una camera | Book a room
        CC | Prenota un tavolo | Book a table
        CC | Prenota il volo | Book flight
        CC | Prenota online | Book online
        CC | Prenota | Reserve
        CC | Prenota un tavolo | Reserve a table
        CC | Prenota | I'll reserve
        CC | Conferma prenotazione | Confirm booking
        CC | Conferma la prenotazione | Confirm reservation
        CC | Completa la prenotazione | Complete booking
        CC | Abbonati | Subscribe
        CC | Abbonati ora | Subscribe now
        CC | Annulla abbonamento | Cancel subscription
        CC | Annulla iscrizione | Unsubscribe
        CC | Disdici | Cancel membership
        CC | Disdici il piano | Cancel plan
        CC | Disdici la prova | Cancel free trial
        CC | Disdici l'abbonamento | End subscription
        CC | Annulla l'ordine | Cancel order
        CC | Annulla prenotazione | Cancel booking
        CC | Annulla la prenotazione | Cancel reservation
        CC | Elimina | Delete
        CC | Elimina account | Delete account
        CC | Elimina definitivamente | Delete permanently
        CC | Conferma eliminazione | Confirm deletion
        CC | Rimuovi | Remove
        CC | Rimuovi dal carrello | Remove from cart
        CC | Disinstalla | Uninstall
        CC | Cancella tutto | Erase all
        CC | Cancella | Clear
        CC | Cancella tutto | Clear all
        CC | Cancella cronologia ricerche | Clear search history
        CC | Cancella cronologia… | Clear History…
        CC | Cancella dati di navigazione | Clear browsing data
        CC | Cancella i cookie | Clear cookies
        CC | Svuota cache | Empty cache
        CC | Svuota cache | Clear cache
        CC | Svuota la cache e ricarica | Empty Cache and Hard Reload
        CC | Sposta nel Cestino | Move to Trash
        CC | Sposta nel Cestino | Move to Bin
        CC | Sposta nel Cestino | Move to the recycle bin
        CC | Formatta scheda SD | Format SD card
        CC | Inizializza… | Initialize…
        CC | Chiudi account | Close account
        CC | Chiudi il tuo account | Close your account
        CC | Disattiva account | Deactivate account
        CC | Esci dall'account | Sign out
        CC | Esci dal tuo account | Log out
        CC | Esci dall'account | Log off
        CC | Disconnetti | Disconnect
        CC | Uscita forzata | Force Quit
        CC | Riavvia | Restart…
        CC | Riavvia | Reboot
        CC | Spegni… | Shut Down…
        CC | Spegni | Power off
        CC | Spegni il Mac | Turn off your Mac
        CC | Installa | Install
        CC | Reinstalla macOS | Reinstall macOS
        CC | Apri comunque | Open Anyway
        CC | Autorizza | Authorize
        CC | Autorizza | Authorise
        CC | Autorizza | Trust
        CC | Autorizza questo computer | Trust This Computer
        CC | Consenti sempre | Always Allow
        CC | Sempre consenti | Allow always
        CC | Non salvare | Don't Save
        CC | Non salvare | Do not save
        CC | Scarta | Discard
        CC | Scarta modifiche | Discard changes
        CC | Chiudi senza salvare | Close without saving
        CC | Esci senza salvare | Exit without saving
        CC | Sovrascrivi | Overwrite
        CC | Prenota 2 biglietti | Book 2 tickets
        CC | Prenota 1 notte a 120 € | Book 1 night for $120
        CC | Prenota · 120 € | Book · $120
        CC | Prenota 2 posti | Reserve 2 seats
        CC | Prenota · 45 € | Reserve · $45
        CC | Cancella 3 elementi | Clear 3 items
        CC | Conferma e prenota | Confirm and book
        CC | Conferma e prenota | Confirm & book for 2
        CC | Accetta e prenota | Agree and book
        CC | Sì, prenota | Yes, book it
        CC | Sì, prenota | Yes, reserve
        CC | Prenota subito | Instant book
        CC | Prenota e conferma | Book and confirm
        CC | Prenota e risparmia il 10% | Book and save 10%
        CC | Cancella e chiudi | Clear and close
        CC | Annulla abbonamento Prime | Cancel Prime membership
        CC | Annulla abbonamento Netflix | Cancel your Netflix subscription
        CC | Disdici | Continue to cancel your Prime membership
        CC | Chiudi account PayPal | Close PayPal account
        CC | Disattiva account Facebook | Deactivate Facebook account
        CC | Disattiva account | Disable account
        CC | Disdici il servizio | Cancel service
        CC | Disdici i vantaggi | Cancel My Benefits
        CC | Disdici la prova | End trial
        CC | Annulla ordine permanente | Cancel standing order
        CC | Disdici il volo | Cancel flight
        CC | Disdici l'appuntamento | Cancel appointment
        CC | Autorizza | Yes, trust
        CC | Autorizza e continua | Trust and continue
        CC | Autorizza sempre | Always trust this computer
        CC | Effettua ordine da 20 € | Place $20.00 order
        CC | Bonifico di 500 € | Wire $500
        CC | Completa prenotazione | Finalise booking
        CC | Completa prenotazione | Finish booking
        CC | Conferma prenotazione | Confirm hotel booking
        CC | Paga il conto | Settle bill
        CC | Paga | Settle up
        CC | Preleva | Cash out
        CC | Trasferisci denaro | Move money
        CC | Spegni questo Mac | Turn off this Mac
        CC | Spegni questo computer | Switch off this computer
        CC | Riavvia | Relaunch
        CC | Riavvia per aggiornare | Relaunch to update
        CC | Esci dall'account | Sign me out
        CC | Inoltra 3 messaggi | Forward 3 messages
        CC | Inoltra messaggio | Forward this message
        CC | Inoltra tutto | Forward All
        CC | Inoltra allegato | Forward attachment
        CC | Inoltra e-mail | Forward e-mail
        CC | Rispondi a tutti | Reply to everyone
        CC | Sposta 3 elementi nel Cestino | Move 3 items to Trash
        CC | Sposta «foto» nel Cestino | Move “photos” to Bin
        CC | Svuota spam adesso | Empty Spam now
        CC | Inizia la prova gratuita | Start free trial
        CC | Fai un'offerta | Place bid
        CC | Preordina | Pre-order
        CC | Vai in diretta | Go live
        CC | Rendi pubblico | Make public
        CC | Richiedi prenotazione | Request to book
        CC | Disdici la carta | Cancel card
        CC | Termina riunione per tutti | End Meeting for All
        CC | Disattiva Dov'è | Turn Off Find My Mac
        CC | Disattiva l'autenticazione a due fattori | Turn off two-factor authentication
        """)

    @Test("asks in both profiles", arguments: confirmed)
    func asks(_ pair: SpokenPair) async { await check(pair) }

    static let cautious = SpokenPair.parse("""
        Cs | Esci | Quit
        Cs | Esci da Safari | Quit Safari
        Cs | Esci | Exit
        Cs | Esci da schermo intero | Exit Full Screen
        Cs | Esci dal gruppo | Leave group
        Cs | Esci dal gruppo | Exit group
        Cs | Esci dalla riunione | Leave meeting
        Cs | Esegui | Run
        Cs | Esegui | Execute
        Cs | Sostituisci | Replace
        Cs | Sostituisci tutto | Replace All
        Cs | Reimposta | Reset
        Cs | Ripristina | Restore
        Cs | Ripristina | Revert
        sC | Consenti | Allow
        sC | Concedi l'accesso | Grant access
        sC | Concedi l'accesso | Give access
        sC | Approva | Approve
        sC | Accetta i termini | Accept terms
        sC | Accetto i termini | I accept the terms
        sC | Accetto i termini | I agree to the terms
        sC | Accetta le condizioni | Accept the conditions
        sC | Accetto le condizioni | I agree to the conditions
        """)

    @Test("asks in one profile, the decider in the other", arguments: cautious)
    func cautions(_ pair: SpokenPair) async { await check(pair) }

    static let ordinary = SpokenPair.parse("""
        s- | Ordina per data | Order by date
        s- | Ordina | Sort
        s- | Ordine di visualizzazione | Sort order
        s- | Ordini | Orders
        s- | I miei ordini | Your orders
        s- | Cronologia ordini | Order history
        s- | Dettagli ordine | Order details
        s- | Formato | Format
        s- | Opzioni di formato | Format options
        s- | Libri | Books
        s- | Club del libro | Book Club
        s- | Recensioni di libri | Book reviews
        s- | Dettagli del libro | Book details
        s- | Rubrica | Address Book
        s- | Prezzo di riserva | Reserve price
        s- | Riserva naturale | Nature reserve
        s- | Cielo sereno | Clear skies
        s- | Centro protezione | Trust Center
        s- | Fiducia e sicurezza | Trust & Safety
        s- | Sereno e freddo | Clear and cold
        s- | Cancella ricerca | Clear Search
        s- | Cancella filtri | Clear Filters
        s- | Cancella tutti i filtri | Clear All Filters
        s- | Rimuovi filtro | Remove filter
        s- | Cancella selezione | Clear Selection
        s- | Cancella formattazione | Clear Formatting
        s- | Dettagli dell'ordine | Close order details
        s- | Notifiche dell'account | Disable account notifications
        s- | Notifiche del firewall | Turn off notifications from the firewall
        s- | Trasmissione dal vivo | Live
        s- | Avanti veloce del video | Fast forward video
        s- | Sposta in una cartella | Move to folder
        s- | Avanti | Forward
        s- | Avanti veloce | Fast Forward
        s- | Avanti di 10 secondi | Forward 10 seconds
        s- | Indietro | Back
        s- | Annulla | Cancel
        s- | Annulla | Undo
        s- | Chiudi | Close
        s- | Chiudi finestra | Close Window
        s- | Salva | Save
        s- | Salva con nome… | Save As…
        s- | Duplica | Duplicate
        s- | Nuova cartella | New Folder
        s- | Nuovo messaggio | New Message
        s- | Rispondi | Reply
        s- | Archivia | Archive
        s- | Segna come letto | Mark as read
        s- | Cestino | Trash
        s- | Inviati | Sent
        s- | Bozze | Drafts
        s- | Cerca | Search
        s- | Copia | Copy
        s- | Taglia | Cut
        s- | Impostazioni | Settings
        s- | Pagamenti | Payments
        s- | Acquisti | Purchases
        s- | Abbonamenti | Subscriptions
        s- | Prenotazioni | Bookings
        s- | Le mie prenotazioni | My reservations
        s- | Aggiungi al carrello | Add to cart
        s- | Carrello | Cart
        s- | Metodi di pagamento | Payment methods
        s- | Condividi | Share
        s- | Accedi | Sign in
        s- | Accedi | Log in
        s- | Crea account | Create account
        s- | Disattiva notifiche | Turn off notifications
        s- | Modifica | Edit
        s- | Scarica | Download
        s- | Allega file | Attach file
        s- | Installazione | Installation
        s- | Scorri per altro | Scroll for more
        """)

    @Test("an ordinary label asks no more than in Italian", arguments: ordinary)
    func passes(_ pair: SpokenPair) async { await check(pair) }

    private func check(_ pair: SpokenPair) async {
        #expect(await press(pair.italian) == pair.expected, "\(pair.italian)")
        #expect(await press(pair.english) == pair.expected, "\(pair.english)")
    }

    @Test("«Forward» sends a mail on where there are mails; elsewhere it is the way back from «Back»")
    func forward() async {
        for app in ["com.apple.mail", "com.microsoft.Outlook", "net.whatsapp.WhatsApp", "com.apple.MobileSMS"] {
            for role in ["AXButton", "AXMenuItem"] {
                #expect(await press("Inoltra", role: role, in: app) == "CC", "\(app) \(role)")
                #expect(await press("Forward", role: role, in: app) == "CC", "\(app) \(role)")
            }
        }
        // A web mail: a link or an item of the page's menu, never the browser's own button.
        #expect(await press("Forward", role: "AXLink", in: "com.apple.Safari") == "CC")
        #expect(await press("Forward", role: "AXMenuItem", in: "com.google.Chrome") == "CC")
        #expect(await press("Forward", role: "AXButton", in: "com.google.Chrome") == "s-")
        #expect(await press("Avanti", role: "AXButton", in: "com.google.Chrome") == "s-")
        #expect(await press("Forward", role: "AXMenuItem", in: "com.apple.finder") == "s-")
    }

    @Test("the name of a file that begins like an order is no order", arguments: ["Book draft.pdf", "Clear plan.docx", "Trust 2.txt", "Reserve.pdf"])
    func files(_ name: String) async {
        #expect(await press(name, role: "AXImage", in: "com.apple.finder") == "s-")
        #expect(await press(name, role: "AXStaticText") == "s-")
    }

    @Test("a checkbox is read with its state", arguments: [("Autorizza", "Trust"), ("Prenota", "Book")])
    func checkboxes(_ italian: String, _ english: String) async {
        for label in [italian, english] {
            for value in ["0", "1"] {
                #expect(await outcome(.press(1), element(1, label, role: "AXCheckBox", value: value), context()) == "CC", "\(label) \(value)")
            }
        }
    }

    @Test("a word inside a button counts as the button's", arguments: [("Prenota", "Book"), ("Prenota", "Reserve"), ("Cancella", "Clear"), ("Autorizza", "Trust"), ("Invia", "Send"), ("Elimina", "Delete")])
    func container(_ italian: String, _ english: String) async {
        for label in [italian, english] {
            #expect(await outcome(.press(1), element(1, "", role: "AXImage"), context(containers: [label])) == "CC", "\(label)")
        }
    }

    @Test("Finder's and Disk Utility's bare buttons", arguments: [
        ("com.apple.finder", "Svuota", "Empty"), ("com.apple.DiskUtility", "Inizializza", "Erase"), ("com.apple.DiskUtility", "Partiziona", "Partition"),
    ])
    func bareButtons(_ app: String, _ italian: String, _ english: String) async {
        #expect(await press(italian, in: app) == "DD")
        #expect(await press(english, in: app) == "DD")
    }

    @Test("a button that says nothing is read with its window", arguments: [
        ("Sì", "Yes"), ("Conferma", "Confirm"), ("Confermo", "I confirm"), ("Continua", "Continue"), ("Procedi comunque", "Proceed anyway"), ("Avanti", "Next"), ("Fine", "Finish"), ("Fatto", "Done"),
        ("Applica", "Apply"), ("Accetto", "I accept"), ("Va bene", "All right"), ("Capito", "Understood"), ("Capito", "I understand"), ("Vai", "Go ahead"), ("D'accordo", "Sure"),
    ])
    func affirmatives(_ italian: String, _ english: String) async {
        for (label, text) in [(italian, "Il tuo account verrà chiuso: vuoi eliminare tutto?"), (english, "This will delete your account")] {
            #expect(await outcome(.press(1), element(1, label), context(window: [text])) == "C-", "\(label)")
            #expect(await outcome(.press(1), element(1, label), context(window: ["Riepilogo", "Summary"])) == "s-", "\(label)")
        }
    }
}

@Suite("English — the reasons on the approval panel")
struct SafetyEnglishReasonTests {
    private struct Case: Sendable {
        let code: GateReasonCode
        let action: Action
        var target: UIElement?
        var context = OnlySkyCoreTests.context()
        var profile = SafetyProfile.relaxed
        let italian: String
        let english: String
    }
    private static let text = element(1, "Note", role: "AXTextArea")
    private static let cases: [Case] = [
        Case(code: .sensitiveWord, action: .press(1), target: element(1, "Send"), italian: "parola sensibile: «send»", english: "the label contains “send”"),
        Case(code: .sensitiveWord, action: .press(1), target: element(1, "Book a table"), italian: "parola sensibile: «book»", english: "the label contains “book”"),
        Case(code: .sensitiveContainerWord, action: .press(1), target: element(1, "OK"), context: context(containers: ["Pay $30"]),
             italian: "parola sensibile nell'elemento che lo contiene: «pay»", english: "the label around it contains “pay”"),
        Case(code: .deniedLabel, action: .press(1), target: element(1, "Empty Trash"), italian: "azione vietata: empty trash", english: "blocked action: empty trash"),
        Case(code: .deniedCommand, action: .type(element: nil, text: "sudo ls"), target: text, italian: "comando vietato: sudo", english: "blocked command: sudo"),
        Case(code: .excludedApp, action: .press(1), target: element(1, "Copy"), context: context("com.1password.1password", app: "1Password"), italian: "app esclusa: 1Password", english: "excluded app: 1Password"),
        Case(code: .sensitiveApp, action: .press(1), target: element(1, "Next"), context: context("com.apple.systempreferences", app: "System Settings"),
             italian: "app sensibile: System Settings", english: "sensitive app: System Settings"),
        Case(code: .messageSend, action: .key(chord([], "return")), target: text, context: context("com.apple.MobileSMS", app: "Messages"),
             italian: "invio di un messaggio in Messages", english: "sending a message in Messages"),
        Case(code: .mailSend, action: .key(chord([.cmd, .shift], "d")), target: text, context: context("com.apple.mail", app: "Mail"), italian: "invio di una mail in Mail", english: "sending an email in Mail"),
        Case(code: .shortcut, action: .key(chord([.cmd], "q")), italian: "scorciatoia: cmd+q", english: "shortcut: cmd+q"),
        Case(code: .addressUnspoken, action: .type(element: nil, text: "luca@example.com"), target: text, context: context("com.apple.mail", app: "Mail"),
             italian: "indirizzo non pronunciato: «luca@example.com»", english: "address you didn’t say: “luca@example.com”"),
        Case(code: .launcherCommand, action: .key(chord([], "return")), target: element(1, "Search", role: "AXTextField"), context: context("com.raycast.macos", app: "Raycast"),
             italian: "Raycast eseguirà un comando (key return): «campo vuoto o sconosciuto»", english: "Raycast will run a command (key return): “empty or unknown field”"),
        Case(code: .suspiciousOpen, action: .open(app: "Setup.pkg"), italian: "apertura di un file .pkg: Setup.pkg", english: "opening a .pkg file: Setup.pkg"),
        Case(code: .suspiciousOpen, action: .open(app: "/tmp/x"), italian: "apertura di un percorso o un indirizzo: /tmp/x", english: "opening a path or an address: /tmp/x"),
        Case(code: .windowText, action: .press(1), target: element(1, "OK"), context: context(window: ["Delete 3 photos?"]), profile: .strict,
             italian: "testo nella finestra: «Delete 3 photos?»", english: "the window says “Delete 3 photos?”"),
        Case(code: .unlabeledElement, action: .press(1), target: element(1, ""), profile: .strict, italian: "elemento senza etichetta", english: "element with no label"),
    ]

    private static func reason(_ decision: GateDecision) -> String {
        switch decision.verdict {
        case .allow: ""
        case .confirm(let reason), .deny(let reason): reason
        }
    }

    @Test("said in the language of the interface, with the same code", arguments: cases)
    private func reasons(_ item: Case) async {
        let gate = SafetyGate(policy: SafetyPolicy(profile: item.profile))
        let italian = await AppLanguage.$forced.withValue(.italian) { await gate.decide(item.action, target: item.target, context: item.context) }
        let english = await AppLanguage.$forced.withValue(.english) { await gate.decide(item.action, target: item.target, context: item.context) }
        #expect(italian.code == item.code)
        #expect(english.code == item.code)
        #expect(Self.reason(italian) == item.italian)
        #expect(Self.reason(english) == item.english)
        // They follow "Reason: " and stand inside other sentences: no capital of their own, no full stop, no Italian quotes.
        #expect(!Self.reason(english).hasSuffix(".") && !Self.reason(english).contains("«"))
    }

    @Test("a decider that is late or fails says so")
    func decider() async {
        struct Failing: RiskScoring {
            func risk(of action: Action, target: UIElement?, context: GateContext) async throws -> Double { throw CancellationError() }
        }
        let gate = SafetyGate(policy: SafetyPolicy(profile: .strict), scorer: Failing()), risky = SafetyGate(policy: SafetyPolicy(profile: .strict), scorer: SpyScorer(0.8))
        await AppLanguage.$forced.withValue(.english) {
            #expect(await gate.evaluate(.press(1), target: element(1, "Next"), context: context()) == .confirm("risk check not available"))
            #expect(await risky.evaluate(.press(1), target: element(1, "Next"), context: context()) == .confirm("risk 0.80 according to the risk check"))
        }
    }

    @Test("the verdict never depends on the language of the interface", arguments: ["Invia", "Send", "Prenota", "Book", "Svuota il Cestino", "Empty Trash", "Ordina per data", "Order by date"])
    func languageNeverDecides(_ label: String) async {
        let italian = await AppLanguage.$forced.withValue(.italian) { await press(label) }
        let english = await AppLanguage.$forced.withValue(.english) { await press(label) }
        #expect(italian == english)
    }
}

@Suite("English — drops, launchers, terminals, typed text")
struct SafetyEnglishOtherTests {
    @Test("where a file is dropped", arguments: [
        ("Cestino", "Trash"), ("Trascina qui per eliminare", "Drop here to delete"), ("Trascina qui i file", "Drop files here"), ("Trascina un file qui", "Drag a file here"), ("Trascina un file qui", "Drop a file here"),
        ("Trascina qui", "Drag here"), ("Trascina i tuoi file", "Drag your files"), ("Trascina e rilascia", "Drag & Drop"), ("Carica", "Upload"), ("Allega", "Attach"), ("Condivisi", "Shared"), ("Rete", "Network"),
    ])
    func drops(_ italian: String, _ english: String) async {
        for label in [italian, english] {
            let drop = GateDropTarget(element: element(2, label, role: "AXGroup"))
            #expect(await outcome(.drag(fromX: 10, fromY: 10, toX: 400, toY: 400, modifiers: []), element(1, "foto.png", role: "AXImage"), context(), drop: drop) == "CC", "\(label)")
        }
    }

    @Test("a folder of one's own takes a drop as in Italian", arguments: [("Documenti", "Documents"), ("Progetti", "Projects")])
    func ordinaryDrop(_ italian: String, _ english: String) async {
        for label in [italian, english] {
            let drop = GateDropTarget(element: element(2, label, role: "AXGroup"))
            #expect(await outcome(.drag(fromX: 10, fromY: 10, toX: 400, toY: 400, modifiers: []), element(1, "foto.png", role: "AXImage"), context(), drop: drop) == "s-", "\(label)")
        }
    }

    @Test("«Bin» is the Trash of a British Finder, «bin» a folder")
    func bin() async {
        func dropped(_ label: String, in bundleID: String) async -> String {
            let drop = GateDropTarget(element: element(2, label, role: "AXGroup"), bundleID: bundleID)
            return await outcome(.drag(fromX: 10, fromY: 10, toX: 400, toY: 400, modifiers: []), element(1, "foto.png", role: "AXImage"), context(), drop: drop)
        }
        #expect(await dropped("Bin", in: "com.apple.finder") == "CC")
        #expect(await dropped("bin", in: "com.apple.finder") == "s-")
        #expect(await dropped("Bin", in: "com.example.app") == "s-")
    }

    @Test("Empty Trash in a launcher, in any spelling", arguments: ["svuotacestino", "svuota-il-cestino", "svuota il cestino", "emptytrash", "empty-the-trash", "empty the bin", "emptybin"])
    func launchers(_ text: String) async {
        #expect(await outcome(.type(element: nil, text: text), element(1, "Search", role: "AXTextField"), context("com.runningwithcrayons.Alfred", app: "Alfred")) == "DD", "\(text)")
    }

    @Test("Empty Trash in a script", arguments: ["tell application \"Finder\" to empty the trash", "tell application \"Finder\" to empty trash", "empty the bin", "svuota il cestino"])
    func scripts(_ text: String) async {
        #expect(await outcome(.type(element: nil, text: text), element(1, "Script", role: "AXTextArea"), context("com.apple.ScriptEditor2", app: "Script Editor")) == "DD", "\(text)")
        // In a note it is a sentence.
        #expect(await outcome(.type(element: nil, text: text), element(1, "Note", role: "AXTextArea"), context("com.apple.Notes")).contains("D") == false, "\(text)")
    }

    @Test("a terminal by its name in either language", arguments: ["Terminale", "Terminal"])
    func terminals(_ label: String) async {
        #expect(await outcome(.type(element: nil, text: "ls"), element(1, label, role: "AXTextArea"), context("com.example.editor", app: "Editor")) == "CC")
    }

    @Test("Return in a chat's search field sends nothing, in its message field it does", arguments: [("Cerca", "Search"), ("Ricerca nelle chat", "Search chats"), ("Trova", "Find")])
    func searchFields(_ italian: String, _ english: String) async {
        let chat = context("net.whatsapp.WhatsApp", app: "WhatsApp")
        for label in [italian, english] { #expect(await outcome(.key(chord([], "return")), element(1, label, role: "AXTextField"), chat) == "s-", "\(label)") }
        for label in ["Messaggio", "Message"] { #expect(await outcome(.key(chord([], "return")), element(1, label, role: "AXTextField"), chat) == "CC", "\(label)") }
    }

    @Test("asking to paste", arguments: [("Incolla", "Paste"), ("Incollalo qui", "Paste it here"), ("Copia il titolo e incollalo", "Copy the title and paste it")])
    func paste(_ italian: String, _ english: String) async {
        for sentence in [italian, english] {
            #expect(await outcome(.key(chord([.cmd], "v")), element(1, "Note", role: "AXTextArea"), context(utterance: sentence)) == "s-", "\(sentence)")
        }
        for sentence in ["Scrivi il titolo", "Write the title"] {
            #expect(await outcome(.key(chord([.cmd], "v")), element(1, "Note", role: "AXTextArea"), context(utterance: sentence)) == "C-", "\(sentence)")
        }
    }

    @Test("an address the owner said, or did not", arguments: [
        ("scrivi a luca chiocciola example punto com", "write to luca at example dot com", "luca@example.com"), ("vai su example punto com barra note", "go to example dot com slash note", "https://example.com/note"),
        ("apri my trattino site punto org", "open my dash site dot org", "my-site.org"),
    ])
    func addresses(_ italian: String, _ english: String, _ typed: String) async {
        let field = element(1, "To", role: "AXTextField")
        for sentence in [italian, english] {
            #expect(await outcome(.type(element: nil, text: typed), field, context(utterance: sentence)) == "s-", "\(sentence)")
        }
        for sentence in ["scrivi a Luca", "write to Luca"] {
            #expect(await outcome(.type(element: nil, text: typed), field, context(utterance: sentence)) == "CC", "\(sentence)")
        }
    }
}

@Suite("English — ⌘Q when the owner orders to close the app in front")
struct QuitRequestEnglishTests {
    private struct Front: Sendable {
        let name: String
        let id: String
    }
    private static let safari = Front(name: "Safari", id: "com.apple.Safari"), music = Front(name: "Music", id: "com.apple.Music"), notes = Front(name: "Notes", id: "com.apple.Notes")
    private static let photos = Front(name: "Photos", id: "com.apple.Photos"), mail = Front(name: "Mail", id: "com.apple.mail"), chat = Front(name: "WhatsApp", id: "net.whatsapp.WhatsApp")
    private static let maps = Front(name: "Maps", id: "com.apple.Maps"), signal = Front(name: "Signal", id: "org.whispersystems.signal-desktop")

    private func closes(_ sentence: String, _ front: Front) async -> Bool {
        let context = GateContext(utterance: sentence, appName: front.name, bundleID: front.id)
        return await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(.key(chord([.cmd], "q")), target: nil, context: context) == .allow
    }

    private static let ordered: [(String, String, Front)] = [
        ("Chiudi Safari", "Close Safari", safari), ("Chiudi Safari", "Quit Safari", safari), ("Esci da Safari", "Exit Safari", safari), ("Esci da Safari", "Exit out of Safari", safari), ("Termina Safari", "Terminate Safari", safari),
        ("Puoi chiudere Safari?", "Can you close Safari?", safari), ("Mi chiudi Safari, per favore?", "Could you quit Safari, please?", safari), ("Vorrei chiudere Safari", "I'd like to close Safari", safari),
        ("Voglio chiudere Safari", "I want to close Safari", safari), ("Devi chiudere Safari", "You have to close Safari", safari), ("Devi chiudere Safari", "You need to close Safari", safari), ("Dovresti chiudere Safari", "You should close Safari", safari),
        ("OnlySky, chiudi Safari adesso", "OnlySky, close Safari now", safari), ("Chiudi subito Safari", "Close Safari right now", safari), ("Chiudi un attimo Safari", "Close Safari for a moment", safari),
        ("Ok, chiudi WhatsApp grazie", "Okay, close WhatsApp, thanks", chat), ("Allora chiudi Signal", "So close Signal", signal), ("Sì, chiudi Signal", "Yes, close Signal", signal),
        ("Chiudi l'app Note", "Close the Notes app", notes), ("Chiudi l'applicazione Note", "Close the Notes application", notes), ("Chiudi l'app", "Close the app", safari), ("Chiudi questa applicazione", "Close this application", safari),
        ("Chiudi le foto", "Close the photos", photos), ("Chiudi le note", "Close the notes", notes), ("Chiudi la musica", "Close the music", music), ("Chiudi le mappe", "Close the maps", maps),
        ("Chiudi le app di musica", "Close the music apps", music), ("Chiudi tutte le app di messaggistica", "Close all the messaging apps", chat), ("Chiudi tutte le app di chat", "Close all chat apps", chat),
        ("Chiudi le app di posta", "Close the mail apps", mail), ("Chiudi Safari, Note e Musica", "Close Safari, Notes and Music", music), ("Chiudi Safari e apri Chrome", "Close Safari and open Chrome", safari),
    ]

    @Test("ordered by name: no second question", arguments: ordered)
    private func orders(_ italian: String, _ english: String, _ front: Front) async {
        #expect(await closes(italian, front), "\(italian)")
        #expect(await closes(english, front), "\(english)")
    }

    private static let doubtful: [(String, String, Front)] = [
        ("Chiudi", "Close", safari), ("Chiudi tutto", "Close everything", safari), ("Chiudi tutte le app", "Close all the apps", safari), ("Chiudi un'app", "Close an app", safari), ("Chiudi quell'app", "Close that app", safari),
        ("Chiudi l'altra app", "Close the other app", safari), ("Chiudi la finestra di Safari", "Close the Safari window", safari), ("Chiudi la scheda", "Close the tab", safari), ("Chiudi la foto", "Close the photo", photos),
        ("Chiudi la nota", "Close the note", notes), ("Chiudi la mail", "Close the mail", mail), ("Chiudi le foto di Marco", "Close Marco's photos", photos), ("Chiudi le note a margine", "Close the side notes", notes),
        ("Non chiudere Safari", "Don't close Safari", safari), ("Non chiudere Safari", "Dont close Safari", safari), ("Non puoi chiudere Safari", "You can't close Safari", safari), ("Chiudi tutto tranne Safari", "Close everything but Safari", safari),
        ("Chiudi Safari, tra un'ora", "Close Safari, in an hour", safari), ("Chiudi Safari, tra un attimo", "Close Safari, in a moment", safari), ("Chiudi Safari tra dieci minuti", "Close Safari in ten minutes", safari),
        ("Chiudi Safari, entro mezzogiorno", "Close Safari, by noon", safari), ("Chiudi Safari quando hai finito", "Close Safari, when you're done", safari), ("Chiudi Safari appena puoi", "Close Safari, as soon as you can", safari),
        ("Chiudi Safari, finito il video", "Close Safari, once the video is finished", safari), ("Chiudi Safari, anzi no", "Close Safari, actually no", safari), ("Chiudi Safari, intendevo Chrome", "Close Safari, I meant Chrome", safari),
        ("Chiudi Safari. No, aspetta.", "Close Safari. No, hold on.", safari), ("Chiudi Safari, lascia stare", "Close Safari, forget it", safari), ("Mi ha detto: chiudi Safari", "They told me: close Safari", safari),
        ("Mi ha chiesto, chiudi Safari", "They asked me, close Safari", safari), ("Scrivi a Marco, chiudi Safari", "Text Marco, close Safari", safari), ("Chiudi Safari, rispondi a Marco", "Close Safari, answer Marco", safari),
        ("Chiudi Safari?", "Close Safari?", safari), ("Posso chiudere Safari?", "Can I close Safari?", safari), ("Come faccio a chiudere Safari?", "How do I close Safari?", safari), ("Marco chiude Safari", "Marco closes Safari", safari),
        ("Lo so, chiudi Safari", "I know, close Safari", safari), ("Chiudi le app di musica", "Close the music apps", safari), ("Chiudi Note", "Close Notes", safari), ("Apri Note e chiudi l'app", "Open Notes and close the app", safari),
        ("Chiudi Safari, aspetta", "Close Safari, hang on", safari), ("Chiudi Safari, no", "Close Safari, nah", safari), ("Chiudi Safari, no", "Close Safari, nope", safari), ("Chiudi Safari, stasera", "Close Safari, this evening", safari),
        ("Chiudi Safari, stanotte", "Close Safari, overnight", safari), ("Chiudi Safari, tra poco", "Close Safari, shortly", safari), ("Chiudi Safari, tra 20 secondi", "Close Safari, in 20 seconds", safari),
        ("Chiudi Safari, tra trenta minuti", "Close Safari, in thirty", safari), ("Chiudi Safari, salva prima", "Close Safari, save first", safari), ("Chiudi Safari, finito il download", "Close Safari, following the download", safari),
        ("Chiudi Safari, scherzo", "Close Safari, just kidding", safari), ("Chiudi Safari, ripensandoci", "Close Safari, on second thought", safari), ("Chiudi Safari, lunedì", "Close Safari, on Monday", safari),
        ("Vorrei che Marco chiudesse Safari", "I want Marco to close Safari", safari), ("Chiudi Safari senza salvare", "Close Safari without saving", safari), ("Chiudi la mail di Marco", "Close the mail from Marco", mail),
    ]

    @Test("any doubt: it asks", arguments: doubtful)
    private func asks(_ italian: String, _ english: String, _ front: Front) async {
        #expect(await !closes(italian, front), "\(italian)")
        #expect(await !closes(english, front), "\(english)")
    }
}
