// The instant commands as English speakers say them: every sentence with what it does, or with nothing when it needs a model or was
// never a command. Both languages are always active together: the Italian suites say what must stay as it is.
import OnlySkyContract
import Testing
@testable import OnlySkyCore

private let grammar = InstantGrammar()
private func key(_ modifiers: Set<Modifier>, _ key: String) -> [Action] { [.key(chord(modifiers, key))] }

private let closeTab = key([.cmd], "w")
private let newTab = key([.cmd], "t")
private let newWindow = key([.cmd], "n")
private let reopenTab = key([.cmd, .shift], "t")
private let nextTab = key([.ctrl], "tab")
private let previousTab = key([.ctrl, .shift], "tab")
private let back = key([.cmd], "[")
private let forward = key([.cmd], "]")
private let reload = key([.cmd], "r")
private let top = key([.cmd], "up")
private let bottom = key([.cmd], "down")
private let pageDown = key([], "pagedown")
private let pageUp = key([], "pageup")
private let copy = key([.cmd], "c")
private let paste = key([.cmd], "v")
private let cut = key([.cmd], "x")
private let undo = key([.cmd], "z")
private let redo = key([.cmd, .shift], "z")
private let save = key([.cmd], "s")
private let selectAll = key([.cmd], "a")
private let find = key([.cmd], "f")
private let zoomIn = key([.cmd], "=")
private let zoomOut = key([.cmd], "-")
private let zoomReset = key([.cmd], "0")
private let fullScreen = key([.ctrl, .cmd], "f")
private let enter = key([], "return")
private let escape = key([], "escape")
private let space = key([], "space")
private let tabKey = key([], "tab")
private func open(_ app: String) -> [Action] { [.open(app: app)] }
private func scroll(_ direction: ScrollDirection, _ amount: Int = 3) -> [Action] { [.scroll(direction, amount: amount)] }
private func type(_ text: String) -> [Action] { [.type(element: nil, text: text)] }

@Suite("English — tabs, windows, pages, editing, keys")
struct EnglishFixedTests {
    static let certain: [(String, [Action])] = [
        // Tabs.
        ("Close this tab", closeTab), ("close that tab", closeTab), ("Close the current tab.", closeTab), ("close my tab", closeTab), ("Shut this tab", closeTab), ("Um, close the tab", closeTab),
        ("So close this tab please", closeTab), ("Alright, close the tab, thank you", closeTab), ("Reopen the last closed tab", reopenTab), ("re-open that tab", reopenTab),
        ("Bring back the tab I just closed", reopenTab), ("bring back the last tab", reopenTab), ("Restore the last tab", reopenTab), ("Go to the next tab", nextTab), ("switch to the next tab", nextTab),
        ("Move to the next tab", nextTab), ("The next tab", nextTab), ("Go to the previous tab", previousTab), ("Switch back to the previous tab", previousTab), ("Go back one tab", previousTab),
        ("the tab on the right", nextTab), ("go to the tab on the left", previousTab), ("Open another tab", newTab), ("Open up a new tab", newTab), ("open a blank tab", newTab), ("Create a new tab", newTab),
        ("Open a new window", newWindow), ("Create a new window", newWindow),
        // The web and a page.
        ("Go back a page", back), ("Go back to the previous page", back), ("previous page", back), ("Navigate back", back), ("Go back one page", back), ("Go forward one page", forward),
        ("Reload this page", reload), ("Refresh the tab", reload), ("refresh this page please", reload), ("Reload the website", reload), ("Refresh the browser", reload),
        ("Go back to the top", top), ("Scroll to the top of the page", top), ("Scroll all the way up", top), ("Scroll back up to the top", top), ("Go to the top of the page", top), ("Go to the beginning of the document", top),
        ("Scroll to the very top", top), ("Scroll all the way down", bottom), ("Scroll down to the bottom", bottom), ("Go to the bottom of the page", bottom), ("Go to the end of the document", bottom),
        ("Scroll all the way to the bottom", bottom), ("Scroll down a page", pageDown), ("Go down one page", pageDown), ("Scroll one page down", pageDown), ("Scroll up a page", pageUp), ("scroll up one page", pageUp),
        // Editing.
        ("Copy the selected text", copy), ("Copy the selection", copy), ("Undo that", undo), ("undo it", undo), ("Undo the last change", undo), ("Undo my last action", undo), ("Redo that", redo),
        ("Redo the last change", redo), ("Save this file", save), ("Save the document", save), ("Save this document please", save), ("Paste from the clipboard", paste),
        ("Select everything on the page", selectAll), ("Search this page", find), ("Find on this page", find), ("Search in this document", find), ("Find something on this page", find),
        // The view.
        ("Zoom in a bit", zoomIn), ("Zoom in a little more", zoomIn), ("Increase the zoom", zoomIn), ("Make the page bigger", zoomIn), ("Zoom out a little", zoomOut), ("Zoom back out", zoomOut),
        ("Decrease the zoom", zoomOut), ("Make this page smaller", zoomOut), ("Reset the zoom", zoomReset), ("Zoom to 100%", zoomReset), ("Back to normal zoom", zoomReset),
        ("Go fullscreen", fullScreen), ("Make it full screen", fullScreen), ("Enter full-screen mode", fullScreen), ("Leave full screen", fullScreen), ("Switch to full screen mode", fullScreen), ("Get out of full screen", fullScreen),
        ("Make the window full screen", fullScreen), ("Exit full screen mode", fullScreen), ("Turn on full screen", fullScreen),
        // Keys.
        ("Press the enter key", enter), ("Hit return", enter), ("Hit the return key", enter), ("Push enter", enter), ("Press the escape key", escape), ("Hit esc", escape), ("Tap escape", escape),
        ("Press the space bar", space), ("Hit the spacebar", space), ("Press the tab key", tabKey), ("Tap enter", enter),
    ]

