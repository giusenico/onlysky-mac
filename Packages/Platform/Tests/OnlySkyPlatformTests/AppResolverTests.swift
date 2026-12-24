import Foundation
import Testing
@testable import OnlySkyPlatform

@Suite("AppResolver")
struct AppResolverTests {
    func app(_ names: String..., running: Bool = false, bundle: String? = nil) -> AppCandidate {
        AppCandidate(
            names: names,
            url: URL(fileURLWithPath: "/Applications/\(names[0]).app"),
            bundleID: bundle ?? "id.\(names[0])",
            isRunning: running
        )
    }

    @Test("normalization: case, diacritics, .app suffix, punctuation and spaces")
    func normalize() {
        #expect(AppResolver.normalize("Impostazioni di Sistema.app") == "impostazioni di sistema")
        #expect(AppResolver.normalize("  Câmera  ") == "camera")
        #expect(AppResolver.normalize("Visual Studio Code — Insiders") == "visual studio code insiders")
        #expect(AppResolver.normalize("\"Safari\".") == "safari")
    }

    @Test("exact match wins over a longer name with the same prefix")
    func exactBeatsPrefix() {
        let apps = [app("Safari Technology Preview"), app("Safari")]
        #expect(AppResolver.resolve("safari", among: apps)?.names == ["Safari"])
    }

    @Test("trailing words match: chrome → Google Chrome, word → Microsoft Word")
    func trailingWords() {
        let apps = [app("Google Chrome"), app("Microsoft Word"), app("Microsoft Excel")]
        #expect(AppResolver.resolve("Chrome", among: apps)?.names == ["Google Chrome"])
        #expect(AppResolver.resolve("word", among: apps)?.names == ["Microsoft Word"])
    }

    @Test("localized display names are matched as well")
    func localizedName() {
        let apps = [app("System Settings", "Impostazioni di Sistema"), app("Calculator", "Calcolatrice")]
        #expect(AppResolver.resolve("impostazioni di sistema", among: apps)?.bundleID == "id.System Settings")
        #expect(AppResolver.resolve("Calcolatrice", among: apps)?.bundleID == "id.Calculator")
    }

    @Test("spacing differences from speech recognition are ignored")
    func despaced() {
        #expect(AppResolver.resolve("text edit", among: [app("TextEdit")])?.names == ["TextEdit"])
        #expect(AppResolver.resolve("sa fari", among: [app("Safari")])?.names == ["Safari"])
    }

    @Test("prefix match, preferring the shortest name")
    func prefix() {
        let apps = [app("Photo Booth"), app("Photos"), app("Calculator")]
        #expect(AppResolver.resolve("calc", among: apps)?.names == ["Calculator"])
        #expect(AppResolver.resolve("photo", among: apps)?.names == ["Photos"])
    }

    @Test("among equal matches a running app wins")
    func runningPreferred() {
        let apps = [app("Notes", bundle: "a"), app("Notes", running: true, bundle: "b")]
        #expect(AppResolver.resolve("notes", among: apps)?.bundleID == "b")
    }

    // MARK: Look-alikes

    static let home = FileManager.default.homeDirectoryForCurrentUser.path

    func app(_ name: String, at path: String?, running: Bool = false, bundle: String) -> AppCandidate {
        AppCandidate(names: [name], url: path.map { URL(fileURLWithPath: $0) }, bundleID: bundle, isRunning: running)
    }

    @Test("an app of the same name that runs from elsewhere is not taken for the installed one", arguments: [
        "/Applications/Notes.app", "/Applications/Utilities/Notes.app", "/System/Applications/Notes.app",
        "/System/Library/CoreServices/Notes.app", "\(home)/Applications/Notes.app",
    ], [
        "\(home)/Downloads/Notes.app", "/Volumes/Notes/Notes.app", "/private/var/folders/x/AppTranslocation/y/d/Notes.app",
        "/ApplicationsOld/Notes.app", "/Applications/../Users/Shared/Notes.app", nil,
    ])
    func lookAlike(installed: String, elsewhere: String?) {
        let real = app("Notes", at: installed, bundle: "real")
        let fake = app("Notes", at: elsewhere, running: true, bundle: "fake")
        for apps in [[real, fake], [fake, real]] {
            #expect(AppResolver.resolve("notes", among: apps)?.bundleID == "real")
            // Heard as part of the name, too.
            #expect(AppResolver.resolve("not", among: apps)?.bundleID == "real")
        }
    }

