local ADDON, KB = ...

-- Language engine. Each language file fills KB.locales.<code>; KB.L[key] returns
-- the text in the active language, falling back to English and then to the key.

KB.locales = {}
KB.languages = { "en", "es", "pt" }
KB.languageNames = { en = "English", es = "Espanol", pt = "Portugues" }

local current = "en"

KB.L = setmetatable({}, {
    __index = function(_, key)
        local t = KB.locales[current]
        return (t and t[key]) or (KB.locales.en and KB.locales.en[key]) or key
    end,
})

function KB.GetLanguage()
    return current
end

-- Language that matches the game client ("esES"/"esMX" -> es, "ptBR"/"ptPT" -> pt).
function KB.DetectLanguage()
    local loc = GetLocale() or "enUS"
    if loc:find("^es") then return "es" end
    if loc:find("^pt") then return "pt" end
    return "en"
end

-- Reads settings.lang ("auto" or a code) and activates the language.
function KB.ApplyLanguage()
    local pref = BloodTallyDB and BloodTallyDB.settings.lang or "auto"
    local code = (pref == "auto") and KB.DetectLanguage() or pref
    if not KB.locales[code] then code = "en" end
    current = code
end

-- Class name in the game client's language (the game provides these).
function KB.ClassName(classFile)
    local names = LOCALIZED_CLASS_NAMES_MALE
    return (names and names[classFile]) or classFile
end