    @Test("certain for whoever hears them", arguments: certain)
    func certain(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(grammar.isPlainCommand(utterance))
    }

    static let said: [(String, [Action])] = [
        // Asked for.
        ("Could you close this tab?", closeTab), ("Can you please close the tab", closeTab), ("Would you close that tab for me?", closeTab), ("Go ahead and close this tab", closeTab),
        ("I'd like you to close this tab", closeTab), ("Id like you to close this tab", closeTab), ("I want you to reload the page", reload), ("Hey, can you go back?", back), ("Can you go back a page please", back),
        ("Would you mind closing this tab?", closeTab), ("Do you mind reloading the page", reload), ("Could you undo that", undo), ("Can you undo?", undo), ("can you select everything", selectAll),
        ("Hey OnlySky, could you please go to the next tab", nextTab), ("OnlySky, close this tab", closeTab), ("Please could you zoom in a bit", zoomIn), ("Do me a favor and close this tab", closeTab),
        ("Will you press enter for me", enter), ("Could you hit escape", escape), ("Can you save this", save), ("Would you be able to refresh the page", reload), ("Can you go full screen", fullScreen),
        ("Go ahead and paste it", paste), ("Go ahead and undo that", undo), ("Close this tab for me", closeTab), ("Reload the page, would you", reload), ("Paste it for me", paste), ("Can you scroll to the top", top),
        // With words that carry nothing.
        ("Now close this tab", closeTab), ("Just reload the page", reload), ("Ok so close this tab now", closeTab), ("Let's close this tab", closeTab), ("Lets go to the next tab", nextTab),
        ("Close this tab real quick", closeTab), ("Refresh the page again", reload), ("Undo that again", undo), ("Zoom in again", zoomIn), ("Actually, reload the page", reload), ("Then open a new tab", newTab),
        ("I want to go to the next tab", nextTab), ("Can we reload the page", reload), ("Hello, close this tab", closeTab), ("Quickly close this tab", closeTab), ("You can close this tab", closeTab),
        // Said to people as often.
        ("Copy that", copy), ("Copy it", copy), ("Paste it", paste), ("Paste it here", paste), ("Cut this", cut), ("Save it", save), ("Save this", save), ("Open a tab", newTab), ("Take me back", back),
        ("Take me to the top", top), ("Go to the beginning", top), ("Jump to the bottom", bottom), ("Go to the end", bottom), ("Paste what I copied", paste), ("Give me a new tab", newTab), ("Normal size", zoomReset),
    ]

    @Test("understood; whom they are for is still to be checked", arguments: said)
    func said(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(!grammar.isPlainCommand(utterance))
    }

    @Test("a model is needed, or it was no command", arguments: [
        // Which one, when, how many: more than a key.
        "Close the third tab", "Go to the third tab", "Open the second link", "Close all the tabs", "Close the other tabs", "Close these tabs", "Close the tab with the recipe", "Switch to the tab with my email", "The last tab",
        "Go to the next page", "Next page", "Go back to the search results", "Go back to where we were", "Go back two pages", "Copy the second paragraph", "Copy the link", "Paste it into the search box", "Paste this into Notes",
        "Save this page as a PDF", "Save it to my desktop", "Save the file as draft and close it", "Select the first paragraph", "Find the invoice", "Search for shoes", "Zoom in on the map", "Make the title bigger",
        "Make it bigger", "Undo everything I did today", "Undo the last three changes", "Redo this", "Redo the kitchen", "Press the blue button", "Press any key", "Hit the lights", "Close this window", "Close the window", "Close it",
        "Close the tab when it finishes", "Close this tab if it's still loading", "Reload the page every five minutes", "Close this tab later", "Close the tab and open Safari", "Don't close this tab", "Dont reload the page",
        "Never close that tab", "Which tab is this?", "Why did you close the tab", "Can you see the next tab?", "How do I close this tab", "What's the next tab",
        // Nouns, tales, talk.
        "Back pain", "Back in a minute", "Copy editor", "Cut the grass", "Cut the cake", "Save the whales", "Save me a seat", "Save some for me", "Paste is a bad idea", "Undo button", "Tab is a soft drink", "Refresh my memory",
        "Enter the building", "The page is loading", "This tab is slow", "I closed the tab", "I like this page", "Like this post", "Play", "Play some music", "Like", "Subscribe", "Next", "Forward", "Forward this email to Sam",
        "Now press enter", "Now go back", "Then go back", "Let's go back", "Let's go", "Ok go back home", "Just copy", "Now cut", "Go back to sleep", "Go back to work", "Move forward", "Go forward with the plan", "Take me back to Rome",
        "Can you copy", "Can you save", "Can you find", "Can you enter", "Can you search", "Come back", "Come on", "Get back here", "Top of the morning", "The bottom line", "Escape from here", "Space is big", "Return the book",
        "I need a new window", "Open another window", "Open a window", "Can you open a window?", "Open the window", "Could you open the window please", "Full of people", "Normal", "Size",
    ])
    func none(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }
}

