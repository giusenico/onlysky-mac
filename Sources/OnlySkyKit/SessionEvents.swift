// OnlySkyKit — what a session tells its host (CLI, menu-bar app) while it runs.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyCore
import OnlySkyModels

/// The menu-bar states.
public enum SessionState: Equatable, Sendable {
    case idle, listening, thinking, acting, awaitingConfirmation, background
}

/// Whether push-to-talk can be used. The speech model must be prepared first (the first run downloads it);
/// until then the talk key is ignored and only text input (`handle(utterance:)`) works.
public enum VoiceStatus: Equatable, Sendable {
    /// `prepare()` of the transcriber has not finished yet ("voce in preparazione").
    case preparing
    case ready
    /// `prepare()` failed; carries a readable message. Text input keeps working.
    case unavailable(String)
}

/// One step of a turn, in order. A turn always ends with `finished`, which carries the journal record.
public enum SessionEvent: Equatable, Sendable {
    case state(SessionState)
    /// Live transcript while the talk key is held; with continuous listening (quick reaction on), the sentence
    /// being spoken, sent only while it looks like a command (at least `.likelyCommand`). `.partial("")` takes
    /// the forming sentence off the bar: every continuous sentence that showed a partial ends with its turn's
    /// `.heard` or with `.partial("")` (ignored, queued as an instruction, dropped, listening off, session stop).
    case partial(String)
    /// The final utterance of the turn (spoken or typed).
    case heard(String)
    case routed(Route)
    /// About to act (in dry-run: where it would act). `frame` is the target's frame in screen points, if any.
    case willPerform(Action, frame: CGRect?)
    /// The live element the next action lands on, emitted right before its `willPerform` whenever Kit knows it
    /// (a planner coordinate click included); for a drag, the dragged item. Its label and role as the table or
    /// the live hit-test give them (nil: unknown), so the app can name the target instead of «Clic». Never
    /// typed text, never a field's value.
    case actionTarget(label: String?, role: String?)
    case performed(Action, ActionOutcome)
    /// A line or action that was not executed: invalid model output, an id not in the table, a dry-run note.
    case skipped(String)
    /// The safety gate denied the action, or the user did not confirm it.
    case denied(Action, String)
    /// OnlySky's reply to the owner (an answer, a question, a stop or background explanation), emitted the
    /// moment it is known: the app writes it on screen. It is also spoken only when
    /// `SessionDependencies.spokenReplies` is on; nothing in the turn waits for speech either way. Replies
    /// arrive whole: the executor yields complete lines and the planner complete responses.
    case spoke(String)
    /// The planner's reply as it is being written: the whole text so far (not a delta), for the app to
    /// write live. "" clears the live line (a new model response started: what came before was narration
    /// of a step). The finished reply always follows as `.spoke`. Model text, shown as plain text only.
    case replyPartial(String)
    /// OnlySky says something to the owner beside the running task, which goes on: the answer to small talk or to a
    /// general question, or the planner's `tell_user`. The whole text so far (not a delta), plain text; `done`: it
    /// is complete. `("", done: true)` takes an unfinished one away (stopped, failed, or the task gets the words).
    /// Never the turn's reply: the running turn's `.replyPartial`, `.spoke`, state and actions are untouched, so the
    /// app shows it without hiding what the task is doing.
    case aside(String, done: Bool)
    /// The turn (or the voice input) ended with a readable error.
    case failed(String)
    case finished(TurnRecord)
    /// The push-to-talk readiness changed, or the talk key was pressed while the voice is not ready.
    case voice(VoiceStatus)
    /// Continuous listening (no wake word) was switched on or off, or failed (`Session.setContinuousListening`).
    case continuousListening(ContinuousListeningStatus)
    /// A sentence heard by continuous listening that did not become a command, for the HUD only: the
    /// transcript clipped to 80 characters plus a short reason. Never journaled, remembered or sent anywhere.
    case ignoredSpeech(String)
    /// A physical Escape key-down seen by the session's input monitor (never OnlySky's own events), in every
    /// state, each press of a double Escape included: the app closes the written reply with it. Nothing is
    /// emitted while the monitor is not running (not started, no Accessibility permission, session stopped).
    /// What Esc already does is unchanged and does not depend on this event.
    case escapePressed
    /// Double Escape, after all that it does here. The app's own part: listening it was about to switch on (a new session whose voice
    /// still loads, a microphone coming back) stays off.
    case killSwitch
    /// Something the owner said to the open microphone, or typed, while a task was running was accepted as an
    /// instruction for it: the cleaned text, at most 500 characters. The bar shows «Aggiunto: …». The planner receives it
    /// at its next request, or it becomes the next turn when the running route cannot take it.
    case instructionQueued(String)
    /// The planner points at where the owner should act: in guide mode («Guida»), or asked to show or teach. `point` is in global screen
    /// points (origin top-left of the main display, as `CGEvent` uses them); `note` is a short
    /// instruction written by the model (plain text, at most 200 characters). Each point replaces the
    /// previous mark.
    case guidancePoint(point: CGPoint, note: String)
    /// The mark is gone. Emitted when the guided run ends for any reason, and when a pure answer
    /// follows a mark. In act mode a mark that answered («dov'è …») stays after the turn, until it has lost its meaning
    /// (`Session+Drawings`).
    case guidanceCleared
    /// True while OnlySky waits for the owner to do the step it showed; false when the wait ends
    /// for any reason (always emitted on the way out of the wait).
    case guidanceWaiting(Bool)
    /// What OnlySky has drawn over the apps now, all of it (`draw_on_screen`, `Session+Drawings`); empty: nothing. In global
    /// screen points; the words are model text.
    case drawings(ScreenDrawing)
    /// The numbers over the controls of the window in front (`Session+Numbers`), all of them; empty: none. In global screen points.
    case numbers(ShownNumbers)
    /// «Cosa posso dire?» (`Session+Help`): the list, its next page, its end. No turn.
    case help(HelpStep)
    /// Who may command, or what is known of the owner's voice, changed (`Session.voiceState`): the app remembers `onlyOwner`
    /// from here.
    case voiceState(OwnerVoiceState)
    /// A line for the bar about whether OnlySky hears and whose voice it listens to: the microphone lost or back, a sentence refused because only the owner may command, the switch
    /// said by voice, «solo io» with nothing left to recognise the owner by. Whole and readable; it never holds what was said.
    case voiceNotice(String)
    /// A task stopped halfway (the owner's hands, «aspetta», a limit) waits, and «continua» takes it up for this many seconds more. nil: it
    /// waits no longer, whatever ended that: it went on, something else was asked for, Esc, a stop, the settings.
    case taskPaused(secondsLeft: TimeInterval?)
    /// Where the owner wants OnlySky's own writing and how big («spostati in alto a destra», «più grande»), in order: the app's
    /// to do and to remember. No turn: whatever runs goes on.
    case bar([BarCommand])
    /// «Continua a leggere»: the rest of the reply that is cut on the bar (`SessionDependencies.replyIsCut`). No turn either.
    case readOn
    /// How fast the owner wants OnlySky to move («vai più veloce»): the same, for the app.
    case pace(PaceCommand)
    /// The live board (`Session+Board`) as it is now; nil: closed.
    case board(BoardStatus?)
    /// The words the board is hearing, for its foot: the tail of them, on screen only (never logged). "" when there are none.
    case boardHearing(String)
    /// A dictation goes on (`Session+DictationMode`): the words being said, on screen only (never logged), "" when there are none. nil: it is over.
    case dictation(String?)
    /// «Copia lo schema» was said: the app copies the board's diagram as an image.
    case boardCopyAsked
}

