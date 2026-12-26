// OnlySkyCore — the folder a task in the background is about («riordina la cartella Download», «rinomina le foto in Documenti/Vacanze»,
// "sort the invoices folder in my Downloads").
//
// Only from the owner's words, and only the Mac's own six or a folder one or two levels inside them, matched by its name on the disk. The
// names of the six are ordinary words too («i documenti per il visto», "music theory"): without «cartella» or a slash they count only where
// the sentence puts something in them, or orders them to be tidied. When in doubt there is no folder, and the task gets an empty one.
import Foundation
import OnlySkyContract

public enum FolderMention: Equatable, Sendable {
    /// The task gets a folder of its own, as always.
    case none
    case folder(NamedFolder)
    /// No folder has that name; empty when the words name none («questa cartella»).
    case missing(String)
    case ambiguous(String, [NamedFolder])
    /// Two or more to be tidied, each on its own: «riordina i download e i documenti»; or one with something in it to be left alone.
    case folders([FolderTask])
    /// Something is to be left alone, and nothing there has that name.
    case unknownException(String)
    /// Two folders at once, and not surely the same work in each.
    case several
    /// The home folder, the Library, a hidden folder, iCloud Drive, another disk, OnlySky's own.
    case forbidden
}

/// What is asked in one of several folders: «riordina i documenti per data» of «riordina i download e i documenti per data».
public struct FolderTask: Equatable, Sendable {
    public let folder: NamedFolder
    public let task: String
    public var except: FolderExceptions

    public init(_ folder: NamedFolder, _ task: String, except: FolderExceptions = .none) {
        self.folder = folder
        self.task = task
        self.except = except
    }
}

public enum FolderPhrases {
    /// - Parameters:
    ///   - files: the names of what else is there, asked only when something is to be left alone or the sentence says more than the folder.
    ///   - list: the names of the folders inside one, as on the disk. Asked only when the words name a folder inside a place.
    public static func find(in task: String, files: @escaping (NamedFolder) -> [String] = { _ in [] }, list: @escaping (NamedFolder) -> [String]) -> FolderMention {
        let whole = FolderSentence(task)
        if whole.isElsewhere { return .forbidden }
        let search = FolderSearch(list: list)
        let left = FolderExclusion(whole)
        let exceptions = ExceptionSearch(folders: list, files: files)
        var said = left.isEmpty ? whole : FolderSentence(left.rest)
        if !left.isEmpty, !said.namesOne, let more = left.restWithPlace { said = FolderSentence(more) }
        let found = place(said, search)
        let tasks: [FolderTask]
        switch found {
        // What is to be left alone is no place to work in.
        case .none: return !left.isEmpty && whole.namesOne ? .missing("") : .none
        case .folder(let folder): tasks = [FolderTask(folder, task)]
        case .folders(let several): tasks = left.isEmpty ? several : several.map { FolderTask($0.folder, "\($0.task), \(left.spoken)") }
        case let unclear: return unclear
        }
        let mention = left.isEmpty ? found : exceptions.leave(left, in: tasks)
        switch mention {
        // «Riordina i documenti, occhio a banca»: something there is named, and what for is not understood.
        case .folder, .folders: return exceptions.isNamed(in: FolderLeftovers(said, tasks.map(\.folder)), of: tasks.map(\.folder)) ? .missing("") : mention
        case let question: return question
        }
    }

    private static func place(_ said: FolderSentence, _ search: FolderSearch) -> FolderMention {
        if let series = said.series { return each(of: series, search) }
        guard !said.isApart else { return .missing("") }
        return said.mention.map(search.find) ?? .none
    }

    /// All of them, or what is wrong with the first that is not clear: no work starts by halves.
    private static func each(of series: [FolderSentence.Listed], _ search: FolderSearch) -> FolderMention {
        var tasks: [FolderTask] = []
        for listed in series {
            let found = search.find(listed.mention)
            guard case .folder(let folder) = found else { return found }
            // «…, la cartella banca mi serve così»: more is said of it than its name.
            if case .named(let words, _) = listed.mention, let name = folder.path.last, TextNormalizer.words(name).count < words.count { return .several }
            guard !tasks.contains(where: { $0.folder.holds(folder) || folder.holds($0.folder) }) else { return .several }
            tasks.append(FolderTask(folder, listed.task))
        }
        return .folders(tasks)
    }

