-- ============================================================================
-- Guild Ledger: Forever - Locales/LocaleManager.lua
-- Client-Side Localization Engine (i18n) with Metatable Fallback
-- ============================================================================

local ADDON_NAME, GLF = ...

_G["GuildLedgerForever"] = GLF
_G["GLF"] = GLF

GLF.name = ADDON_NAME

GLF.Locales = GLF.Locales or {
    enUS = {},
    huHU = {},
    deDE = {},
}

local activeLocale = "enUS"

function GLF:SetLocale(langCode)
    if GLF.Locales and GLF.Locales[langCode] then
        activeLocale = langCode
        if GLF.db then
            GLF.db.global = GLF.db.global or {}
            GLF.db.global.language = langCode
        end
        if GLF.Emit then
            GLF:Emit("GLF_LOCALE_CHANGED", langCode)
        end
        if GLF.UI and GLF.UI.UpdateAllLocalizedTexts then
            GLF.UI:UpdateAllLocalizedTexts()
        end
    end
end

function GLF:GetLocale()
    return activeLocale
end

-- 3-Tier Metatable Fallback: Active Locale -> enUS Master -> Key String
-- Guarantees to NEVER return nil or empty string (""), always falling back to English and ultimately the key name.
GLF.L = setmetatable({}, {
    __index = function(_, key)
        if not key then return "" end
        local curDict = GLF.Locales and GLF.Locales[activeLocale]
        if curDict and curDict[key] ~= nil and curDict[key] ~= "" then
            return curDict[key]
        end
        local masterDict = GLF.Locales and GLF.Locales.enUS
        if masterDict and masterDict[key] ~= nil and masterDict[key] ~= "" then
            return masterDict[key]
        end
        return tostring(key) -- Fallback directly to the key identifier
    end,
})

-- DevSuite Helper: List missing translations in active or target locale
function GLF:GetMissingLocales(targetLang)
    targetLang = targetLang or "huHU"
    local master = GLF.Locales.enUS or {}
    local target = GLF.Locales[targetLang] or {}
    local missing = {}

    for k in pairs(master) do
        if target[k] == nil or target[k] == "" then
            table.insert(missing, k)
        end
    end
    table.sort(missing)
    return missing
end
