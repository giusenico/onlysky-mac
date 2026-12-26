// OnlySkyKit — «abbassa il volume», «metti in pausa la musica» while a task runs: the Mac's sound (`SoundKey`) is nobody's window, so it is
// done at once beside the task, which goes on and is told nothing. With nothing running it is a turn like any other. In Guide it is only said.
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

extension Session {
    func isAboutSound(_ text: String) -> Bool { soundKey(text) != nil }

    private func soundKey(_ text: String) -> SoundKey? {
        deps.router.grammar.match(text).flatMap { $0.count == 1 ? SoundKey($0[0]) : nil }
    }

    /// `text`, known to be for OnlySky. False: it is about something else.
    func takesSound(_ text: String, recorder: TurnRecorder) -> Bool {
        guard let key = soundKey(text) else { return false }
        Task { [weak self] in
            guard let self else { return }
            var recorder = recorder
            recorder.record.route = Route.instant([key.action]).name
            recorder.mark(.routed)
            let context = GateContext(utterance: text, appName: "", bundleID: "")
            guard await deps.gate.evaluate(key.action, target: nil, context: context) == .allow else { return }
            let outcome = mode == .act ? await deps.actor.perform(key.action, snapshot: nil) : .ok
            recorder.append(key.action, outcome: outcome)
            recorder.mark(.executed)
            deps.journal.append(recorder.record)
            if case .failed(let message) = outcome { emit(.aside(message.prefix(1).uppercased() + message.dropFirst() + ".", done: true)) } else { emit(.aside(mode == .act ? key.doing : Messages.wouldDo(key.toDo), done: true)) }
        }
        return true
    }
}