/// Who may command by voice, and what is there to tell the owner's voice (`Session.voiceState`).
public struct OwnerVoiceState: Equatable, Sendable {
    /// The model that tells voices apart is on disk (`Session.downloadVoiceModel`).
    public var isModelOnDisk: Bool
    /// The owner's voice was learned (`Session.beginVoiceEnrolment`).
    public var isVoiceLearned: Bool
    /// «Ascolta solo me»: only that voice may command. False: everyone may.
    public var onlyOwner: Bool

    public init(isModelOnDisk: Bool = false, isVoiceLearned: Bool = false, onlyOwner: Bool = false) {
        self.isModelOnDisk = isModelOnDisk
        self.isVoiceLearned = isVoiceLearned
        self.onlyOwner = onlyOwner
    }
}

/// What happens while the owner's voice is learned (`Session.beginVoiceEnrolment`). The texts are readable lines.
/// `learned` and `failed` are the last.
public enum VoiceEnrolmentEvent: Equatable, Sendable {
    /// OnlySky hears: the owner may say the first sentence. After each `accepted` or `refused` it is ready for the next one.
    case ready
    /// Sentences accepted so far, and how many are needed as far as is known: 5, one more at a time if they were short. The
    /// count may go down when the first ones turn out to be another voice.
    case accepted(Int, of: Int)
    /// Not used: why, and what to do. The same sentence may be said again.
    case refused(String)
    /// The voice is learned and saved.
    case learned
    /// Nothing was learned and nothing changed: why.
    case failed(String)
}

/// Where continuous listening stands. `failed` carries a readable message; the microphone is
/// released in every state but `starting` and `on`.
public enum ContinuousListeningStatus: Equatable, Sendable {
    case off, starting, on
    case failed(String)
}
