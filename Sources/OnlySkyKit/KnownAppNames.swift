// OnlySkyKit — the app and site names the transcriber should know (`BlendedTranscriber.knownNames`): a sentence in which
// only one of its two engines heard such a name is taken from that engine.
//
// `current()` is read at every decode, partials included: it answers from memory and never waits. The list starts as
// `starter`; the names of the apps installed or running are added in the background, at most once a minute, and stay once
// seen (an app the owner closed is one they may ask to open). Not the system's own apps, whose names are everyday words («Note»,
// «Mappe», «Home»: the ones that are not are in `starter`), nor any name made only of Italian words («Righello»): they would take a
// sentence from the better engine for a word that is no name. Names only, in memory only: they are not sent, logged or saved.
import AppKit
import Foundation
import NaturalLanguage
import OnlySkyPlatform

/// An app that is running with a place in the Dock.
public struct OpenApp: Equatable, Sendable {
    public let name: String
    public let bundleID: String

    public init(name: String, bundleID: String) {
        self.name = name
        self.bundleID = bundleID
    }

    static let running: @Sendable () -> [OpenApp] = {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap { app in
            app.localizedName.map { OpenApp(name: $0, bundleID: app.bundleIdentifier ?? "") }
        }
    }
}

public final class KnownAppNames: Sendable {
    /// How long a scan is good for.
    static let refreshSeconds: TimeInterval = 60

    private struct State {
        var names: [String]
        var lastScan: Date?
        var isScanning = false
    }

    private let state: LockedState<State>
    private let scan: @Sendable () -> [String]
    private let now: @Sendable () -> Date
    private let inBackground: @Sendable (@escaping @Sendable () -> Void) -> Void

    /// The live list. Building it scans nothing: the first `current()` starts that.
    public convenience init() {
        self.init(
            starter: Self.starter, scan: { Self.names(of: InstalledApp.all()) }, now: { Date() },
            inBackground: { work in DispatchQueue.global(qos: .utility).async(execute: work) }
        )
    }

    init(
        starter: [String], scan: @escaping @Sendable () -> [String], now: @escaping @Sendable () -> Date,
        inBackground: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
    ) {
        state = LockedState(State(names: starter))
        self.scan = scan
        self.now = now
        self.inBackground = inBackground
    }

    /// The names known so far. At most once a minute it also starts a scan, for the calls after that.
    public func current() -> [String] {
        let now = self.now()
        let (names, isDue) = state.withLock { state -> ([String], Bool) in
            let isDue = !state.isScanning && state.lastScan.map { now.timeIntervalSince($0) >= Self.refreshSeconds } ?? true
            if isDue {
                state.isScanning = true
                state.lastScan = now
            }
            return (state.names, isDue)
        }
        if isDue {
            inBackground { [weak self] in self?.refresh() }
        }
        return names
    }

    private func refresh() {
        // Outside the lock: a slow scan never holds a decode.
        let found = scan()
        state.withLock { state in
            var seen = Set(state.names.map { $0.lowercased() })
            state.names += found.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            state.isScanning = false
        }
    }

    /// The names in `apps` worth listening for, as they are said: without version numbers.
    static func names(of apps: [InstalledApp], isEverydayWord: (String) -> Bool = ItalianWords.contains) -> [String] {
        apps.filter { $0.bundleID?.hasPrefix("com.apple.") != true }.flatMap(\.names).compactMap { name in
            // WhatsApp's begins with an invisible mark.
            let shown = String(String.UnicodeScalarView(name.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
            let words = shown.split { $0.isWhitespace || $0 == "_" }.filter { !$0.allSatisfy(\.isNumber) }.map(String.init)
            return words.allSatisfy(isEverydayWord) ? nil : words.joined(separator: " ")
        }
    }

    /// Apps and sites often asked for by voice. Sites are in no app list. No name that is an everyday Italian word
    /// («Note», «Musica», «Foto»): it would take a sentence from the better engine for a word that is not a name.
    static let starter = [
        "YouTube", "Gmail", "Google", "Google Maps", "Google Drive", "Google Calendar", "Wikipedia", "Netflix", "Prime Video",
        "Disney Plus", "Twitch", "Amazon", "eBay", "Booking", "Airbnb", "Instagram", "Facebook", "TikTok", "Twitter", "LinkedIn",
        "Reddit", "Pinterest", "GitHub", "ChatGPT", "Claude", "Gemini", "Perplexity",
        "Safari", "Firefox", "Chrome", "Google Chrome", "Brave", "Microsoft Edge", "Spotify", "Apple Music", "WhatsApp", "Telegram",
        "Messenger", "Signal", "Slack", "Discord", "Zoom", "Microsoft Teams", "Teams", "Skype", "FaceTime", "Outlook", "Finder",
        "Word", "Excel", "PowerPoint", "OneNote", "OneDrive", "Dropbox", "Keynote", "Numbers", "Pages", "Notion", "Obsidian",
        "Evernote", "Todoist", "Trello", "Figma", "Canva", "Excalidraw", "Miro", "Photoshop", "Illustrator", "Lightroom", "Final Cut", "GarageBand", "iMovie",
        "Visual Studio Code", "Visual Studio", "Xcode", "Cursor", "PyCharm", "IntelliJ", "Android Studio", "Docker", "Postman",
        "iTerm", "Ghostty", "Raycast", "Alfred", "AirDrop", "App Store", "Mission Control", "Launchpad", "Siri", "OnlySky", "VLC",
    ]
}

/// The words of the Italian dictionary, as macOS's own language model knows them, on this Mac.
enum ItalianWords {
    /// Without the dictionary every word counts as one of them: no name is favoured on a guess.
    static func contains(_ word: String) -> Bool {
        guard let lemma = lemma(word) else { return lemma("casa") == nil }
        // A name it knows keeps its capital («Excel», «Firefox»).
        return lemma == lemma.lowercased()
    }

    private static func lemma(_ word: String) -> String? {
        let word = word.lowercased()
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = word
        tagger.setLanguage(.italian, range: word.startIndex..<word.endIndex)
        return tagger.tag(at: word.startIndex, unit: .word, scheme: .lemma).0?.rawValue
    }
}
