-- English strings are the keys; add a table to support another language
local translations = {
    fr = {
        ["Sync complete: %d books\n\nUpdated: %d\nAlready up to date: %d\nNever opened: %d\nNot in Onyx: %d\nErrors: %d"] =
            "Synchro terminée : %d livres\n\nMis à jour : %d\nDéjà à jour : %d\nJamais ouverts : %d\nAbsents d'Onyx : %d\nErreurs : %d",
        ["Onyx sync: %d / %d"] =
            "Synchro Onyx : %d / %d",
        ["No errors recorded."] =
            "Aucune erreur enregistrée.",
        ["Onyx sync log"] =
            "Journal Synchro Onyx",
        ["Automatic sync"] =
            "Synchronisation automatique",
        ["Book synced."] =
            "Livre synchronisé.",
        ["This book is not in the Onyx library."] =
            "Ce livre n'est pas dans la bibliothèque Onyx.",
        ["Failed: see the log."] =
            "Échec : voir le journal.",
        ["Sync this book"] =
            "Synchroniser ce livre",
        ["Copy this book's whole history again"] =
            "Recopier tout l'historique de ce livre",
        ["Sync this folder and its subfolders"] =
            "Synchroniser ce dossier et ses sous-dossiers",
        ["Show the error log"] =
            "Voir le journal des erreurs",
        ["Onyx sync"] =
            "Synchro Onyx",
        ["Send reading progress and reading time to the Onyx library."] =
            "Envoie la progression et le temps de lecture vers la bibliothèque Onyx.",
    },
}

local function translator(language)
    language = language or "en"
    local strings = translations[language] or translations[language:sub(1, 2)] or {}
    return function(text)
        return strings[text] or text
    end
end

return {
    translations = translations,
    translator = translator,
    gettext = translator(G_reader_settings and G_reader_settings:readSetting("language")),
}
