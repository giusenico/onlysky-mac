// An evicted snapshot is stale, the retention capacity is public, and an approved point click compares the retained element of the
// judged row, not its look-alike.
import CoreGraphics
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyPlatform

private func key(_ seconds: Double, _ bundle: String = "com.example.app") -> SnapshotKey {
    SnapshotKey(takenAt: Date(timeIntervalSince1970: seconds), bundleID: bundle)
}

private func record(_ pid: pid_t) -> SnapshotRecord<FakeAXNode> {
    SnapshotRecord(pid: pid, elements: [1: RegisteredElement(node: FakeAXNode("AXButton"), clip: nil)])
}

@Suite("ElementRegistry retention")
struct RegistryRetentionTests {
    @Test("snapshots pushed out are remembered as evicted; never-stored ones are unknown")
    func evictedVsUnknown() {
        let registry = ElementRegistry<FakeAXNode>(capacity: 2)
        for second in 0..<3 { registry.store(record(pid_t(second)), for: key(Double(second))) }
        #expect(registry.retention(of: key(0)) == .evicted)
        #expect(registry.retention(of: key(1)) == .retained)
        #expect(registry.retention(of: key(2)) == .retained)
        #expect(registry.retention(of: key(99)) == .unknown)
        #expect(registry.record(for: key(0)) == nil)
    }

    @Test("storing an evicted key again makes it retained")
    func restored() {
        let registry = ElementRegistry<FakeAXNode>(capacity: 1)
        registry.store(record(1), for: key(1))
        registry.store(record(2), for: key(2))
        #expect(registry.retention(of: key(1)) == .evicted)
        registry.store(record(1), for: key(1))
        #expect(registry.retention(of: key(1)) == .retained)
        #expect(registry.retention(of: key(2)) == .evicted)
    }

    @Test("the memory of evicted keys is bounded (the oldest are forgotten)")
    func boundedMemory() {
        let registry = ElementRegistry<FakeAXNode>(capacity: 1, evictedMemory: 3)
        for second in 0..<6 { registry.store(record(pid_t(second)), for: key(Double(second))) }
        // Evicted in order 0, 1, 2, 3, 4; only the last 3 are remembered.
        #expect(registry.retention(of: key(0)) == .unknown)
        #expect(registry.retention(of: key(1)) == .unknown)
        #expect(registry.retention(of: key(2)) == .evicted)
        #expect(registry.retention(of: key(4)) == .evicted)
        #expect(registry.retention(of: key(5)) == .retained)
        #expect(ElementRegistry<FakeAXNode>.defaultEvictedMemory == 64)
    }

    @Test("the shared registry retains exactly SystemActor.retainedSnapshotCount snapshots")
    func publicCapacity() {
        #expect(SystemActor.retainedSnapshotCount == 4)
        #expect(SharedElementRegistry.shared.capacity == SystemActor.retainedSnapshotCount)
        let registry = ElementRegistry<FakeAXNode>(capacity: SystemActor.retainedSnapshotCount)
        let count = SystemActor.retainedSnapshotCount
        for second in 0...count { registry.store(record(pid_t(second)), for: key(Double(second))) }
        #expect(registry.retention(of: key(0)) == .evicted)
        #expect((1...count).allSatisfy { registry.retention(of: key(Double($0))) == .retained })
    }

    @Test("the system environment: no frame+role fallback, an unknown or evicted snapshot finds no element")
    func systemEnvironment() {
        let registry = ElementRegistry<SystemAXNode>(capacity: 1)
        let env = SystemActorEnvironment(registry: registry)
        let element = UIElement(id: 1, role: "AXButton", label: "Invia", value: nil, frame: rect(10, 10, 80, 30),
                                enabled: true, focused: false, secure: false)
        let first = UISnapshot(appName: "A", bundleID: "com.example.app", windowTitle: nil, elements: [element], takenAt: Date(timeIntervalSince1970: 1))
        let second = UISnapshot(appName: "A", bundleID: "com.example.app", windowTitle: nil, elements: [element], takenAt: Date(timeIntervalSince1970: 2))
        #expect(env.target(for: element, in: first) == nil)
        #expect(env.snapshotRetention(first) == .unknown)
        registry.store(SnapshotRecord(pid: 7, elements: [:]), for: SnapshotKey(first))
        registry.store(SnapshotRecord(pid: 7, elements: [:]), for: SnapshotKey(second))
        #expect(env.snapshotRetention(first) == .evicted)
        #expect(env.snapshotRetention(second) == .retained)
        #expect(env.target(for: element, in: first) == nil)
    }
}

