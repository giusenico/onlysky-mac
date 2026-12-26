// OnlySkyAppCore — whether the reply on the bar goes on past what is shown there: Kit asks, from its own tasks, before it takes «continua a
// leggere» to be for the bar.
import Foundation

public final class CutReply: @unchecked Sendable {
    private let lock = NSLock()
    private var isUp = false

    func set(_ isUp: Bool) { lock.withLock { self.isUp = isUp } }

    public var isOnBar: Bool { lock.withLock { isUp } }
}
