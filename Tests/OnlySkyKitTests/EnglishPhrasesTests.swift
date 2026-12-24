// What the owner says in English is taken as the same sentence is in Italian: each table mirrors the Italian one of the suite it names.
import Foundation
import OnlySkyContract
import OnlySkyCore
import Testing
@testable import OnlySkyKit

@Suite("English: which sentences are answered, shown, or done")
struct EnglishConversationTests {
    @Test("Questions, explanations and requests to look something up ask for an answer; commands do not", arguments: [
        // `QuestionRoutingTests`, `PlanGoesOnTests`.
        ("What time is it?", true), ("what does it say here", true), ("Has the file been saved?", true), ("OnlySky, what time is it?", true),
        ("Explain this error to me", true), ("please summarize the page", true), ("translate it into Italian", true), ("tell me what you see", true),
        ("Thank you very much", true), ("why doesn't it work", true), ("sorry, where are the downloads", true), ("do you know what time it is", true),
        ("what's the weather like", true), ("who's the last email from", true), ("so how do I turn it off", true), ("whose file is this", true),
        ("open Mail and tell me who wrote", true), ("open Mail and read me the last message", true),
        ("Open Outlook for a second, look at my latest emails and tell me what they are", true), ("analyze the emails I need to answer", true),
        ("check tomorrow's calendar", true), ("open the calendar and see if I'm free on Thursday", true), ("read the last message in Teams", true),
        ("open WhatsApp, see if anyone replied", true), ("can you check the notifications", true), ("could you please check my notifications", true),
        ("go through this document", false), ("compare these two tables", true), ("look at the prices on this page", true),
        ("see if the download is done", true), ("have a look at this page", true), ("take a look at my calendar", true),
        ("go to GitHub and give me a summary of the issues", true), ("open Notes and let me know what's left to do", true),
        ("Great, check the return flights", true), ("find out who wrote this", true), ("verify the totals", true), ("examine this chart", true),
        ("give me a quick rundown of my emails", true), ("list my unread emails", true), ("describe this picture", true),
        // Orders stay orders.
        ("What", true), ("Search how to make pizza", false), ("type hello in the Name field", false), ("click Save", false), ("press Save?", false),
        ("Search for a present on Amazon", false), ("Can you open Mail?", false), ("Could you open Mail, please?", false), ("scroll down", false),
        ("open Safari", false), ("fill in the form with my details", false), ("I want yesterday's document", false),
        ("Look, open Safari", false), ("close the window", false), ("open the list of downloads", false),
    ])
    func asksForAnswer(utterance: String, expected: Bool) {
        #expect(Conversation.asksForAnswer(utterance) == expected)
    }

    @Test("Asked to be shown, taught or to draw: the planner", arguments: [
        // `TeachInActTests`.
        ("show me where to turn on dark mode", true), ("Show me how to export to PDF", true), ("teach me to use layers", true), ("teach me how to make a chart", true),
        ("can you show me where the downloads are", true), ("OnlySky, show me how it's done", true), ("guide me through setting up email", true),
        ("walk me through the setup", true), ("point out where to click", true), ("point me to the right button", true), ("circle the two errors", true),
        ("underline the price", true), ("highlight the right button", true), ("draw an arrow to the total", true), ("put an arrow on the total", true),
        ("keep score", true), ("make me a checklist for the trip", true), ("keep a checklist", true),
        ("show me the photos", false), ("teach me a poem", false), ("make a folder", false), ("draw a house in Paint", false), ("make a new document", false),
        ("guide", false), ("point", false),
    ])
    func asksToBeShown(utterance: String, expected: Bool) {
        let words = TextNormalizer.normalize(Conversation.withoutName(utterance)).split(separator: " ").map(String.init)
        #expect(Conversation.asksToBeShown(words) == expected)
    }

    @Test("What only an app can be told to do, with something drawn on the screen", arguments: [
        ("open Safari", true), ("please click Save", true), ("type hello", true), ("ok, select everything", true), ("now scroll down", true),
        ("copy the arrow", false), ("move the arrow up", false), ("make it red", false), ("add a circle", false),
    ])
    func surelyForAnApp(utterance: String, expected: Bool) {
        #expect(Conversation.isSurelyForAnApp(utterance) == expected)
    }

