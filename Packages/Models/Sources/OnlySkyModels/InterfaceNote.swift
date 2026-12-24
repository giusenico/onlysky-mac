// OnlySkyModels — the language of OnlySky's interface, as the models are told.
//
// They answer in the language of the owner's last words, and in the interface's when those do not tell it (a name, one
// word). The system prompts are cached and the same for everyone: they say that the interface is in Italian unless the
// message says another language, and only then does this line go into it. So an Italian owner's requests stay as they were.
import OnlySkyContract

enum InterfaceNote {
    static var line: String? { AppLanguage.current == .italian ? nil : "OnlySky's interface is in English." }
}
