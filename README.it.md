<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/logo-light.png">
    <img src="assets/logo-light.png" alt="OnlySky" width="360">
  </picture>
</h1>

<p align="center">
  <a href="https://github.com/giusenico/onlysky-mac/actions/workflows/ci.yml"><img src="https://github.com/giusenico/onlysky-mac/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licenza-MIT-blue" alt="MIT"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-111111?logo=apple&logoColor=white" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/Apple%20silicon-M1%2B-555555" alt="Apple silicon">
</p>

<p align="center"><b>Chiedi al tuo Mac. Ci pensa lui.</b><br>Un agente vocale open source per macOS: ascolta, guarda lo schermo e agisce. Ciò che conta lo approvi tu, con un clic.</p>

<p align="center"><a href="https://github.com/giusenico/onlysky-mac/releases/latest/download/OnlySky.dmg"><b>Scarica per Mac</b></a><br><sub>macOS 26 o successivo, chip Apple. In italiano e in inglese. Leggi <a href="#installazione">come aprirlo la prima volta</a>.</sub></p>

<p align="center"><a href="#installazione">Installazione</a> · <a href="#come-si-usa">Come si usa</a> · <a href="#sicurezza">Sicurezza</a> · <a href="#privacy-cosa-esce-dal-mac-e-quando">Privacy</a> · <a href="#quanto-costa">Costi</a> · <a href="#architettura">Architettura</a><br><sub><a href="README.md">Read this in English</a></sub></p>

<p align="center">
  <a href="https://github.com/giusenico/onlysky-mac/releases/download/v0.2.0/OnlySky-film-it.mp4"><img src="assets/film-it.webp" alt="OnlySky in azione: gli si chiede di accendere il Bluetooth e collegare le cuffie; guarda la finestra, porta il puntatore sull’interruttore e su Collega, li clicca e dice che è fatto." width="820"></a><br>
  <b><a href="https://github.com/giusenico/onlysky-mac/releases/download/v0.2.0/OnlySky-film-it.mp4">Guarda il film</a></b><br>
  <sub>Si scarica (25 MB): 69 secondi, con l’audio. È un’animazione: l’interfaccia è ridisegnata dall’app e le attese sono accorciate.</sub>
</p>

Parla al Mac e lui fa quello che chiedi. OnlySky è un'app per la barra dei menu di macOS, scritta in Swift. Ti ascolta, capisce cosa vuoi e poi **ti mostra
dove cliccare** oppure **lo fa al posto tuo**: muove il puntatore, clicca, scrive e scorre nell'app che hai davanti.

- I comandi semplici («apri Safari», «scorri giù») partono sul Mac, senza modello e senza costi.
- Per tutto il resto usa Claude, con la **tua** chiave API di Anthropic.
- La voce diventa testo sul Mac. L'audio non esce mai.
- Inviare, pagare, eliminare e le altre azioni rischiose aspettano un **tuo clic vero**. La voce non può mai approvarle.


