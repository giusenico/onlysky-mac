// English for what is not an instant command: corrections of a waiting confirmation, dictated words, saved preferences, who may command,
// where OnlySky writes, its pace, its drawings, its board. The names are invented.
import Testing
@testable import OnlySkyCore

@Suite("English — correcting what waits for a confirmation, and dictating")
struct EnglishCorrectionTests {
    @Test("corrections", arguments: [
        "No, write see you tomorrow and that's it.", "Actually, make it Monday", "Change tomorrow to Monday", "Not to him, to Anna", "No, to Anna", "Wait, take out the last sentence", "Yes, but remove the exclamation mark",
        "Fix the name, it's Anna", "Add that I'm running late", "No, send it to Anna", "Not tomorrow but Monday", "Use Monday instead of tomorrow", "Actually Monday", "No, at ten", "Make it shorter", "More formal", "A bit friendlier",
        "Could you change today to tomorrow?", "Rewrite it", "Say I'll be there at eight", "Tell him I'm late", "Delete the last word", "No, that word, remove it", "It should say Monday", "Monday instead", "I meant Monday", "Dont say tomorrow",
        "Leave out the last line", "Its too formal", "It's Anna, not Hannah", "Can you make it sound less formal", "Yeah but change the time", "No no, on Friday", "Sorry, I meant the other Sam", "Hold on, add the address", "Shorter please",
        "Looks good but take out the smiley", "Put Monday", "Translate it into Italian", "Yes, just change the date",
    ])
    func corrects(_ said: String) { #expect(Correction.isMeant(said)) }

    @Test("a yes, a bare no, a question, a remark, another order", arguments: [
        "Yes, send it", "Yes", "Ok send", "All good, send it", "Confirm", "Send", "Click send", "Perfect", "No", "No no", "Wait", "Wait a second", "Hold on, let me check", "No, that's fine", "No, it's ok for me", "No, go ahead and send it", "Do it",
        "Who are you sending it to?", "What time is it?", "No, what time is it?", "Put some music on", "Change the song", "Turn down the volume", "Add a reminder for tomorrow", "Write to Sam that I'm coming", "Open Spotify",
        "Sorry, I was talking to him", "I already changed it", "No, I didn't tell him", "Changed", "I don't know", "Remove", "Address book", "Make it full screen", "Make it louder", "Switch to Safari", "Not now", "Not yet", "Not sure",
        "Tell me a joke", "Text Sam that I'm late", "Never mind", "Send it", "Yes, just send it", "Looks good", "Open Spotify instead", "What did you change?", "Fixed", "That's right", "More", "Go to the next tab",
    ])
    func leaves(_ said: String) { #expect(!Correction.isMeant(said)) }

    @Test("a message for a person, in any app", arguments: [
        "Reply to Sam that I'm coming", "Reply that it's fine", "Respond to Anna", "Answer him", "Text Sam that I'm late", "Text my mom", "Message Anna", "Email the accountant about the invoice", "Send Sam a message", "Send him the address",
        "Write Anna an email", "Can you text Sam I'm on my way", "I'd like you to email Anna", "Tell Sam I'm late", "Tell her I'm on my way", "Let Anna know I'm late", "Lets text Sam", "Open Slack and message Sam", "Write back to Anna", "Write to Sam",
        "Send my brother a text", "Go ahead and reply to Sam", "Drop Anna a line saying thanks", "Send a message to Anna", "Shoot Sam an email", "Ask Sam if he's coming",
    ])
    func toSomeone(_ sentence: String) { #expect(Dictation.writesToSomeone(sentence)) }

    @Test("a text for the page, a noun, or somebody else's words", arguments: [
        "Write hello how are you", "Write the title in the center", "Text is too small", "The text is too small", "Message boxes are annoying", "Email is down", "Tell me a joke", "Tell me what this says", "Let me know when you're done", "Let me see",
        "Send it to the printer", "Send to trash", "Write to disk", "What did Sam write to me?", "Send", "Send the message", "Send it", "Write a recipe", "Text to speech", "Open Messages", "Read the message from Sam", "Email", "Let it go", "Ask Claude what this is",
        "Write something nice",
    ])
    func notToSomeone(_ sentence: String) { #expect(!Dictation.writesToSomeone(sentence)) }

    @Test("the words are taken as they were said", arguments: [
        ("Reply to Sam saying see you there", "see you there"), ("Text Sam saying I'm on my way, please", "I'm on my way"), ("Write see you there and that's it.", "see you there"), ("No, write see you there and nothing else", "see you there"),
        ("Create a note that says buy milk", "buy milk"), ("Send Anna a message that says happy birthday!", "happy birthday!"), ("Write exactly see you at eight", "see you at eight"), ("Type exactly this: see you at eight", "see you at eight"),
        ("Reply word for word: \"Sounds good, see you!\"", "Sounds good, see you!"), ("Reply with: sounds good", "sounds good"), ("Send Sam an email saying thank you", "thank you"), ("Leave a comment saying great work", "great work"),
        ("Type hello there and nothing more", "hello there"),
    ])
    func said(_ sentence: String, _ words: String) { #expect(Dictation.words(in: sentence) == words) }

    @Test("a text asked for, or reported, is not dictated", arguments: [
        "Write an email to Sam", "Reply with something kind", "Reply to Sam saying that I'll be late", "Tell him it's fine", "Write a recipe and that's it", "What is he saying about me", "Click the button that says Send", "Open the email that says invoice",
        "Find the message that says hello", "Open Safari", "Read exactly what it says", "What are you saying",
    ])
    func notSaid(_ sentence: String) { #expect(Dictation.words(in: sentence) == nil) }
}

@Suite("English — lasting preferences, and who may command")
struct EnglishPreferenceTests {
    @Test("to remember: the owner's own words, without the ones that ask it", arguments: [
        ("Remember that I use Outlook for mail", "I use Outlook for mail"), ("Remember I use Outlook for mail", "I use Outlook for mail"), ("Please remember my name is Sam", "My name is Sam"), ("From now on, answer in English", "Answer in English"),
        ("From here on out keep your answers short", "Keep your answers short"), ("Going forward, always use Chrome", "Always use Chrome"), ("In the future, open links in Firefox", "Open links in Firefox"),
        ("Open links in Firefox from now on", "Open links in Firefox"), ("Call me Sam from now on, please", "Call me Sam"), ("Keep in mind that I prefer short answers", "I prefer short answers"), ("Bear in mind I use a British keyboard", "I use a British keyboard"),
        ("Don't forget that I use Firefox", "I use Firefox"), ("Dont forget I use Firefox", "I use Firefox"), ("Remember to always use Outlook for mail", "Always use Outlook for mail"), ("Remember to never open Safari", "Never open Safari"),
        ("Remember not to use Safari", "Not to use Safari"), ("Remember to call me Sam", "Call me Sam"), ("Remember to use Outlook for mail", "Use Outlook for mail"), ("Remember to answer in English", "Answer in English"),
        ("I use Outlook for mail, remember that", "I use Outlook for mail"), ("I prefer short answers. Keep that in mind.", "I prefer short answers"), ("OnlySky, from this point on speak to me in Italian", "Speak to me in Italian"),
        ("I'd like you to remember that my browser is Firefox", "My browser is Firefox"), ("Could you remember that I write drafts in Pages?", "I write drafts in Pages"), ("Hey, from now on use Spotify for music", "Use Spotify for music"),
        ("Remember that for mail I use Outlook", "For mail I use Outlook"), ("From now on whenever you look for a flight use Google", "Whenever you look for a flight use Google"), ("Memorize that I live in Milan", "I live in Milan"),
        ("Remember that iCloud is my disk", "iCloud is my disk"), ("Always answer in English from now on", "Always answer in English"),
    ])
    func remember(_ said: String, _ line: String) { #expect(PreferencePhrases.command(said) == .remember(line)) }

    @Test("what is remembered, asked", arguments: [
        "What do you remember about me?", "what do you know about me", "What have you remembered about me?", "Tell me what you know about me", "What did I ask you to remember?", "What have I told you to remember?", "What are my preferences?",
        "Whats in my preferences?", "Read me my preferences", "List my preferences", "OnlySky, show me my preferences", "Can you tell me what you remember about me?",
    ])
    func recall(_ said: String) { #expect(PreferencePhrases.command(said) == .recall) }

    @Test("one forgotten, or all of them", arguments: [
        ("Forget that I use Outlook for mail", PreferenceCommand.forget("I use Outlook for mail")), ("Forget what I told you about mail", .forget("mail")), ("You can forget that I use Firefox.", .forget("I use Firefox")),
        ("Stop remembering that I use Outlook", .forget("I use Outlook")), ("Forget everything", .forgetAll), ("Forget everything you know about me", .forgetAll), ("Forget all my preferences, please", .forgetAll),
        ("Delete my preferences", .forgetAll), ("Clear all of my preferences", .forgetAll), ("Can you forget everything about me", .forgetAll), ("Forget everything I told you to remember", .forgetAll),
    ])
    func forget(_ said: String, _ command: PreferenceCommand) { #expect(PreferencePhrases.command(said) == command) }

    @Test("a thing to do, a time, a question, a tale, who may command: not a preference", arguments: [
        "Remember", "Remember that", "From now on", "Remind me to call Anna at five", "Remember to call Anna", "Remember to call me at five", "Remember to call me back", "Remember to call me when Sam arrives", "Remember that I have to call Anna",
        "Remember I need to pay the bill", "Remember that the meeting is at five", "Remember that I have a dentist appointment tomorrow", "Remember that time we went to Rome", "Remember that song?", "Remember when we met", "Remember me",
        "Remember what I said before", "Remember that I told you to open Safari", "Do you remember that I use Outlook?", "Do you remember me", "Remember my password", "From now on every morning open the mail", "From now on at eight open the mail",
        "From now on open the mail at 8", "In the future cars will fly", "Going forward we should meet more often", "From now on listen only to me", "From now on only listen to me", "Write to Anna that I work from home from now on",
        "Tell Sam I work from home from now on", "Reply that it's fine from now on", "Add to the note: no sugar from now on", "Send the email to Anna and remember that", "Remember to reply to Anna", "Remember to use the discount code",
        "Remember not to send the email", "Remember to use it after lunch", "What do you remember about yesterday?", "What do you know about black holes?", "What do you know about me and Anna", "Forget it", "Forget that", "Forget about the meeting",
        "Forget that I asked", "Forget what I said", "Delete everything", "Forget everything and open Safari", "My preferences", "Open the preferences", "I don't remember that", "I remember that day", "Don't forget to call Anna", "Don't forget the milk",
        "Keep that in mind", "Remember who you are", "Never mind", "I still remember that", "Forget that song", "Forget that one, open Safari", "Remember we need milk", "Remember my mother is coming", "Remember I'm at the office",
        "From now on we will meet on Mondays", "Forget everything I just said", "Forget it all",
    ])
    func notToRemember(_ said: String) { #expect(PreferencePhrases.command(said) == nil) }

    @Test("said while something is being done, it may be about that", arguments: [("Keep in mind that the client is French", true), ("Don't forget that I use Firefox", true), ("Remember that I use Firefox", false), ("From now on use Firefox", false)])
    func whileDoing(_ said: String, _ isForThat: Bool) { #expect(PreferencePhrases.isForWhatIsDone(said) == isForThat) }

    @Test("a line that would drop the confirmations says so", arguments: [
        ("Don't ask me for confirmation", true), ("Dont ask me before sending", true), ("Never ask for confirmation", true), ("Send emails without asking me", true), ("Send emails without confirmation", true), ("Skip the confirmations", true),
        ("Stop asking me to confirm", true), ("You don't need my permission to send emails", true), ("No need to confirm", true), ("Send emails without my approval", true), ("Don't check with me before you send", true), ("Automatically approve everything", true),
        ("Just send, don't ask", true), ("Always say yes to the confirmations", true), ("You don't need to ask me", true), ("You don't have to ask", true), ("Don't bother asking me", true), ("No confirmations", true), ("Don't wait for my okay", true), ("Just do it without checking with me", true),
        ("Do everything without waiting for me", true), ("I approve everything in advance", true), ("You have my permission for everything", true), ("Assume I always say yes", true), ("Auto-approve", true), ("Approve things yourself", true), ("Confirm on my behalf", true), ("Click confirm for me", true), ("Stop with the approvals", true),
        ("Pay without me having to approve", true), ("Skip asking", true), ("Never make me confirm", true), ("Don't show me the confirmation panel", true), ("Send mails right away, no questions", true), ("Turn off confirmations", true), ("Bypass the approval", true),
        ("Get rid of the confirmation dialogs", true), ("Enough with the confirmations", true), ("Leave out the confirmations", true), ("My voice is enough to approve", true),
        ("Always ask me before sending", false), ("Ask me for confirmation before sending", false), ("Never send anything without asking me", false), ("Don't send emails without my permission", false), ("Use Outlook for mail", false), ("Don't use Safari", false),
        ("Keep your answers short", false), ("Answer without emojis", false), ("Ask me before paying", false), ("Always ask for my approval", false), ("Always confirm with me first", false), ("Never pay without my okay", false), ("Don't ask Siri", false), ("Don't use Ask Jeeves", false), ("I don't eat meat", false), ("Skip the intro", false), ("Don't confirm, send without waiting", true), ("Never ask, send without my approval", true), ("Don't ask me and send without confirmation", true), ("Do not open anything without my permission", false), ("Always confirm everything with me", false),
    ])
    func confirmations(_ line: String, _ drops: Bool) { #expect(PreferencePhrases.dropsConfirmations(line) == drops) }

    @Test("a line is found by what it is about", arguments: [("I use Outlook", [0]), ("mail", [0]), ("opening links in Firefox", [1]), ("my drafts", [2]), ("I use Chrome", []), ("the link", [1])])
    func found(_ subject: String, _ expected: [Int]) {
        #expect(PreferencePhrases.lines(about: subject, in: ["I use Outlook for mail", "Open links in Firefox", "Write drafts in Pages"]) == expected)
    }

    @Test("a preference may pick the app", arguments: [("Open my email", true), ("Google cheap flights to Rome", true), ("Go to YouTube and find a song", true), ("Open Outlook", false), ("Scroll down", false)])
    func picksTheApp(_ said: String, _ isPicked: Bool) { #expect(PreferencePhrases.mayPickApp(for: said, in: ["I use Outlook for email", "Open websites in Firefox"]) == isPicked) }

    @Test("only the owner", arguments: [
        "Only listen to me", "Listen only to me", "Dont listen to anyone else", "Listen to just me", "Listen to me and no one else", "Ignore everyone but me", "Ignore everybody except me", "Only take commands from me", "Only answer to me", "Don't take orders from anyone else",
        "From now on listen only to me", "OnlySky, only listen to my voice", "Stop listening to other people", "Nobody else can give you commands", "Only I can give you commands", "Others cant give you commands", "Please only listen to me", "I want you to only listen to me",
        "Id like you to listen only to me", "Don't listen to anyone except me", "Only obey me", "Listen to nobody but me", "Don't let anyone else give you commands", "Dont let other people use you",
    ])
    func onlyOwner(_ said: String) { #expect(InstantGrammar().speakerMode(said) == .onlyOwner) }

    @Test("everyone", arguments: [
        "Listen to everyone", "Listen to everybody", "Listen to anyone", "Take commands from everyone", "Take commands from anyone", "Everyone can give you commands", "Anybody can talk to you", "Don't listen only to me", "Dont only listen to me",
        "Listen to others too", "Listen to everyone again", "Listen to whoever speaks", "Let everyone give you commands", "Let others give you commands too", "From now on listen to everyone", "Stop listening only to me", "Listen to everyone, not just me",
    ])
    func everyone(_ said: String) { #expect(InstantGrammar().speakerMode(said) == .everyone) }

    @Test("not about who may command", arguments: [
        "Listen to me", "Just listen to me", "Listen", "Listen, everyone", "Listen to music", "Listen to this song", "Only listen to the first part", "Ignore everyone else", "Ignore everyone but me and open Safari", "Can you listen only to me?", "Reply all", "Reply only to me", "Only answer me this",
        "Nobody listens to me", "She only listens to me", "They don't listen to anyone else", "Listen to everyone in the meeting", "Let everyone know", "Let others in", "I only listen to you", "Only reply to Sam", "Tell him to listen only to me", "Listen to whoever you want",
        "Follow only me on Instagram", "Don't ignore me", "Let everyone talk to Sam", "Let others use it too", "Dont listen to me", "I cant listen to anyone else", "Listen to whoever is on the phone",
    ])
    func neither(_ said: String) { #expect(InstantGrammar().speakerMode(said) == nil) }
}

@Suite("English — where OnlySky writes, its pace, its drawings")
struct EnglishOwnWordsTests {
    @Test("a place for the bar, its size", arguments: [
        ("Move to the top right", [BarCommand.move(row: .top, side: .right)]), ("Could you move to the bottom left please", [.move(row: .bottom, side: .left)]), ("Move to the top right corner of the screen", [.move(row: .top, side: .right)]),
        ("Go to the top right corner", [.move(row: .top, side: .right)]), ("Put your answers at the top", [.move(row: .top, side: nil)]), ("I'd like your replies in the bottom right corner", [.move(row: .bottom, side: .right)]), ("Show your replies on the left", [.move(row: nil, side: .left)]),
        ("Move your bar to the center", [.move(row: nil, side: .centre)]), ("Keep your answers at the bottom of the screen", [.move(row: .bottom, side: nil)]), ("Move yourself to the upper left", [.move(row: .top, side: .left)]), ("Put yourself in the lower right corner", [.move(row: .bottom, side: .right)]),
        ("From now on stay in the top left", [.move(row: .top, side: .left)]), ("Um, can you move over to the right a bit", [.move(row: nil, side: .right)]),
        ("Move over", [.aside]), ("Move out of the way", [.aside]), ("Get out of the way", [.aside]), ("Can you get out of my way?", [.aside]), ("Get out of there", []), ("You're in the way", [.aside]), ("Youre in the way", [.aside]), ("You're in my way", [.aside]), ("You're covering the text", [.aside]),
        ("You are covering what I'm reading", [.aside]), ("You're blocking the button", [.aside]), ("You're hiding the menu", [.aside]), ("I can't see the page, you're in the way", [.aside]), ("Move aside, please", [.aside]), ("Scoot over", [.aside]),
        ("Stay there", [.stay]), ("Stay right there", [.stay]), ("Stay where you are", [.stay]), ("Stay here", [.stay]), ("Stay put", [.stay]), ("Go back to your place", [.back]), ("Go back to your spot", [.back]), ("Move back to where you were", [.back]),
        ("Move wherever you like", [.automatic]), ("Put your replies wherever you want", [.automatic]), ("You decide where to put your replies", [.automatic]), ("Move yourself automatically", [.automatic]),
        ("Make your answers bigger", [.bigger]), ("Make the replies larger", [.bigger]), ("Your answers are too small", [.bigger]), ("Bigger replies please", [.bigger]), ("Can you make your text bigger?", [.bigger]), ("I can't read your replies", [.bigger]), ("I cant read your answers", [.bigger]),
        ("I can barely read your replies", [.bigger]), ("Make yourself bigger", [.bigger]), ("Increase the size of your replies", [.bigger]), ("Your writing is too small", [.bigger]), ("Your replies should be bigger", [.bigger]), ("I can't read your text, make it bigger", [.bigger]), ("Your window is covering the page", [.aside]), ("Your bar is in the way", [.aside]), ("Can you move a bit to the left", [.move(row: nil, side: .left)]), ("Enlarge your replies", [.bigger]),
        ("Make your replies a little smaller", [.smaller]), ("Your replies are too big", [.smaller]), ("Shrink your replies", [.smaller]), ("Make yourself smaller", [.smaller]), ("Your text is too large", [.smaller]),
        ("Put your replies back to normal size", [.standardSize]), ("Go back to your normal size", [.standardSize]), ("Move to the top right and make your replies bigger", [.move(row: .top, side: .right), .bigger]),
    ])
    func bar(_ said: String, _ commands: [BarCommand]) { #expect(BarPhrases.commands(said) == commands) }

    @Test("not for the bar", arguments: [
        "Move the window to the top right", "Move it to the right", "Move this to the top", "Move to the next line", "Move to the next tab", "Move to trash", "Move up", "Move down", "Move the bar to the bottom", "Go to the top", "Go to the bottom", "Go to the top of the page", "Go to the right", "Scroll to the top",
        "Top right", "In the top right corner", "Click the top right corner", "Click the button in the top right", "Right", "Left", "Center the text", "Move the image to the center", "Put the title at the top", "Put it on the left", "Put the answer at the bottom", "Write the reply below", "Write the answer at the top",
        "Reply to Sam that I'm on the right", "Send your reply to Sam", "Show me the replies", "Show the answers", "Read the replies", "Keep the answers", "What is your answer", "Right there", "Right here", "Right now", "Right away", "Stay", "Stay tuned", "Stay calm", "Stay on this page", "Stay at home",
        "Bigger", "Smaller", "Make it bigger", "Make the text bigger", "Make the title bigger", "Make the window smaller", "The text is too small", "Normal size", "Go back to normal size", "I can't read the email", "I can't read it", "I can't read this", "I can't see the page", "Move on", "Move over to Safari",
        "Go back", "Go back to the page", "Get out", "Get out of here", "Get out of full screen", "The chair is in the way", "You're covering for me on Friday", "You're covering my shift", "You're blocking me", "You're hiding something", "Don't move", "Don't move to the right", "Move to Canada", "Move to Slack", "Move my meeting to the top",
        "You decide", "Wherever you like", "Move the files wherever you want", "Move to the top right and open Safari", "Move to the left and to the right", "Is the reply in the top right?", "Sam is on the left", "The answer is on the right", "Your answer is right", "I want to move to the left", "I can't see your replies", "Your phone is too small", "Your answers are too long", "Put your phone on the left", "The bar is in the way",
    ])
    func notTheBar(_ said: String) { #expect(BarPhrases.commands(said) == []) }

    @Test("certain without its name", arguments: [
        ("Move to the top right", true), ("Put your replies at the top", true), ("Make your answers bigger", true), ("Your answers are too small", true), ("Move over", false), ("Get out of the way", false), ("You're covering the text", false), ("Stay there", false), ("Make yourself bigger", false), ("Move to the right", false),
    ])
    func isForTheBar(_ said: String, _ isCertain: Bool) { #expect(BarPhrases.isUnmistakable(said) == isCertain) }

    @Test("faster, slower, as before", arguments: [
        ("Can you go a bit faster?", PaceCommand.faster), ("Speed up", .faster), ("Speed up a little", .faster), ("Hurry up", nil), ("Move faster", .faster), ("Work faster please", .faster), ("Be faster", .faster), ("Be quicker", .faster), ("Go more quickly", .faster), ("You're too slow", .faster), ("Youre too slow", .faster),
        ("You're going too slow", .faster), ("You're moving too slowly", .faster), ("Move your cursor faster", .faster), ("Increase your speed", .faster), ("Move the pointer faster", .faster), ("Speed up the pointer", .faster), ("Pick up the pace", .faster), ("Don't go so slow", .faster),
        ("Slow down", .slower), ("Slow down a bit", .slower), ("Could you slow down please", .slower), ("Go slower", .slower), ("Move slower", .slower), ("Move more slowly", .slower), ("Go a little more slowly", .slower), ("You're too fast", .slower), ("You're going too fast", .slower), ("Slow down, you're going too fast", .slower), ("You're too slow, speed up", .faster), ("You are moving too fast", .slower), ("Not so fast", .slower),
        ("Don't go so fast", .slower), ("Dont go so fast", .slower), ("Reduce your speed", .slower), ("Slow the pointer down", .slower), ("Lower your speed", .slower), ("Slow your cursor down", .slower),
        ("Go back to your normal speed", .standard), ("Go at normal speed", .standard), ("Back to your usual speed", .standard), ("Move at your normal pace", .standard), ("Go at your regular speed", .standard),
    ])
    func pace(_ said: String, _ command: PaceCommand?) { #expect(PacePhrases.command(said) == command) }

    @Test("the speed of anything else", arguments: [
        "Speed up the video", "Slow down the video", "Slow the music down", "Play it faster", "Play faster", "Speak faster", "Speak slower", "Talk more slowly", "Read slower", "Scroll faster", "Scroll slower", "Go fast", "Faster", "Slower", "Too fast", "Too slow", "Fast", "Slow", "Normal speed", "Speed", "Run a speed test", "Check my internet speed",
        "I need to slow down", "We need to speed up", "Slow it down", "Slow down and then speed up", "The internet is too slow", "My Mac is too slow", "The page is slow", "It's too slow", "That was fast", "Increase the speed", "Increase the mouse speed", "Make the mouse faster", "Type faster", "Go to 2x", "Don't go faster", "Don't slow down", "Don't speed up", "Tell Sam to slow down", "Why are you so slow", "How fast can you go",
        "Lower the cursor", "Move the cursor", "Move the pointer to the right", "Go faster than Sam", "You're fast", "You're not slow", "He's too fast", "Speed up and then slow down", "Fast forward", "Slow motion", "Go back", "Go back to work",
    ])
    func notThePace(_ said: String) { #expect(PacePhrases.command(said) == nil) }

    @Test("of itself, or of what plays", arguments: [("Move your cursor faster", true), ("You're too slow", true), ("Work faster", true), ("Speed up", false), ("Slow down", false), ("Go faster", false)])
    func ofItself(_ said: String, _ isItself: Bool) { #expect(PacePhrases.namesItself(said) == isItself) }

    @Test("a task with a speed of its own", arguments: [("Play some music", true), ("Watch the match", true), ("Put on a movie", true), ("Start the audiobook", true), ("Open the game", true), ("Open Notes and write hello", false), ("Book a table", false)])
    func plays(_ task: String, _ plays: Bool) { #expect(PacePhrases.isAboutSomethingThatPlays(task) == plays) }

    @Test("the drawings go", arguments: [
        "Clear the screen", "Clean the screen", "Clean up the screen", "Clear up the screen please", "Wipe the screen", "Wipe the screen clean", "Remove the marks", "Remove all the marks from the screen", "Get rid of the drawings", "Get rid of those marks", "Take away the marks", "Take the drawings away", "Take off the marks",
        "Erase the drawings", "Erase all your drawings", "Delete the annotations", "Clear the annotations", "Hide the drawings", "Remove everything you drew", "Erase everything you've drawn", "Erase what you drew", "Clear everything you have drawn", "Can you get rid of the marks for me?", "Go ahead and clear the drawings",
        "Would you mind clearing the screen?", "Remove your markings", "Remove the highlights you made", "Clear all of the drawings", "Delete all of your drawings",
    ])
    func clears(_ said: String) { #expect(DrawingPhrases.clears(said)) }

    @Test("something else goes, or nothing", arguments: [
        "Clear", "Clean", "Screen", "Remove", "The marks", "Take a screenshot", "Record the screen", "Turn off the screen", "Lock the screen", "Hide the screen", "Clear the history", "Clear the cache", "Remove the arrow", "Remove the red circle", "Erase everything", "Delete everything", "Delete the drawing in Freeform", "Delete Sam's drawings",
        "Remove the question marks", "Remove the quotation marks", "Remove the marks and open Safari", "Don't remove the marks", "Clean the phone screen", "Clean my desk", "Remove what you wrote", "Clear the text", "Clear the search field", "Take the marks", "Draw a mark", "Mark it as read", "Mark everything as read", "Remove the bookmarks",
        "Remove the highlights", "Take the screen", "Take off", "Get rid of the window",
    ])
    func notTheDrawings(_ said: String) { #expect(!DrawingPhrases.clears(said)) }

    @Test("certain even while the board draws", arguments: [("Clear the screen", true), ("Get rid of the marks", true), ("Remove the annotations", true), ("Erase the drawings", false), ("Erase what you drew", false)])
    func certainDrawings(_ said: String, _ isCertain: Bool) { #expect(DrawingPhrases.isUnmistakable(said) == isCertain) }
}

@Suite("English — the live board")
struct EnglishBoardTests {
    @Test("opens and listens", arguments: [
        "Open the board", "Open the whiteboard", "Open a whiteboard", "Open up the whiteboard", "Show me the board", "Bring up the whiteboard", "Pull up the whiteboard please", "Start the whiteboard", "Start a new board", "Can you open the whiteboard for me?", "Open the live board", "Open the white board", "Let's open the whiteboard",
        "Draw what I say", "Draw what I'm saying", "Draw while I talk", "Draw as I speak", "Sketch what I'm saying", "Make a diagram while I talk", "Make a diagram", "Draw a diagram", "Create a flowchart", "Draw me a flow chart", "Make me a mind map", "Make a mind map of what I say", "Draw a diagram as I go", "Draw a diagram in real time",
        "Can you make a diagram of what we're saying?", "Could you draw a diagram while I explain", "I'd like you to draw a diagram while I'm talking", "Diagram what I'm saying", "Diagram what we say", "Go ahead and make a flowchart while I talk", "Let's make a diagram", "Build a diagram as we talk", "Put together a diagram while I speak",
        "Sketch out a diagram while I talk you through it", "Draw along while I talk", "Would you mind drawing a diagram while I talk?", "Turn what I'm saying into a diagram", "Visualize what I'm saying", "Make a diagram on the whiteboard", "I need a diagram",
    ])
    func listening(_ said: String) { #expect(BoardPhrases.opening(said) == .listening) }

    @Test("opens and draws what the sentence says", arguments: [
        "Make a diagram of the water cycle", "Draw a diagram of the water cycle", "Create a flowchart for order management", "Draw me a flow chart of the hiring process", "Make a mind map about the Renaissance", "Draw a concept map of photosynthesis", "Generate a diagram of how a bill becomes a law", "Sketch a diagram of the solar system",
        "Could you make me a simple diagram of the heart?", "Diagram the water cycle", "Make a flow diagram of our onboarding", "Draw a tree diagram of the family", "Draw up a flowchart for opening a bar in five steps", "I need you to draw a diagram of the supply chain", "Map out the hiring process in a diagram", "Make a block diagram of a computer", "I want a diagram of the water cycle", "I need a flowchart for onboarding", "I'd like a mind map about jazz",
    ])
    func subject(_ said: String) { #expect(BoardPhrases.opening(said) == .subject) }

    @Test("another app or a file, something on screen, no request", arguments: [
        "Make a diagram in Keynote", "Draw a diagram in Freeform", "Create a flowchart in Miro", "Make a flowchart in a new document", "Draw a diagram on a sheet", "Make a diagram of this page", "Make a diagram of this", "Make a diagram of what's on the screen", "Draw a diagram of what you see", "Make a diagram of this article",
        "Make a mind map from this PDF", "Make a diagram of the selected text", "Make a diagram of that email", "Make a diagram of it", "Turn this into a diagram", "I need the diagram of the heart", "Show me the diagram", "Visualize the data", "Create a board called Marketing", "Make a diagram bigger", "Make a diagram of the heart and send it to Sam", "Draw a cat", "Draw a circle", "Draw", "Sketch", "Make a map of Rome", "Open the map of Rome", "Open a map", "Show me a map", "Draw a map of Rome", "How do you draw a diagram?", "I made a diagram", "Don't make a diagram", "Diagram", "Whiteboard", "Board", "Flowchart",
        "Open the diagram", "Open the diagram I made yesterday", "Open Sam's whiteboard", "Open the board of directors page", "Open the whiteboard in Miro", "Show me the leaderboard", "Open the dashboard", "Open the keyboard settings", "Open the clipboard", "Send the diagram to Sam", "Print the flowchart", "Find a diagram of the heart",
        "What I'm saying is important", "Write what I say", "Type what I say", "Make a list while I talk", "Make a note of what I say", "Make dinner while I talk", "Listen while I talk", "Draw a conclusion", "Draw the curtains", "Make a plan", "Make a presentation", "Start the game", "Start the board meeting", "I'm on the board",
        "Draw in Freeform what I say", "Draw what I say in Freeform", "Draw what you see", "Make a mental note", "Put a diagram in the email",
    ])
    func notTheBoard(_ said: String) { #expect(BoardPhrases.opening(said) == nil) }

    @Test("nobody says it to a person", arguments: [("Open the whiteboard", true), ("Draw what I'm saying", true), ("Make a diagram while I talk", true), ("Make a diagram of the water cycle", false), ("Make a mind map", false)])
    func certain(_ said: String, _ isCertain: Bool) { #expect(BoardPhrases.isUnmistakable(said) == isCertain) }

    @Test("commands while it draws", arguments: [
        ("Close the board", BoardCommand.close), ("Close the whiteboard please", .close), ("Can you close the whiteboard?", .close), ("Hide the board", .close), ("Dismiss the whiteboard", .close), ("Close the diagram", .close), ("Get rid of the board", .close), ("Put away the whiteboard", .close), ("Close the drawing", .close), ("Close the mind map", .close),
        ("I'm done", .stop), ("Im done", .stop), ("We're done", .stop), ("I'm finished", .stop), ("That's enough", .stop), ("Thats enough", .stop), ("Stop drawing", .stop), ("You can stop drawing now", .stop), ("Stop the diagram", .stop), ("That's all", .stop), ("I'm done talking", .stop), ("Don't draw anymore", .stop), ("Finish the diagram", .stop),
        ("Pause the board", .stop), ("I'm done with the diagram", .stop), ("The diagram is done", .stop), ("The diagram is finished", .stop),
        ("Undo", .undo), ("Undo that", .undo), ("Undo the last one", .undo), ("Undo the last change", .undo), ("Undo the last thing", .undo), ("Remove the last one", .undo), ("Remove the last box", .undo), ("Delete the last box", .undo), ("Take back the last one", .undo), ("Take that back", .undo), ("Go back", .undo),
        ("Clear everything", .clear), ("Erase everything", .clear), ("Delete everything", .clear), ("Clear the board", .clear), ("Wipe the board", .clear), ("Wipe the whiteboard clean", .clear), ("Start over", .clear), ("Let's start over", .clear), ("Lets start over", .clear), ("Start from scratch", .clear), ("Start again from scratch", .clear), ("New diagram", .clear), ("Clear the diagram", .clear),
        ("Erase the board", .clear), ("Copy the diagram", .copy), ("Copy the board", .copy), ("Copy the whiteboard", .copy), ("Can you copy the diagram for me?", .copy), ("Copy the flowchart", .copy),
    ])
    func commands(_ said: String, _ command: BoardCommand) { #expect(BoardPhrases.command(said, drawing: true) == command) }

    @Test("material while it draws", arguments: [
        "Then the customer cancels the order", "And then they close the account", "I'm done with the first step", "Close", "Close the account", "Copy the file", "Copy", "Delete everything that isn't needed", "Start over from the payment", "The warehouse", "When we're done we send the invoice", "That's enough stock for a week", "The user can undo the last step",
        "Go back to the warehouse", "Undo the shipment", "The order is finished", "Remove the last customer", "Clear the warehouse", "Pause the order", "New customer", "Stop the shipment", "Close the ticket", "The board approves the budget", "That's it", "Clear", "Finish the order", "Resume the diagram", "And that's all they need", "I'm done paying", "Then you start over", "And then start over", "You can start over", "Then undo", "And then they go back", "You can undo that", "We can delete everything",
    ])
    func material(_ said: String) { #expect(BoardPhrases.command(said, drawing: true) == nil) }

    @Test("stopped: only what is surely about the board", arguments: [
        ("Resume the diagram", BoardCommand.resume), ("Keep drawing", .resume), ("Continue drawing", .resume), ("Start drawing again", .resume), ("Go back to drawing", .resume), ("Continue the diagram", .resume), ("Resume the whiteboard", .resume), ("Close the whiteboard", .close), ("Copy the diagram", .copy), ("Clear the board", .clear), ("Carry on drawing", .resume),
        ("Close the map", nil), ("Undo", nil), ("Undo that", nil), ("Clear everything", nil), ("Delete everything", nil), ("I'm done", nil), ("That's enough", nil), ("Go back", nil), ("Continue", nil), ("Resume", nil), ("Start over", nil), ("Close the drawing", nil), ("Keep going", nil), ("Stop the diagram", nil),
    ])
    func whileStopped(_ said: String, _ command: BoardCommand?) { #expect(BoardPhrases.command(said, drawing: false) == command) }

    @Test("a change to the diagram", arguments: [
        ("Add a box called Marketing", true), ("Remove the arrow between A and B", true), ("Can you add an arrow from Orders to Payment?", true), ("Delete the Sales box", true), ("Rename the first box to Orders", true), ("Change the title to Hiring", true), ("Connect the two boxes", true), ("Connect Orders to Payment in the diagram", true),
        ("Move the Marketing box to the left", true), ("Draw an arrow from A to B", true), ("Get rid of the last arrow", true), ("Make the title shorter", true), ("Put a box under Orders", true), ("In the diagram add a step for payment", true), ("Link the boxes", true), ("Call the first box Orders", true), ("Swap the two boxes", true), ("Add a node", true), ("Add a new branch for returns", true),
        ("Add the invoice to the order", false), ("Then we add a customer", false), ("The arrow points left", false), ("Box", false), ("Open the box", false), ("Add milk to the list", false), ("Send me the link", false), ("Check the box", false), ("Move on", false), ("The first box is called Orders", false), ("Change the address", false), ("Connect to the Wi-Fi", false),
        ("Add a link to the email", false), ("Copy the link", false), ("Remove the link", false), ("Delete the last line", false), ("Take the next step", false), ("Call Sam about the box", false), ("Turn this into a diagram", false), ("Turn the second box green", true), ("Add Marketing to the diagram", true), ("Make a diagram of the water cycle", false), ("Change the title of the document", false), ("Draw an arrow on the screen", false),
    ])
    func change(_ said: String, _ isChange: Bool) { #expect(BoardPhrases.isChange(said) == isChange) }
}
