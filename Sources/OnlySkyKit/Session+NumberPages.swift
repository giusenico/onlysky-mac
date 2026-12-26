// OnlySkyKit — more controls than there are numbers (`NumberedControls.max`): said once, then «altri numeri» puts the same numbers on the next ones
// and «i numeri di prima» goes back. The page lasts as long as the numbers do, over the window it was asked for.
import OnlySkyContract
import OnlySkyCore

extension NumbersState {
    /// The one to draw on `table`: another window starts from the first.
    func page(on table: UISnapshot?) -> Int {
        guard let table, let pageOf, !NumberedControls.isSameWindow(pageOf, table) else { return page }
        return 0
    }

    /// The owner asked for these: a number said as they come up is one of them.
    func isTurning(to page: Int, of table: UISnapshot) -> Bool {
        guard let shown, shown.page != page else { return false }
        return page == self.page && NumberedControls.isSameWindow(shown.table, table)
    }

    /// Once, until they are taken away.
    mutating func tellsOfMore() -> String? {
        guard let shown, shown.pages > 1, !hasToldOfMore else { return nil }
        hasToldOfMore = true
        return Messages.moreNumbers
    }

    mutating func forgetPage() { (page, pageOf, hasToldOfMore) = (0, nil, false) }
}

extension Session {
    func turnNumbers(by step: Int) {
        guard let shown = shared.withLock({ $0.numbers.shown }) else { return }
        let page = shown.page + step
        guard (0..<shown.pages).contains(page) else { return refuseNumbers(step > 0 ? Messages.noMoreNumbers : Messages.firstNumbers) }
        showNumbers(page: page)
    }
}
