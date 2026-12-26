// The list of «cosa posso dire?» on the screen: its pages, how long it stays, what takes it away, and where it goes.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

private let inSafari = HelpScene(app: .browser, isWriting: true, hasControls: true)

@Suite("«Cosa posso dire?»: its pages")
struct HelpPagesTests {
    @Test("Each is read in ten seconds, none is lost, and what fits the app in front comes first", arguments: [
        HelpScene(), HelpScene(hasControls: true), inSafari, HelpScene(app: .browser, hasControls: true), HelpScene(app: .finder, hasControls: true), HelpScene(app: .finder),
        HelpScene(app: .browser, isWriting: true, hasSelection: true, hasControls: true), HelpScene(app: .browser, hasSelection: true, hasControls: true),
        HelpScene(app: .finder, isWriting: true, hasControls: true), HelpScene(isWriting: true, hasControls: true),
    ])
    func pages(_ scene: HelpScene) {
        let pages = HelpPages.pages(for: scene), sections = HelpTable.sections(for: scene)
        #expect(pages.flatMap(\.groups).map(\.heading) == sections.map(\.heading) && pages.flatMap(\.groups).flatMap(\.sentences) == sections.flatMap(\.sentences))
        #expect(pages.map(\.number) == Array(1...pages.count) && pages.allSatisfy { $0.count == pages.count })
        #expect(pages.count <= (scene == HelpScene() ? 5 : 7))
        // One heading each when the text is large.
        #expect(HelpPages.pages(for: scene, size: .huge).map(\.groups.count) == sections.map { _ in 1 })
        for section in sections { #expect(HelpPages.time([section]) <= HelpPages.readingTime) }
        for page in pages {
            let characters = page.groups.flatMap { [$0.heading] + $0.sentences }.reduce(0) { $0 + $1.italian.count }
            #expect(Double(characters) * BarModel.readingTimePerCharacter <= HelpPages.readingTime)
        }
    }
}

@Suite("«Cosa posso dire?»: on the screen")
@MainActor
struct HelpModelTests {
    private let scheduler = ManualScheduler()
    private let model: HelpModel

    init() {
        model = HelpModel(scheduler: scheduler)
        model.windowFrame = { CGRect(x: 500, y: 300, width: 460, height: 300) }
    }

    @Test("Opened on its first page; each «avanti» turns it, and after the last comes the first; «chiudi» takes it away")
    func turns() {
        #expect(model.page == nil && !model.onScreen.isUp)
        model.apply(.help(.turn))
        #expect(model.page == nil)
        model.apply(.help(.open(inSafari)))
        let count = model.pages.count
        #expect(model.page?.number == 1 && count > 2 && model.onScreen.isUp)
        for number in 2...count {
            model.apply(.help(.turn))
            #expect(model.page?.number == number)
        }
        model.turn()
        #expect(model.page?.number == 1)
        model.apply(.help(.close))
        #expect(model.page == nil && !model.onScreen.isUp)
    }

    @Test("Asked for again it starts again, on what is in front now")
    func again() {
        model.apply(.help(.open(inSafari)))
        model.turn()
        model.apply(.help(.open(HelpScene(app: .finder))))
        #expect(model.page?.number == 1 && model.page?.groups.first?.heading.italian == "Nel Finder")
    }

    @Test("It goes after a minute without a word; a word, or a new page, and the minute starts again")
    func quiet() {
        model.apply(.help(.open(inSafari)))
        scheduler.advance(by: 50)
        model.apply(.partial("nuova"))
        scheduler.advance(by: 50)
        model.turn()
        scheduler.advance(by: 59)
        #expect(model.page?.number == 2)
        scheduler.advance(by: 1)
        #expect(model.page == nil && !model.onScreen.isUp)
        // A word with nothing up starts nothing.
        model.apply(.partial("nuova"))
        #expect(scheduler.pendingCount == 0)
    }

    @Test("The owner's click outside takes it away; on it, or the one that opened it from the menu, it does not")
    func clicks() {
        var isOver = true
        model.pointerIsOver = { isOver }
        model.apply(.help(.open(inSafari)))
        scheduler.advance(by: 2)
        model.apply(.help(.ownerActs))
        #expect(model.page != nil)
        isOver = false
        model.apply(.help(.open(inSafari)))
        model.apply(.help(.ownerActs))
        #expect(model.page != nil)
        scheduler.advance(by: 1)
        model.apply(.help(.ownerActs))
        #expect(model.page == nil)
    }

    @Test("Out of the way of a click under it, not of one elsewhere")
    func clearance() {
        model.apply(.help(.open(inSafari)))
        model.clear(boxes: [CGRect(x: 10, y: 10, width: 44, height: 44)])
        #expect(model.page != nil)
        model.clear(boxes: [CGRect(x: 600, y: 400, width: 44, height: 44)])
        #expect(model.page == nil)
    }

    @Test("VoiceOver hears each page whole")
    func announced() {
        var said: [String] = []
        model.onAnnounce = { said.append($0) }
        model.apply(.help(.open(HelpScene())))
        model.turn()
        model.close()
        #expect(said.count == 2)
        for (text, page) in zip(said, model.pages) { #expect(page.groups.flatMap(\.sentences).allSatisfy { text.contains($0.text) }) }
    }

    @Test("The first window says how to ask for it, in words that do", .inEachLanguage)
    func firstWindow() throws {
        let said = try #require(OnboardingTexts.voiceReady.split { "«»“”".contains($0) }.dropFirst().first)
        #expect(HelpPhrases.command(String(said), isUp: false) == .open)
    }

    @Test("Nothing brings it up by itself: not listening switched on, nor a turn")
    func neverByItself() {
        for event in [SessionEvent.continuousListening(.on), .state(.listening), .heard("cosa posso dire"), .killSwitch] { model.apply(event) }
        #expect(model.page == nil)
    }
}

@Suite("«Cosa posso dire?»: where it goes")
struct HelpGeometryTests {
    private let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)

    @Test("Never where the bar is or may grow, at the top or at the bottom, at every size", arguments: BarTextSize.allCases)
    func offTheBar(_ size: BarTextSize) {
        let bars = [CGRect(x: 600, y: 134, width: 240, height: 56), CGRect(x: 400, y: 134, width: 640, height: 170), CGRect(x: 600, y: 795, width: 240, height: 56), CGRect(x: 24, y: 700, width: 640, height: 151)]
        for bar in bars {
            let room = HelpGeometry.room(in: screen, bar: bar, size: size)
            for height in [120, room.height] {
                let frame = HelpGeometry.frame(CGSize(width: 460, height: height), tallest: room.height, in: room)
                #expect(!frame.intersects(bar.insetBy(dx: 0, dy: -BarGeometry.keepOutMargin + 0.5)) && screen.contains(frame), "\(bar) \(height)")
            }
        }
        // Still out: it will come at the bottom.
        #expect(HelpGeometry.room(in: screen, bar: nil, size: size).minY >= screen.minY + BarGeometry.bottomMargin + BarGeometry.roomToGrow.height)
    }

    @Test("The pages start from the same line")
    func sameTop() {
        let room = HelpGeometry.room(in: screen, bar: nil, size: .standard)
        let short = HelpGeometry.frame(CGSize(width: 460, height: 150), tallest: 400, in: room), tall = HelpGeometry.frame(CGSize(width: 460, height: 400), tallest: 400, in: room)
        #expect(short.maxY == tall.maxY && abs(tall.midY - room.midY) < 1 && tall.midX == screen.midX)
    }
}
