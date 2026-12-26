// What makes an alert go off: something that was not so when it was set, or that has changed since. Never what was already there, never a
// flicker, never a look that could not be taken.
import Foundation
import Testing
@testable import OnlySkyCore

@Suite("When an alert goes off")
struct AlertWatchTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func fires(_ check: AlertCheck, _ sights: [AlertSight], at step: TimeInterval = 1) -> [Int] {
        var watch = AlertWatch(check, setAt: Self.start)
        return sights.indices.filter { watch.look(sights[$0], at: Self.start.addingTimeInterval(Double($0) * step)) }
    }

    private func text(_ count: Int, page: String? = nil, window: Int = 1) -> AlertSight { .text([.init(window: window, page: page, matches: count)]) }

    private static let appears = AlertCheck.textAppears("Fatto", app: .init(name: "Xcode", bundleID: "x"))
    private static let goes = AlertCheck.textDisappears("Scaricamento", app: .init(name: "Safari", bundleID: "s"))

    @Test("a text that appears: at the first look with it")
    func appears() { #expect(fires(Self.appears, [text(0), text(0), text(1)]) == [2]) }

    @Test("one already there when set says nothing; one more of them does")
    func alreadyThere() {
        #expect(fires(Self.appears, [text(1), text(1), text(1)]) == [])
        #expect(fires(Self.appears, [text(1), text(2)]) == [1])
    }

    @Test("gone for good and back: it is new; gone for one look: a flicker")
    func goneAndBack() {
        #expect(fires(Self.appears, [text(1), text(0), text(0), text(1)]) == [3])
        #expect(fires(Self.appears, [text(1), text(0), text(1), text(0), text(1)]) == [])
    }

    @Test("a look that could not be taken counts for nothing")
    func unreadable() {
        #expect(fires(Self.appears, [text(1), .none, .none, .none, text(1)]) == [])
        #expect(fires(Self.goes, [text(1), .none, .none, .none]) == [])
        // Nor does it join two looks that were not one after the other.
        #expect(fires(Self.goes, [text(1), text(0), .none, text(0), text(0)]) == [4])
    }

    @Test("a text that goes: on the second look in a row without it, and only if it was there")
    func disappears() {
        #expect(fires(Self.goes, [text(1), text(0), text(0)]) == [2])
        #expect(fires(Self.goes, [text(1), text(0), text(1), text(0), text(1)]) == [])
        #expect(fires(Self.goes, [text(0), text(0), text(0)]) == [])
        #expect(fires(Self.goes, [text(0), text(1), text(0), text(0)]) == [3])
        // One of two is not all of them.
        #expect(fires(Self.goes, [text(2), text(1), text(1)]) == [])
    }

    @Test("another page in the same window is not the text going, nor its coming back the text appearing")
    func anotherPage() {
        #expect(fires(Self.goes, [text(1, page: "a.it"), text(0, page: "b.it"), text(0, page: "b.it"), text(1, page: "a.it"), text(0, page: "a.it"), text(0, page: "a.it")]) == [5])
        #expect(fires(Self.appears, [text(1, page: "a.it"), text(0, page: "b.it"), text(0, page: "b.it"), text(1, page: "a.it")]) == [])
        #expect(fires(Self.appears, [text(0, page: "a.it"), text(1, page: "b.it")]) == [1])
    }

    @Test("a window read only in part: what is missing from it is not gone, what is found in it counts")
    func readInPart() {
        func part(_ count: Int) -> AlertSight { .text([.init(window: 1, page: nil, matches: count, isComplete: false)]) }
        #expect(fires(Self.goes, [text(1), part(0), part(0), part(0)]) == [])
        #expect(fires(Self.appears, [text(1), part(0), part(0), text(1)]) == [])
        #expect(fires(Self.appears, [part(0), part(0), part(1)]) == [2])
    }

    @Test("the window that closes takes its text with it")
    func windowCloses() { #expect(fires(Self.goes, [text(1), .text([]), .text([])]) == [2]) }

    @Test("an app that opens, and one that quits on two looks")
    func apps() {
        let opens = AlertCheck.appOpens(.init(name: "Zoom", bundleID: "z")), quits = AlertCheck.appQuits(.init(name: "Zoom", bundleID: "z"))
        #expect(fires(opens, [.running(false), .running(true)]) == [1])
        #expect(fires(opens, [.running(true), .running(true)]) == [])
        #expect(fires(opens, [.running(true), .running(false), .running(false), .running(true)]) == [3])
        #expect(fires(quits, [.running(true), .running(false), .running(false)]) == [2])
        #expect(fires(quits, [.running(false), .running(false), .running(false)]) == [])
        #expect(fires(quits, [.running(true), .running(false), .running(true)]) == [])
    }

    @Test("a download: the unfinished file is gone and the finished one is there", arguments: [
        ("Safari", ["a.txt", "film.mp4.download"], ["a.txt", "film.mp4"]),
        ("Chrome", ["a.txt", "Unconfirmed 4711.crdownload"], ["a.txt", "film.mp4"]),
        ("Firefox", ["a.txt", "film.mp4", "film.Xy12.mp4.part"], ["a.txt", "film.mp4"]),
        ("the .aria2 of a tool", ["film.mp4", "film.mp4.aria2"], ["film.mp4"]),
    ])
    func downloads(_ browser: String, _ during: [String], _ after: [String]) {
        #expect(fires(.downloadFinishes(named: nil), [.files(during), .files(during), .files(after), .files(after)]) == [3], "\(browser)")
        // It starts after the alert was set.
        #expect(fires(.downloadFinishes(named: nil), [.files(["a.txt"]), .files(during), .files(after), .files(after)]) == [3], "\(browser)")
    }

    @Test("a download given up, an old unfinished one, a folder where nothing is downloaded")
    func noDownload() {
        let any = AlertCheck.downloadFinishes(named: nil)
        #expect(fires(any, [.files(["a.txt", "film.mp4.crdownload"]), .files(["a.txt"]), .files(["a.txt"]), .files(["a.txt"])]) == [])
        #expect(fires(any, [.files(["old.zip.download"]), .files(["old.zip.download"]), .files(["old.zip.download"])]) == [])
        #expect(fires(any, [.files(["a.txt"]), .files([]), .files([])]) == [])
        // The old one stays, the new one ends.
        #expect(fires(any, [.files(["old.zip.download", "b.zip.download"]), .files(["old.zip.download", "b.zip"]), .files(["old.zip.download", "b.zip"])]) == [2])
    }

    @Test("a download too quick to be seen unfinished")
    func quickDownload() { #expect(fires(.downloadFinishes(named: nil), [.files(["a.txt"]), .files(["a.txt", "b.pdf"]), .files(["a.txt", "b.pdf"])]) == [2]) }

    @Test("only the download that was named")
    func namedDownload() {
        let film = AlertCheck.downloadFinishes(named: "film")
        #expect(fires(film, [.files(["b.zip.download", "Film.mp4.download"]), .files(["b.zip", "Film.mp4.download"]), .files(["b.zip", "Film.mp4.download"])]) == [])
        #expect(fires(film, [.files(["Film.mp4.download"]), .files(["Film.mp4"]), .files(["Film.mp4"])]) == [2])
    }

    @Test("a time: from that moment on, whatever is seen")
    func time() {
        #expect(fires(.time(Self.start.addingTimeInterval(2)), [.none, .none, .none]) == [2])
    }

    @Test("a sound: only its own")
    func sound() {
        #expect(fires(.sound(.clap), [.none, .heard(.knock), .heard(.clap)]) == [2])
    }

    @Test("the screen: from no to yes, never a yes that was so from the start")
    func screen() {
        let check = AlertCheck.screen("the render is finished", app: nil)
        #expect(fires(check, [.answer(false), .answer(true)]) == [1])
        #expect(fires(check, [.answer(true), .answer(true)]) == [])
        #expect(fires(check, [.answer(true), .answer(false), .answer(true)]) == [2])
    }

    @Test("looked at further, it goes off again each time it happens again, and not while it stays so")
    func again() {
        #expect(fires(Self.appears, [text(0), text(1), text(1), text(0), text(0), text(1)]) == [1, 5])
        #expect(fires(Self.appears, [text(0), text(1), text(2), text(2)]) == [1, 2])
        #expect(fires(Self.goes, [text(1), text(0), text(0), text(0), text(1), text(0), text(0)]) == [2, 6])
        #expect(fires(.screen("x", app: nil), [.answer(false), .answer(true), .answer(true), .answer(false), .answer(true)]) == [1, 4])
        let folder: [[String]] = [["a.zip.crdownload"], ["a.zip"], ["a.zip"], ["a.zip"], ["a.zip", "b.zip.crdownload"], ["a.zip", "b.zip"], ["a.zip", "b.zip"], ["a.zip", "b.zip"]]
        #expect(fires(.downloadFinishes(named: nil), folder.map(AlertSight.files)) == [2, 6])
        // Two at once: each its own.
        let both: [[String]] = [["a.zip.crdownload", "b.zip.crdownload"], ["a.zip", "b.zip.crdownload"], ["a.zip", "b.zip.crdownload"], ["a.zip", "b.zip"], ["a.zip", "b.zip"]]
        #expect(fires(.downloadFinishes(named: nil), both.map(AlertSight.files)) == [2, 4])
    }

    @Test("a text is the same whatever its capitals, accents and spaces")
    func matching() {
        #expect(AlertWatch.lines(with: "build succeeded", in: "Build  Succeeded\nIndexing\nBUILD SUCCEEDED | 12:03") == 2)
        #expect(AlertWatch.lines(with: "È pronto", in: "e pronto\nnon ancora") == 1)
        #expect(AlertWatch.lines(with: "100%", in: "100%\n99%\n1000") == 1)
        #expect(AlertWatch.lines(with: "…", in: "Caricamento…") == 1)
        #expect(AlertWatch.lines(with: " ", in: "a b") == 0)
    }
}
