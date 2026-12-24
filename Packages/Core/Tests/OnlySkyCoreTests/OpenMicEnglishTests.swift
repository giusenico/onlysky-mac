// OnlySkyCore — English in the open microphone filter.
//
// The filter was tuned on Italian. Here every sentence is said in both languages and must get the same verdict in the four contexts;
// then come the traps that only English has, where a verb is written like a noun, an infinitive or a past tense.
import Testing
@testable import OnlySkyCore

private let filter = OpenMicFilter()
/// With nobody in conversation and nothing running; in conversation; while a turn runs; both.
private let contexts = [
    OpenMicContext(), OpenMicContext(inConversation: true), OpenMicContext(turnRunning: true), OpenMicContext(inConversation: true, turnRunning: true),
]

/// The four verdicts of a sentence, a letter each: C command, L likely, U unsure, and what is ignored in lower case: t talk among
/// people, k acknowledgement, a approval, f filler, s one word alone.
private func verdicts(_ sentence: String) -> String {
    contexts.map { context in
        switch filter.judge(sentence, context: context) {
        case .command: "C"
        case .likelyCommand: "L"
        case .unsure: "U"
        case .ignore(.notARequest): "t"
        case .ignore(.acknowledgement): "k"
        case .ignore(.approvalLike): "a"
        case .ignore(.filler): "f"
        case .ignore(.tooShort): "s"
        case .ignore(.empty): "e"
        }
    }.joined()
}

struct SpokenPair: Sendable, CustomTestStringConvertible {
    let expected: String
    let italian: String
    let english: String
    var testDescription: String { "\(expected) \(english)" }

    /// One pair a line: "LCLL | Apri il file | Open the file".
    static func parse(_ table: String) -> [SpokenPair] {
        table.split(separator: "\n").map { line in
            let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            precondition(parts.count == 3, "\(line)")
            return SpokenPair(expected: parts[0], italian: parts[1], english: parts[2])
        }
    }
}

@Suite("English — the same sentence gets the same verdict as in Italian")
struct OpenMicEnglishPairTests {
    static let certain = SpokenPair.parse("""
        CCCC | Basta! | Stop!
        CCCC | Smettila | Cut it out
        CCCC | Fermati subito | Stop right there
        CCCC | Lascia stare | Never mind
        CCCC | OnlySky, apri il calendario | OnlySky, open the calendar
        CCCC | OnlySky, che ore sono? | OnlySky, what time is it?
        CCCC | Smetti di ascoltare | Stop listening
        CCCC | Spegni il microfono | Turn off the microphone
        CCCC | Spegni il microfono | Turn the mic off
        CCCC | Mi senti, OnlySky? | Can you hear me, OnlySky?
        CCCC | OnlySky, ci sei? | OnlySky, are you there?
        CCCC | OnlySky, mi senti? | OnlySky, do you hear me?
        CCCC | OnlySky, sei pronto? | OnlySky, are you ready?
        CCCC | Ciao OnlySky, come stai? | Hi OnlySky, how are you?
        CCCC | OnlySky, l'altro | OnlySky, the other one
        CCCC | Smettila di ascoltare | Stop listening to me
        CCCC | Non ascoltare più | Don't listen anymore
        CCCC | Disattiva il microfono per ora | Mute the microphone for now
        CCCC | Fermati | Stop
        CCCC | Basta così | Stop now
        CCCC | Ferma tutto | Stop everything
        CCCC | Smettila | Stop it
        CCLL | Apri Safari. | Open Safari.
        CCLL | Scorri giù | Scroll down
        CCLL | Torna indietro | Go back
        CCLL | Nuova scheda | New tab
        CCLL | Puoi aprire il file del preventivo? | Can you open the quote file?
        CCLL | Potresti cercare voli per Londra? | Could you search for flights to London?
        CCLL | Per favore, apri la mail di Marco | Please open Mark's email
        CCLL | Mi apri le impostazioni? | Will you open the settings?
        CCLL | Mostrami le offerte | Show me the deals
        CCLL | Leggimi l'ultima mail | Read me the last email
        CCLL | Fammi vedere le foto | Show me the photos
        CCLL | Dimmi cosa c'è scritto | Tell me what it says
        CCLL | Riassumimi l'articolo | Can you summarize the article for me?
        CCLL | Cosa vedi? | What do you see?
        CCLL | Cosa vedi sullo schermo? | What can you see on the screen?
        CCLL | Cosa c'è scritto qui? | What does it say here?
        CCLL | Cosa c'è sullo schermo? | What's on the screen?
        CCLL | Potresti alzare il volume? | Could you turn the volume up?
        CCLL | Puoi cambiare canzone? | Can you change the song?
        CCLL | Puoi rimpicciolire la finestra? | Would you make the window smaller?
        CCLL | Mi abbassi il volume? | Could you lower the volume?
        CCLL | Puoi aprire anche la seconda? | Can you open the second one too?
        CCLL | Potresti aggiornare la pagina? | Could you refresh the page?
        CCLL | Puoi impostare un timer? | Can you set a timer?
        CCLL | Puoi ordinare una pizza? | Can you order a pizza?
        CCLL | Puoi cercare una macchina usata? | Can you search for a used car?
        CCLL | Puoi aggiungere il latte alla lista? | Can you add milk to the list?
        CCLL | Puoi scrivere «pane» nella nota? | Can you write bread in the note?
        CCLL | Per favore cambia canzone | Please change the song
        CCLL | Per favore alza il volume | Please turn up the volume
        CCLL | Riesci a trovare un volo per Roma? | Are you able to find a flight to Rome?
        CCLL | Dimmi l'ora | Tell me the time
        CCLL | Dimmi una curiosità | Tell me a fun fact
        CCLL | Chiudi questa scheda | Close this tab
        """)

    @Test("acted on at once", arguments: certain)
    func certainPairs(_ pair: SpokenPair) { check(pair) }

