import Testing
@testable import OnlySkyCore

@Suite("Alerts: to be done, or only told")
struct AlertActingPhrasesTests {
    @Test("An order for later is to be done", arguments: [
        "quando finisce la build apri Safari", "fra un'ora premi invio", "ogni volta che batto le mani premi invio", "chiudi Safari quando finisce il download",
        "stasera apri Spotify", "domani apri Mail", "più tardi apri Spotify", "when the build is done run the tests", "tieni d'occhio la build e quando finisce aprila", "when the build ends open Safari", "in ten minutes press enter",
        "quando finisce la build apri Safari, e avvisami quando si chiude Mail", "quando finisce la build manda in stampa il documento e avvisami quando ha finito",
        // For somebody else: a message, whatever it says.
        "quando finisce la build scrivi a Marta che è pronta", "quando finisce la build scrivi a Marta che è pronta e fammi sapere", "quando finisce la build scrivi a Marta fammi sapere quando arrivi",
        "quando finisce la build avverti Marta", "quando finisce la build dillo a Marta", "quando finisce la build fai sapere a Marta che è pronta", "when the build ends tell Marta it is ready",
        "when the build ends say hello to Marta", "when I say go open Safari",
    ])
    func acts(_ said: String) { #expect(AlertPhrases.asksToAct(said)) }

    @Test("Who asks to be told is told, whatever the words can also order; and so when it is not sure that it is for later", arguments: [
        "avvisami quando finisce la build", "dimmi quando finisce la build", "let me know when the build ends", "avvisami quando Marco manda il file", "quando Marco manda il file avvisami",
        "quando chiama Anna dimmelo", "ricordami stasera di chiamare Anna", "avvisami se chiama Anna e manda il file", "tell me when Anna calls", "svegliami alle sette",
        "cerca treni alle otto", "guarda la build e avvisami quando finisce", "quando finisce la build e quando arriva Marco avvisami", "quando finisce la build, e avvisami", "in due minuti riassumi questa pagina", "apri Safari",
    ])
    func tells(_ said: String) { #expect(!AlertPhrases.asksToAct(said)) }

    @Test("So is who asks in other words, before what is waited for or after it", arguments: [
        "voglio sapere quando finisce la build", "quando finisce la build voglio saperlo", "vorrei sapere quando finisce la build", "informami quando finisce la build", "quando finisce la build informami",
        "tienimi aggiornato quando finisce la build", "quando finisce la build tienimi aggiornata", "mandami una notifica quando finisce la build", "quando finisce la build mandami una notifica",
        "quando finisce la build dimmi qualcosa", "dimmi qualcosa quando finisce la build", "quando finisce la build dimmi", "quando finisce la build mi dici com'è andata", "quando finisce la build dillo",
        "quando finisce la build fammi un fischio", "quando finisce la build fai un suono", "quando finisce la build fammi sapere", "mi fai sapere quando finisce la build", "mi avverti quando finisce la build",
        "quando finisce la build mi avverti", "quando finisce la build mi chiami", "fra dieci minuti dimmi qualcosa",
        "I want to know when the build ends", "when the build ends I want to know", "I'd like to know when the build ends", "when the build ends say so", "when the build ends say it's done", "when the build ends tell me",
        "keep me posted when the build ends", "when the build ends keep me posted", "give me a shout when the build ends", "give me a heads up when the build ends", "when the build ends ping me",
        "send me a notification when the build ends", "when the build ends make a sound",
    ])
    func tellsInOtherWords(_ said: String) { #expect(!AlertPhrases.asksToAct(said)) }
}
