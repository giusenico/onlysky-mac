// OnlySkyContract — prompt-ready text of the action DSL.

public enum ActionDSL {
    /// The DSL as it is shown to the models, in English.
    public static let reference: String = """
    Action language. Reply with actions only, one action per line, and nothing else.
    Each line runs as soon as it is complete. #N is an id from the numbered element table.

    press #12            accessibility press on element 12
    click #12            click the centre of element 12
    click 640 360        click screen coordinates x y (vision planner only)
    click 640 360 right  click x y with options: right or middle, double or triple, modifiers such as cmd+shift (vision planner only)
    drag 10 20 to 300 40 press the left button at x1 y1, move to x2 y2 and release; modifiers allowed (vision planner only)
    move 640 360         move the pointer to x y without clicking (vision planner only)
    type #7 "text"       type text into element 7
    type "text"          type text into the focused field
    key cmd+s            keyboard shortcut; modifiers cmd, shift, alt, ctrl, fn joined with +
    scroll down 3        scroll up, down, left or right by n notches
    open "Safari"        launch an app or bring it to the front
    wait 300             wait n milliseconds
    say "done"           speak a short message to the user
    ask "which file?"    ask the user a question and end the turn
    escalate             the element table is not enough; hand over to the vision planner
    done                 the task is complete

    Rules:
    - One action per line.
    - Use only ids that appear in the element table.
    - No markdown, numbering or commentary.
    """
}