@Suite("English — scrolling")
struct EnglishScrollTests {
    static let sentences: [(String, [Action])] = [
        ("Scroll down a bit", scroll(.down)), ("scroll down a tad", scroll(.down)), ("Scroll down slightly", scroll(.down)), ("Scroll down some more", scroll(.down)), ("Scroll down a little more", scroll(.down)),
        ("Scroll down just a little bit", scroll(.down)), ("Scroll a bit down", scroll(.down)), ("Scroll a little further down", scroll(.down)), ("Scroll down more", scroll(.down, 10)), ("Scroll down further", scroll(.down, 10)),
        ("Scroll down quite a bit", scroll(.down, 10)), ("Scroll down a lot more", scroll(.down, 10)), ("Scroll further down", scroll(.down, 10)), ("Scroll down loads", scroll(.down, 10)),
        ("Scroll down twice", scroll(.down, 2)), ("Scroll down three times", scroll(.down, 3)), ("scroll down 3 times", scroll(.down, 3)), ("Scroll down to times", scroll(.down, 2)), ("Scroll up for times", scroll(.up, 4)),
        ("Scroll down a couple of times", scroll(.down, 2)), ("Scroll down a few times", scroll(.down, 3)), ("Scroll down fifteen", scroll(.down, 15)), ("Scroll down by ten", scroll(.down, 10)), ("Scroll down five lines", scroll(.down, 5)),
        ("Scroll down eight clicks", scroll(.down, 8)), ("Scroll back up", scroll(.up)), ("Scroll back down", scroll(.down)), ("Scroll up a bit please", scroll(.up)), ("Scroll the page down", scroll(.down)),
        ("Scroll down the page", scroll(.down)), ("Scroll up this page", scroll(.up)), ("Scroll downwards", scroll(.down)), ("Scroll to the left", scroll(.left)), ("Scroll to the right a bit", scroll(.right)),
        ("Scroll right", scroll(.right)), ("Um, scroll down", scroll(.down)), ("So, scroll up", scroll(.up)), ("Go down a bit", scroll(.down)), ("Go up a little", scroll(.up)),
    ]

    @Test("plain", arguments: sentences)
    func plain(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(grammar.isPlainCommand(utterance))
    }

    @Test("asked for, or with words around", arguments: [
        ("Can you scroll down?", scroll(.down)), ("Could you please scroll down a bit", scroll(.down)), ("Can you scroll down for me", scroll(.down)), ("Would you mind scrolling down a little", scroll(.down)),
        ("Now scroll down", scroll(.down)), ("Scroll down again", scroll(.down)), ("Scroll down a bit again", scroll(.down)), ("Just scroll up a little", scroll(.up)), ("Keep scrolling", scroll(.down)), ("Keep scrolling up", scroll(.up)),
        ("Go down the page", scroll(.down)), ("Move up the page", scroll(.up)), ("Can you go down a bit", scroll(.down)), ("Could you go up a little", scroll(.up)), ("Let's scroll down", scroll(.down)),
        ("Go ahead and scroll down five times", scroll(.down, 5)), ("I'd like you to scroll up", scroll(.up)), ("Can you just scroll down real quick", scroll(.down)), ("Scroll down now", scroll(.down)),
    ])
    func said(_ utterance: String, _ expected: [Action]) {
        #expect(grammar.match(utterance) == expected)
        #expect(!grammar.isPlainCommand(utterance))
    }

    @Test("until something, to somewhere, or no scrolling at all", arguments: [
        "Scroll down until you see the price", "Scroll down to the comments", "Can you scroll to the comments?", "Scroll down to", "Scroll down for", "Scroll down and click the link", "Scroll through my photos", "Scroll of parchment",
        "Scroll down two pages", "Scroll down half a page", "Scroll down slowly", "Scroll the list on the left", "Scroll down zero times", "Now go down", "Go down to the shop", "Go up the stairs", "Go down three floors", "Go down in history",
        "Don't scroll down", "I scrolled down", "Stop scrolling", "Keep going", "Keep scrolling until the end", "The scroll bar is gone", "Going up",
    ])
    func none(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }
}