    /// Without looking at the disk: `task` is about a folder of the owner's.
    static func namesOne(_ task: String) -> Bool {
        let said = FolderSentence(task)
        return said.isElsewhere || said.namesOne
    }
}

/// The words of a name on the disk.
private struct FolderSearch {
    typealias Token = FolderSentence.Token
    let list: (NamedFolder) -> [String]

    func find(_ mention: FolderSentence.Mention) -> FolderMention {
        switch mention {
        case .place(let place): .folder(NamedFolder(place))
        case .several: .several
        case .forbidden: .forbidden
        case .path(let place, let steps): path(steps, in: place)
        case .named(let words, let place): words.isEmpty ? .missing("") : folder(words, in: place)
        case .longer(let words, let place): longer(words, in: place)
        }
    }

    /// «La cartella documenti vecchi»: by the whole name wherever it is, else inside the place («la cartella documenti banca»).
    private func longer(_ words: ArraySlice<Token>, in place: NamedFolder.Place) -> FolderMention {
        let first = inside(NamedFolder.Place.allCases.map { NamedFolder($0) })
        for folders in [first, inside(first)] {
            let whole = longest(folders, in: words).filter { TextNormalizer.words($0.path.last ?? "").count > 1 }
            if whole.count == 1 { return .folder(whole[0]) }
            if !whole.isEmpty { return .ambiguous(FolderSentence.name(words), whole) }
        }
        let found = folder(words.dropFirst(), in: place)
        if case .missing = found { return .missing(FolderSentence.name(words)) }
        return found
    }

    /// «Documenti/Vacanze/2024»: every step is a name, and only the last may go on into the sentence («… per data»).
    func path(_ steps: [ArraySlice<Token>], in place: NamedFolder.Place) -> FolderMention {
        guard steps.count <= 2 else { return .missing(steps.map(FolderSentence.name).joined(separator: "/")) }
        var folder = NamedFolder(place)
        for (index, step) in steps.enumerated() {
            let isLast = index == steps.count - 1
            let matches = longest(list(folder).filter { isLast || TextNormalizer.words($0).count == step.count }, in: step)
            guard let name = matches.first else { return .missing(FolderSentence.name(step)) }
            guard matches.count == 1 else { return .ambiguous(FolderSentence.name(step), matches.map { NamedFolder(place, folder.path + [$0]) }) }
            folder = NamedFolder(place, folder.path + [name])
        }
        return .folder(folder)
    }

    /// The nearest wins: right inside the place, then one level below, then a longer name that begins so («progetto» → «Progetto Alfa»).
    func folder(_ words: ArraySlice<Token>, in place: NamedFolder.Place?) -> FolderMention {
        let places = (place.map { [$0] } ?? NamedFolder.Place.allCases).map { NamedFolder($0) }
        let first = inside(places)
        var found = longest(first, in: words)
        if found.isEmpty { found = longest(inside(first), in: words) }
        let name = FolderSentence.name(words)
        if found.isEmpty {
            let said = TextNormalizer.words(name)
            found = first.filter { TextNormalizer.words($0.path.last ?? "").starts(with: said) }
        }
        found.sort { ($0.place.order, $0.path.joined(separator: "/")) < ($1.place.order, $1.path.joined(separator: "/")) }
        switch found.count {
        case 0: return .missing(name)
        case 1: return .folder(found[0])
        default: return .ambiguous(name, found)
        }
    }

    private func inside(_ folders: [NamedFolder]) -> [NamedFolder] {
        folders.flatMap { folder in list(folder).map { NamedFolder(folder.place, folder.path + [$0]) } }
    }

    private func longest(_ folders: [NamedFolder], in words: ArraySlice<Token>) -> [NamedFolder] {
        let names = Set(longest(folders.compactMap(\.path.last), in: words))
        return folders.filter { $0.path.last.map(names.contains) ?? false }
    }

    /// Of `names`, those with the most words that `words` begin with: «Foto di Roma» before «Foto».
    private func longest(_ names: [String], in words: ArraySlice<Token>) -> [String] {
        let said = words.map(\.word)
        let matching = names.map { ($0, TextNormalizer.words($0)) }.filter { !$0.1.isEmpty && said.starts(with: $0.1) }
        let most = matching.map(\.1.count).max()
        return matching.filter { $0.1.count == most }.map(\.0)
    }
}

extension NamedFolder.Place {
    fileprivate var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