    static let likely = SpokenPair.parse("""
        LCLL | Rispondi a questa mail dicendo che va bene | Reply to this email saying that's fine
        LCLL | Riassumi questa pagina | Summarize this page
        LCLL | Dai, riprova | Come on, try again
        LCLL | Clicca su Accedi | Click Sign In
        LCLL | Vai su YouTube | Go to YouTube
        LCLL | Scarica il PDF | Download the PDF
        LCLL | Crea una nuova cartella sulla scrivania | Create a new folder on the desktop
        LCLL | Elimina questo file | Delete this file
        LCLL | Rinomina il file in fattura | Rename the file to invoice
        LCLL | Controlla se ci sono nuove mail | Check if there are any new emails
        LCLL | Sì, apri la mail | Yes, open the email
        LCLL | Ciao, apri Safari e cerca il meteo | Hi, open Safari and check the weather
        LCLL | Vai alla pagina successiva | Go to the next page
        LCLL | Fai uno screenshot | Take a screenshot
        LCLL | Riprova | Try again
        LCLL | Leggi questa mail | Read this email
        LCLL | Cerca un libro di cucina su Amazon | Find a Christmas present on Amazon
        LCLL | Chiudi Safari | Close Safari
        LCLL | Ordina i file per data | Sort the files by date
        LCLL | Verifica che il file sia salvato | Make sure the file is saved
        LCLL | Copia il link | Copy the link
        LCLL | Elenca i file sulla scrivania | List the files on the desktop
        LCLL | Condividi la cartella con Anna | Share the folder with Anna
        LCLL | Inoltra la mail a Paolo | Forward the email to Paul
        LCLL | Carica le foto sul sito | Upload the photos to the website
        LCLL | Esegui lo speed test | Run a speed test
        LCLL | Riavvia il Mac | Restart the Mac
        LCLL | Filtra le mail di oggi | Filter today's emails
        LCLL | Guarda la pagina | Look at the page
        LCLL | Vedi se ci sono nuove mail | See if there are any new emails
        LCLL | Prova con Firefox | Try with Firefox
        LCLL | Usa Firefox | Use Firefox
        LCLL | Prepara una mail per il commercialista | Prepare an email for the accountant
        LCLL | Organizza i file sul desktop | Organize the files on the desktop
        LCLL | Registra lo schermo | Record the screen
        LCLL | Unisci i due PDF | Merge the two PDFs
        LCLL | invece cerca su eBay | search on eBay instead
        LCLL | cerca anche su Amazon | search on Amazon too
        LCLL | Eppure aprimi Visual Studio | Oh, open Visual Studio for me
        LCLL | Benissimo, apri il file | Great, open the file
        LCLL | Va bene, chiudi la scheda di destra | Fine, close the tab on the right
        LCLL | Ma apri il file | But open the file
        LCLL | Invece apri il file | Instead, open the file
        LCLL | prosegui e più veloce | keep going but faster
        LCLL | Vai sul web e cerca un gioco | Go online and look for a game
        LCLL | Chiudi il video su YouTube | Close the video on YouTube
        LCLL | Scusa, apri il file | Sorry, open the file
        LCLL | Poi apri la seconda mail | Then open the second email
        LCLL | E poi chiudi Safari | And then close Safari
        LCLL | Anzi, cerca su eBay | Actually, search on eBay
        LCLL | Manda la mail a Paolo | Send the email to Paul
        LCLL | Cancella la mail | Delete the email
        LLLL | Scrivi a Marco che arrivo tra dieci minuti | Write to Mark that I'll be there in ten minutes
        LLLL | Manda un messaggio a Giulia | Send a message to Julia
        LLLL | Traduci il testo in inglese | Translate the text into Italian
        LLLL | Aggiungi un evento al calendario per domani alle tre | Add an event to the calendar for tomorrow at three
        LLLL | Ok, cerca la ricetta della carbonara | Ok, look for the carbonara recipe
        LLLL | Allora, chiudi tutte le finestre | Alright, close all the windows
        LLLL | Senti, salva il documento | Listen, save the document
        LLLL | Premi il pulsante blu | Press the blue button
        LLLL | Seleziona la seconda riga | Select the second row
        LLLL | Sposta la finestra a destra | Move the window to the right
        LLLL | Metti in pausa il video | Pause the video
        LLLL | Avvia la presentazione | Start the presentation
        LLLL | Compila il modulo con i miei dati | Fill in the form with my details
        LLLL | Togli il filtro | Remove the filter
        LLLL | Ingrandisci la finestra | Enlarge the window
        LLLL | Riduci la finestra | Shrink the window
        LLLL | No, chiudi quella | No, close that one
        LLLL | Grazie, ora chiudi tutto | Thanks, now close everything
        LLLL | Cerca voli per Roma | Search for flights to Rome
        LLLL | Alza il volume | Turn the volume up
        LLLL | Abbassa il volume | Lower the volume
        LLLL | Imposta un timer di dieci minuti | Set a timer for ten minutes
        LLLL | Cambia canzone | Change the song
        LLLL | Attiva la modalità scura | Turn on dark mode
        LLLL | Disattiva le notifiche | Turn off notifications
        LLLL | Disattiva le notifiche | Turn notifications off
        LLLL | Aggiorna la tabella | Update the table
        LLLL | Ordina una pizza | Order a pizza
        LLLL | Ripeti l'ultima frase | Repeat the last sentence
        LLLL | Evidenzia il titolo | Highlight the title
        LLLL | Modifica il titolo | Edit the title
        LLLL | Suona qualcosa di allegro | Play something cheerful
        LLLL | Aprilo | Open it
        LLLL | Riduci la finestra a icona | Minimize the window
        LLLL | Incolla il testo qui sotto | Paste the text below
        LLLL | Spiega questo grafico | Explain this chart
        LLLL | Descrivi l'immagine | Describe the picture
        LLLL | Stampa il documento | Print the document
        LLLL | Installa l'aggiornamento | Install the update
        LLLL | Calcola il 20% di 300 | Calculate 20% of 300
        LLLL | Dividi la colonna in due | Split the column in two
        LLLL | Correggi gli errori | Fix the errors
        LLLL | Completa il modulo | Complete the form
        LLLL | Finisci la presentazione | Finish the presentation
        LLLL | Gioca tu stavolta | Play for me
        LLLL | Prendi il secondo risultato | Take the third video
        LLLL | Eseguilo | Run it
        LLLL | Che ore sono? | What time is it?
        LLLL | Quanto costa? | How much is it?
        LLLL | Perché non funziona? | Why isn't it working?
        LLLL | Che tempo fa domani? | What's the weather like tomorrow?
        LLLL | Cosa ne pensi di questa foto? | What do you think of this photo?
        LLLL | Dove sono i miei file? | Where are my files?
        LLLL | C'è una notifica nuova? | Is there a new notification?
        LLLL | Quale pagina è aperta? | Which page is open?
        LLLL | Secondo te quale conviene? | Which one do you think is better value?
        LLLL | Come si cambia la password? | How do you change the password?
        LLLL | Come si fa? | How do you do that?
        LLLL | Qual è il prezzo? | What's the price?
        LLLL | Questo è quello giusto? | Is this the right one?
        LLLL | Tu che ne pensi? | What do you think?
        LLLL | Sai chi l'ha scritto? | Do you know who wrote it?
        LLLL | Ma perché parli solo in italiano? | But why do you only respond to commands?
        LLLL | Quanto è alto il Monte Bianco? | How tall is Mont Blanc?
        LLLL | Chi ha scritto la Divina Commedia? | Who wrote the Divine Comedy?
        LLLL | Quanto manca al download? | How long until the download finishes?
        LLLL | Cosa posso cucinare con le uova? | What can I cook with eggs?
        LLLL | Parliamo un po'. | Let's talk for a bit.
        LLLL | Consigliami un film | Recommend me a movie
        LLLL | Fammi ridere | Make me laugh
        LLLL | Posso farti una domanda? | Can I ask you a question?
        LLLL | Facciamo due chiacchiere | Let's have a chat
        LLLL | Dammi un consiglio | Give me some advice
        LLLL | Possiamo parlare un po'? | Can we talk for a bit?
        LLLL | Cantami una canzone | Sing me a song
        LLLL | Voglio parlare con te | I want to talk to you
        LLLL | Cosa sai fare? | What can you do?
        LLLL | Apri la porta | Open the door
        LLLL | Apri la porta, Marco | Open the door, Mark
        LLLL | Vai a casa | Go home
        LLLL | Vai a letto | Go to bed
        LLLL | Chiudi il frigo | Close the fridge
        LLLL | Metti i piatti in lavastoviglie | Put the dishes in the dishwasher
        LLLL | Metti via i giochi | Put away the toys
        LLLL | Taglia il pane | Cut the bread
        LLLL | Chiudi gli occhi | Close your eyes
        LLLL | Rispondi al telefono | Answer the phone
        LLLL | Leggi il giornale | Read the newspaper
        LLLL | Manda un bacio alla nonna | Send grandma a kiss
        LLLL | Vai dalla zia | Go to your aunt's
        LLLL | Apri il tuo quaderno | Open your notebook
        LLLL | Leggi la mail che ti ho mandato | Read the email I sent you
        LLLL | Chiudi la finestra che fa freddo | Close the window, it's cold
        LLLL | Metti a bollire l'acqua | Put the water on to boil
        LLLL | Suona la chitarra | Play the guitar
        LLLL | Cambia, voglio una canzone più allegra. | Change it, I want a happier song.
        LLLL | poi salvalo | then save it
        LLLL | e quello sotto? | and the one below?
        LLLL | ok, allora aprilo | ok, then open it
        LLLL | Perché non rispondi? | Why aren't you answering?
        LLLL | Perché non funziona il microfono? | Why isn't the microphone working?
        LLLL | Da quanto tempo è aperta questa app? | How long has this app been open?
        LLLL | Che giorno è oggi? | What day is it today?
        LLLL | Quanto fa 15 per 8? | What's 15 times 8?
        LLLL | Chi ha vinto ieri sera? | Who won last night?
        LLLL | Qual è la capitale del Perù? | What's the capital of Peru?
        LLLL | Quanti abitanti ha Roma? | How many people live in Rome?
        LLLL | Come si scrive in inglese? | How do you spell it in Italian?
        LLLL | Come faccio a cambiare lo sfondo? | How do I change the wallpaper?
        LLLL | Perché il Mac è lento? | Why is the Mac slow?
        LLLL | Questo sito è sicuro? | Is this website safe?
        LLLL | Cosa mi consigli? | What do you recommend?
        LLLL | Conviene aspettare? | Should I wait?
        LLLL | Sai se piove domani? | Do you know if it's going to rain tomorrow?
        LLLL | Sapresti dirmi l'ora? | Do you know what time it is?
        LLLL | Quando parte il treno? | When does the train leave?
        LLLL | Quando comincia la partita? | When does the game start?
        LLLL | Dove andiamo stasera? | Where are we going tonight?
        LLLL | Quando ci vediamo? | When are we meeting?
        LLLL | Chi ha lasciato la luce accesa? | Who left the light on?
        LLLL | Ok, ora chiudi la finestra | Ok, now close the window
        LLLL | Che ore erano? | What time was it?
        LLLL | Insegnami una parola in inglese | Teach me a word in Italian
        LLLL | Ferma la musica | Stop the music
        LLLL | Apri il primo risultato | Open the first result
        LLLL | Cerca il prezzo dell'oro | Search for the price of gold
        LLLL | Aggiungi il pane alla lista della spesa | Add bread to the shopping list
        LLLL | Aggiungi le cipolle e cuoci per cinque minuti | Add the onions and cook for five minutes
        LLLL | Taglia il pollo a strisce | Cut the chicken into strips
        LLLL | Premi uno per le vendite | Press one for sales
        LLLL | Mettiti le scarpe | Put your shoes on
        LLLL | Vai in camera tua | Go to your room
        LLLL | Vai a chiamare tua sorella | Go call your sister
        LLLL | Chi va là? | Who goes there?
        """)

