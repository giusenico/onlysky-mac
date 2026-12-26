// A reply longer than the bar: «continua a leggere» shows what follows, a page at a time, and the bar tells Kit whether there is any.
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

private let long = (1...24).map { "Frase numero \($0) di una risposta che non sta tutta sulla barra di OnlySky." }.joined(separator: " ")
private let longer = "Un'altra. " + long

@MainActor
private final class Rig {
    let scheduler = ManualScheduler()
    lazy var model = BarModel(scheduler: scheduler)
    var announced: [String] = []

    init(_ events: SessionEvent...) {
        model.mode = .act
        model.onAnnounce = { [unowned self] in announced.append($0) }
        for event in events { model.apply(event) }
    }

    var text: String? { model.display?.content.text }
    var isCut: Bool { model.cutReply.isOnBar }
}

@Suite("Bar: the pages of a long reply")
struct BarPagesTests {
    @Test("Page after page nothing is lost, each takes up the last line of the one before, and the last is not cut", arguments: BarTextSize.allCases)
    func pages(_ size: BarTextSize) throws {
        for whole in [long, (1...20).map { "\($0). Milano" }.joined(separator: "\n"), String(repeating: "a", count: 3000)] {
            var page = whole
            var read = 0
            var count = 1
            while let next = BarPages.next(after: page, size: size) {
                let shown = BarPages.first(of: page, size: size)
                let rest = String(next.dropFirst(2))
                #expect(whole.hasSuffix(rest) && next.hasPrefix("… "))
                let start = whole.count - rest.count
                // It starts within what was shown, and past where that started.
                #expect(start > read && start <= read + shown.count)
                read = start
                page = next
                count += 1
                try #require(count < 60)
            }
            #expect(count > 1 && !BarPages.isCut(page, size: size))
        }
    }

    @Test("A short text is whole")
    func short() {
        #expect(BarPages.next(after: "In treno.", size: .standard) == nil)
        #expect(!BarPages.isCut("", size: .huge, within: 400))
    }
}

@Suite("Bar: «continua a leggere»")
@MainActor
struct BarReadOnTests {
    @Test("The next lines, with their own reading time, to the end; the menu and VoiceOver have had it all")
    func reply() throws {
        let rig = Rig(.heard("raccontami"), .state(.idle), .spoke(long))
        #expect(rig.isCut && rig.text == long)
        var pages = 1
        while rig.isCut {
            let before = try #require(rig.text)
            rig.scheduler.advance(by: BarModel.readingTime(for: before) - 1)
            rig.model.apply(.readOn)
            let after = try #require(rig.text)
            #expect(after.hasPrefix("… ") && after.count < before.count)
            pages += 1
            try #require(pages < 20)
        }
        #expect(pages > 2)
        let last = try #require(rig.text)
        #expect(long.hasSuffix(String(last.dropFirst(2))))
        #expect(rig.model.lastReply == long && rig.announced == [long])
        // Its own time from the last page on.
        rig.scheduler.advance(by: BarModel.minReadingTime - 0.5)
        #expect(rig.text != nil)
        rig.scheduler.advance(by: BarModel.maxReadingTime)
        #expect(rig.text == nil && !rig.isCut)
    }

    @Test("Nothing to read on: a short reply, one being written, a warning, a pill")
    func nothing() {
        for events in [[.spoke("In treno.")], [.state(.thinking), .replyPartial(long)], [.skipped(String(long.prefix(300)))], [.state(.acting)]] as [[SessionEvent]] {
            let rig = Rig(.heard("raccontami"))
            for event in events { rig.model.apply(event) }
            let before = rig.model.display
            #expect(!rig.isCut)
            rig.model.apply(.readOn)
            #expect(rig.model.display == before)
        }
    }

    @Test("Another reply starts from its beginning, and so does the same one said again")
    func another() {
        let rig = Rig(.heard("raccontami"), .state(.idle), .spoke(long), .readOn)
        #expect(rig.text != long)
        rig.model.apply(.heard("un'altra"))
        #expect(!rig.isCut)
        rig.model.apply(.spoke(longer))
        #expect(rig.isCut && rig.text == longer)
        rig.model.apply(.heard("ancora la prima"))
        rig.model.apply(.spoke(long))
        #expect(rig.text == long)
    }

    @Test("While the sentence that asks for it is being heard the reply is still there to read on")
    func whileHeard() {
        let rig = Rig(.heard("raccontami"), .state(.idle), .spoke(long), .partial("Continua a leg"))
        #expect(rig.text == "Continua a leg" && rig.isCut)
        rig.model.apply(.partial(""))
        rig.model.apply(.readOn)
        #expect(rig.text?.hasPrefix("… ") == true)
    }

    @Test("With the talk key, which clears the bar: the reply comes back at the next lines; without the words it does not")
    func talkKey() {
        let rig = Rig(.heard("raccontami"), .state(.idle), .spoke(long), .readOn)
        let second = rig.text
        rig.model.apply(.state(.listening))
        #expect(rig.isCut && rig.text != second)
        rig.model.apply(.partial("continua a leggere"))
        rig.model.apply(.readOn)
        rig.model.apply(.state(.idle))
        #expect(rig.text?.hasPrefix("… ") == true && rig.text != second)
        rig.model.apply(.state(.listening))
        rig.model.apply(.state(.idle))
        #expect(!rig.isCut && rig.text == nil)
    }

    @Test("What was said beside a task too, and it keeps the time to be read")
    func aside() throws {
        let rig = Rig(.heard("cerca i voli"), .state(.thinking), .aside(long, done: true))
        #expect(rig.isCut && rig.model.display?.content.asides.map(\.text) == [long])
        rig.scheduler.advance(by: 20)
        rig.model.apply(.readOn)
        rig.scheduler.advance(by: 20)
        let next = try #require(rig.model.display?.content.asides.first)
        #expect(next.text.hasPrefix("… "))
        // The task ends with a long reply of its own: that one first.
        rig.model.apply(.spoke(longer))
        rig.model.apply(.state(.idle))
        rig.model.apply(.readOn)
        #expect(rig.text?.hasPrefix("… ") == true)
        #expect(rig.model.display?.content.asides.first == next)
    }

    @Test("On a narrower screen, or with bigger words, less of it is there and more follows")
    func fit() throws {
        let rig = Rig(.heard("raccontami"), .state(.idle), .spoke(long))
        rig.model.fit = (.huge, 700)
        rig.model.apply(.readOn)
        let narrow = try #require(rig.text)
        #expect(narrow == BarPages.next(after: long, size: .huge, within: 700))
        let wide = try #require(BarPages.next(after: long, size: .standard))
        #expect(narrow.count > wide.count)
    }
}