    @Test("What stands for something said before", arguments: [
        // `PlanGoesOnTests.leans`.
        ("open it", true), ("Great, open it", true), ("open it with Preview please", true), ("ok send it to me on Telegram", true), ("can you close it", true),
        ("now move them to Documents", true), ("open that one", true), ("Rename it Contract", true), ("delete them", true), ("save that", true),
        ("send that to Marta", true), ("print this one", false), ("undo that", true), ("open the first one", false),
        ("open Safari", false), ("click Save", false), ("type open it in the Name field", false), ("open the file, the blue one", false), ("save the document", false),
        ("open that file", false), ("", false),
    ])
    func leans(sentence: String, expected: Bool) { #expect(Conversation.leansOnEarlier(sentence) == expected) }

    @Test("Chat, asks for words and general questions; nothing that may need the Mac", arguments: [
        // `WantsOnlyWordsTests`.
        ("How are you?", true), ("OnlySky, how are you?", true), ("Tell me a joke", true), ("What time is it?", true), ("what time is it", true),
        ("what time is it now", true), ("what's the time", true), ("OnlySky, what day is it today?", true), ("what's today's date", true), ("what month is it", true),
        ("Who wrote the Divine Comedy?", true), ("What's the capital of France?", true), ("sorry, how many people live in Rome?", true),
        ("do you know who painted the Mona Lisa?", true), ("what is the tallest mountain in the world", true), ("what time is it in Tokyo", true),
        ("how long does it take to fly to Tokyo", true), ("how many countries are there in Europe", true), ("how do you make pancakes", true), ("so what is the tallest one", false),
        ("What does it say here?", false), ("what do you see on the screen?", false), ("Has the file been saved?", false), ("where are the downloads", false),
        ("Who wrote to me today?", false), ("who wrote it?", false), ("How much is it?", false), ("why doesn't it work?", false),
        ("Why doesn't anything work anymore?", false), ("How do I rotate this photo?", false), ("What's the weather tomorrow in Milan?", false),
        ("Are you done?", false), ("and the one below?", false), ("Explain this error", false), ("What time is it and open Safari", false),
        ("What time is it? Open Safari", false), ("I'm tired, put on some music", false), ("open Safari", false), ("Can you open Mail?", false),
        ("yes", false), ("thanks a lot", false), ("when's my next meeting", false), ("what's on my calendar this week", false),
        ("how many unread emails are there", false), ("what's the score of the game", false),
    ])
    func wantsOnlyWords(utterance: String, expected: Bool) {
        #expect(Conversation.wantsOnlyWords(utterance) == expected)
    }

    @Test("A question about what is in front", arguments: [
        ("what do you think of this website?", true), ("do you like this photo?", true), ("what's on the screen?", true), ("what do you think of this idea?", false),
        ("how old is the universe?", false),
    ])
    func aboutTheScreen(utterance: String, expected: Bool) {
        #expect(Conversation.asksAboutTheScreen(utterance) == expected)
    }
}

@Suite("English: answers to what OnlySky asked or offered")
struct EnglishAnswerTests {
    @Test("“Do you want me to look at the screen?”: only a plain yes, whole", arguments: [
        ("Yes.", true), ("yes look", true), ("Look!", true), ("sure, look", true), ("ok", true), ("All right.", true), ("alright", true), ("of course", true),
        ("Yes, thanks.", true), ("OnlySky, yes", true), ("yes, OnlySky", true), ("yes please", true), ("yes please do", true), ("please do", true), ("go for it", true),
        ("take a look", true), ("yes, take a look", true), ("have a look", true), ("ok go ahead", true), ("look at the screen", true), ("yes, look at the screen", true),
        ("sounds good", true), ("absolutely", true), ("why not", true), ("yup", true), ("sure thing", true), ("do it", true), ("yes you can", true),
        ("Yes, but open Safari first", false), ("look how nice", false), ("ok proceed with it", false), ("yes, delete everything", false), ("thanks", false),
        ("OnlySky", false), ("no", false), ("Pass me the salt.", false), ("look at that dog", false), ("right", false),
    ])
    func plainYes(utterance: String, expected: Bool) {
        #expect(Conversation.isPlainYes(utterance) == expected)
    }