    @Test("nor when the name was misheard, whatever bundle ID it claims")
    func lookAlikeMisheard() {
        let real = app("Claude", at: "/Applications/Claude.app", bundle: "com.anthropic.claude")
        let fake = app("Claude", at: "\(Self.home)/Downloads/Claude.app", running: true, bundle: "com.anthropic.claude")
        for query in ["clade", "iCloud"] {
            for apps in [[real, fake], [fake, real]] { #expect(AppResolver.resolve(query, among: apps) == real, "\(query)") }
        }
    }

    @Test("a better match still comes first wherever it is, and an app found only elsewhere is still opened")
    func elsewhereOnly() {
        let built = app("Notes", at: "\(Self.home)/Developer/Build/Notes.app", bundle: "built")
        let running = app("Notes", at: "/Volumes/Notes/Notes.app", running: true, bundle: "running")
        #expect(AppResolver.resolve("notes", among: [built, app("Notes Exporter", at: "/Applications/Notes Exporter.app", bundle: "x")]) == built)
        #expect(AppResolver.resolve("notes", among: [built, running]) == running)
    }

    @Test("too-short partial queries and unknown names resolve to nothing")
    func noMatch() {
        let apps = [app("Safari"), app("Mail")]
        #expect(AppResolver.resolve("sa", among: apps) == nil)
        #expect(AppResolver.resolve("pippo", among: apps) == nil)
        #expect(AppResolver.resolve("", among: apps) == nil)
        #expect(AppResolver.resolve("mail", among: []) == nil)
    }

    @Test("a short exact name still matches")
    func shortExact() {
        #expect(AppResolver.resolve("tv", among: [app("TV"), app("Safari")])?.names == ["TV"])
    }

    // MARK: Misheard names

    /// A Mac with many apps, some with names close to one another.
    static let installed = [
        "KeePassXC", "Opera", "Zoom", "Claude", "Claude URL Helper", "Discord", "Figma", "Firefox", "Blender",
        "Google Chrome", "Audacity", "Microsoft Word", "Obsidian", "Notion", "Numbers", "Inkscape", "Safari", "Signal", "Slack",
        "Transmit", "Spotify", "Telegram", "Visual Studio Code", "WhatsApp", "Xcode", "Calendario", "Promemoria", "Calcolatrice",
        "Messaggi", "Mappe", "Mail", "Musica", "Foto", "Finder", "Terminale",
    ]

    func heard(_ query: String, among names: [String] = installed) -> String? {
        AppResolver.resolve(query, among: names.map { app($0) })?.names.first
    }

    @Test("a name heard slightly wrong finds the one app it can be", arguments: [
        ("clade", "Claude"), ("Claud e", "Claude"), ("Cloude", "Claude"),
        ("fairfox", "Firefox"), ("firefocs", "Firefox"), ("fire focs", "Firefox"), ("Firefocks", "Firefox"),
        ("whatsap", "WhatsApp"), ("spotifai", "Spotify"), ("telegran", "Telegram"), ("discor", "Discord"),
        ("promemorie", "Promemoria"), ("calcolatrici", "Calcolatrice"), ("visual studio cod", "Visual Studio Code"),
        ("visuals studio cod", "Visual Studio Code"),
    ])
    func misheard(query: String, expected: String) {
        #expect(heard(query) == expected)
    }

    @Test("a different word is not a misheard name", arguments: [
        "shopify", "discorsi", "mela", "maila", "laude", "signore", "notizia", "finestra", "claudio", "figaro", "numeri",
    ])
    func otherWords(query: String) {
        #expect(heard(query) == nil)
    }

    @Test("«Claude» is heard as «iCloud» or «cloud»: it is meant when no app has that name", arguments: ["iCloud", "i cloud", "cloud", "Clod", "Claud", "clode"])
    func claude(query: String) {
        #expect(heard(query) == "Claude")
        #expect(heard(query, among: ["Firefox", "Calendario"]) == nil)
        #expect(heard("iCloud", among: ["Claude", "iCloud"]) == "iCloud")
        #expect(heard("cloud", among: ["Claude", "Creative Cloud"]) == "Creative Cloud")
    }

    @Test("two apps equally close: neither; the closer of two: that one")
    func ambiguous() {
        #expect(heard("Notior", among: ["Notion", "Notios"]) == nil)
        #expect(heard("Promemorib", among: ["Promemoria", "Promemxria"]) == "Promemoria")
        // Two copies of the same app are one app, the running one first.
        let copies = [app("Claude", bundle: "com.anthropic.claude"), app("Claude", running: true, bundle: "com.anthropic.claude")]
        #expect(AppResolver.resolve("clade", among: copies)?.isRunning == true)
    }

    @Test("an app with several names counts once")
    func severalNames() {
        #expect(AppResolver.resolve("calcolatrixe", among: [app("Calculator", "Calcolatrice", "Calcolatrici")])?.bundleID == "id.Calculator")
    }

    @Test("a real match, even partial, always comes before a misheard one")
    func matchFirst() {
        #expect(heard("cloud", among: ["Claude", "Cloud Storage"]) == "Cloud Storage")
        #expect(heard("slack", among: ["Slacks", "Slack"]) == "Slack")
    }

    @Test("Visual Studio is Visual Studio Code where only that is installed")
    func visualStudio() {
        #expect(heard("Visual Studio") == "Visual Studio Code")
        #expect(heard("visual studio", among: ["Visual Studio Code - Insiders", "Visual Studio Code"]) == "Visual Studio Code")
        #expect(heard("visual studio", among: ["Visual Studio Code", "Visual Studio"]) == "Visual Studio")
    }
}