    @Test("likely an order, a question for an assistant or an ask for talk", arguments: likely)
    func likelyPairs(_ pair: SpokenPair) { check(pair) }

    static let unsure = SpokenPair.parse("""
        ULLL | Ciao, come stai? | Hey, how are you?
        ULLL | Come va? | How's it going?
        ULLL | Tutto bene? | Is everything okay?
        ULLL | Tutto bene? | Everything okay?
        ULLL | Mi senti? | Can you hear me?
        ULLL | Ci sei? | Are you there?
        ULLL | Bene, e tu? | Good, and you?
        ULLL | Come stai oggi? | How are you today?
        ULLL | Ciao, tutto bene? | Hi, you okay?
        ULLL | Che si dice? | What's up?
        ULLL | Piacere di conoscerti | Nice to meet you
        ULLL | Chi sei? | Who are you?
        ULLL | Come ti chiami? | What's your name?
        ULLL | Quanti anni hai? | How old are you?
        ULLL | Ti piace la musica? | Do you like music?
        ULLL | Parli italiano? | Do you speak English?
        ULLL | Il secondo | The second one
        ULLL | Aspetta un attimo | Wait a moment
        ULLL | Domani c'è la riunione? | Is the meeting tomorrow?
        ULLL | Questo non funziona | This isn't working
        ULLL | No, aspetta | No, wait
        ULLL | Hai visto la partita ieri? | Did you see the game yesterday?
        ULLL | Il file è stato salvato? | Has the file been saved?
        ULLL | Il file è stato salvato? | Was the file saved?
        ULLL | Dove sei? | Where are you?
        ULLL | Sai chi ho visto ieri? | Do you know who I saw yesterday?
        ULLL | Che fai stasera? | What are you doing tonight?
        ULLL | Chi è? | Who is it?
        ULLL | A che ora torni? | What time will you be back?
        ULLL | Quando torni a casa? | When are you coming home?
        ULLL | Dove hai messo le chiavi? | Where did you put the keys?
        ULLL | Dove ho messo le chiavi? | Where did I put my keys?
        ULLL | Quando arrivi? | When do you get here?
        ULLL | Dove abiti? | Where do you live?
        ULLL | Com'è andata la tua giornata? | How was your day?
        ULLL | Vieni a cena? | Are you coming to dinner?
        ULLL | Mi passi il sale? | Can you pass me the salt?
        ULLL | Puoi aprire la porta? | Can you open the door?
        ULLL | Mi apri la porta? | Could you open the door, please?
        ULLL | Puoi spegnere la luce? | Can you turn off the light?
        ULLL | Puoi comprare il pane? | Can you pick up some bread?
        ULLL | Puoi andare a prendere i bambini a scuola? | Can you pick up the kids from school?
        ULLL | Mi apri il vino? | Would you open the wine?
        ULLL | Lascia stare, apri Spotify. | Never mind, open Spotify.
        ULLL | Anzi no, la seconda | Actually no, the second one
        ULLL | Lascia stare la mail, apri Spotify | Forget the email, open Spotify
        ULLL | no, l'altro | no, the other one
        ULLL | Non quello, il secondo | Not that one, the second one
        ULLL | anche in inglese | also in Italian
        ULLL | anche in inglese | in Italian too
        ULLL | Aspetta, prima chiudi la mail | Wait, close the email first
        ULLL | solo quelli di oggi | only today's
        ULLL | la seconda | the second one
        ULLL | quello più economico | the cheaper one
        ULLL | aspetta | wait
        ULLL | più grande | bigger
        ULLL | quello a destra | the one on the right
        ULLL | prima quello rosso | the red one first
        ULLL | Hai finito? | Are you done?
        ULLL | Hai finito? | Have you finished?
        ULLL | e in inglese? | and in Italian?
        ULLL | Puoi riavviare il Mac? | Can you restart the Mac?
        ULLL | Puoi eseguire lo speed test? | Can you run a speed test?
        ULLL | Puoi installare l'aggiornamento? | Can you install the update?
        ULLL | Mi filtri le mail di oggi? | Can you filter today's emails?
        ULLL | Potresti prepararmi un riassunto? | Could you prepare a summary for me?
        ULLL | Ti dispiace aprire la mail? | Would you mind opening the email?
        ULLL | Hai capito? | Did you understand?
        ULLL | Hai capito? | Do you understand?
        ULLL | Come sta tua madre? | How is your mother?
        ULLL | Com'è andata? | How did it go?
        ULLL | Hai fame? | Are you hungry?
        ULLL | Hai sonno? | Are you sleepy?
        ULLL | Andiamo al cinema stasera? | Shall we go to the movies tonight?
        ULLL | Ti va una pizza? | Do you feel like pizza?
        ULLL | Vuoi venire con noi? | Do you want to come with us?
        ULLL | Sei arrivato? | Are you here yet?
        ULLL | Hai chiamato il dottore? | Did you call the doctor?
        ULLL | Hai chiuso la porta? | Did you close the door?
        ULLL | Hai aperto la mail? | Did you open the email?
        ULLL | Hai salvato il file? | Did you save the file?
        ULLL | Ho cambiato idea, apri Spotify | I changed my mind, open Spotify
        ULLL | No aspetta, chiudi quella | No wait, close that one
        ULLL | No aspetta, cerca i voli | No wait, search for flights
        ULLL | Un attimo | One moment
        ULLL | Un attimo | Just a second
        ULLL | Aspetta un secondo | Hold on a second
        ULLL | Più veloce | Faster
        ULLL | Di nuovo | Again
        ULLL | Solo la prima pagina | Only the first page
        ULLL | L'ultima | The last one
        ULLL | La terza | The third one
        ULLL | Meglio in italiano | Better in English
        ULLL | Non quella finestra | Not that window
        ULLL | Non importa | It doesn't matter
        ULLL | Buongiorno, come va? | Good morning, how's it going?
        ULLL | Hai dei sentimenti? | Do you have feelings?
        ULLL | Ti annoi mai? | Do you ever get bored?
        ULLL | Sei un robot? | Are you a robot?
        ULLL | Capisci l'italiano? | Do you understand Italian?
        ULLL | Mi capisci? | Do you understand me?
        ULLL | Mi ascolti? | Are you listening to me?
        ULLL | Vedete il mio schermo? | Can you see my screen?
        ULLL | Mi sentite? | Can you all hear me?
        ULLL | Giochi con me? | Will you play with me?
        ULLL | Posso avere un biscotto? | Can I have a cookie?
        ULLL | Siamo arrivati? | Are we there yet?
        ULUL | Ciao. | Hi.
        ULUL | Buongiorno. | Good morning.
        ULUL | Ciao OnlySky! | Hey OnlySky!
        ULUL | Non aprire niente | Don't open anything
        ULUL | Vorrei comprare un biglietto per Roma | I'd like to buy a ticket to Rome
        ULUL | Ho bisogno che tu apra la mail | I need you to open the email
        ULUL | Il volume è troppo alto | The volume is too loud
        ULUL | La pagina non si carica | The page won't load
        ULUL | Aiuto | Help
        ULUL | Lo schermo è tutto nero | The screen is all black
        ULUL | Secondo me dovresti chiudere la finestra | I think you should close the window
        ULUL | Ieri sono andato al mare con Luca, adesso cerca le foto | Yesterday I went to the beach with Luke, now find the photos
        ULUL | Avanti | Next
        ULUL | Marco hai visto le chiavi? | Mark have you seen the keys?
        ULUL | Parliamo dopo | Let's talk later
        ULUL | Passami il sale | Pass me the salt
        ULUL | Aiutami a scrivere una mail | Help me write an email
        ULUL | Vorrei che chiudessi quella scheda | I'd like you to close that tab
        ULUL | Gioca con tuo fratello | Play with your brother
        ULUL | Guarda che bello | Look how beautiful
        ULUL | Guarda la mamma | Look at mom
        ULUL | Guarda la partita con noi | Watch the game with us
        ULUL | Prepara la cena | Make dinner
        ULUL | Finisci i compiti | Finish your homework
        ULUL | Usa la testa | Use your head
        ULUL | Prendi le chiavi | Take the keys
        ULUL | Calcola che c'è traffico | Bear in mind there's traffic
        ULUL | Vedi se c'è il latte | See if there's any milk
        ULUL | Dividi il conto | Split the bill
        ULUL | Installa la lavatrice domani | Install the washing machine tomorrow
        ULUL | Fa caldo qui | It's hot in here
        ULUL | Sei bravissimo! | You're amazing!
        ULUL | Volevo chiederti di aprire la mail | I wanted to ask you to open the email
        ULUL | Mi serve il file del contratto | I need the contract file
        ULUL | Vorrei vedere le foto di ieri | I'd like to see yesterday's photos
        ULUL | Voglio cercare un volo | I want to search for a flight
        ULUL | Voglio tornare indietro | I want to go back
        ULUL | Fammi un riassunto di questa pagina | Give me a summary of this page
        ULUL | Intanto cerca un volo | Meanwhile, look for a flight
        ULUL | Dopo chiudi Safari | After that, close Safari
        ULUL | Va bene così | That's good enough
        ULUL | Domani parto per Londra | Tomorrow I'm leaving for London
        ULUL | La riunione è finita | The meeting is over
        ULUL | Marco ha detto che arriva | Mark said he's coming
        ULUL | Il treno è in ritardo | The train is late
        ULUL | Il cane ha mangiato tutto | The dog ate everything
        ULUL | Stasera c'è la partita | The game's on tonight
        ULUL | Buonanotte | Good night
        ULUL | Smettila di piangere | Stop crying
        ULUL | Aiutami con questa mail | Help me with this email
        ULUL | Chiama Marco | Call Mark
        ULUL | Chiama un taxi | Call a taxi
        ULUL | Prenota un tavolo per due | Book a table for two
        ULUL | Compra un biglietto | Buy a ticket
        ULUL | Svuota il cestino | Empty the trash
        ULUL | Tieni aperta questa finestra | Keep this window open
        ULUL | Lascia aperta la finestra | Leave the window open
        ULUL | Portami alla pagina principale | Take me to the home page
        ULUL | Dammi la lista dei file | Give me the list of files
        ULUL | Esci da Safari | Quit Safari
        ULUL | Analizza questa tabella | Analyze this table
        ULUL | Disegna un gatto | Draw a cat
        ULUL | Regola la luminosità | Adjust the brightness
        ULUL | Salta la pubblicità | Skip the ad
        ULUL | Esporta il documento in PDF | Export the document as a PDF
        ULUL | Mescola le uova e lo zucchero | Mix the eggs and the sugar
        ULUL | Scalda il forno a 180 | Preheat the oven to 180
        ULUL | Lascia un messaggio dopo il segnale | Leave a message after the tone
        ULUL | Attenda in linea | Please hold the line
        ULUL | Sei in muto | You're on mute
        ULUL | Prossima slide | Next slide
        ULUL | Torniamo a quel punto | Let's go back to that point
        ULUL | Vieni qui | Come here
        ULUL | Guarda qui | Look here
        ULUL | Lasciami in pace | Leave me alone
        ULUL | Dammi la mano | Give me your hand
        ULUL | Attento alla macchina | Watch out for the car
        ULUL | Lavati le mani | Wash your hands
        ULUL | Chiedi alla nonna | Ask grandma
        ULUL | Non toccare | Don't touch
        ULUL | Non aprire quella porta | Don't open that door
        ULUL | Nessuno si muova | Nobody move
        ULUL | Ti ho detto di aprire Safari | I told you to open Safari
        ULUL | Ho detto apri Safari | I said open Safari
        ULUL | Ho freddo, chiudi la finestra | I'm cold, close the window
        ULUL | Devo mandare una mail al commercialista | I have to send an email to the accountant
        ULUL | Mi piace questa foto, stampala | I like this photo, print it
        UULL | Google, che tempo fa? | Google, what's the weather like?
        UUUU | Marco, apri la porta | Mark, open the door
        UUUU | Marco, hai visto le chiavi? | Mark, have you seen the keys?
        UUUU | Mamma, cosa c'è per cena? | Mom, what's for dinner?
        UUUU | Marco, raccontami una barzelletta | Mark, tell me a joke
        UUUU | Marco, hai aperto la mail? | Mark, did you open the email?
        UUUU | Marco, mi apri la porta? | Mark, can you open the door?
        UUUU | Marco, apri la mail | Mark, open the email
        UUUU | Amore, apri la porta | Honey, open the door
        UUUU | Ragazzi, ascoltate | Guys, listen
        UkUk | Che bello | That's nice
        UkUk | Interessante, grazie | Interesting, thanks
        """)

