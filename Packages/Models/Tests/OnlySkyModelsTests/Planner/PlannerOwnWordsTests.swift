// What the planner is told about the owner's words and about where they work: a dictated reply is written as it was said, «un documento
// nuovo» is made in the app in front.
import Testing
@testable import OnlySkyModels

@Suite("The owner's words and the place they work in, in the prompts")
struct PlannerOwnWordsTests {
    @Test("Dictated words as said; a text of its own only when asked; the right person first", arguments: [
        "exactly those words, as they said them", "Add nothing: no greeting, name, signature or emoji",
        "Compose a text yourself only when they ask for one", "check on the screenshot that the open chat, mail or thread is with them",
        "say who it goes to and quote the text", "replacing the text that is there, and ask again",
    ])
    func writing(line: String) { #expect(PlannerPrompt.system.contains(line)) }

    @Test("A new document is made where they are working, and nothing there is lost for it", arguments: [
        "Stay where the user is working", "Never move their work to another app because it is easier, and do not suggest it",
        "What they turned down is not to be done or proposed again", "first save or export a copy, then go on without asking and say in your reply where the copy is",
        "where the user is working and what they turned down",
    ])
    func place(line: String) { #expect(PlannerPrompt.system.contains(line)) }

    @Test("Drawing (a scheme is not put in order by eye, one drag at a time, nor said done with texts over each other)", arguments: [
        "Decide the layout before drawing", "align and distribute commands", "Group a box with its text and arrows before moving it",
        "bring the whole drawing into view", "texts or shapes that overlap", "Say that it is in order only if that last screenshot shows it",
    ])
    func drawing(line: String) { #expect(PlannerPrompt.system.contains(line)) }

    @Test("«Aprilo» after a download is what was downloaded; «iCloud» may be Claude; the screenshot shortcuts hide the app")
    func references() {
        #expect(PlannerPrompt.system.contains("«aprilo» right after a download is the file just downloaded"))
        #expect(PlannerPrompt.system.contains("\"Clade\", \"cloud\" and, as an app, \"iCloud\" are Claude"))
        #expect(PlannerPrompt.system.contains("cmd+shift+4 and its variants cover the screen"))
    }

    @Test("Long reading: the first findings are said on the way")
    func findings() { #expect(PlannerPrompt.system.contains("do not leave them waiting in silence")) }
}