@Suite("English — opening apps")
struct EnglishOpenTests {
    static let certain: [(String, String)] = [
        ("Open Notes", "Notes"), ("open notes", "Notes"), ("Open my notes", "Notes"), ("Open the Notes app", "Notes"), ("open notes app", "Notes"), ("Open my notes app please", "Notes"), ("Open up Safari", "Safari"),
        ("Open Safari up", "Safari"), ("Um, open Safari", "Safari"), ("Alright, open Spotify", "Spotify"), ("So open Mail", "Mail"), ("Ok so open Safari", "Safari"), ("Open my calendar", "Calendar"), ("Open Calendario", "Calendar"), ("open Impostazioni", "System Settings"),
        ("Open Impostazioni di Sistema", "System Settings"), ("Open System Settings", "System Settings"), ("Open System Preferences", "System Settings"), ("Open settings", "System Settings"), ("Open Reminders", "Reminders"),
        ("Open my reminders", "Reminders"), ("Open the calculator", "Calculator"), ("Open the App Store", "App Store"), ("Open Activity Monitor", "Activity Monitor"), ("Open the clock", "Clock"), ("Open Books", "Books"),
        ("Open Stocks", "Stocks"), ("Open Voice Memos", "Voice Memos"), ("Open my photos", "Photos"), ("Open my messages", "Messages"), ("Open iMessage", "Messages"), ("Open face time", "FaceTime"), ("Open my email", "Mail"), ("Open the mail", "Mail"),
        ("Open email", "Mail"), ("Open my e-mail please", "Mail"), ("Launch Chrome", "Google Chrome"), ("launch VS Code", "Visual Studio Code"), ("Open Word", "Microsoft Word"), ("Open the Slack app", "Slack"),
        ("Open the application Notes", "Notes"), ("Open Blender", "Blender"), ("open blender", "Blender"), ("Open Zoom", "Zoom"), ("Open iMovie", "iMovie"), ("Open Final Cut Pro", "Final Cut Pro"), ("Open 1Password", "1Password"),
        ("Switch to Slack", "Slack"), ("Switch over to Chrome", "Google Chrome"), ("Switch back to Safari", "Safari"), ("Switch to Blender", "Blender"), ("Pull up Safari", "Safari"), ("Bring up Slack", "Slack"),
        ("Fire up Xcode", "Xcode"), ("Start Spotify", "Spotify"), ("Start up Chrome", "Google Chrome"), ("Launch the Claude app", "Claude"), ("Open Safari, thank you very much", "Safari"), ("Bring Safari to the front", "Safari"),
    ]

    @Test("certain for whoever hears them", arguments: certain)
    func certain(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == open(app))
        #expect(grammar.isPlainCommand(utterance))
    }

    @Test("asked for, or with words around", arguments: [
        ("Could you open Safari?", "Safari"), ("Can you please open my notes", "Notes"), ("Can you open up Spotify for me", "Spotify"), ("Would you open the calculator", "Calculator"), ("Could you please open Blender", "Blender"),
        ("Go ahead and open Safari", "Safari"), ("I'd like you to open Slack", "Slack"), ("I would like you to open the Notes app", "Notes"), ("I want you to open my calendar", "Calendar"), ("Would you mind opening Safari?", "Safari"),
        ("Hey, can you open Mail", "Mail"), ("Hey OnlySky, open Safari", "Safari"), ("Um, so, can you open, uh, Safari", "Safari"), ("Now open Safari", "Safari"), ("Open Safari now", "Safari"),
        ("Open Safari real quick", "Safari"), ("Just open Safari", "Safari"), ("Open Safari for me please", "Safari"), ("Open Safari if you can", "Safari"), ("Open Safari again", "Safari"), ("Let's open Safari", "Safari"),
        ("Lets open my calendar", "Calendar"), ("I want to open Safari", "Safari"), ("I'd like to open Slack please", "Slack"), ("Can we open Spotify", "Spotify"), ("Actually, open Chrome instead", "Google Chrome"), ("No, open Safari", "Safari"),
        ("Go to Slack", "Slack"), ("Go back to Safari", "Safari"), ("Jump to Finder", "Finder"), ("Take me to System Settings", "System Settings"), ("Can you go to Safari", "Safari"), ("Head over to Slack", "Slack"),
        ("Pull up my calendar", "Calendar"), ("Bring up my notes", "Notes"), ("Pull my calendar up", "Calendar"), ("Bring up the calculator", "Calculator"), ("Can you pull up the weather app", "Weather"), ("Start Word", "Microsoft Word"),
        ("Could you switch to Slack?", "Slack"), ("Good morning, open Mail", "Mail"), ("Can I open Safari", "Safari"), ("Open Safari, will you", "Safari"), ("Open Safari right away", "Safari"),
        ("Is it possible to open Safari", "Safari"), ("Do you think you could open Safari for me?", "Safari"), ("OnlySky, open the Slack app", "Slack"),
    ])
    func said(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == open(app))
        #expect(!grammar.isPlainCommand(utterance))
    }

    static let windows: [(String, String, String)] = [
        ("Open a new Chrome window", "Google Chrome", "n"), ("Open a new Safari tab", "Safari", "t"), ("New Finder window", "Finder", "n"), ("Open a Finder window", "Finder", "n"), ("Open another Chrome window", "Google Chrome", "n"),
        ("Can you open a new tab in Chrome", "Google Chrome", "t"), ("Could you open a new Safari window please", "Safari", "n"), ("Open a tab in Safari", "Safari", "t"), ("Open up a new window in Firefox", "Firefox", "n"),
        ("Give me a new tab in Safari", "Safari", "t"), ("Open a new terminal window", "Terminal", "n"), ("Create a new tab on Chrome", "Google Chrome", "t"), ("Open another window in Safari", "Safari", "n"),
        ("Open a new window with Safari", "Safari", "n"), ("Open a new tab in my Chrome", "Google Chrome", "t"), ("Now open a new tab in Safari", "Safari", "t"), ("Open a new window in the Finder for me", "Finder", "n"),
    ]

    @Test("a window or a tab in an app, before or after its name", arguments: windows)
    func window(_ utterance: String, _ app: String, _ letter: String) {
        #expect(grammar.match(utterance) == open(app) + key([.cmd], letter))
    }

    @Test("not an app, not only an app, or no order", arguments: [
        // Things on the Mac that are no app.
        "Open downloads", "Open Downloads", "Open my documents", "Open the downloads folder", "Open the file", "Open the budget file", "Open this link", "Open the menu", "Open the sidebar", "Open my inbox", "Open Trash", "Open the email",
        "Open the email from Sam", "Open an email", "Open my last email", "Open the last document", "Open my browser", "Open a browser", "Open the settings of this app", "Open bookmarks", "Open History", "Open the first one", "Open the next one",
        "Open it", "Open that", "Open them", "Open both", "Open everything", "Open something", "Open one", "Open another one", "Open up", "Open it up", "Open the app", "Open the banking app", "Open an app", "Open my notes from yesterday",
        "Open Notes and write hello", "Open Safari and search for shoes", "Open Safari then Mail", "Open Safari or Chrome", "Open Safari, search for shoes", "Open nytimes.com", "Open a new document", "Open a new browser window",
        "Open a new private window", "Open a new incognito tab in Chrome", "Open a new tab in the background", "Open a new tab in there", "Open a new tab with YouTube", "Open a new tab on the left", "Open the Chrome window", "Open Notes in full screen",
        "Open Safari later", "Open Safari in five minutes", "Open Safari when you're done", "Open Safari tomorrow", "Don't open Safari", "Never open Safari", "I opened Safari", "Did you open Safari", "Is Safari open", "Why is Safari open",
        "Go to YouTube", "Go to Google", "Go to settings", "Go to my notes", "Go to messages", "Switch to dark mode", "Switch to English", "Switch to Italian", "Switch to the other window", "Switch to my other account",
        "Switch to Speaker View", "Switch to the speakers", "Start the music", "Start music", "Start a timer", "Start over", "Start again", "Start recording", "Start the video", "Run", "Run the script", "Run the tests", "Pull up a chair", "Pull up",
        "Bring up the subject", "Bring up the volume", "Bring me the menu", "Fire up the grill", "Start the car", "Launch the campaign", "Launch the rocket", "Take me to the river", "Take me home", "Show me my calendar",
        // Said to people, or the word as a noun and an adjective.
        "Open the door", "Open the door please", "Can you open the door?", "Could you open the jar for me", "Open your mouth", "Open your eyes", "Open Your Eyes", "Open your books", "Now open your books", "Open wide", "Open the books", "Open up, Marco",
        "Open the box", "Open the bottle", "Open the garage", "Open source", "Open Source", "Open source is great", "Open bar tonight", "Open house on Sunday", "Open House", "Open minded people", "Open air cinema", "Open question", "Open all day",
        "Open till late", "Open for business", "Open to everyone", "Open at nine", "Open on Sundays", "Open Monday", "The shop is open", "We are open", "Open enrollment", "Open world games", "Launch party", "Launch time", "Opening hours",
        "Go to bed", "Go to hell", "Go home", "Go to sleep", "Go to school", "Go to the kitchen", "Go to Rome", "Word", "Notes", "Mail", "Safari", "Pages of history", "Excel at sports", "Slack off", "Cut me some slack", "Go to Marco",
    ])
    func none(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }
}