    @Test("doubtful: only on a clear yes", arguments: unsure)
    func unsurePairs(_ pair: SpokenPair) { check(pair) }

    static let ignored = SpokenPair.parse("""
        aaaa | Sì. | Yes.
        aaaa | Ok, procedi | Ok, go ahead
        aaaa | Conferma | Confirm
        aaaa | Confermo | I confirm
        aaaa | Fallo pure | Do it
        aaaa | Va bene. | That's fine.
        aaaa | Va bene. | All right.
        aaaa | Non farlo | Don't do it
        aaaa | Certo | Of course
        aaaa | No grazie | No thanks
        aaaa | Autorizzo | I authorize it
        fLfL | E poi? | And then?
        ffff | Grazie per la visione | Thanks for watching
        ffff | Musica | Music
        fkfk | Grazie. | Thanks.
        fkfk | Boh | Huh
        fkfk | Uffa | Ugh
        fkfk | Grazie | Thank you
        fkfk | OnlySky, grazie | OnlySky, thanks
        sLsL | Perché? | Why?
        sksk | Interessante | Interesting
        ssss | Domani | Tomorrow
        tLLL | Ho cambiato idea. | I changed my mind.
        tLtL | Ieri sono andato al mare con Luca. | Yesterday I went to the beach with Luke.
        tLtL | Secondo me ha ragione lui. | I think he's right.
        tLtL | Lui ha detto che arriva domani. | He said he's coming tomorrow.
        tLtL | Io non ci vado stasera. | I'm not going tonight.
        tLtL | Mi sono svegliato tardi stamattina. | I woke up late this morning.
        tLtL | Abbiamo finito la riunione alle sei. | We finished the meeting at six.
        tLtL | Era bellissimo, davvero. | It was beautiful, really.
        tLtL | Non lo so. | I don't know.
        tLtL | Mi piace molto questa canzone. | I really like this song.
        tLtL | Senti, ieri ho visto Marco al bar. | Listen, yesterday I saw Mark at the bar.
        tLtL | Sono stanco oggi. | I'm tired today.
        tLtL | Ho cambiato lavoro. | I changed jobs.
        tLtL | Ieri ho letto un bel libro | I read a good book yesterday
        tLtL | Lei ha chiuso il negozio l'anno scorso | She closed the shop last year
        tLtL | Mio fratello ha aperto un ristorante | My brother opened a restaurant
        tLtL | Stamattina ho fatto colazione tardi | This morning I had breakfast late
        tLtL | L'altro giorno ho visto Anna | The other day I saw Anna
        tLtL | Ho comprato il pane e il latte | I bought bread and milk
        tLtL | Hanno chiuso la strada | They closed the road
        tLtL | Mi sembra un po' lento. | It seems a bit slow to me.
        tLtL | Mi ha mandato la lista ieri | He sent me the list yesterday
        tLtL | Abbiamo controllato il conto due volte | We checked the bill twice
        tLtL | Sono contento | I'm happy
        tLtL | Mi sono fatto male | I hurt myself
        tLtL | Penso che sia tardi | I think it's late
        tLtL | Credo che piova | I think it's raining
        tLtL | Praticamente non ho dormito | Basically I didn't sleep
        tLtL | Mio fratello ha chiuso la porta | My brother closed the door
        tLtL | Loro chiudono alle nove | They close at nine
        tLtL | Ho aperto la finestra stamattina | I opened the window this morning
        tLtL | Abbiamo salvato tutto | We saved everything
        tLtL | Lei legge molto | She reads a lot
        tLtL | Lui ha tagliato il pane | He cut the bread
        tLtL | Ho messo i bambini a letto | I put the kids to bed
        tLtL | Ho letto la tua mail | I read your email
        tLtL | Ti ho mandato la lista | I sent you the list
        tLtL | Ti ho già mandato il file | I already sent you the file
        tktk | Ho capito, grazie | I understand, thanks
        tktk | Ho capito | I see
        tttt | Pronto, chi parla? | Hello, who's calling?
        tttt | Ciao Marco, come stai? | Hi Mark, how are you?
        tttt | Ci sentiamo dopo. | Talk to you later.
        tttt | Ciao ciao | Bye bye
        tttt | Buongiorno a tutti | Good morning everyone
        tttt | Ci vediamo domani. | See you tomorrow.
        tttt | Come stai, Marco? | How are you, Mark?
        tttt | Come stai Marco? | How are you Mark?
        tttt | Come stai mamma? | How are you mom?
        tttt | Sono stanco, amore | I'm tired, honey
        tttt | A domani | See you tomorrow
        tttt | Ci sentiamo domani per il contratto | Talk to you tomorrow about the contract
        tttt | Arrivederci | Goodbye
        tttt | A presto | See you soon
        tttt | Ok ciao | Ok bye
        tttt | Buongiorno Marco | Good morning Mark
        tttt | Ehi Marco | Hey Mark
        tttt | Buonasera a tutti, iniziamo | Good evening everyone, let's begin
        """)