    @Test("A no", arguments: [
        ("No.", true), ("no thanks", true), ("No, thank you.", true), ("don't", true), ("no, don't", true), ("don't look", true), ("no need", true), ("there's no need", true),
        ("never mind", true), ("leave it", true), ("no, leave it", true), ("don't bother", true), ("not now", true), ("forget it", true), ("it's fine", true),
        ("nah", true), ("nope", true), ("rather not", true), ("I'd rather not", true), ("it doesn't matter", true), ("ok, no", true),
        ("no, open Safari", false), ("yes", false), ("not that one, the other", false), ("nothing works", false), ("", false),
    ])
    func refusal(utterance: String, expected: Bool) {
        #expect(Conversation.isRefusal(utterance) == expected)
    }

    @Test("What a reply leaves open", arguments: [
        // `ReplyClosingTests`.
        ("I've made the diagram. Do you want me to add a title?", ReplyClosing.question),
        ("What should I open? You can give me the name of an app or a file.", .question),
        ("Thanks. If you'd rather have another order, with the titles by section, just tell me.", .offer),
        ("I closed the tab. If you meant the whole Firefox window, tell me.", .offer),
        ("Done. If you’d like, I can add a title.", .offer), ("Done. If you want, I’ll add a title.", .offer), ("Done. I could also add a title.", .offer),
        ("Done. I can add a title if you need one.", .offer), ("Done. Just say the word and I’ll add a title.", .offer), ("Done. Let me know if it’s not right.", .offer),
        ("Done. If you prefer, I’ll use columns.", .offer), ("Done. Happy to add a title.", .offer), ("Done. Feel free to ask for a title.", .offer),
    ])
    func open(reply: String, closing: ReplyClosing) {
        #expect(ReplyClosing(of: reply) == closing)
    }

    @Test("Nothing left open", arguments: [
        "I sent Luca “Hi, how are you? All good?” on Signal.", "I opened Safari.", "Done.", "Marta asks: “are you signing today?”",
        "You asked where? I found it. It’s on the desktop. It’s open now.", "I told Marta you’d like it.",
    ])
    func closed(reply: String) {
        #expect(ReplyClosing(of: reply) == nil)
    }

    @Test("Taking an offer up: a yes or a go-ahead, not a mere “ok”", arguments: [
        ("Yes.", true), ("yes, thanks", true), ("Yes please", true), ("yes, sure", true), ("go ahead", true), ("please do", true), ("yes, do it", true), ("go for it", true),
        ("proceed", true), ("yup", true), ("sure", true), ("sure, go ahead", true), ("I'd love that", true), ("yes, of course", true), ("yes, that would be great", true),
        ("ok", false), ("all right", false), ("thanks", false), ("no", false), ("fine", false), ("yes, but open Safari first", false), ("go", false),
    ])
    func acceptsOffer(utterance: String, expected: Bool) {
        #expect(Conversation.acceptsOffer(utterance) == expected)
    }

    @Test("An answer opened with a yes", arguments: [("Yes, add it", true), ("yeah, the second one", true), ("sure, add it", true), ("yup, add it", true), ("yesterday it rained", false), ("add it", false)])
    func opensWithYes(utterance: String, expected: Bool) {
        #expect(Conversation.opensWithYes(utterance) == expected)
    }

    @Test("Something that can be the answer to a question", arguments: [
        ("Yes.", true), ("Ok", true), ("the second one", true), ("yesterday's one", true), ("sure", true), ("No, thanks.", false), ("no", false), ("Thanks", false),
    ])
    func saysSomething(utterance: String, expected: Bool) {
        #expect((Conversation.saysSomething(utterance) && !Conversation.isRefusal(utterance)) == expected)
    }