@Suite("English — typing")
struct EnglishTypeTests {
    @Test("the words, as said", arguments: [
        ("Type hello world", "hello world"), ("Type Hello, how are you?", "Hello, how are you?"), ("Type in hello world", "hello world"), ("Type out good morning everyone", "good morning everyone"), ("Write hello everyone", "hello everyone"),
        ("Write I'll be there at five", "I'll be there at five"), ("Please type see you tomorrow", "see you tomorrow"), ("Type: thanks a lot", "thanks a lot"), ("Type I'll call you now", "I'll call you now"), ("Um, type hello", "hello"),
        ("Type the following: hello there", "hello there"), ("Write Dear Anna", "Dear Anna"), ("Type 42", "42"), ("Type open source", "open source"), ("Type stop", "stop"), ("Type rock and roll", "rock and roll"),
        ("Type the quick brown fox", "the quick brown fox"), ("Type close the door please", "close the door please"), ("Write see you soon", "see you soon"),
    ])
    func typed(_ utterance: String, _ text: String) {
        #expect(grammar.match(utterance) == type(text))
        #expect(grammar.isPlainCommand(utterance))
    }

    @Test("asked for: the courtesy after it is not text", arguments: [
        ("Can you type hello world", "hello world"), ("Could you please type hello for me", "hello"), ("Go ahead and type good morning", "good morning"), ("Can you write hello everyone please", "hello everyone"),
        ("I'd like you to type I'm on my way", "I'm on my way"), ("Would you mind typing hello", "hello"),
    ])
    func asked(_ utterance: String, _ text: String) {
        #expect(grammar.match(utterance) == type(text))
        #expect(!grammar.isPlainCommand(utterance))
    }

    @Test("to compose, to put somewhere, more than typing, or no order", arguments: [
        "Type", "Write", "Write an email to Sam", "Write a message", "Write to Sam", "Write a poem about spring", "Write me a summary", "Write something nice", "Write it down", "Write that down", "Write down the address", "Write back",
        "Write about the sea", "Write code that sorts a list", "Write the report", "Write my name", "Write your name", "Write this in Italian", "Write in capital letters", "Write clearly", "Write it again", "Write him a letter", "Write some code",
        "Type my password", "Type my email address", "Type your name", "Type the date", "Type today's date", "Type it again", "Type this", "Type that", "Type me a letter", "Type what I say", "Type in the search box", "Type in Italian",
        "Type hello in the search bar", "Type hello into the box", "Type shoes in the address bar", "Type hello and press enter", "Type hello and hit send", "Type hello then go back", "Type hello, then press return", "Type hello. Send it",
        "Type faster", "Type up the minutes", "Type 2 diabetes", "Type two diabetes is common", "Type A personality", "Type of thing", "Type is important", "Type to search", "Type error on line three", "Now type hello", "Let's write a song",
        "I type fast", "He writes well", "What type is it", "Don't type anything", "Can you type", "Can you type faster", "Can you write an email", "Dont write that",
    ])
    func none(_ utterance: String) {
        #expect(grammar.match(utterance) == nil)
    }
}