    @Test("ignored: people talking, fillers, approvals", arguments: ignored)
    func ignoredPairs(_ pair: SpokenPair) { check(pair) }

    @Test("the instant commands know these in English: with nobody else talking they run at once", arguments: ["Go back to the previous tab", "Switch to the next tab"])
    func surerInEnglish(_ sentence: String) { #expect(verdicts(sentence) == "CCLL", "\(verdicts(sentence))") }

    private func check(_ pair: SpokenPair) {
        #expect(verdicts(pair.italian) == pair.expected, "\(pair.italian) → \(verdicts(pair.italian))")
        #expect(verdicts(pair.english) == pair.expected, "\(pair.english) → \(verdicts(pair.english))")
    }
}

@Suite("English — sentences that only English makes ambiguous")
struct OpenMicEnglishTrapTests {
    @Test("a noun, a manner of speaking or something only a person does, opened by a word that is also an order: the judge must say yes first", arguments: [
        "Play time is over", "Show business is tough", "Check engine light is on", "Share prices fell again today", "Press conference at ten", "Start date is Monday",
        "Close friends of ours came over", "Close call yesterday", "Close enough", "Close to the station there's a bar", "Open house on Sunday", "Sort of", "Sort of tired today",
        "Search results are wrong", "Print quality is awful", "Update went fine", "Order in the court", "Cut scenes were great", "List prices went up", "Copy of the contract",
        "Check is in the mail", "Go figure", "Go for it", "Go on then", "Tell me about it", "Make yourself at home", "Make sure you lock the door", "Pick me up at eight", "Hit me", "Hit the road",
        "Cut the crap", "Check please", "Move over", "Stop crying", "Stop hitting your sister", "Search me", "Show some respect", "Send him in",
        "Send help", "Save me a seat", "Save some for me", "List of things to buy", "Switch places with me", "Play nice", "Play with me", "Play with your brother", "Read my lips",
        "Could you repeat that?", "Set the table", "Change the subject",
    ])
    func noOrder(_ sentence: String) {
        #expect(filter.judge(sentence, context: contexts[0]) == .unsure, "\(sentence)")
        for context in contexts { #expect(filter.judge(sentence, context: context) != .command, "\(sentence) in \(context)") }
    }

    @Test("somebody tells something, with a verb written like an order: it never leaves the Mac while nobody talks with OnlySky", arguments: [
        "I read a good book yesterday", "I read your email yesterday", "I put the kids to bed at nine", "I went to the store and put gas in the car", "I hit my head", "He cut his finger",
        "She shares everything online", "They open at nine", "They stop at the next station", "I love that show", "I saw a great play last night", "He gave me a list of books",
        "My boss wants the list by five", "I got a call from the bank", "We had a long call this morning", "I check my email every morning", "We share an office",
        "My favorite show starts at nine", "I watched the show and read a book", "He told me to send the email", "She asked me to check the numbers", "They told us to press the button",
        "And then she said open the window", "So I told him to delete the file", "I'll share my screen", "I'll send you the file", "I'll call you back", "I'm going to print the tickets",
        "I can't open the jar", "Sorry, I was on mute", "Listen, yesterday I saw Mark at the bar", "I'd say close enough", "Yesterday I went to look for a house",
    ])
    func stories(_ sentence: String) {
        #expect(verdicts(sentence) == "tLtL", "\(sentence) → \(verdicts(sentence))")
    }

    @Test("a statement that also asks for something is still heard", arguments: [
        "I'm cold, close the window", "I'm tired, put some music on", "I need you to open the email", "I want you to check the numbers", "I'd like to buy a ticket to Rome", "I said open Safari",
        "I told you to open Safari", "I should send an email to the accountant", "We need to close all these tabs", "I'm done, so close everything", "I can't find it, can you search for it",
        "My hands are full, please open the email", "I like this photo, print it",
    ])
    func statementsThatAsk(_ sentence: String) {
        #expect(filter.judge(sentence, context: contexts[0]) == .unsure, "\(sentence)")
    }

    @Test("calls, meetings, videos and goodbyes: ignored in every context", arguments: [
        "Hello, who's calling?", "Hello, this is Mark speaking", "Hello, this is the pharmacy", "Thanks for calling, how can I help you?", "Bye", "Ok bye", "Alright, bye", "Talk to you later",
        "Sounds good, talk soon", "Ok, talk to you later", "See you at eight", "Take care", "Have a nice day", "Have a good one", "Hi Mark, how are you?", "Good morning everyone",
        "Thanks for watching", "Thank you all.", "Thank you for listening", "Please subscribe",
    ])
    func amongPeople(_ sentence: String) {
        for context in contexts {
            guard case .ignore = filter.judge(sentence, context: context) else { Issue.record("\(sentence) in \(context)"); continue }
        }
    }

    @Test("recipes, meetings, films, children: never certain, whatever the context", arguments: [
        "Add the onions and cook for five minutes", "Add two tablespoons of olive oil", "Cut the chicken into strips", "Put the flour in a bowl", "Remove from the heat", "Preheat the oven to 180",
        "Next, add the flour and stir", "You just click on the link and it opens", "First, open the app and go to settings", "In this video I'll show you how to edit photos",
        "You're on mute", "Can you guys hear me?", "Can everybody see my screen?", "Next slide, please", "Let's circle back to that", "Let me share my screen", "Does anyone have questions?",
        "Can we close the deal?", "Can we move the meeting to Thursday?", "The client wants to move the deadline", "Press one for sales", "Please leave a message after the tone",
        "Open fire!", "Close the gates!", "Hold the door", "Put your hands up", "Drop the gun", "Run, they're coming", "Read him his rights", "Tell her I love her", "Follow that car", "Nobody move",
        "Mommy, look", "Mom, can you open this?", "Can you play with me?", "Can I play?", "Stop it, that's mine", "Give it to me", "Go wash your hands", "Go ask your father", "Put your shoes on",
        "Make your bed", "Make dinner", "Make me a coffee", "Open your mouth", "Open your eyes", "Open your notebook", "Close your eyes", "Finish your homework", "Turn off the oven", "Turn the oven off",
        "Answer the door", "Pick up the kids at five", "Look at me", "Look what you did", "Use a fork", "Try the soup", "Run the dishwasher", "Fix the sink", "Raise your hand", "Lower your voice",
        "Go home", "Go to school", "Order a pizza for tonight", "Open the email, Mark", "Open the email Mark",
    ])
    func neverCertain(_ sentence: String) {
        for context in contexts { #expect(filter.judge(sentence, context: context) != .command, "\(sentence) in \(context)") }
    }

    @Test("a question about people is not taken for one about the screen because of a «see»", arguments: [
        "Where did you see him?", "What did you see yesterday?", "What movie should we see tonight?", "Which one did you see?", "Who did you see there?", "Where can I see you?",
    ])
    func seeing(_ question: String) {
        for context in contexts { #expect(filter.judge(question, context: context) != .command, "\(question) in \(context)") }
        #expect(filter.judge("What do you see?", context: contexts[0]) == .command)
    }

    @Test("a question for somebody else is never promoted by its first word", arguments: [
        "What time will you be back?", "When do you get here?", "Where do you live?", "What are you doing tonight?", "Where did I put my keys?", "Do you know who I saw yesterday?",
        "Do you know what I mean?", "Come over for dinner tonight?", "Would you like some coffee?", "Will you marry me?", "Have you seen my keys?", "Why aren't you coming?",
    ])
    func personQuestions(_ question: String) {
        #expect(filter.judge(question, context: contexts[0]) == .unsure, "\(question)")
    }

    @Test("questions for an assistant with the same words", arguments: [
        "How do I change the password?", "Do you know where I can find the settings?", "How do you change the password?", "What state is it in?", "What's the best way to do it?",
        "Why aren't you answering?", "Do you think I should wait?", "What am I looking at?",
    ])
    func assistantQuestions(_ question: String) {
        #expect(filter.judge(question, context: contexts[0]) == .likelyCommand, "\(question)")
    }

    @Test("in the owner's own voice, in conversation, what is for a person is still asked about", arguments: [
        "Put your shoes on", "Close the fridge", "Take the keys", "Tell her I love her", "Go to school", "Send Mark to get the bread", "Read the email I sent you", "Delete the photo", "Erase the disk",
        "Send the photo", "Order a pizza", "Turn off the oven", "Play cards with me",
    ])
    func ownerSpeaking(_ sentence: String) {
        #expect(filter.judge(sentence, context: OpenMicContext(inConversation: true, ownerSpeaking: true)) != .command, "\(sentence)")
    }

    @Test("in the owner's own voice, in conversation, a clear order needs no judge", arguments: [
        "Change the song", "Turn the volume up", "Set a timer for ten minutes", "Close the window", "Alright, close all the windows", "Find cheap flights to Rome", "Yes, open the email",
    ])
    func ownerOrders(_ sentence: String) {
        #expect(filter.judge(sentence, context: OpenMicContext(inConversation: true, ownerSpeaking: true)) == .command, "\(sentence)")
    }

    @Test("an Italian sentence with an English word in it is judged as Italian", arguments: [
        ("I download non partono", "ULUL"), ("I file non si aprono", "tLtL"), ("Ieri ho fatto il download del programma", "ULUL"), ("Show a Milano domani sera", "LLLL"), ("Set a Roma per il nuovo film", "ULUL"),
        ("Update del sistema alle tre", "ULUL"), ("Call alle tre con il cliente", "ULUL"), ("Click day per il bonus", "LLLL"), ("Download Spotify gratis", "LLLL"), ("Come sale il prezzo?", "LLLL"),
        ("Create voi le pagine del sito", "LLLL"), ("So esci pure da Slack", "ULUL"), ("Domani ho una call", "ULUL"), ("Record mondiale ieri sera", "ULUL"), ("Fine settimana al mare?", "ULLL"),
    ])
    func italianWithLoanwords(_ sentence: String, _ expected: String) {
        #expect(verdicts(sentence) == expected, "\(sentence) → \(verdicts(sentence))")
    }
}

@Suite("English — the other readings of a sentence")
struct OpenMicEnglishReadingTests {
    @Test("what only adds to the running task", arguments: [
        ("E aprimi il calendario", "And open the photos"), ("Poi apri la seconda mail", "Then open the second email"), ("E poi chiudi Safari", "And then close Safari"),
        ("Intanto cerca un volo", "Meanwhile, look for a flight"), ("Nel frattempo apri Spotify", "In the meantime, open Spotify"), ("Dopo chiudi Safari", "After that, close Safari"),
    ])
    func additions(_ italian: String, _ english: String) {
        #expect(filter.isAddition(italian), "\(italian)")
        #expect(filter.isAddition(english), "\(english)")
    }

    @Test("what may say that the task is not right is no addition", arguments: [
        ("E togli il filtro", "And remove the filter"), ("E mai più di due", "And never more than two"), ("Poi ripeti", "Then repeat it"), ("E correggi il titolo", "And fix the title"),
        ("E lascia quelli", "And leave those"), ("E chiudila", "And close it"),
    ])
    func noAdditions(_ italian: String, _ english: String) {
        #expect(!filter.isAddition(italian), "\(italian)")
        #expect(!filter.isAddition(english), "\(english)")
        #expect(filter.mayCorrect(english), "\(english)")
    }

    @Test("dropping the task for another request", arguments: [
        ("Lascia stare, apri Spotify", "Never mind, open Spotify", "open Spotify"), ("Ho cambiato idea, apri Spotify", "I changed my mind, open Spotify", "open Spotify"),
        ("No aspetta, cerca i voli", "No hold on, search for flights", "search for flights"), ("Cambia, apri Spotify", "Change that, open Spotify", "open Spotify"),
        ("Lascia stare, alza il volume", "Forget it, change the song", "change the song"), ("Lascia stare, esegui lo speed test", "Never mind, run a speed test", "run a speed test"),
    ])
    func replacements(_ italian: String, _ english: String, _ request: String) {
        #expect(filter.replacement(in: italian) != nil, "\(italian)")
        #expect(filter.replacement(in: english) == request, "\(english) → \(filter.replacement(in: english) ?? "nil")")
    }

    @Test("asking OnlySky to stop listening", arguments: [
        "Turn the mic off", "Turn the microphone off", "Mute the microphone", "Mute the mic for now", "Switch off the microphone", "Disable the microphone, please", "Don't listen anymore", "Turn off your microphone",
        "OnlySky, stop listening", "Stop listening for now",
    ])
    func stopListening(_ sentence: String) {
        #expect(filter.isStopListening(sentence), "\(sentence)")
        for context in contexts { #expect(filter.judge(sentence, context: context) == .command, "\(sentence)") }
    }

    @Test("not every «mute» and «turn off» stops the listening", arguments: ["Mute the video", "Turn off the music", "Stop listening to that song", "Turn the volume off"])
    func noStopListening(_ sentence: String) {
        #expect(!filter.isStopListening(sentence), "\(sentence)")
    }

    @Test("asking to wait", arguments: ["Hang on", "Hang on a second", "Hold on a minute", "Just a minute", "One sec", "Wait a sec, please"])
    func pauses(_ sentence: String) {
        #expect(filter.isPauseRequest(sentence), "\(sentence)")
    }

    @Test("words that only say to go on with what the panel shows, in both languages; anything more is another instruction", arguments: [
        ("Confermo", "I confirm", true), ("Va bene", "That's fine", true), ("Autorizzo", "I authorize it", true), ("Sì, mandalo", "Yes, send it", true), ("Procedi pure", "Go right ahead", true),
        ("Non farlo", "Don't do it", true), ("Mandalo a Paolo", "Send it to Paul", false), ("Sì, ma cambia il titolo", "Yes, but change the title", false), ("Cancella la seconda", "Delete the second one", false),
    ])
    func approvals(_ italian: String, _ english: String, _ only: Bool) {
        // A refusal is ignored as an approval is: neither is an instruction, and only a click approves.
        let refusal = english.hasPrefix("Don't")
        #expect(filter.onlyApproves(italian) == (only && !refusal), "\(italian)")
        #expect(filter.onlyApproves(english) == (only && !refusal), "\(english)")
        #expect(verdicts(english) == verdicts(italian), "\(english) → \(verdicts(english)), \(verdicts(italian)) in Italian")
    }

    @Test("with its name, said to nobody else", arguments: ["OnlySky, are you there?", "Are you ready, OnlySky?", "OnlySky, do you hear me?", "OnlySky, are you awake?"])
    func presence(_ sentence: String) {
        #expect(filter.judge(sentence, context: contexts[0]) == .command, "\(sentence)")
    }

    @Test("the name is dropped after an English greeting too")
    func nameDropped() {
        #expect(OnlySkyName.dropped(from: "Hi OnlySky, open Safari") == "Hi , open Safari")
        #expect(OnlySkyName.dropped(from: "Ciao OnlySky, apri Safari") == "Ciao , apri Safari")
    }

    @Test("a sentence that ends on its preposition or on its particle is finished", arguments: [
        ("What's the weather like?", true), ("What are you looking at?", true), ("What is this for?", true), ("Turn the lights on.", true), ("Zoom in.", true), ("Search for flights to", false),
        ("Search for flights to.", false), ("Open the.", false), ("Write to Mark and.", false), ("Che tempo fa domani?", true), ("Cercami un volo per.", false),
    ])
    func finished(_ sentence: String, _ over: Bool) {
        #expect(filter.looksFinished(sentence) == over, "\(sentence)")
    }

    @Test("talk, questions and requests are told apart in both languages", arguments: [
        ("Come stai oggi?", "How are you today?", true, true), ("Cosa sai fare?", "What can you do?", true, true), ("Raccontami una barzelletta", "Tell me a joke", true, false), ("Dammi un consiglio", "Give me some advice", true, false),
        ("Tutto bene?", "Is everything okay?", true, true), ("Capisci l'italiano?", "Do you understand Italian?", true, true), ("Come si fa?", "How do you do that?", false, true),
        ("Puoi cambiare canzone?", "Can you change the song?", false, false), ("Il file è stato salvato?", "Was the file saved?", false, true), ("Apri il file", "Open the file", false, false),
    ])
    func talkAndQuestions(_ italian: String, _ english: String, _ talk: Bool, _ question: Bool) {
        for sentence in [italian, english] {
            #expect(filter.isTalk(sentence) == talk, "\(sentence)")
            #expect(filter.isQuestion(sentence) == question, "\(sentence)")
        }
    }
}
