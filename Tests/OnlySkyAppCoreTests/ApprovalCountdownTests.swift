// The approval countdown: one length for every request, long enough to come back to the Mac or to read a long text, and always
// under Kit's own backstop. It ends in "no answer", which is not the owner's no.
import AVFoundation
import Foundation
import OnlySkyContract
import Testing
@testable import OnlySkyAppCore

@Suite("Approval countdown")
@MainActor
struct ApprovalCountdownTests {
    private func make() -> (ApprovalModel, ManualScheduler) {
        let scheduler = ManualScheduler()
        return (ApprovalModel(scheduler: scheduler, uptime: { scheduler.uptime }), scheduler)
    }

    private func begin(_ model: ApprovalModel, _ request: ConfirmationRequest = Sample.request) async -> Task<ConfirmationReply, Never> {
        let task = Task { @MainActor in await model.request(request) }
        _ = await eventually { model.prompt != nil }
        return task
    }

    @Test("110 s: under Kit's 120 s, so that the panel is the one that closes")
    func length() {
        #expect(ApprovalModel.timeout == 110)
        #expect(ApprovalModel.timeout < 120)
    }

    @Test("Nobody there: at the end the panel goes and the answer is «no answer», not «no»")
    func unanswered() async {
        let (model, scheduler) = make()
        let start = scheduler.now
        let task = await begin(model)
        #expect(model.prompt?.deadline == start.addingTimeInterval(110))
        scheduler.advance(by: 109.9)
        #expect(model.prompt != nil)
        scheduler.advance(by: 0.1)
        #expect(model.prompt == nil)
        model.denyPending()                                  // no-op once answered; never hangs on failure
        #expect(await task.value == .unanswered)
    }

    @Test("A long text is read in that time too: scrolling does not move the end")
    func scrolling() async {
        let (model, scheduler) = make()
        let task = await begin(model, ConfirmationRequest(
            action: .type(element: nil, text: String(repeating: "a", count: 1800)), targetLabel: nil, appName: "Terminale", reason: "app sensibile"
        ))
        model.typedTextOverflows(true)
        let deadline = model.prompt?.deadline
        scheduler.advance(by: 100)
        _ = model.handleKey(.key(125))
        #expect(model.scrollRequest != nil)
        #expect(model.prompt?.deadline == deadline)
        _ = model.handleKey(.key(119))
        model.typedTextScrolledToEnd()
        scheduler.advance(by: 9)
        #expect(model.click(at: scheduler.uptime))
        #expect(await task.value == .approved)
    }

    @Test("Esc, a stopped turn and a second request at the same time are a no")
    func denials() async {
        let (model, _) = make()
        var task = await begin(model)
        #expect(await model.request(Sample.other) == .denied)
        _ = model.handleKey(.escape)
        #expect(await task.value == .denied)
        task = await begin(model)
        task.cancel()
        #expect(await task.value == .denied)
    }

    @Test("Heard once, when the panel is up: never again for the same request, never for one refused at once")
    func sound() async {
        let (model, scheduler) = make()
        var heard = 0
        model.onPresented = { heard += model.prompt == nil ? 100 : 1 }
        var task = await begin(model)
        #expect(await model.request(Sample.other) == .denied)
        model.typedTextOverflows(true)
        _ = model.handleKey(.key(125))
        #expect(model.footText == ApprovalModel.onlyClickText)
        model.hearsOwner = { true }
        #expect(model.footText.contains("ferma"))
        model.ownerSaid("aspetta")
        #expect(model.footText == ApprovalModel.heardText("aspetta"))
        scheduler.advance(by: 110)
        _ = await task.value
        #expect(heard == 1)
        task = await begin(model)
        #expect(heard == 2)
        model.denyPending()
        _ = await task.value
    }

    /// The open microphone keeps a sentence from 0.3 s of voice on (`VADContinuousListener`).
    @Test("The sound is a tick the open microphone cannot take for a word")
    func soundIsShort() throws {
        let file = try AVAudioFile(forReading: AlertSound.file)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength)).map(abs)
        let peak = try #require(samples.max())
        let last = try #require(samples.lastIndex { $0 > peak / 100 })
        #expect(Double(last) / file.processingFormat.sampleRate < 0.1)
    }
}