    @Test("“Continue” and its like pick a stopped task up", arguments: [
        ("continue", true), ("Continue, please.", true), ("please continue", true), ("carry on", true), ("keep going", true), ("go on", true), ("resume", true), ("go on then", true),
        ("pick up where you left off", true), ("continue the letter", false), ("go", false), ("go forward", false),
    ])
    func continuation(utterance: String, expected: Bool) {
        #expect(TurnMemory.isContinuation(utterance) == expected)
    }
}

@Suite("English: a step shown, and the rest handed over")
struct EnglishGuidancePhraseTests {
    @Test("The step is done", arguments: [
        ("done", true), ("ok, done", true), ("I did it", true), ("I've done it", true), ("I'm done", true), ("next", true), ("OnlySky, next", true), ("done it", true), ("all done", true),
        ("it's done", true), ("next step", true), ("what's next", true), ("go on", true),
        ("not done", false), ("done with the letter", false), ("the next one is broken", false), ("", false),
    ])
    func done(utterance: String, expected: Bool) {
        #expect(GuidancePhrases.isDone(utterance) == expected)
    }

    @Test("“You do it”", arguments: [
        // `HandOverPhraseTests`.
        ("you do it", true), ("You do it.", true), ("ok, you do it", true), ("no, you do it please", true), ("you go on", true), ("you take care of it", true), ("OnlySky, you do it", true),
        ("you finish it", true), ("finish it for me", true), ("can you do it for me", true), ("just do it for me", true), ("do it for me", true), ("take over", true), ("you take over", true),
        ("you do the shopping", false), ("you", false), ("done", false), ("I'll do it", false), ("continue", false), ("", false),
    ])
    func handsOver(utterance: String, expected: Bool) {
        #expect(GuidancePhrases.handsOver(utterance) == expected)
    }
}

@Suite("English: a summary that says it sends")
struct EnglishSendingWordsTests {
    // What is not a sending asks once more; a sending missed only asks once more too: in doubt no.
    @Test("It does", arguments: [
        "About to send “Hi” to Luca on Signal", "I’m about to send Marta: “I’ll be late”.", "I'm sending the message to Marta", "Send the email to Luca?", "I’m going to reply to Luca.",
        "I’ll reply “ok” to Marta", "I’ll send it to Marta", "I’m forwarding the email to Luca", "I’ll forward the email to Luca", "Replying to Marta", "The message “I’m not coming” will be sent to Marta",
        "This sends “Hi” to Marta", "I’m about to press Return to send the message to Marta", "I’m about to send Marta the email with no subject",
        "Marta hasn’t answered. I’m about to send “are you there?”", "Your reply will be sent to Marta",
    ])
    func sends(summary: String) { #expect(SendingWords.saySending(summary)) }

    @Test("It does not, or in doubt", arguments: [
        "I’m deleting the draft instead of sending it", "Discard the draft without sending it", "I’m canceling the message that will be sent tomorrow", "I’m archiving the email to send to Luca",
        "I’ll save the draft before sending it", "I’ll schedule the email to be sent tomorrow at 9", "The message won’t be sent", "The message will not be sent", "I’m not sending anything",
        "I’m closing without sending", "I’m blocking Marta: she can’t send you messages any more", "I’m deleting “send you everything”", "I’m opening the Sent folder", "I’m pressing Send Later", "I’m opening the draft to send to Marta",
        "I’m about to delete the reply", "I’ll remove the email before it’s sent", "I’m turning off the send button", "I’m about to buy the ticket", "Unsend the message to Marta",
        "I’m stopping the message from being sent", "I’m undoing the message that was sent",
        "I’m about to put the text in the message box; nothing will be sent yet.", "I’ll write the draft: no message will be sent", "The message cannot be sent yet", "Nobody will be sent anything",
        "I’m about to stop sending read receipts", "I’m about to refuse to send the photo", "I’m about to pause sending", "I’ll avoid sending the photo", "I’ll postpone sending it", "I’ll delay sending it", "I’ll hold off sending it",
        "I’m replacing the message being sent", "I’m about to report 'we will send the parcel' as junk", "I’m about to report ‘we’ll send the parcel’ as junk", "The reply is ready to send",
        "I’ll write the reply, so you can send it", "The draft is ready for you to send",
    ])
    func doesNot(summary: String) { #expect(!SendingWords.saySending(summary)) }
}