@Suite("ActionPerformer with an evicted snapshot")
struct EvictedSnapshotActionTests {
    let env: FakeActorEnvironment
    let performer: ActionPerformer

    init() {
        let env = FakeActorEnvironment()
        for element in ActionPerformerTests.snapshot.elements {
            env.targets[element.id] = FakeTarget(from: element)
        }
        env.layout = ["s": LayoutKey(code: 1, modifiers: [])]
        env.commandLayout = ["s": LayoutKey(code: 1, modifiers: [])]
        self.env = env
        self.performer = ActionPerformer(environment: env)
    }

    static let actions: [Action] = [
        .press(1), .clickElement(1), .clickPoint(x: 140, y: 115), .clickPoint(x: 10, y: 10),
        .type(element: 2, text: "ciao"), .type(element: 4, text: "x"), .type(element: nil, text: "x"),
        .key(KeyChord(modifiers: [.cmd], key: "s")), .scroll(.down, amount: 2),
    ]

    @Test("every input action against an evicted snapshot is stale, with nothing posted and no AX action", arguments: actions)
    func evicted(action: Action) async {
        env.retention = .evicted
        #expect(await performer.perform(action, snapshot: ActionPerformerTests.snapshot) == .staleTarget)
        #expect(env.sideEffectCount == 0)
        #expect(env.hitTests.isEmpty && env.pointChecks.isEmpty && env.focusChecks == 0)
    }

    @Test("a retained snapshot behaves as before", arguments: actions)
    func retained(action: Action) async {
        env.retention = .retained
        #expect(await performer.perform(action, snapshot: ActionPerformerTests.snapshot) == .ok)
    }

    @Test("open and wait do not depend on the snapshot")
    func notInput() async {
        env.retention = .evicted
        #expect(await performer.perform(.wait(ms: 10), snapshot: ActionPerformerTests.snapshot) == .ok)
        #expect(await performer.perform(.done, snapshot: ActionPerformerTests.snapshot) == .ok)
    }
}

@Suite("Approved point click: the retained element of the judged row")
struct RetainedRowPointClickTests {
    // The approved table: row #2 is a mail cell; its retained element is `approvedRow`.
    static let mail = UIElement(id: 2, role: "AXCell", label: "Luca Rossi Riunione 10:30", value: nil,
                                frame: rect(200, 100, 400, 30), enabled: true, focused: false, secure: false)
    static let approved = UISnapshot(appName: "Esempio", bundleID: "com.example.app", windowTitle: "Finestra",
                                     elements: [mail], takenAt: Date(timeIntervalSince1970: 1000))

    @Test("a different element with the same role, label and frame now under the point → stale; the same element → click")
    func identity() async {
        let env = FakeActorEnvironment()
        let approvedRow = FakeTarget(from: Self.mail)
        let lookAlike = FakeTarget(from: Self.mail)
        env.targets[2] = approvedRow
        let performer = ActionPerformer(environment: env)

        env.underPoint = [lookAlike]
        #expect(await performer.perform(.clickPoint(x: 300, y: 115), snapshot: Self.approved) == .staleTarget)
        #expect(env.clicks.isEmpty)
        #expect(env.pointChecks.first?.row === approvedRow)

        env.underPoint = [approvedRow]
        #expect(await performer.perform(.clickPoint(x: 300, y: 115), snapshot: Self.approved) == .ok)
        #expect(env.clicks == [CGPoint(x: 300, y: 115)])
    }

    @Test("the walk up compares identity, not description: a look-alike row is outside")
    func rowPathIdentity() {
        final class Node {
            let parent: Node?
            init(_ parent: Node?) { self.parent = parent }
        }
        let description = HitElement(role: "AXCell", label: "Luca Rossi Riunione 10:30", pressable: false)
        let window = Node(nil)
        let retained = Node(window)
        let lookAlike = Node(window)
        let text = Node(lookAlike)
        let relation = RowPath.relation(of: text, to: retained, parent: { $0.parent }, same: { $0 === $1 }, describe: { _ in description })
        #expect(relation == .outside)
        let inside = RowPath.relation(of: Node(retained), to: retained, parent: { $0.parent }, same: { $0 === $1 }, describe: { _ in description })
        #expect(inside == .inside(below: [description]))
    }
}
