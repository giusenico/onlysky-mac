import AppKit
import ApplicationServices
import Foundation

/// Process-wide Accessibility helpers shared by `AXUIReader` and `SystemActor`.
enum SystemAccessibility {
    /// Global messaging timeout for this process's Accessibility calls without an explicit one
    /// (the system-wide reads and hit-tests below): a hung app cannot block an action for the 6 s
    /// default. Elements read by `SystemAXNode` always get their own, shorter timeout.
    static let globalTimeout: Float = 1.0

    /// Set to true on an application element, it makes an Electron app expose its element tree (Electron's
    /// accessibility guide; not in the SDK headers). Other apps answer that they do not know it. Never
    /// `AXEnhancedUserInterface`, which more apps obey but which also moves and animates their windows.
    static let elementTreeAttribute = "AXManualAccessibility"
    /// Firefox shows its pages only to those who have asked the application for its role (its `Platform.mm`): asking is enough.
    static let roleAttribute = kAXRoleAttribute
    /// How long to wait for the answer, which is ignored: an app that is slow to give it still gets the request.
    static let elementTreeTimeout: Float = 0.1

    static func requestElementTree(pid: pid_t) {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, elementTreeTimeout)
        _ = AXUIElementSetAttributeValue(application, elementTreeAttribute as CFString, kCFBooleanTrue)
        var role: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(application, roleAttribute as CFString, &role)
    }

    private static let configured: Void = {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), globalTimeout)
    }()

    /// Sets the global timeout once; called when an adapter is created.
    static func configure() {
        _ = configured
    }

    /// The application with keyboard focus, read live from Accessibility. Nil when Accessibility
    /// cannot answer (for example, not trusted).
    static func accessibilityFrontmostApplication() -> FrontmostApp? {
        guard let pid = focusedApplicationPID() else { return nil }
        let app = NSRunningApplication(processIdentifier: pid)
        return FrontmostApp(name: app?.localizedName ?? "", bundleID: app?.bundleIdentifier ?? "", pid: pid)
    }

    /// `NSWorkspace.frontmostApplication`: only refreshed while the main run loop spins, which a CLI
    /// host may never do, so it can be stale.
    static func workspaceFrontmostApplication() -> FrontmostApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return FrontmostApp(name: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "", pid: app.processIdentifier)
    }

    /// The app's own answer, read from it now.
    static func saysItIsInFront(pid: pid_t) -> Bool {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, elementTreeTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFrontmostAttribute as CFString, &value) == .success else { return false }
        return (value as? Bool) == true
    }

    static func focusedApplicationPID() -> pid_t? {
        guard let application = systemWideElement(kAXFocusedApplicationAttribute) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(application, &pid) == .success, pid > 0 else { return nil }
        return pid
    }

    /// The element with keyboard focus in whichever app has it.
    static func focusedElement() -> AXUIElement? {
        systemWideElement(kAXFocusedUIElementAttribute)
    }

    /// The topmost element at a global point, in whichever app's window is there.
    static func element(at point: CGPoint) -> AXUIElement? {
        configure()
        let systemWide = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success else { return nil }
        return hit
    }

    /// Whether `element` is `target` or inside it (parents compared with `CFEqual`).
    static func relation(of element: AXUIElement, to target: AXUIElement) -> TargetRelation {
        TargetAncestry.relation(of: element, to: target, parent: parent(of:), same: { CFEqual($0, $1) })
    }

    static func parent(of element: AXUIElement) -> AXUIElement? {
        guard let parent = SystemAXNode(element).copyAttribute(kAXParentAttribute),
              CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
        return (parent as! AXUIElement)
    }

    /// Role, label (as the table would show it) and AXPress support of an element found by a
    /// hit-test; nil if it cannot be read. A secure field's value is never read.
    static func hitElement(_ element: AXUIElement) -> HitElement? {
        let node = SystemAXNode(element)
        guard let info = node.readInfo() else { return nil }
        return HitElement(role: info.role, label: ElementDescriber.label(info, of: node), pressable: node.supportsPress())
    }

    /// Reads an element-valued attribute of the system-wide element, within `globalTimeout`.
    private static func systemWideElement(_ attribute: String) -> AXUIElement? {
        configure()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}

extension FrontmostReader {
    /// Accessibility first; NSWorkspace only where `forSnapshot()` allows it.
    static let system = FrontmostReader(
        accessibility: { SystemAccessibility.accessibilityFrontmostApplication() },
        workspace: { SystemAccessibility.workspaceFrontmostApplication() },
        saysItIsInFront: { SystemAccessibility.saysItIsInFront(pid: $0) }
    )
}