@Suite("English — stopping")
struct EnglishStopTests {
    @Test("stops", arguments: [
        "Stop", "Stop!", "Um, stop", "So stop", "Please stop", "Stop please", "Stop that", "Stop this", "Stop it now", "Stop right now", "Stop right there", "Just stop", "Stop doing that", "Stop what you're doing", "Can you stop", "Can you stop?",
        "Could you stop please", "Would you stop", "Enough", "That's enough", "Thats enough", "Ok that's enough", "Cut it out", "Knock it off", "Forget it", "Forget about it", "Never mind", "Nevermind", "Don't bother", "You can stop now", "Halt", "Abort",
        "No, stop", "Wait, stop", "Stop stop stop", "Hey, stop", "Well, stop", "Stop everything please", "Stop immediately", "Quit it",
    ])
    func stops(_ utterance: String) {
        #expect(grammar.isStop(utterance))
        #expect(grammar.match(utterance) == nil)
        #expect(Router().route(utterance, snapshot: nil) == .stop)
    }

    @Test("stops only what runs", arguments: ["Cancel", "Cancel that", "Cancel it", "Cancel this please", "Cancel everything"])
    func whileRunning(_ utterance: String) {
        #expect(grammar.isStop(utterance, whileRunning: true))
        #expect(!grammar.isStop(utterance))
    }

    @Test("no stop", arguments: [
        "Don't stop", "Dont stop", "Stop the music", "Stop at the second page", "Stop by the shop", "Bus stop", "Stop sign", "Non-stop", "Can you stop the video", "When does it stop", "Stop motion animation", "Never mind the noise", "Enough is enough for me",
        "I've had enough coffee", "Stop when you find it", "The next stop", "Stop loading the page", "Cancel my subscription", "Cancel the order", "Cancel culture", "Forget what I said", "Stop listening", "Quit", "Quit Safari", "Wait", "Pause", "That's it",
    ])
    func none(_ utterance: String) {
        #expect(!grammar.isStop(utterance, whileRunning: true))
    }
}

@Suite("English — web searches")
struct EnglishWebSearchTests {
    @Test("the query, as spoken", arguments: [
        ("Google cheap flights to Rome", "cheap flights to Rome"), ("google how to boil an egg", "how to boil an egg"), ("Can you google the best pizza in Naples", "the best pizza in Naples"), ("Could you please google cheap flights", "cheap flights"),
        ("Go ahead and google the weather in Paris", "the weather in Paris"), ("Search for cheap flights online", "cheap flights"), ("Look up cheap flights on Google", "cheap flights"), ("Look up the weather in Rome online", "the weather in Rome"),
        ("Look cheap flights up on Google", "cheap flights"), ("Search Google for cheap flights", "cheap flights"), ("Search the internet for cheap flights please", "cheap flights"), ("Search online for running shoes", "running shoes"),
        ("Do a Google search for running shoes", "running shoes"), ("Do a quick Google search on black holes", "black holes"), ("Do a web search for running shoes", "running shoes"), ("Do a search for running shoes on Google", "running shoes"),
        ("Look online for a used bike", "a used bike"), ("Look for a used bike online", "a used bike"), ("Look on Google for a used bike", "a used bike"), ("Go online and search for cheap flights", "cheap flights"),
        ("Go on Google and look up cheap flights", "cheap flights"), ("Hey, can you search for cheap flights on Google?", "cheap flights"), ("Search on Google for mac and cheese", "mac and cheese"),
        ("Search for Tom and Jerry on Google", "Tom and Jerry"), ("I'd like you to search the web for used cars", "used cars"), ("Google cheap flights for me", "cheap flights"), ("Let's google Italian restaurants in Milan", "Italian restaurants in Milan"),
        ("Search Google for what time it is in Tokyo", "what time it is in Tokyo"), ("Look up train times on the internet, thanks", "train times"), ("Search up black holes on Google", "black holes"),
        ("Would you mind googling cheap flights", "cheap flights"), ("Can you look up a recipe for pancakes on the web", "a recipe for pancakes"),
    ])
    func query(_ utterance: String, _ expected: String) {
        #expect(grammar.webSearch(utterance) == expected)
        #expect(grammar.match(utterance) == nil)
    }

