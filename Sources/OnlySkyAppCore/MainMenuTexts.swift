// OnlySkyAppCore — the main menu's titles (it shows only while one of OnlySky's own windows is in front): Apple's own words in each language.
import OnlySkyContract

public enum MainMenuTexts {
    public static var hide: String { tr("Nascondi OnlySky", "Hide OnlySky") }
    public static var quit: String { StatusMenuLabels.quit }
    public static var edit: String { tr("Modifica", "Edit") }
    public static var undo: String { tr("Annulla", "Undo") }
    public static var redo: String { tr("Ripeti", "Redo") }
    public static var cut: String { tr("Taglia", "Cut") }
    public static var copy: String { tr("Copia", "Copy") }
    public static var paste: String { tr("Incolla", "Paste") }
    public static var selectAll: String { tr("Seleziona tutto", "Select All") }
    public static var window: String { tr("Finestra", "Window") }
    public static var close: String { tr("Chiudi", "Close") }
    public static var minimize: String { tr("Contrai", "Minimize") }
}
