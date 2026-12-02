-- ============================================================================
-- Guild Ledger: Forever - UI/Theme.lua
-- Polestar-Inspired Clean Dark-Slate Visual Design System & Color Tokens
-- ============================================================================

local _, GLF = ...

local Theme = {
    -- Core Background & Surface Colors (R, G, B, A)
    bgMain         = { 0.07, 0.08, 0.11, 0.96 }, -- Deep Polestar Slate (#12141C)
    bgSidebar      = { 0.05, 0.06, 0.08, 0.98 }, -- Darker Navigation Sidebar (#0D0F14)
    bgCard         = { 0.11, 0.13, 0.17, 0.92 }, -- Elevated Card Surface (#1C212B)
    bgCardHover    = { 0.15, 0.18, 0.23, 0.95 }, -- Highlighted Row / Card (#262E3B)
    bgHeader       = { 0.09, 0.10, 0.14, 0.98 }, -- Top Header Bar
    bgInput        = { 0.04, 0.05, 0.07, 0.95 }, -- Input Field Well

    -- Borders & Dividers
    borderSubtle     = { 0.19, 0.22, 0.28, 0.90 }, -- Clean 1px Slate Border
    borderGold       = { 0.62, 0.50, 0.22, 0.80 }, -- Muted Metallic Amber/Gold Accent (Non-harsh)
    borderGoldBright = { 0.90, 0.72, 0.26, 0.90 }, -- High-contrast Gold Highlight
    borderCyan       = { 0.30, 0.75, 0.95, 0.85 }, -- Polestar Cyan Highlight

    -- Accent & Status Colors
    accentGold     = { 0.90, 0.72, 0.26, 1.00 }, -- #E5B842
    accentCyan     = { 0.40, 0.80, 1.00, 1.00 }, -- #66CCFF
    statusGreen    = { 0.22, 0.82, 0.46, 1.00 }, -- Fresh / Online / Ready
    statusYellow   = { 0.95, 0.75, 0.20, 1.00 }, -- Partial Lockout / Claimed
    statusRed      = { 0.92, 0.28, 0.28, 1.00 }, -- Full Lockout / Missing Key
    textPrimary    = { 0.94, 0.95, 0.98, 1.00 },
    textSecondary  = { 0.62, 0.66, 0.74, 1.00 },
    textMuted      = { 0.44, 0.48, 0.55, 1.00 },
    textDisabled   = { 0.45, 0.48, 0.54, 0.70 },

    -- Standard Class Hex Colors
    classHex = {
        WARRIOR = "C79C6E",
        PALADIN = "F58CBA",
        HUNTER  = "ABD473",
        ROGUE   = "FFF569",
        PRIEST  = "FFFFFF",
        SHAMAN  = "0070DE",
        MAGE    = "40C7EB",
        WARLOCK = "8787ED",
        DRUID   = "FF7D0A",
    },
    gold = { 0.90, 0.72, 0.26, 1.00 },
    fontPath = "Interface\\AddOns\\GuildLedgerForever\\Media\\Fonts\\GLF_Font.ttf",
}

GLF.UI.Theme = Theme

-- ============================================================================
-- Cold-Boot Font Pre-warming (C++ Glyph Atlas Pre-rasterization)
-- Creates a hidden 1x1 dummy FontString on UIParent (alpha=0) to force the WoW
-- client C++ engine to parse GLF_Font.ttf and load Hungarian glyphs into GPU cache.
-- ============================================================================
local function PrewarmGLFFont()
    local parent = UIParent or (WorldFrame or nil)
    local dummy = nil
    if parent and parent.CreateFontString then
        dummy = parent:CreateFontString(nil, "BACKGROUND")
    else
        local dummyFrame = CreateFrame("Frame", "GLF_FontPrewarmFrame", UIParent)
        dummyFrame:SetSize(1, 1)
        dummy = dummyFrame:CreateFontString(nil, "BACKGROUND")
    end
    if dummy then
        dummy:SetSize(1, 1)
        dummy:SetPoint("BOTTOMLEFT", parent or UIParent, "BOTTOMLEFT", -10, -10)
        dummy:SetAlpha(0)
        dummy:SetFont(Theme.fontPath, 11, "")
        dummy:SetText("AaÁáEeÉéIiÍíOoÓóÖöŐőUuÚúÜüŰű0123456789")
        Theme._prewarmDummy = dummy
    end
end
pcall(PrewarmGLFFont)

local prewarmEvFrame = CreateFrame("Frame")
prewarmEvFrame:RegisterEvent("PLAYER_LOGIN")
prewarmEvFrame:SetScript("OnEvent", function(self)
    pcall(PrewarmGLFFont)
    self:UnregisterAllEvents()
end)

-- Applies our bundled Unicode Friz Quadrata font (supports Hungarian: ő, ű, á, é, etc.)
function Theme:ApplyFont(fs, sizeOverride, flagsOverride)
    if not fs or not fs.SetFont then return end
    local oldText = (fs.GetText and fs:GetText())
    local _, s, f = fs:GetFont()
    local finalSize = sizeOverride
    if not finalSize or finalSize <= 0 then
        if s and type(s) == "number" and s >= 8 then
            finalSize = s
        else
            finalSize = 11
        end
    end
    local finalFlags = flagsOverride or (f and type(f) == "string" and f) or ""
    local ok = fs:SetFont(self.fontPath, finalSize, finalFlags)
    if not ok then
        fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", finalSize, finalFlags)
    end
    if oldText and oldText ~= "" and fs.SetText then
        fs:SetText("")
        fs:SetText(oldText)
    end
end

-- Recursively scans all FontStrings and EditBoxes in a frame hierarchy and applies GLF_Font.ttf
-- Ensures 100% of Hungarian accented characters (ő, ű, á, é, í, ó, ú) render cleanly without boxes!
function Theme:ApplyFontToHierarchy(rootFrame)
    if not rootFrame then return end
    local fontPath = self.fontPath
    local function applyRecursive(f)
        if not f then return end
        if f.GetObjectType and f:GetObjectType() == "EditBox" and f.SetFont then
            local oldText = (f.GetText and f:GetText())
            local curFont, s, flags = f:GetFont()
            local size = (s and type(s) == "number" and s >= 8) and s or 12
            local fl = (flags and type(flags) == "string") and flags or ""
            if not curFont or string.lower(curFont) ~= string.lower(fontPath) then
                local ok = f:SetFont(fontPath, size, fl)
                if not ok then
                    f:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, fl)
                end
                if oldText and oldText ~= "" and f.SetText then
                    f:SetText("")
                    f:SetText(oldText)
                end
            end
        end
        if f.GetRegions then
            local regions = { f:GetRegions() }
            for i = 1, #regions do
                local r = regions[i]
                if r and r.GetObjectType and r:GetObjectType() == "FontString" and r.SetFont then
                    local oldText = (r.GetText and r:GetText())
                    local curFont, s, flags = r:GetFont()
                    local size = (s and type(s) == "number" and s >= 8) and s or 11
                    local fl = (flags and type(flags) == "string") and flags or ""
                    if not curFont or string.lower(curFont) ~= string.lower(fontPath) then
                        local ok = r:SetFont(fontPath, size, fl)
                        if not ok then
                            r:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, fl)
                        end
                        if oldText and oldText ~= "" and r.SetText then
                            r:SetText("")
                            r:SetText(oldText)
                        end
                    end
                end
            end
        end
        if f.GetChildren then
            local children = { f:GetChildren() }
            for i = 1, #children do
                applyRecursive(children[i])
            end
        end
    end
    applyRecursive(rootFrame)
end

-- Helper to check if a frame belongs to GuildLedger to prevent tainting external UI
local function IsGLFFrame(f)
    if not f then return false end
    if f._glfFrame or f._glfPin or f._glfBtn or f._glfCard or f._glfBg then return true end
    local name = f.GetName and f:GetName()
    if name and (string.find(name, "GLF") or string.find(name, "GuildLedger")) then
        return true
    end
    local p = f.GetParent and f:GetParent()
    local depth = 0
    while p and depth < 6 do
        if p._glfFrame or p._glfCard or p._glfBg then return true end
        local pName = p.GetName and p:GetName()
        if pName and (string.find(pName, "GLF") or string.find(pName, "GuildLedger")) then
            return true
        end
        p = p.GetParent and p:GetParent()
        depth = depth + 1
    end
    return false
end

-- Applies GLF_Font.ttf to all active lines of a GameTooltip (fixing Hungarian ő, ű glyphs)
-- ONLY when opened by a GuildLedger UI frame, completely avoiding taint on Blizzard UI!
function Theme:ApplyFontToTooltip(tip)
    if not tip then return end
    if InCombatLockdown and InCombatLockdown() then return end

    -- STRICT TAINT PROTECTION: Never touch GameTooltip lines unless the owner is explicitly a GLF frame!
    local owner = tip.GetOwner and tip:GetOwner()
    if not owner or not IsGLFFrame(owner) then
        return
    end

    local fontPath = self.fontPath
    local tipName = tip.GetName and tip:GetName()
    if not tipName then return end

    local numLines = (tip.NumLines and tip:NumLines()) or 30
    for i = 1, numLines do
        local left = _G[tipName .. "TextLeft" .. i]
        local right = _G[tipName .. "TextRight" .. i]
        if left and left.SetFont then
            local curFont, s, flags = left:GetFont()
            local size = (s and type(s) == "number" and s >= 8) and s or 11
            local fl = (flags and type(flags) == "string") and flags or ""
            if not curFont or string.lower(curFont) ~= string.lower(fontPath) then
                local ok = left:SetFont(fontPath, size, fl)
                if not ok then left:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, fl) end
            end
        end
        if right and right.SetFont then
            local curFont, s, flags = right:GetFont()
            local size = (s and type(s) == "number" and s >= 8) and s or 11
            local fl = (flags and type(flags) == "string") and flags or ""
            if not curFont or string.lower(curFont) ~= string.lower(fontPath) then
                local ok = right:SetFont(fontPath, size, fl)
                if not ok then right:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", size, fl) end
            end
        end
    end
end

-- Hook GameTooltip safely without mutating Blizzard's global FontObjects or writing fields onto GameTooltip
local gameTooltipHooked = false
local function InitTooltipFonts()
    if GameTooltip and hooksecurefunc and not gameTooltipHooked then
        gameTooltipHooked = true
        hooksecurefunc(GameTooltip, "Show", function(self)
            if InCombatLockdown and InCombatLockdown() then return end
            if Theme and Theme.ApplyFontToTooltip then
                pcall(function() Theme:ApplyFontToTooltip(self) end)
            end
        end)
    end
end
pcall(InitTooltipFonts)

-- Applies a flat, modern Polestar-style 1px bordered panel using Solid Color Textures
-- (Works reliably across 16001 Mainline without requiring BackdropTemplateMixin)
function Theme:ApplyPanelStyle(frame, bgColor, borderColor)
    bgColor = bgColor or self.bgCard
    borderColor = borderColor or self.borderSubtle

    if not frame._glfBg then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
        bg:SetAllPoints(frame)
        frame._glfBg = bg

        local top = frame:CreateTexture(nil, "BORDER")
        top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        top:SetHeight(1)

        local bottom = frame:CreateTexture(nil, "BORDER")
        bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        bottom:SetHeight(1)

        local left = frame:CreateTexture(nil, "BORDER")
        left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
        left:SetWidth(1)

        local right = frame:CreateTexture(nil, "BORDER")
        right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
        right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        right:SetWidth(1)

        frame._glfBorders = { top, bottom, left, right }
    end

    frame._glfBg:SetColorTexture(unpack(bgColor))
    for _, b in ipairs(frame._glfBorders) do
        b:SetColorTexture(unpack(borderColor))
    end
end

function Theme:ColorizeClass(name, classFile)
    local hex = self.classHex[classFile or ""] or "E2E8F0"
    return "|cff" .. hex .. tostring(name or "Unknown") .. "|r"
end

function Theme:FormatRoleBadge(role)
    if role == "TANK" then
        return "|cff66CCFF[TANK]|r"
    elseif role == "HEALER" then
        return "|cff38D975[HEAL]|r"
    elseif role == "MELEE" then
        return "|cffF56565[MDPS]|r"
    elseif role == "RANGED" then
        return "|cffF6AD55[RDPS]|r"
    else
        return "|cffF56565[DPS]|r"
    end
end