    @Test("no place named, another place, more than a search, or no request", arguments: [
        "Search for cheap flights", "Look up cheap flights", "Look up", "Look up!", "Look it up", "Look it up on Google", "Google it", "Google", "Google that", "Google this", "Search for it on Google", "Search for this word on Google",
        "Search for shoes on Amazon", "Search YouTube for cat videos", "Search for a restaurant on Google Maps", "Search Google Maps for a restaurant", "Search for cat videos on YouTube", "Search my email for the invoice",
        "Google cheap flights and open the first one", "Google Rome and tell me how old it is", "Search for hotels on Google and book one", "Google cheap flights, then compare the prices", "Search for flights online and email them to Sam",
        "Hey Google, what's the weather", "Ok Google, play some music", "Hey Google turn off the lights", "Google, what time is it?", "Google is down", "Google Maps", "Google Chrome", "Google Translate is great", "Google says it's raining",
        "Google just called", "Google has a new phone", "Google and Apple", "Google's new phone", "Google Drive", "Google non funziona", "Google mi ha scritto", "Google dice che piove", "I googled it", "I googled cheap flights", "She always googles everything",
        "Did you google it?", "Don't google it", "Dont google my name", "I found it on Google", "I saw it online", "I bought it online", "Buy it online", "Go online", "Go to Google", "Look at this on Google", "Look for me online", "Never search for that online",
        "Search the house for my keys", "Search everywhere", "Look for my keys", "Look up to him", "Look up from your phone", "Do a search", "Do a Google search", "Search Google", "Search online", "Search for something on Google",
    ])
    func none(_ utterance: String) {
        #expect(grammar.webSearch(utterance) == nil)
        #expect(grammar.match(utterance) == nil)
    }
}

@Suite("English — the end and the beginning of a longer sentence")
struct EnglishClauseTests {
    @Test("a command at the end", arguments: [
        ("I have to go out in an hour, but open Safari", "Safari"), ("It's getting late, so could you open Spotify", "Spotify"), ("My head hurts, but open Notes", "Notes"), ("The weather is awful. Can you open Spotify for me?", "Spotify"),
        ("I'm bored. Open Spotify please.", "Spotify"), ("We're running late, so open Maps", "Maps"), ("I like this song. Pull up Spotify", "Spotify"),
        ("I've got to go, but please open Mail", "Mail"), ("It was a long day. Open Spotify. Thanks!", "Spotify"),
    ])
    func trailing(_ utterance: String, _ app: String) {
        #expect(grammar.match(utterance) == nil)
        #expect(grammar.trailingCommand(utterance) == open(app))
    }

    @Test("something before is asked, reported, quoted or a condition", arguments: [
        "I need to reply to Sam, so open Mail", "Remind me to call Sam. Open Safari", "Tell Sam I'm late, but open Safari", "Don't answer. Open Safari", "Hold on. Open Safari", "Wait, but open Safari", "Can you hear me? Open Safari",
        "She told me she was tired. Open Safari", "He wrote back. Open Mail", "If it rains, so open Safari", "When I'm done. Open Safari", "Not yet. Open Safari", "Later, but open Safari", "What's the time? Open Safari",
        "I have to go to YouTube, so open Safari", "I need a hand, so open Safari", "Play some music. Open Safari", "The report is late, so send it. Open Safari", "Please book a table, but open Safari", "He asked me to open Safari",
    ])
    func noTrailing(_ utterance: String) {
        #expect(grammar.trailingCommand(utterance) == nil)
    }

    @Test("the app that a sentence still being said already needs", arguments: [
        ("Open Firefox and look for", "Firefox"), ("Can you open Slack and see if", "Slack"), ("Open up Safari and go", "Safari"), ("Go to Slack and tell me", "Slack"), ("Switch to Chrome and close", "Google Chrome"),
        ("Check Slack for new messages", "Slack"), ("Can you check on Slack if Sam", "Slack"), ("Look in Slack for the", "Slack"), ("Send a message on WhatsApp to", "WhatsApp"), ("Search on Chrome for", "Google Chrome"),
        ("Could you go to Visual Studio Code and run", "Visual Studio Code"), ("Pull up Spotify and play", "Spotify"), ("Hey, go back to Slack and", "Slack"), ("Open Notes and write", "Notes"), ("Open my calendar and tell me", "Calendar"),
    ])
    func leading(_ sentence: String, _ app: String) {
        #expect(grammar.leadingOpen(sentence) == LeadingOpen(app: app, endsThere: false))
    }

    @Test("no app yet, or not an order", arguments: [
        "Open", "Open the", "Open the door and", "Don't open Firefox and", "If you open Firefox and", "I opened Firefox and", "Firefox is slow and", "Write on Slack that I'm", "Type open Firefox and", "Reply on Slack that",
        "What do you think of Firefox and", "I'm on Slack and", "Check the oven and", "Go to the kitchen and", "Close Slack and open", "Open your book and", "Check my notes for", "Cut me some slack and",
    ])
    func noLeading(_ sentence: String) {
        #expect(grammar.leadingOpen(sentence) == nil)
    }

    @Test("the web, whatever the browser", arguments: [
        ("Go to YouTube and", true), ("Can you go to Amazon and look", true), ("Open YouTube and play", true), ("Go online and find", true), ("Search YouTube for cat", true), ("Check Amazon for a", true), ("Look on Amazon for", true),
        ("Go on the internet and", true), ("Pull up YouTube and", true), ("Go to YouTube", false), ("Go to Slack and", false), ("Don't open YouTube and", false), ("Write on YouTube that", false), ("I saw on YouTube that", false),
        ("Open the email from Amazon and", false), ("Type go to YouTube and", false),
    ])
    func web(_ sentence: String, _ leads: Bool) {
        #expect(grammar.leadsToTheWeb(sentence) == leads)
    }
}

