// Modules that import CoreGraphics (Platform, Kit, App) must use UIElement without ambiguity,
// and a frame must encode exactly as CoreGraphics encodes a CGRect.
import CoreGraphics
import Foundation
import Testing
@testable import OnlySkyContract

@Suite("CoreGraphics interop")
struct CoreGraphicsInteropTests {
    @Test("UIElement.frame works with the CoreGraphics API")
    func frameWithCoreGraphics() {
        let element = UIElement(
            id: 1, role: "AXButton", label: "Send", value: nil,
            frame: CGRect(x: 100, y: 50, width: 80, height: 20),
            enabled: true, focused: false, secure: false
        )
        #expect(element.frame == CGRect(x: 100, y: 50, width: 80, height: 20))
        #expect(element.frame.midX == 140)
        #expect(element.frame.midY == 60)
    }

    @Test("the frame uses CoreGraphics' CGRect wire format")
    func frameWireFormat() throws {
        let frame = CGRect(x: 1.5, y: 2, width: 300, height: 22)
        let element = UIElement(id: 1, role: "AXButton", label: "Send", value: nil, frame: frame, enabled: true, focused: false, secure: false)
        let elementJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(element)) as? [String: Any]
        let frameJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(frame))
        #expect((elementJSON?["frame"] as? NSArray) == (frameJSON as? NSArray))
        #expect(elementJSON?["value"] == nil)
    }
}
