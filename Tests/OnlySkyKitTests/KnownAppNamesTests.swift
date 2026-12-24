// The names the transcriber listens for are answered from memory at every decode, and the list is
// brought up to date in the background at most once a minute.
import Foundation
import OnlySkyPlatform
import OnlySkySpeech
import Testing
@testable import OnlySkyKit

@Suite("The app names the transcriber knows")
struct KnownAppNamesTests {
    /// Scans run when the test says so.
    private final class Rig: Sendable {
        let clock = Locked(Date(timeIntervalSince1970: 1_000_000))
        let running = Locked(["Spotify", "Bear"])
        let scans = Locked(0)
        let started = Locked<[@Sendable () -> Void]>([])

        func names(starter: [String] = ["YouTube", "Spotify"]) -> KnownAppNames {
            KnownAppNames(
                starter: starter,
                scan: { [self] in
                    scans.withLock { $0 += 1 }
                    return running.current
                },
                now: { [clock] in clock.current },
                inBackground: { [started] work in started.withLock { $0.append(work) } }
            )
        }

        func finishScan() { started.withLock { $0.isEmpty ? nil : $0.removeFirst() }?() }
        func advance(_ seconds: Double) { clock.withLock { $0 = $0.addingTimeInterval(seconds) } }
    }

    @Test("Before the first scan is done: the starter list, at once, with nothing scanned on the caller's path")
    func starter() {
        let rig = Rig()
        let names = rig.names()
        #expect(rig.started.current.isEmpty)
        #expect(names.current() == ["YouTube", "Spotify"])
        #expect(rig.started.current.count == 1)
        #expect(rig.scans.current == 0)
        #expect(names.current() == ["YouTube", "Spotify"])
    }

    @Test("After it: the apps found too, each once; the starter list stays")
    func afterScan() {
        let rig = Rig()
        rig.running.withLock { $0 = ["SPOTIFY", "Bear", "", "Bear"] }
        let names = rig.names()
        _ = names.current()
        rig.finishScan()
        #expect(names.current() == ["YouTube", "Spotify", "Bear"])
    }

    @Test("At most one scan a minute, and never two at once")
    func oncePerMinute() {
        let rig = Rig()
        let names = rig.names()
        for _ in 0..<50 { _ = names.current() }
        #expect(rig.started.current.count == 1)
        // Still going a minute later: no second one beside it.
        rig.advance(61)
        _ = names.current()
        #expect(rig.started.current.count == 1)
        rig.finishScan()
        _ = names.current()
        #expect(rig.started.current.count == 1)
        rig.advance(30)
        _ = names.current()
        #expect(rig.started.current.count == 1)
        rig.advance(31)
        rig.running.withLock { $0 = ["Zed"] }
        _ = names.current()
        rig.finishScan()
        // An app closed since is still a name the owner may say.
        #expect(names.current() == ["YouTube", "Spotify", "Bear", "Zed"])
        #expect(rig.scans.current == 2)
    }

    @Test("The starter list has the sites an app list never holds, and at most the 100 names Apple's engine reads")
    func starterList() {
        let list = KnownAppNames.starter
        #expect(["YouTube", "Gmail", "Firefox", "Spotify", "WhatsApp", "Visual Studio Code", "Claude", "Excalidraw"].allSatisfy(list.contains))
        #expect(list.count <= 100)
        #expect(Set(list.map { $0.lowercased() }).count == list.count)
    }

    @Test("Installed apps count, running or not; not the system's own, nor a name that is an Italian word; no version numbers")
    func installed() {
        let apps = [
            InstalledApp(names: ["Excalidraw"], bundleID: "com.excalidraw.app"), InstalledApp(names: ["Notes", "Note"], bundleID: "com.apple.Notes"),
            InstalledApp(names: ["Mappe"], bundleID: "com.apple.Maps"), InstalledApp(names: ["Righello"], bundleID: "it.example.righello"),
            InstalledApp(names: ["Foto", "Casa"], bundleID: nil), InstalledApp(names: ["TidyDisk_5", "dbAdmin 4"], bundleID: "x"),
            InstalledApp(names: ["Visual Studio Code", "Code"], bundleID: "com.microsoft.VSCode"), InstalledApp(names: ["1942", "\u{200E}Filmio"], bundleID: "y"),
            InstalledApp(names: ["Note Studio"], bundleID: "z"),
        ]
        #expect(KnownAppNames.names(of: apps) == ["Excalidraw", "TidyDisk", "dbAdmin", "Visual Studio Code", "Filmio"])
    }

    @Test("The live list has the apps installed on this Mac")
    func live() async {
        let names = KnownAppNames()
        #expect(names.current() == KnownAppNames.starter)
        let installed = KnownAppNames.names(of: InstalledApp.all())
        #expect(await eventually { Set(names.current()).isSuperset(of: installed) })
        let known = Set(names.current())
        #expect(known.isDisjoint(with: ["Notes", "Note", "Maps", "Mappe", "Photos", "Foto", "Home", "Casa", "Calendar"]))
    }

    @Test("The live session hears with both engines")
    func liveTranscriber() {
        let transcriber: any Sendable = LiveComposition.makeTranscriber()
        #expect(transcriber is BlendedTranscriber)
    }
}
