// OnlySkyCore — which Italian words are a verb with its person: «la mail te la mando domani» is a sentence, «la mail di Marco» is not.
//
// The everyday verbs are written out from their infinitives, the irregular ones by hand; the endings that only a verb has tell of the others. Words as
// `TextNormalizer` leaves them, with «è» already read as «fu» and «arriverà» as «arriverebbe» (`marked`). What is a noun just as often («arrivo»,
// «parte», «firma») is a verb only where the words around it say so.
import Foundation

enum ItalianVerbs {
    /// Accents tell «è» from «e» and the future from a noun: said in letters that survive without them.
    static func marked(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<!\p{L})([èÈ]|[eE]['’](?=\s))(?!\p{L})"#, with: "fu", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!\p{L})(?!però|perciò)(\p{L}+r)à(?!\p{L})"#, with: "$1ebbe", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!\p{L})(?!però)(\p{L}+r)ò(?!\p{L})"#, with: "$1emo", options: .regularExpression)
    }

    /// Surely a verb, wherever it stands.
    static func isFinite(_ word: String) -> Bool { isAnyForm(word) && !nounsToo.contains(word) }
    /// It may be one.
    static func isAnyForm(_ word: String) -> Bool { first.contains(word) || second.contains(word) || third.contains(word) || hasVerbEnding(word) }
    static func isSecond(_ word: String) -> Bool { second.contains(word) || word.count > 4 && secondEndings.contains(where: word.hasSuffix) }
    static func isThird(_ word: String) -> Bool { third.contains(word) || word.count > 4 && thirdEndings.contains(where: word.hasSuffix) }
    /// «Rispondimi», «chiamami», «dimmelo».
    static func isImperativeWithPronoun(_ word: String) -> Bool {
        pronouns.contains { word.hasSuffix($0) && imperatives.contains(String(word.dropLast($0.count))) } || ["dimm", "damm", "famm", "digl", "dill", "fall", "dacc", "dicc", "facc", "datt", "fatt"].contains { word.hasPrefix($0) && word.count > 4 && !["fatto", "fatta", "fatti", "fatte", "faccia", "facce"].contains(word) }
    }

    /// «Andare», «venire», «chiamarmi».
    static func isInfinitive(_ word: String) -> Bool { word.count > 3 && OpenMicFilter.isInfinitive(word) }

    // MARK: - Endings

    private static let firstEndings = ["iamo", "eremo", "iremo", "aremo", "dremo", "tremo", "rremo", "erei", "irei", "avamo", "evamo", "ivamo"]
    private static let secondEndings = ["erai", "irai", "arai", "drai", "trai", "rrai", "erete", "irete", "arete", "drete", "trete", "eresti", "iresti"]
    private static let thirdEndings = ["eranno", "iranno", "aranno", "dranno", "tranno", "rranno", "arebbe", "erebbe", "irebbe", "drebbe", "trebbe", "rrebbe", "erebbero", "irebbero", "avano", "evano", "ivano"]
    private static func hasVerbEnding(_ word: String) -> Bool { word.count > 4 && (firstEndings + secondEndings + thirdEndings).contains(where: word.hasSuffix) }

    // MARK: - Forms

    private static func words(_ list: String) -> [String] { list.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// A noun, an adjective or something else as often as a verb.
    static let nounsToo = Set(words("""
        parte parti porto porta porte conto conti costo costi arrivo arrivi lavoro lavori gioco giochi invito inviti regalo regali saluto saluti bacio baci abbraccio abbracci aiuto aiuti ricordo ricordi canto canti ballo balli
        volo voli suono suoni prenoto firma firme prova prove prego cerca usa uso usi cena pranzo inizio inizi cambio cambi passo passi mostra mostre domanda domande consiglio consigli sbaglio sbagli viaggio viaggi giro giri
        controllo controlli notte noti nota note carico salvo salvi ordino ordini ordine scherzo scherzi cammino camminata guida guide presenti presento presente tratto tratti rischio rischi interessi interesse importa importi
        sale sali legge leggi perdite viste scelta scelte offerta offerte scritte dei aperte coperte pulite unite finite
        mandate date dai stato estate patate giornate serate entrate uscite passate arrivate fermate telefonate chiamate mattinate annate durate ondate spremute risate occhiate vetrate abbassate schermate richiamo lancio lanci divano ivano estremo
        fermo fermi ferma vivo vivi viva bolle resti resto tocco tocchi copia copie ritiro ritiri meriti merito batte batti
        """))

    /// After an article a noun, elsewhere a verb: «la consegna slitta», «lo studio chiude».
    static let nounsAfterArticle = nounsToo.union(words("""
        consegna conferma verifica scarica carica paga costa cucina sveglia insegna sposa studio scarico scatto sposo incontro odio invio ascolto urlo rifiuto disturbo riposo parcheggio recupero salto racconto
        """))

    private struct Table { var first: Set<String> = [], second: Set<String> = [], third: Set<String> = [], imperatives: Set<String> = [] }
    private static let table: Table = {
        var table = Table()
        for verb in words("""
            parlare mandare portare trovare guardare pensare lavorare chiamare arrivare tornare passare entrare restare aspettare lasciare mangiare giocare comprare pagare costare iniziare cominciare durare funzionare mancare contare
            cambiare spettare diventare bastare sembrare toccare riguardare sperare ricordare dimenticare aiutare usare provare preparare organizzare prenotare ordinare incontrare salutare ringraziare consigliare raccontare spiegare domandare amare
            odiare adorare abbracciare baciare sposare viaggiare camminare girare fermare alzare abbassare spostare continuare terminare firmare inviare caricare scaricare salvare copiare controllare verificare confermare annullare accettare rifiutare
            invitare festeggiare cenare pranzare studiare insegnare imparare ascoltare suonare cantare ballare cucinare lavare regalare mostrare lanciare volare atterrare decollare nevicare scherzare esagerare sbagliare litigare urlare importare
            interessare preoccupare disturbare stancare riposare svegliare addormentare presentare parcheggiare guidare consegnare ritirare recuperare trattare significare notare meritare rischiare evitare accompagnare prestare cercare saltare
            superare scattare combinare
            """) {
            let stem = String(verb.dropLast(3))
            let soft = stem.hasSuffix("c") || stem.hasSuffix("g") ? stem + "h" : stem.hasSuffix("i") ? String(stem.dropLast()) : stem
            table.first.formUnion([stem + "o", soft + "iamo", stem + "avo", stem + "avamo"])
            table.second.formUnion([soft + "i", stem + "ate", stem + "avi", stem + "avate"])
            table.third.formUnion([stem + "a", stem + "ano", stem + "ava", stem + "avano"])
            table.imperatives.formUnion([stem + "a", stem + "ate", soft + "iamo"])
        }
        for verb in words("""
            vedere prendere mettere leggere scrivere chiedere rispondere chiudere perdere vincere vivere correre credere ripetere ricevere vendere spendere accendere decidere ridere piangere crescere conoscere nascere succedere dipendere scendere
            smettere permettere promettere aggiungere raggiungere risolvere muovere attendere difendere offendere nascondere dividere condividere cedere esistere insistere assistere battere riconoscere
            """) {
            let stem = String(verb.dropLast(3))
            table.first.formUnion([stem + "o", stem + "iamo", stem + "evo"])
            table.second.formUnion([stem + "i", stem + "ete", stem + "evi"])
            table.third.formUnion([stem + "e", stem + "ono", stem + "eva", stem + "evano"])
            table.imperatives.formUnion([stem + "i", stem + "ete", stem + "iamo"])
        }
        for verb in words("partire dormire sentire aprire offrire soffrire seguire servire coprire scoprire divertire avvertire bollire fuggire") {
            let stem = String(verb.dropLast(3))
            table.first.formUnion([stem + "o", stem + "iamo", stem + "ivo"])
            table.second.formUnion([stem + "i", stem + "ite", stem + "ivi"])
            table.third.formUnion([stem + "e", stem + "ono", stem + "iva", stem + "ivano"])
            table.imperatives.formUnion([stem + "i", stem + "ite", stem + "iamo"])
        }
        for verb in words("finire capire preferire pulire costruire spedire unire gestire sparire guarire chiarire inserire suggerire garantire fornire sostituire restituire riferire definire impedire tradire fallire") {
            let stem = String(verb.dropLast(3))
            table.first.formUnion([stem + "isco", stem + "iamo", stem + "ivo"])
            table.second.formUnion([stem + "isci", stem + "ite", stem + "ivi"])
            table.third.formUnion([stem + "isce", stem + "iscono", stem + "iva", stem + "ivano"])
            table.imperatives.formUnion([stem + "isci", stem + "ite", stem + "iamo"])
        }
        table.first.formUnion(words("""
            ho abbiamo siamo ero eravamo avevo vado andiamo faccio facciamo facevo sto stiamo stavo do diamo dico diciamo dicevo posso possiamo potevo voglio vogliamo volevo devo dobbiamo dovevo so sappiamo sapevo vengo veniamo esco usciamo
            bevo beviamo tengo teniamo rimango rimaniamo salgo saliamo scelgo scegliamo tolgo togliamo propongo spengo vorrei potrei dovrei sarei avrei farei
            """))
        table.second.formUnion(words("""
            hai avete sei siete eri eravate avevi vai andate fai fate facevi stai state stavi dai dici dite dicevi puoi potete potevi vuoi volete volevi devi dovete dovevi sai sapete sapevi vieni venite esci bevi bevete tieni tenete rimani
            rimanete sali scegli scegliete togli togliete proponi proponete spegni vorresti potresti dovresti saresti avresti
            """))
        table.third.formUnion(words("""
            ha hanno sono era erano aveva avevano va vanno andava fa fanno faceva facevano sta stanno stava dice dicono diceva puo possono poteva vuole vogliono voleva deve devono doveva sa sanno sapeva viene vengono veniva esce escono beve bevono
            tiene tengono rimane rimangono sale salgono sceglie scelgono piace piacciono piaceva vale valgono pare paiono toglie tolgono propone propongono spegne spengono muore muoiono piove conviene convengono appare compare accade avviene
            traduce produce contiene ottiene mantiene sarebbe avrebbe farebbe vorrebbe potrebbe dovrebbe fu furono
            """))
        table.imperatives.formUnion(["vieni", "venite", "tieni", "tenete", "fa", "fate", "da", "date", "sta", "state", "di", "dite", "va", "andate"])
        return table
    }()
    private static let first = table.first, second = table.second, third = table.third
    static let imperatives = table.imperatives
    private static let pronouns = ["mi", "ci", "lo", "la", "li", "le", "ne", "gli", "melo", "mela", "meli", "mele", "celo", "cela", "glielo", "gliela", "gliene"]
}
