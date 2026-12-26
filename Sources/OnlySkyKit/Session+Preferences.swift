// OnlySkyKit — «ricorda che per la posta uso Outlook», «cosa ti ricordi di me?», «dimentica tutto»: the owner's lasting preferences (`OwnerPreferences`),
// changed and heard in words (`PreferencePhrases`). Taken as `Session+OwnWords` says; a voice known not to be the owner's changes and hears nothing, and one
// that nobody can vouch for changes nothing without a click: a line kept for good steers every turn after it.
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

extension Session {
    var preferences: [String] { deps.ownerPreferences?.lines ?? [] }

    /// Nil when there is no list to keep them in, too.
    func preferenceCommand(_ text: String) -> PreferenceCommand? {
        guard let store = deps.ownerPreferences, let command = PreferencePhrases.command(text) else { return nil }
        guard shared.withLock({ Self.turnRunning($0) }) else { return command }
        // During a task «tieni presente che il cliente è francese» is for it, and «dimentica tutto» may be about it: only what names the owner is not.
        return switch command {
        case .remember: PreferencePhrases.isForWhatIsDone(text) ? nil : command
        case .forgetAll: store.lines.isEmpty || !PreferencePhrases.namesTheOwner(text) ? nil : command
        case .recall, .forget: command
        }
    }

    func changesPreferences(_ text: String) -> Bool {
        guard let store = deps.ownerPreferences, let command = preferenceCommand(text) else { return false }
        let reply = switch command {
        case .remember(let line) where PreferencePhrases.dropsConfirmations(line): Messages.confirmationsStay
        case .remember(let line): remember(line, in: store)
        case .recall: store.lines.isEmpty ? Messages.nothingRemembered : Messages.allRemembered(store.lines)
        case .forget(let subject): told(store.forget(about: subject), orNone: Messages.nothingToForget)
        case .forgetAll: told(store.forgetAll(), orNone: Messages.nothingRemembered)
        }
        tell(reply)
        return true
    }

    private func remember(_ line: String, in store: OwnerPreferences) -> String {
        switch store.add(line) {
        case .added: Messages.remembered(line, whileRunning: shared.withLock { Self.turnRunning($0) })
        case .full: Messages.preferencesFull
        case .tooLong: Messages.preferenceTooLong
        }
    }

    /// One by one: there is no other way back from words that may have meant something else.
    private func told(_ gone: [String], orNone none: String) -> String { gone.isEmpty ? none : Messages.forgotten(gone) }

    /// The answer to what was said about OnlySky itself: no turn's reply.
    func tell(_ reply: String) {
        emit(.aside(reply, done: true))
        say(reply)
        openConversationWindow()
    }

    // MARK: - Asked first

    /// The question about `command` before it changes anything (`MemoryQuestion`): at once, or when the running task is over, for a panel would take
    /// the screen from it. One after the other. A click changes the lines shown, whatever else goes on by then. False: there is nothing to ask.
    /// Said twice, asked once.
    func asksBeforeChanging(_ command: PreferenceCommand, whileListening generation: Int) -> Bool {
        guard let store = deps.ownerPreferences, let (lines, toForget) = store.change(command) else { return false }
        if shared.withLock({ Self.turnRunning($0) }) { emit(.voiceNotice(Messages.rememberedLater)) }
        let question = MemoryQuestion.request(lines, toForget: toForget)
        shared.withLock { state in
            guard Self.isListening(state, generation), !state.memoryAsked.contains(question) else { return }
            state.memoryAsked.append(question)
            let earlier = state.memoryQuestion
            state.memoryQuestion = Task { [weak self] in
                // Dropping the last one drops those before it too.
                await withTaskCancellationHandler { await earlier?.value } onCancel: { earlier?.cancel() }
                let isApproved = await self?.approvedByClick(question) == true
                self?.shared.withLock { state in
                    // Dropped, the same may have been said again since.
                    if !Task.isCancelled, let index = state.memoryAsked.firstIndex(of: question) { state.memoryAsked.remove(at: index) }
                }
                guard isApproved, let self else { return }
                tell(toForget ? told(store.forget(lines), orNone: Messages.nothingToForget) : remember(lines[0], in: store))
            }
        }
        return true
    }

    /// Shown while no turn runs; one that starts closes it (`withdrawMemoryPanel`), and the question comes back after it.
    private func approvedByClick(_ question: ConfirmationRequest) async -> Bool {
        let confirmer = deps.confirmer
        while !Task.isCancelled {
            // In one step: a turn that starts finds the panel, or the panel finds the turn.
            let panel = shared.withLock { state -> Task<Bool, Never>? in
                guard !Self.turnRunning(state) else { return nil }
                let panel = Task { await confirmer.confirm(question) == .approved }
                state.memoryPanel = panel
                return panel
            }
            guard let panel else {
                try? await Task.sleep(for: .milliseconds(100))
                continue
            }
            let letDisplaySleep = deps.keepDisplayOn?()
            let approved = await withTaskCancellationHandler { await panel.value } onCancel: { panel.cancel() }
            letDisplaySleep?()
            let isWithdrawn = shared.withLock { state in
                guard state.memoryPanel == panel else { return true }
                state.memoryPanel = nil
                return false
            }
            guard !Task.isCancelled else { return false }
            if approved { return true }
            if isWithdrawn { continue }
            emit(.aside(Messages.memoryUnchanged, done: false))
            return false
        }
        return false
    }

    /// A turn starts: the screen is its own. Closed before this returns.
    func withdrawMemoryPanel() async {
        let panel = shared.withLock { state in
            defer { state.memoryPanel = nil }
            return state.memoryPanel
        }
        guard let panel else { return }
        panel.cancel()
        _ = await panel.value
        noteClosedPanel(over: "")
    }

    /// «Stop», «lascia stare» with no task running is about the question that is up: closed for good, as with its own button.
    func stopsMemoryQuestion(_ text: String) -> Bool {
        guard shared.withLock({ $0.memoryPanel != nil && !Self.turnRunning($0) }),
              [text, Self.bareWords(text)].contains(where: { deps.router.grammar.isStop($0, whileRunning: true) }) else { return false }
        dropMemoryQuestion()
        emit(.aside(Messages.memoryUnchanged, done: false))
        return true
    }

    /// Double Escape, a stop, or the end of the session: nothing is asked any more.
    func dropMemoryQuestion() {
        let task = shared.withLock { state in
            defer { (state.memoryQuestion, state.memoryAsked) = (nil, []) }
            return state.memoryQuestion
        }
        task?.cancel()
    }

    /// One of `preferences` may say which app `text` needs («apri la posta»): a model that knows them picks it, if there is one.
    func leavesAppToModel(_ text: String, _ preferences: [String]) -> Bool {
        guard !preferences.isEmpty, canPlan else { return false }
        return PreferencePhrases.mayPickApp(for: text, in: preferences, browser: deps.defaultBrowser?())
    }
}