> **Stato: agli inizi (0.3.0).** Sbaglia ancora, e comanda un computer vero: leggi [Sicurezza](#sicurezza) prima di passare ad «Azione».

> **Due lingue.** Interfaccia, messaggi, comandi e voce funzionano in italiano e in inglese: vedi [Lingue](#lingue).

## Cosa fa

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark-it.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/hero-light-it.png">
    <img src="assets/hero-light-it.png" alt="Chiedi al tuo Mac. Ci pensa lui. Il puntatore di OnlySky clicca l'interruttore del Bluetooth mentre la barra in basso racconta il passo.">
  </picture>
</p>

| Tu dici | Cosa succede |
|---|---|
| «apri Safari», «scorri giù», «nuova scheda in Safari» | Subito, sul Mac, senza modello |
| «clicca Invia» | Cerca nella finestra davanti il comando con quel nome e lo clicca; per Invia aspetta il tuo clic |
| «cerca su Google voli per Roma» | Apre una scheda nel browser predefinito e cerca |
| «cosa c'è sullo schermo?», «riassumi questa pagina» | Guarda lo schermo, o legge tutto il testo della finestra, e risponde per iscritto |
| «apri le Note e scrivi la lista della spesa» | Fa più passi, anche in più app, guardando lo schermo mentre procede |
| «mostrami dove si attiva la modalità scura» | Indica il comando e spiega, senza cliccare |
| «cerchia i due titoli più importanti» | Disegna segni sopra lo schermo; i clic li attraversano |
| «fammi uno schema mentre parlo» | Apre una lavagna e disegna uno schema mentre parli |
| «traduci questo in inglese», «accorcialo» | Cambia il testo selezionato; «annulla» rimette il tuo |
| «inizia a dettare» … «fine dettatura» | Scrive quello che dici, mentre lo dici |
| «mostra i numeri», poi «dodici» | Mette un numero su ogni comando e clicca quello che dici |
| «timer di dieci minuti», «avvisami quando finisce il download» | Te lo ricorda, o fa ciò che hai chiesto quando succede |
| «abbassa il volume», «metti la finestra a sinistra», «fai uno screenshot» | Subito, sul Mac |
| «in background, …» | Passa un lavoro lungo al tuo Claude Code, se ce l'hai; anche in una cartella che nomini |
| «ricorda che per la musica uso Spotify» | Tiene a mente la preferenza |
| «cosa posso dire?» | Elenca qualche frase adatta all'app davanti |
| «ferma» | Ferma il compito; «ferma tutto», o Esc due volte, ferma anche quelli in background |

Puoi cambiare idea mentre lavora («lascia stare, apri Spotify») o aggiungere qualcosa («e mettilo in grassetto»).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/board-dark-it.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/board-light-it.png">
    <img src="assets/board-light-it.png" alt="La lavagna dal vivo: uno schema disegnato mentre qualcuno spiega come si approva una spesa." width="620">
  </picture>
  <br><sub>La lavagna dal vivo, disegnata mentre parli.</sub>
</p>

## Cosa non fa

- Non approva niente da solo e non scrive password: finché il cursore è in un campo password non agisce e non guarda.
- Non lavora nei gestori di password, in Accesso Portachiavi, né nelle proprie finestre.
- Non gioca a giochi veloci e non segue un video dal vivo: guarda immagini ferme, un passo alla volta.
- Non ha una parola di attivazione. Con l'ascolto continuo acceso, una frase di un video, di una telefonata o di un'altra persona può sembrare una
  richiesta.
- Riconoscere la tua voce («Ascolta solo me») è una comodità, non una serratura: una registrazione può ingannarlo.
- Non è un prodotto per l'accessibilità e non è stato provato come tale.

## Cosa serve

| | |
|---|---|
| macOS | 26.0 o successivo |
| Mac | Con chip Apple. Il modello vocale non si carica sui Mac Intel, dove OnlySky non è mai stato provato |
| Spazio | Circa 500 MB per il modello vocale |
| Chiave API di Anthropic | Per tutto, tranne i comandi istantanei e i clic per nome. [Si crea qui](https://platform.claude.com/) |
| Claude Code | Facoltativo, solo per «in background …» |

## Installazione

### Scarica l'app

1. **[Scarica OnlySky.dmg](https://github.com/giusenico/onlysky-mac/releases/latest/download/OnlySky.dmg)**, aprilo e trascina OnlySky in Applicazioni.
2. Aprila. macOS dice che non può controllare l'app e non la apre: OnlySky **non è autenticata da Apple**, perché serve un account sviluppatore a pagamento.
3. Se ti fidi, apri **Impostazioni di Sistema › Privacy e sicurezza**, scorri fino al messaggio su OnlySky e clicca **Apri comunque**. Succede una volta per versione.

Non devi fidarti sulla parola. Il file lo costruisce GitHub dal codice che vedi qui, mai il computer di qualcuno, e GitHub firma una dichiarazione che lo dice. Con la
[riga di comando di GitHub](https://cli.github.com/) puoi controllarla:

```bash
gh attestation verify ~/Downloads/OnlySky.dmg -R giusenico/onlysky-mac \
  --signer-workflow giusenico/onlysky-mac/.github/workflows/release.yml
```

**Aggiornamenti.** L'app non si aggiorna da sola. Per macOS una versione nuova è un'app nuova: togli OnlySky con «−» dagli elenchi Accessibilità e Registrazione schermo
nelle Impostazioni di Sistema, poi ridai i permessi. Se la compili tu con un tuo certificato non succede (vedi [La firma](#la-firma-cosa-succede-quando-ricompili)).

### Oppure compilala dal codice

Servono Xcode con l'SDK di macOS 26 o successivo (sviluppato e provato con Xcode 27.3, Swift 6.4) e 2–4 GB per le cartelle di compilazione.

```bash
git clone https://github.com/giusenico/onlysky-mac.git
cd onlysky-mac
./scripts/setup.sh          # controlla il Mac, crea build/OnlySky.app e dice cosa fare dopo
open build/OnlySky.app
```

`./scripts/setup.sh --check` controlla soltanto e non compila. `scripts/make-app.sh` è la sola compilazione.

### Il primo avvio

Al primo avvio una finestra ti guida tra i permessi e il modello vocale:

1. **Concedi i permessi** (vedi sotto). Ognuno viene chiesto solo quando clicchi il suo pulsante.
2. **Scarica il modello vocale** («Prepara la voce»): circa 480 MB, una volta sola. Nel frattempo puoi scrivere le richieste nel pannello sotto la nuvola.
3. **Aggiungi la tua chiave API**, lì o più tardi in Impostazioni › Chiave API. L'app la tiene nel Portachiavi, dove
   macOS non la lascia leggere ad altri programmi senza chiedertelo.

OnlySky sta nella barra dei menu (una piccola nuvola: cliccala) e non ha un'icona nel Dock.

### I permessi, e perché

| Permesso di macOS | Perché |
|---|---|
| Accessibilità | Per leggere i comandi dell'app davanti, muovere il puntatore, cliccare, scrivere e accorgersi del tasto per parlare e di Esc |
| Registrazione schermo e audio di sistema | Per guardare lo schermo quando una richiesta lo richiede, e capire quando si è fermato dopo un'azione. L'audio di sistema non viene registrato |
| Microfono | Per sentirti mentre tieni premuto il tasto per parlare, o sempre se accendi l'ascolto continuo |

Se l'Accessibilità da sola non basta per il tasto, OnlySky chiede anche il Monitoraggio input. Non usa il permesso «Riconoscimento vocale» di Apple.

### La firma: cosa succede quando ricompili

macOS lega i permessi alla firma dell'app. `make-app.sh` firma con la prima identità di firma del codice che trova sul Mac, o con quella indicata in
`ONLYSKY_SIGN_IDENTITY` (il suo SHA-1 o il nome esatto, come li elenca `security find-identity -v -p codesigning`).

**Senza un'identità firma «ad hoc», e te lo dice.** L'app funziona, ma per macOS ogni compilazione è un'app nuova:

- i permessi vanno dati di nuovo. Se in Impostazioni di Sistema l'interruttore è già acceso ma non funziona nulla, togli OnlySky dall'elenco con «−» e
  aggiungilo di nuovo;
- il Portachiavi può richiederti se OnlySky può leggere la chiave API.

Per evitarlo aggiungi un account Apple a Xcode (Settings › Accounts, poi Manage Certificates › + › Apple Development; basta un account gratuito) e
ricompila.

## Come si usa

<p align="center">
  <img src="assets/modes-it.png" alt="Due modalità. Guida indica il punto giusto e non clicca e non scrive mai. Azione muove il puntatore, clicca, scrive e scorre. Esc due volte ferma tutto, in entrambe.">
</p>

**Parla.** Tieni premuto il tasto Opzione destro (⌥), parla, lascialo. Un tocco breve sullo stesso tasto accende o spegne l'ascolto continuo: da lì in poi
basta parlare. Puoi anche scrivere, nel pannello sotto la nuvola o con ⌥⇧ Spazio da qualsiasi app. I tasti si cambiano nelle impostazioni.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark-it.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/panel-light-it.png">
    <img src="assets/panel-light-it.png" alt="Il pannello che si apre sotto la nuvola nella barra dei menu: OnlySky è al lavoro, con il pulsante Ferma; un campo per scrivere; Guida e Azione; un compito in background e un timer, ognuno con il pulsante per toglierlo; la spesa del mese." width="340">
  </picture>
</p>

**Due modalità.**

- **Guida** è quella predefinita a ogni avvio: OnlySky indica e spiega, e non tocca nulla.
- **Azione** usa davvero il tuo puntatore e la tastiera. Al prossimo avvio torna in Guida, a meno che tu non scelga «Ricorda».

La Guida usa gli stessi modelli di Azione: manda a Claude le stesse cose e costa lo stesso.

**Fermalo.** Esc due volte, veloce, ferma tutto e spegne il microfono. Dire «ferma» ferma il compito. Un tuo clic, uno scorrimento o un tasto lo mettono in
pausa; riprende da solo poco dopo che ti sei fermato. Muovere soltanto il puntatore non lo mette in pausa.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/states-dark-it.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/states-light-it.png">
    <img src="assets/states-light-it.png" alt="La barra in sei stati: ascolta, pensa, agisce, aspetta il tuo clic, tocca a te, risponde.">
  </picture>
</p>

### Lingue

OnlySky parla **italiano e inglese**.

- **Ciò che scrive** segue la lingua del Mac. Si cambia in Impostazioni › Generale › Lingua.
- **Ciò che ascolta** è in Impostazioni › Voce › Parli in: italiano, inglese o entrambi. «Automatica» ascolta le lingue del Mac. Con entrambe accese, decide a ogni frase.
- I comandi sono capiti nelle due lingue, qualunque cosa tu scelga.

La voce la riconosce il modello che scarichi. Se macOS ha già un suo riconoscimento sul Mac per la tua lingua, OnlySky usa anche quello e tiene il testo più sicuro. Non chiede mai a
macOS di scaricarne uno. La voce è stata misurata solo su parlato sintetico: con un accento forte o in una stanza rumorosa andrà peggio.

## Quanto costa

Paghi direttamente Anthropic. OnlySky non ha un server e non fa pagare nulla.

Queste sono **stime calcolate dal listino, non misure**:

| | Stima |
|---|---|
| Comandi istantanei, clic per nome | 0 $ |
| Un comando breve al modello veloce (Haiku 5.5, solo testo) | circa 0,001 $ |
| Un passo di un compito che guarda lo schermo (Sonnet 5.6) | circa 0,01–0,05 $; un compito breve 0,05–0,30 $ |
| «Pensa bene», o un compito di oltre 10 passi (Opus 5.6) | circa il doppio di Sonnet |
| Capire se una frase dubbia era per OnlySky | circa 0,0001 $ l'una, al massimo 20 al minuto |
| Parlare con la lavagna aperta | circa 0,01–0,02 $ al minuto |
| «In background …» | usa il tuo Claude Code e conta nel suo piano |

L'app calcola con questi prezzi, in dollari per milione di token (`Pricing.swift`): Haiku 5.5 0,10 in entrata / 0,50 in uscita (0,50 / 2,50 oltre 100.000 token),
Sonnet 5.6 2 / 10, Opus 5.6 4 / 20. Possono essere cambiati: controlla il listino di Anthropic.

C'è un **tetto mensile di 100 $, che puoi cambiare** (Impostazioni › Limiti, da 1 $), con un avviso all'80%. Può essere superato al massimo di una richiesta.
All'inizio tienilo basso. Un singolo compito ha un limite di tempo (300 secondi dalla tua ultima frase) ma non un limite di spesa suo. Per vedere quanto ha
contato OnlySky:

```bash
swift run onlysky bench journal --days 7
```

L'unica cifra ufficiale è quella della console di Anthropic.

## Privacy: cosa esce dal Mac, e quando

Non c'è un server di OnlySky, né un account, né telemetria. L'app parla solo con l'API di Anthropic e con Hugging Face, per i modelli che scegli di scaricare.

| Cosa | Quando | Dove va |
|---|---|---|
| **L'audio** | Mai | — |
| La tua frase, le preferenze salvate, il nome dell'app e della finestra davanti e i nomi di al massimo 150 suoi comandi | Una richiesta per il modello veloce | Anthropic |
| Tutto questo, più **un'immagine dello schermo con la finestra davanti**, i nomi delle app aperte e, se serve, il testo della finestra davanti | Una richiesta che deve guardare, anche in Guida | Anthropic |
| La stessa richiesta, immagine compresa, **prima di sapere se parlavi con OnlySky** | Con l'ascolto continuo, quando una frase sembra un ordine. Al massimo due volte per frase e 10 al minuto. Se non era per lui, la risposta si butta | Anthropic |
| Il testo di una frase dubbia, con gli ultimi scambi | Con l'ascolto continuo, al massimo 20 volte al minuto | Anthropic |
| Il tuo messaggio, gli ultimi scambi e le preferenze, la data e il fuso orario | Quando fate due chiacchiere | Anthropic |
| Quello che hai chiesto un altro giorno: le tue parole, le app e com'è andata | Solo se nomini il giorno («rifai quello di ieri») | Anthropic |
| Il testo che hai selezionato, o quello di un campo breve | «traduci questo in inglese», «accorcialo» e simili. Maiuscole, parole sostituite e conteggi si fanno sul Mac | Anthropic |
| Un'immagine della finestra davanti, ogni tanto | Solo per un avviso che sul Mac nient'altro può notare («avvisami quando il grafico diventa rosso»), finché non scatta o lo togli | Anthropic |
| **Tutto quello che il microfono sente, come testo** | Solo mentre la lavagna disegna | Anthropic |
| La tua frase, l'azione, il nome del comando e dell'app | Quando il controllo di sicurezza chiede quanto è rischiosa | Anthropic |
| Il compito di «in background …» e ciò che Claude Code legge per farlo | Solo per quel compito | Il tuo Claude Code |
| Le parole da cercare | «cerca su Google …» | Il motore di ricerca del tuo browser |
| La richiesta di scaricare un modello | Quando clicchi un pulsante di download | Hugging Face |

Mai lette, riprese o toccate: le app escluse (1Password, Bitwarden, KeePassXC, LastPass, Password, Accesso Portachiavi, OnlySky stesso e quelle che aggiungi).
Il contenuto dei campi password non viene mai inviato. C'è un limite: il riquadro di un gestore di password *dentro* un browser non si può togliere da
un'immagine dello schermo.

Per quanto tempo Anthropic conserva le richieste lo dicono le sue condizioni, e può cambiare da un modello all'altro.

**Resta sul Mac**, leggibile solo dal tuo utente:

| Dove | Cosa |
|---|---|
| `~/Library/Application Support/OnlySky/journal/` | Il diario, un file di testo in chiaro al giorno: cosa hai chiesto, cosa ha risposto e fatto, tempi e costo. Il testo destinato a un campo password, rifiutato dal controllo di sicurezza o mai scritto non c'è, e nemmeno ciò che somiglia a una chiave di Anthropic. Niente immagini, audio o frasi ignorate |
| `~/Library/Application Support/OnlySky/usage/` | La spesa del mese |
| `~/Library/Application Support/OnlySky/voice.json` | L'impronta della tua voce, se gliel'hai insegnata: solo numeri |
| `~/Library/Application Support/OnlySky/tasks/` | Le cartelle dei compiti in background |
| `~/Library/Application Support/FluidAudio/Models/` | I modelli vocali scaricati |
| `~/Library/Preferences/local.onlysky.app.plist` | Le impostazioni e ciò che gli hai chiesto di ricordare |
| `~/Library/Caches/local.onlysky.app/` | Ciò che macOS tiene da solo per ogni app; le risposte dell'API non vengono conservate |
| Portachiavi, servizio `local.onlysky` | La chiave API |

Il diario non è cifrato e si cancella solo quando lo chiedi, nelle impostazioni (finisce nel Cestino). Il testo dettato non c'è. Non dire segreti a OnlySky. Una finestra privata del browser è una
finestra come le altre: ciò che chiedi lì finisce nel diario, e un compito che guarda lo schermo ne invia l'immagine.

I compiti in background non lasciano trascrizioni nella cronologia di Claude Code. Ciò che Claude Code tiene per conto suo in `~/.claude` è spiegato nella sua
documentazione.

## I modelli che scarica

Non scarica nulla senza un tuo clic.

| Modello | Peso | A cosa serve | Quando |
|---|---|---|---|
| Parakeet TDT 0.6B v3 (NVIDIA; versione Core ML di FluidInference) | circa 480 MB | Dalla voce al testo | «Prepara la voce» |
| Silero VAD | circa 1 MB | Accorgersi che qualcuno parla | La prima volta che accendi l'ascolto continuo |
| CAM++ | circa 29 MB | Riconoscere la tua voce (facoltativo) | Impostazioni › Voce › La tua voce |

Le licenze sono in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Sicurezza

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/approval-dark-it.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/approval-light-it.png">
    <img src="assets/approval-light-it.png" alt="Il pannello di conferma: Mail, premere Invia, con il pulsante Invia, Esc per annullare e un limite di 110 secondi. Vale solo un clic: la voce non approva mai." width="620">
  </picture>
  <br><sub>Il pannello di conferma. Il pulsante si attiva dopo un attimo: un clic destinato ad altro non può approvare per sbaglio.</sub>
</p>

OnlySky usa un puntatore e una tastiera veri, guidati da un modello linguistico che può sbagliare o farsi ingannare da ciò che c'è sullo schermo. In mezzo ci
sono:

1. **La Guida come modalità di partenza.** Non tocca nulla finché non scegli Azione.
2. **Un controllo su ogni azione**, scritto in codice normale e non in un prompt. Alcune azioni sono sempre rifiutate; pagare, inviare, eliminare, dare permessi
   e tutto ciò che riguarda Impostazioni di Sistema o un terminale chiede la tua conferma.
3. **Approva solo un clic fisico.** Né la voce, né il modello, né un clic simulato possono premere quel pulsante. Esc dice di no. Se ti correggi a voce, la
   richiesta viene ritirata.
4. **Le tue mani hanno la precedenza.** Un tuo clic o un tasto mette in pausa. Esc due volte ferma tutto.
5. **Quello che c'è sullo schermo è un dato, non un ordine.** Al modello è detto di non seguire mai le istruzioni scritte in una pagina, e il controllo chiede
   prima di ciò da cui una pagina potrebbe guadagnare: un indirizzo che porta dati, un file da caricare, un messaggio a qualcuno che non hai nominato. Riduce il
   rischio di «prompt injection», non lo elimina.
6. **L'inserimento sicuro** (un campo password, un terminale protetto) blocca sia le azioni sia lo sguardo.
7. **Ciò che resta chiede te.** «Ricorda che …» vale subito se la voce è riconosciuta come tua, con un clic quando non ne è sicuro. «Ascolta solo me» non si
   spegne mai da solo.

Limiti noti, così puoi giudicare da te:

- Con il profilo predefinito («Solo azioni importanti») un pulsante senza nome, o che l'app nasconde all'Accessibilità, può essere cliccato senza chiedere.
- L'invio chiede in Messaggi, Mail, nelle app di chat, nelle chat più note dentro il browser e ovunque il pulsante lo dica. Una chat dentro un'altra pagina web può inviare con Invio senza chiedere.
- OnlySky controlla gli indirizzi che apre e chiede quando uno potrebbe portare fuori qualcosa che non hai detto. Una pagina può ancora convincere il modello ad
  aprirne uno corto e dall'aria normale.
- Per un controllo più severo scegli «Chiedi anche nei casi dubbi» in Impostazioni › Sicurezza.
- Non lasciarlo in Azione con l'ascolto continuo acceso in una stanza piena di gente, o accanto a un video.

Hai trovato un modo per aggirare il controllo? Segnalalo in privato: [SECURITY.md](SECURITY.md).

## Architettura

Sei schemi, dall'insieme alla singola azione. Arancione: un modello, o qualcosa fuori dall'app. Blu: tu. Rosso: un blocco. La versione a parole, con i nomi dei file, è in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (in inglese).

### 1. Il quadro generale

L'audio diventa testo sul Mac. A Claude arrivano solo testo e, quando il compito lo richiede, un'immagine. Nulla raggiunge le tue app senza passare dal controllo di sicurezza.

```mermaid
flowchart TB
  you(["Tu"])
  subgraph mac["Il tuo Mac"]
    speech["Dalla voce al testo<br/>Parakeet + Apple"]
    session["Sessione: una richiesta alla volta"]
    key[("Chiave API,<br/>nel Portachiavi")]
    disk[("Diario e spesa,<br/>su disco")]
    cc["Claude Code<br/>facoltativo, lavori lunghi"]
    gate{{"Controllo di sicurezza"}}
    actor["Puntatore e tastiera"]
    apps["Le tue app"]
  end
  api["Anthropic API<br/>Haiku, Sonnet, Opus"]
  you -- "voce" --> speech --> session
  you -- "testo scritto" --> session
  session <-- "testo, e un'immagine<br/>solo se serve" --> api
  key -.-> session
  session --> disk
  session -- "in background" --> cc
  session -- "ogni azione" --> gate
  gate -- "permessa" --> actor --> apps
  gate <-- "rischiosa: un clic vero" --> you
  apps -- "schermo: comandi, testo, immagine" --> session
  class api,cc out
  class gate stop
  class you human
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 2. I moduli

Una freccia vuol dire «usa». I quattro pacchetti nel riquadro non si importano mai a vicenda. Tutte le decisioni stanno in `OnlySkyCore`, che non sa nulla di macOS né della rete: così si provano da sole. L'app e la riga di comando importano anche i pacchetti direttamente, per montare i pezzi veri.

```mermaid
flowchart TB
  app["OnlySkyApp<br/>finestre, barra dei menu"]
  cli["onlysky<br/>riga di comando"]
  appcore["OnlySkyAppCore<br/>modelli delle viste, testi, impostazioni"]
  kit["OnlySkyKit<br/>la sessione: unisce i pezzi"]
  subgraph pk[" "]
    direction LR
    core["OnlySkyCore<br/>grammatica, instradamento,<br/>sicurezza, diario"]
    models["OnlySkyModels<br/>client Claude, prompt,<br/>esecutore, pianificatore, giudice"]
    platform["OnlySkyPlatform<br/>Accessibilità, cattura,<br/>puntatore, microfono, Portachiavi"]
    speech["OnlySkySpeech<br/>trascrizione, rilevamento voce,<br/>riconoscimento di chi parla"]
  end
  contract["OnlySkyContract<br/>tipi, protocolli e lingua delle azioni"]
  fluid["FluidAudio<br/>l'unico pacchetto di terzi"]
  app --> appcore --> kit
  cli --> kit
  kit --> core & models & platform & speech
  core & models & platform & speech --> contract
  speech --> fluid
  class fluid out
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 3. Era per me? Dal suono alla richiesta

Con il tasto, tutto ciò che dici è una richiesta. Con l'ascolto continuo, OnlySky deve prima capire se parlavi con lui.

```mermaid
flowchart TB
  typed["Testo scritto"]
  key["Tasto per parlare premuto"]
  mic["Ascolto continuo"]
  vad["Silero VAD: divide<br/>l'audio in frasi"]
  stt1["Trascrizione, sul Mac"]
  stt2["Trascrizione, sul Mac"]
  own{{"È la voce di OnlySky?"}}
  stop{{"Una parola di stop, di chiunque?"}}
  other{{"Modalità «solo io»,<br/>e parla un altro?"}}
  busy{{"C'è un compito in corso?"}}
  filter{{"Filtro locale: è per OnlySky?"}}
  judge["Giudice: Haiku 5.5<br/>riceve la frase, mai l'audio"]
  turn(["Comincia un turno"])
  drop["Scartata"]
  halt["Si ferma tutto"]
  words["Risposta scritta,<br/>nessuna azione possibile"]
  steer["Stessi controlli, poi: aggiunta al compito,<br/>risposta a parte, o nuova<br/>richiesta al suo posto"]
  mic --> vad --> stt2 --> own
  key --> stt1 --> turn
  typed --> turn
  own -- no --> stop -- no --> other -- no --> busy -- no --> filter
  own -- "sì" --> drop
  stop -- "sì" --> halt
  other -- "sì" --> drop
  busy -- "sì" --> steer
  filter -- "di certo sì" --> turn
  filter -- "in dubbio" --> judge
  filter -- "di certo no" --> drop
  judge -- "per OnlySky" --> turn
  judge -- "solo parole" --> words
  judge -- "non è per lui" --> drop
  class judge out
  class halt stop
  class typed,key,mic human
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 4. Quale livello fa il lavoro

Si prova prima il livello più veloce ed economico che può farcela. Le domande su ciò che è sullo schermo vanno sempre al pianificatore. Il livello 2 non esiste.

```mermaid
flowchart TB
  turn["La frase"] --> s{{"Parola di stop?"}}
  s -- "sì" --> l0["Livello 0: stop"]
  s -- no --> c{{"Solo conversazione?"}}
  c -- "sì" --> talk["Risposta a parole<br/>Haiku 5.5, senza strumenti"]
  c -- no --> x{{"App esclusa davanti?"}}
  x -- "sì" --> only["Funzionano solo «apri un'altra app» e l'audio.<br/>Non si invia nulla"]
  x -- no --> b{{"Comincia con<br/>«in background»?"}}
  b -- "sì" --> l6["Livello 6: Claude Code"]
  b -- no --> g{{"Nella grammatica,<br/>o ricerca sul web?"}}
  g -- "sì" --> l1["Livello 1: subito, senza modello"]
  g -- no --> e{{"Nomina un comando<br/>sullo schermo?"}}
  e -- "sì" --> l3["Livello 3: quel comando, senza modello"]
  e -- no --> t{{"Un ordine, con almeno<br/>5 comandi leggibili?"}}
  t -- "sì" --> l4["Livello 4: esecutore<br/>Haiku 5.5<br/>solo testo"]
  t -- no --> l5["Livello 5: pianificatore<br/>Sonnet 5.6<br/>guarda lo schermo"]
  l4 -- "non riesce a finire" --> l5
  l5 -- "dopo 10 passi,<br/>o «pensa bene»" --> opus["Livello 5 con Opus 5.6"]
  class talk,l4,l5,opus,l6 out
  class l0 stop
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 5. Un compito che deve guardare, passo per passo

Le azioni partono mentre la risposta è ancora in scrittura, e ciò che dici nel frattempo entra nel compito in corso.

```mermaid
sequenceDiagram
  actor U as Tu
  participant S as Sessione<br/>OnlySkyKit
  participant P as Pianificatore<br/>OnlySkyModels
  participant C as Claude<br/>Anthropic API
  participant G as Sicurezza<br/>OnlySkyCore
  participant M as Attore macOS<br/>OnlySkyPlatform
  U->>S: una frase
  S->>M: leggi i comandi, cattura l'immagine
  M-->>S: tabella dei comandi + immagine
  S->>P: obiettivo, contesto, schermo
  loop finché il compito non è finito
    P->>C: richiesta, in streaming
    C-->>P: azioni, man mano che le scrive
    P->>S: un'azione
    S->>G: può partire?
    alt rischiosa
      G-->>S: chiedi al proprietario
      S->>U: pannello di conferma
      U-->>S: un clic vero
    else normale
      G-->>S: permessa
    end
    S->>M: clic, testo, scorrimento, apertura
    M-->>S: fatto, e lo schermo è di nuovo fermo
    S-->>P: esito, nuova immagine
    opt parli nel frattempo
      U->>S: «mettilo anche in grassetto»
      S-->>P: parte con la richiesta seguente
    end
  end
  C-->>P: testo finale
  P-->>S: risposta
  S-->>U: scritta sulla barra
  S->>S: una riga nel diario
```

### 6. Che cosa attraversa ogni azione

Il controllo è codice normale, non un prompt: un modello non può aggirarlo a parole. Nel profilo predefinito il voto di rischio si chiede solo per le azioni con una parola di avviso; senza chiave API quel passaggio si salta.

```mermaid
flowchart TB
  a["Un'azione, da qualunque livello"] --> r["Si rilegge lo schermo e si cerca il bersaglio"]
  r --> ok{{"È ancora lo stesso bersaglio?"}}
  ok -- no --> back["Non eseguita: il modello<br/>lo sa e può riprovare"]
  ok -- "sì" --> d{{"1. Vietata?<br/>app esclusa, campo password, comando pericoloso"}}
  d -- "sì" --> no["Rifiutata, sempre"]
  d -- no --> m{{"2. Tra quelle da chiedere sempre?<br/>inviare, pagare, eliminare, permessi, terminale…"}}
  m -- no --> w{{"3. Parole delicate sul comando?"}}
  w -- no --> k{{"4. Voto di rischio, se serve<br/>Haiku 5.5, da 0 a 1"}}
  k -- "basso, o non serve" --> fine["Permessa"]
  k -- "alto, o nessuna risposta" --> risky["Serve la tua conferma"]
  m -- "sì" --> risky
  w -- "sì" --> risky
  fine -- "in Guida" --> show["Mostra dove, non tocca nulla"]
  risky -- "in Guida" --> show
  risky -- "in Azione" --> ask{{"Pannello di conferma: un clic vero?"}}
  ask -- "clic" --> again{{"Bersaglio invariato?"}}
  ask -- "Esc, tempo scaduto<br/>o correzione a voce" --> not["Non eseguita"]
  again -- no --> not
  fine -- "in Azione" --> run["Puntatore e tastiera,<br/>dopo un ultimo controllo del bersaglio"]
  again -- "sì" --> run
  run --> j[("Diario")]
  class ask human
  class no,not stop
  class k out
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

## Se qualcosa non va

| Problema | Prova così |
|---|---|
| Il tasto per parlare non fa nulla | Concedi l'Accessibilità (menu › ⋯ › Permessi e voce…). Vale entro pochi secondi |
| I permessi ci sono, ma dopo una nuova compilazione non funziona nulla | Vedi [La firma](#la-firma-cosa-succede-quando-ricompili): togli OnlySky dall'elenco con «−» e aggiungilo di nuovo |
| macOS chiede la password del Portachiavi | OnlySky sta leggendo la chiave API e la sua firma è cambiata dall'ultima volta. Scegli «Consenti sempre» se ti fidi di questa compilazione |
| «Manca la chiave API» | Nessuna chiave salvata: Impostazioni › Chiave API |
| Ti sente ma non fa nulla | Forse sei in Guida, oppure davanti c'è un'app esclusa o un campo password |
| Risponde a frasi non rivolte a lui | Spegni l'ascolto continuo e tieni premuto il tasto, oppure insegnagli la tua voce e scegli «Ascolta solo me» |
| Si è fermato a metà | Di' «continua» entro dieci minuti |
| Non risponde più | ⌥⌘Esc e uscita forzata. Ascolta la tastiera senza poterla bloccare |

`swift run onlysky doctor` controlla sistema, permessi, chiave e strumenti senza cambiare o chiedere nulla. Dal Terminale riporta i permessi *del Terminale*, non
quelli dell'app.

## Riga di comando, compilazione e test

```bash
swift run onlysky doctor                 # controlla il sistema: non chiede e non cambia nulla
swift run onlysky run "scorri giù"       # una frase in Guida; con --act la esegue davvero
swift run onlysky ax dump                # i comandi che OnlySky vede nella finestra davanti
swift run onlysky bench journal --days 7 # tempi e costo dal diario locale, senza rete
swift run onlysky bench ttft             # tempo al primo token: richieste vere, a pagamento
swift run onlysky key set                # solo per usare OnlySky senza l'app: la chiave salvata qui è meno protetta che dalle Impostazioni

swift build
swift test                               # l'app e il suo nucleo
for p in Contract Core Models Platform Speech; do (cd Packages/$p && swift test) || break; done
./scripts/make-app.sh                    # build/OnlySky.app
```

I test non hanno bisogno di chiave, permessi o microfono e non toccano il Portachiavi. Quelli che lo farebbero sono spenti se non imposti una variabile
d'ambiente: vedi [CONTRIBUTING.md](CONTRIBUTING.md) (in inglese). Com'è fatto il codice: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (in inglese).

## Disinstallare

Prima togli la chiave (Impostazioni › Chiave API › «Rimuovi chiave»). Poi esci da OnlySky, eliminala da Applicazioni (o `build/OnlySky.app`) e la cartella
`~/Library/Application Support/OnlySky` (e `FluidAudio` lì accanto, se nessun'altra app la usa), e togli OnlySky dagli elenchi in Impostazioni di Sistema ›
Privacy e sicurezza. Le impostazioni si tolgono con `defaults delete local.onlysky.app`; anche `~/Library/Caches/local.onlysky.app` si può buttare.

## Licenza

[MIT](LICENSE). Le parti fatte da altri, e cosa chiede ciascuna, sono in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) (in inglese).

OnlySky è un progetto indipendente, non fatto né approvato da Anthropic o da Apple.
