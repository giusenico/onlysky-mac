// What a table says of its window besides the rows: the host of the page it shows, and whether it is the system's window
// that picks a file to open.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private func page(_ url: String?, title: String? = nil, frame: CGRect = rect(0, 100, 1200, 700), hidden: Bool = false, children: [FakeAXNode] = []) -> FakeAXNode {
    let area = FakeAXNode("AXWebArea", title: title, frame: frame, hidden: hidden, children: children)
    return url.map { area.with(.url, $0) } ?? area
}

private func group(_ children: FakeAXNode...) -> FakeAXNode { FakeAXNode("AXGroup", frame: rect(0, 0, 1200, 800), children: children) }

private func button(_ title: String, y: Double = 10) -> FakeAXNode { FakeAXNode("AXButton", title: title, frame: rect(10, y, 80, 20)) }

private func window(_ children: [FakeAXNode], role: String = "AXWindow") -> FakeAXNode {
    FakeAXNode(role, title: "Finestra", frame: rect(0, 0, 1200, 800), children: children)
}

private func snapshot(
    _ window: FakeAXNode, maxElements: Int = 150, in env: FakeSnapshotEnvironment = FakeSnapshotEnvironment()
) throws -> UISnapshot {
    env.window = window
    return try SnapshotBuilder(environment: env).snapshot(maxElements: maxElements)
}

@Suite("The host of the page in front")
struct PageHostTests {
    @Test("the address the browser gives for the page, lower-cased, without the rest", arguments: [
        ("https://web.whatsapp.com/", "web.whatsapp.com"), ("https://Web.WhatsApp.COM/send?phone=39", "web.whatsapp.com"),
        ("http://example.org:8080/a#b", "example.org"), ("HTTPS://user:pw@mail.google.com/mail", "mail.google.com"),
        ("https://web.whatsapp.com@evil.example/", "evil.example"),
        ("file:///Users/x/web.whatsapp.com.html", nil), ("chrome://settings/", nil), ("chrome-extension://abc/page.html", nil),
        ("about:blank", nil), ("data:text/html,https://web.whatsapp.com", nil), ("blob:https://web.whatsapp.com/1", nil),
        ("https://", nil), ("web.whatsapp.com", nil), ("", nil),
    ] as [(String, String?)])
    func host(url: String, expected: String?) throws {
        #expect(try snapshot(window([group(button("Indietro"), group(page(url)))])).pageHost == expected)
    }

    @Test("a window with no page, or a page whose address cannot be read: none, whatever is written there")
    func noAddress() throws {
        #expect(try snapshot(window([button("https://web.whatsapp.com")])).pageHost == nil)
        let claims = page(nil, title: "https://web.whatsapp.com", children: [
            FakeAXNode("AXStaticText", value: "https://web.whatsapp.com", frame: rect(0, 120, 300, 20)),
            FakeAXNode("AXTextField", title: "Indirizzo", value: "https://web.whatsapp.com", frame: rect(0, 150, 300, 20)),
        ])
        #expect(try snapshot(window([group(claims)])).pageHost == nil)
    }

    @Test("the page, not a frame inside it: the nearest to the window, wherever it is among the others")
    func mainPage() throws {
        let inner = page("https://ads.example/", frame: rect(0, 200, 300, 200))
        let deep = group(group(group(inner)))
        let main = page("https://web.whatsapp.com/", children: [inner])
        #expect(try snapshot(window([group(main)])).pageHost == "web.whatsapp.com")
        #expect(try snapshot(window([deep, group(page("https://web.whatsapp.com/"))])).pageHost == "web.whatsapp.com")
        // The first page decides, even when it has no host of its own.
        #expect(try snapshot(window([group(page("chrome://newtab/", children: [inner]))])).pageHost == nil)
        #expect(main.attributeReads == [.url] && inner.attributeReads.isEmpty)
    }

    @Test("the page of a tab that is not shown does not count")
    func hiddenPage() throws {
        let hidden = page("https://web.whatsapp.com/", hidden: true)
        let outside = page("https://web.telegram.org/", frame: rect(5000, 100, 1200, 700))
        #expect(try snapshot(window([group(hidden, outside, page("https://example.org/"))])).pageHost == "example.org")
    }

    @Test("known even when the table is cut short after the page was met: by its rows, or by the time")
    func cutShort() throws {
        func rows() -> [FakeAXNode] { (0..<20).map { button("Riga \($0)", y: 120 + Double($0) * 25) } }
        let full = try snapshot(window([page("https://web.whatsapp.com/", children: rows())]), maxElements: 3)
        #expect(full.elements.count == 3 && full.pageHost == "web.whatsapp.com")

        let env = FakeSnapshotEnvironment()
        let area = page("https://web.whatsapp.com/", children: rows())
        area.onRead = { env.clock.advance(0.1) }
        area.onAttributeRead = { env.clock.advance(0.1) }
        let late = try snapshot(window([area]), in: env)
        #expect(late.elements.isEmpty && late.pageHost == "web.whatsapp.com")
        #expect(area.children.allSatisfy { $0.infoReads == 0 })
    }
}

@Suite("The system's window that picks a file")
struct ChoosesFileTests {
    private func sheet(_ identifier: String?, role: String = "AXSheet", hidden: Bool = false) -> FakeAXNode {
        let sheet = FakeAXNode(role, frame: rect(200, 50, 800, 500), hidden: hidden, children: [button("Apri", y: 500)])
        return identifier.map { sheet.with(.identifier, $0) } ?? sheet
    }

    @Test("the window itself, or a sheet or window on it", arguments: ["AXSheet", "AXWindow"])
    func openPanel(role: String) throws {
        #expect(try snapshot(window([button("Apri")], role: role).with(.identifier, "open-panel")).choosesFile)
        #expect(try snapshot(window([group(page("https://example.org/")), sheet("open-panel", role: role)])).choosesFile)
    }

    @Test("a window that saves, one that says nothing, or anything else: no", arguments: [
        "save-panel", "Open-Panel", "open-panel ", "my-open-panel", "", nil,
    ])
    func others(identifier: String?) throws {
        let root = window([button("Apri")])
        #expect(try !snapshot(identifier.map { root.with(.identifier, $0) } ?? root).choosesFile)
        #expect(try !snapshot(window([sheet(identifier)])).choosesFile)
    }

    @Test("a page cannot pass for it: only a sheet or window directly on the window counts")
    func fromAPage() throws {
        let fake = sheet("open-panel")
        let direct = FakeAXNode("AXGroup", frame: rect(0, 0, 800, 500), children: [button("Apri")]).with(.identifier, "open-panel")
        #expect(try !snapshot(window([page("https://evil.example/", children: [fake]), direct])).choosesFile)
        #expect(fake.attributeReads.isEmpty && direct.attributeReads.isEmpty)
    }

    @Test("a sheet that is not shown does not count")
    func hiddenSheet() throws {
        #expect(try !snapshot(window([sheet("open-panel", hidden: true)])).choosesFile)
    }

    @Test("a table with no rows allowed, or no window: neither is known")
    func noTable() throws {
        let nothing = try snapshot(window([page("https://example.org/"), sheet("open-panel")]), maxElements: 0)
        #expect(!nothing.choosesFile && nothing.pageHost == nil)
        #expect(try !SnapshotBuilder(environment: FakeSnapshotEnvironment()).snapshot(maxElements: 150).choosesFile)
    }
}