@Suite("English — in the background, and what a plan leaves out")
struct EnglishRoutingTests {
    @Test("no hurry: in the background", arguments: [
        ("In the background, tidy up my downloads", "tidy up my downloads"), ("Take your time and tidy up my downloads.", "tidy up my downloads"), ("No rush, but tidy up my downloads", "tidy up my downloads"),
        ("Take your time, tidy up my downloads", "tidy up my downloads"),
    ])
    func background(_ utterance: String, _ task: String) {
        #expect(Router().route(utterance, snapshot: nil) == .background(task))
    }

    @Test("an ordinary request", arguments: ["Take your time", "No rush", "Tidy up my downloads in the background", "Play music in the background", "Take your time with it", "In the background there is a dog", "In the end it works"])
    func foreground(_ utterance: String) {
        if case .background = Router().route(utterance, snapshot: nil) { Issue.record("\(utterance)") }
    }

    @Test("opening the app was not all", arguments: [
        ("Open Firefox and go to Wikipedia", "Firefox"), ("Can you open YouTube in Firefox", "Firefox"), ("Open a new note in Notes", "Notes"), ("Go to Chrome and look for a flight", "Google Chrome"), ("Play some jazz on Spotify", "Spotify"),
    ])
    func more(_ request: String, _ app: String) { #expect(PlanCheck.asksForMore(than: [app], in: request)) }

    @Test("…or it was", arguments: [
        ("Could you please open up Firefox for me", "Firefox"), ("Go ahead and open the Firefox browser", "Firefox"), ("I'd like you to switch over to Google Chrome", "Google Chrome"), ("Hey OnlySky, bring up my calendar real quick", "Calendar"),
        ("Um, so, let's open Slack now", "Slack"), ("I want you to launch the Spotify app, thank you", "Spotify"), ("Would you mind opening Notes", "Notes"), ("Pull up the calculator would you", "Calculator"),
    ])
    func notMore(_ request: String, _ app: String) { #expect(!PlanCheck.asksForMore(than: [app], in: request)) }

    @Test("a search has a text to write", arguments: [
        ("Search for Sam Carter", true), ("Can you look up black holes", true), ("Google black holes", true), ("Look for the invoice", true), ("Could you find my flight", true), ("Go ahead and search for shoes", true),
        ("Search", false), ("Can you search", false), ("Look up", false), ("Press search", false), ("Look at this", false), ("Open Safari", false),
    ])
    func search(_ request: String, _ asks: Bool) { #expect(PlanCheck.asksToSearch(request) == asks) }

    private static let screen = snapshot(fillerButtons(20) + [
        element(1, "Send"), element(2, "Cancel"), element(3, "OK"), element(4, "Save"), element(5, "Log In"), element(6, "New Tab"), element(7, "General", role: "AXTab"), element(8, "File", role: "AXMenuBarItem"),
        element(9, "Email", role: "AXTextField"), element(10, "Play"), element(11, "Sign up"), element(12, "Terms and Conditions", role: "AXLink"), element(13, "First"), element(14, "Colour"), element(15, "Remember me", role: "AXCheckBox"),
        element(16, "Next"), element(17, "Add to Cart"),
    ])

    @Test("one element by its name", arguments: [
        ("Click Send", 1), ("Click on the Send button", 1), ("Could you click Send?", 1), ("Can you please click on Send for me", 1), ("Go ahead and press the Cancel button", 2), ("Hit Send", 1), ("Hit the Play button", 10), ("Hit play", 10),
        ("Click OK", 3), ("Click okay", 3), ("Press OK please", 3), ("Tap the OK button", 3), ("Choose Save", 4), ("Pick Save", 4), ("Push the Save button", 4), ("Click login", 5), ("Click on log in", 5), ("Click the sign-up button", 11),
        ("Click New Tab", 6), ("Click the General tab", 7), ("Click the File menu", 8), ("Click on the email field", 9), ("Click the e-mail field", 9), ("Click on Terms and Conditions", 12), ("Click color", 14), ("Select the Remember me checkbox", 15),
        ("Um, click Send", 1), ("Now click Send", 1), ("Click where it says Send", 1), ("Click the button that says Send", 1), ("Click the button called Send", 1), ("Would you mind clicking Send", 1), ("I'd like you to click Send", 1),
        ("Click the next button", 16), ("Click add to cart", 17), ("Click on the cancel button please", 2),
    ])
    func clicked(_ utterance: String, _ id: Int) {
        guard case .element(let match) = Router().route(utterance, snapshot: Self.screen) else {
            Issue.record("\(Router().route(utterance, snapshot: Self.screen))")
            return
        }
        #expect(match.element.id == id)
    }

    @Test("left to a model: none, more than one, another click, something more", arguments: [
        "Click", "Click on it", "Click the button", "Click here", "Right click Send", "Right-click on Send", "Double click Send", "Click Send and then Cancel", "Click Send twice", "Click the first button", "Click the first link", "Click the third result",
        "Don't click Send", "Dont click Send", "Click the red button", "Did you click Send", "I clicked Send", "Send", "The Send button is gone", "Hold down Send", "Click through the slides", "Check Send", "Click Sent", "Pick me up", "Hit me", "Press releases",
        "Select a file", "Choose the best one",
    ])
    func noElement(_ utterance: String) {
        #expect(Router().route(utterance, snapshot: Self.screen) == .executor)
    }
}
