// «Vai in fondo», «torna in cima»: ⌘↓ and ⌘↑ are the two ends of a text; with none around the cursor they open a file, leave a folder or turn the volume.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

@Suite("To the bottom and to the top, app by app")
struct PageEndsTests {
    private func route(_ said: String, _ bundleID: String, _ role: String?, host: String? = nil) -> Route {
        let elements = role.map { [element(1, "", role: $0, value: "", focused: true)] } ?? [element(1, "Contratto.pdf", role: "AXTextField")]
        return Router().route(said, snapshot: snapshot(elements, appName: "App", bundleID: bundleID))
    }
    private func key(_ modifiers: Set<Modifier>, _ key: String) -> Route { .instant([.key(KeyChord(modifiers: modifiers, key: key))]) }

    static let bottom = ["Vai in fondo", "Vai in fondo alla pagina", "Torna in fondo", "Go to the bottom"], top = ["Vai in cima", "Torna all'inizio", "Go to the top"]

    @Test("In Finder, in a player, in a list or on a page: End and Home, which only scroll", arguments: [
        ("com.apple.finder", nil), ("com.apple.finder", "AXTextField"), ("com.apple.Music", "AXTextField"), ("com.spotify.client", nil), ("org.videolan.vlc", nil), ("com.apple.mail", "AXTable"), ("com.apple.Safari", "AXWebArea"), ("com.apple.Safari", nil),
        // A panel to open a file, over an app to write in.
        ("com.apple.TextEdit", "AXOutline"),
    ] as [(String, String?)])
    func scrolls(_ bundleID: String, _ focused: String?) async {
        for said in Self.bottom { #expect(route(said, bundleID, focused) == key([], "end"), "\(said)") }
        for said in Self.top { #expect(route(said, bundleID, focused) == key([], "home"), "\(said)") }
        let context = GateContext(utterance: "Vai in fondo", appName: "App", bundleID: bundleID)
        #expect(await SafetyGate(policy: SafetyPolicy(profile: .relaxed)).decide(.key(KeyChord(modifiers: [], key: "end")), target: nil, context: context) == .allow)
    }

    @Test("In a text the cursor goes there too", arguments: [("com.apple.TextEdit", "AXTextArea"), ("com.apple.Notes", nil), ("com.google.Chrome", "AXTextArea"), ("com.microsoft.Excel", nil), ("com.microsoft.VSCode", nil)] as [(String, String?)])
    func moves(_ bundleID: String, _ focused: String?) {
        #expect(route("Vai in fondo", bundleID, focused) == key([.cmd], "down"))
        #expect(route("Vai in cima", bundleID, focused) == key([.cmd], "up"))
    }

    @Test("In Word ⌘↓ is the next paragraph")
    func word() {
        #expect(route("Vai in fondo", "com.microsoft.Word", "AXTextArea") == key([.cmd], "end"))
        #expect(route("Vai in cima", "com.microsoft.Word", nil) == key([.cmd], "home"))
    }

    @Test("The key by its name is that key")
    func named() { #expect(route("premi comando freccia giù", "com.apple.finder", nil) == key([.cmd], "down")) }
}
