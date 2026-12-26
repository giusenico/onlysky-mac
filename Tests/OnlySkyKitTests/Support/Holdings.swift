// What a value holds, found by itself: nobody has to remember to count a field that is added later.
import Foundation

struct Holdings {
    /// Every collection by its path, and how many things are in it (the most, for those inside others).
    private(set) var counts: [String: Int] = [:]
    /// The paths of the tasks.
    private(set) var tasks: Set<String> = []

    init(_ value: Any) { walk(value, "") }

    private mutating func walk(_ value: Any, _ path: String) {
        if value is Task<Void, Never> || value is Task<Bool, Never> {
            tasks.insert(path)
            return
        }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .optional:
            if let some = mirror.children.first { walk(some.value, path) }
        case .collection, .set, .dictionary:
            counts[path] = max(counts[path] ?? 0, mirror.children.count)
            for item in mirror.children.prefix(50) { walk(item.value, path + "[]") }
        case .struct, .tuple, .enum:
            for field in mirror.children { walk(field.value, path.isEmpty ? field.label ?? "" : path + "." + (field.label ?? "")) }
        default: break
        }
    }
}
