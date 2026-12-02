-- ============================================================================
-- Guild Ledger: Forever - UI/Views/OnboardingWizard.lua
-- First-Time Character Onboarding Wizard & Guild-Required Detection
-- Modern 4-Step Interactive Flow (1. Welcome & Lang, 2. Role, 3. Sync, 4. Finish)
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

local Onboarding = {
    currentStep = 1,
    selectedRole = nil, -- "MAIN" or "ALT"
    enteredMainName = nil,
    stepTabs = {},
}
GLF.UI.Onboarding = Onboarding

-- ============================================================================
-- 3-Step Intelligent Main Resolution (Alt Side)
-- 1. Explicit Main (Player configured for guild)
-- 2. Inferred Main (Exactly 1 account character in guild -> isInferredMain = true)
-- 3. Fallback (Highest level character in guild)
-- ============================================================================
function GLF:ResolveMainForGuild(guildName, realm)
    if not guildName or guildName == "" then return nil, false end
    realm = (realm and realm ~= "" and realm ~= "Unknown") and realm or self:GetCleanRealmName()
    local guildKey = guildName .. "-" .. realm

    -- 1. Explicit Main
    if self.db and self.db.accountMain then
        local explicit = self.db.accountMain[guildKey] or self.db.accountMain[realm .. "-" .. guildName] or self.db.accountMain[guildName]
        if explicit and explicit ~= "" then
            local mName = (self.CanonicalMemberName and self:CanonicalMemberName(explicit)) or explicit
            return mName, false
        end
    end
    if self.GetGuildDB then
        local gdb = self:GetGuildDB()
        if gdb and gdb.profile and gdb.profile.mainCharacter and gdb.profile.mainCharacter ~= "" then
            local mName = (self.CanonicalMemberName and self:CanonicalMemberName(gdb.profile.mainCharacter)) or gdb.profile.mainCharacter
            return mName, false
        end
    end
    if self.db and self.db.accountGuilds and self.db.accountGuilds[guildKey] then
        local gData = self.db.accountGuilds[guildKey]
        if gData.mainName and gData.mainName ~= "" then
            local mName = (self.CanonicalMemberName and self:CanonicalMemberName(gData.mainName)) or gData.mainName
            return mName, false
        end
    end

    -- 2. Count account characters belonging to this guild
    local inGuildChars = {}
    local myShort = self:GetPlayerShortName()
    if self.db and self.db.accountCharacters then
        for cName, cData in pairs(self.db.accountCharacters) do
            if cData and type(cData) == "table" and cData.guildName == guildName then
                local cRealm = cData.realm or realm
                if cRealm == realm or self:IsSameRuleset(cRealm, realm) then
                    local short = self:ShortName(cName)
                    if not self:IsSamePlayer(short, myShort) then
                        table.insert(inGuildChars, {
                            name = cName,
                            level = tonumber(cData.level) or 1,
                            class = cData.class or "WARRIOR",
                        })
                    end
                end
            end
        end
    end

    -- Step 2: Exactly 1 character in this guild -> Inferred Main
    if #inGuildChars == 1 then
        return inGuildChars[1].name, true
    end

    -- Step 3: 2+ characters without explicit main -> Fallback to highest level
    if #inGuildChars > 1 then
        table.sort(inGuildChars, function(a, b) return a.level > b.level end)
        return inGuildChars[1].name, true
    end

    return nil, false
end

-- ============================================================================
-- Officer Verified Presence Check
-- ============================================================================
function GLF:IsOfficerVerifiedOnline(name)
    if not name or name == "" then return false end
    local clean = self:ShortName(name)
    if self.verifiedOfficers and self.verifiedOfficers[clean] and (GetTime() - self.verifiedOfficers[clean]) < 120 then
        return true
    end
    if self.IsPlayerOnline and self:IsPlayerOnline(name) then
        return true
    end
    return false
end

-- ============================================================================
-- Global Officer Invite Request Cooldown (30-45s)
-- ============================================================================
GLF.inviteCooldownEnd = 0
local cooldownTicker = nil

function GLF:TriggerOfficerInviteCooldown(duration)
    self.inviteCooldownEnd = GetTime() + (duration or 30)
    self:UpdateOfficerCooldownButtons()
    if not cooldownTicker then
        cooldownTicker = C_Timer.NewTicker(1, function()
            local remaining = math.ceil((GLF.inviteCooldownEnd or 0) - GetTime())
            if remaining <= 0 then
                if cooldownTicker then
                    cooldownTicker:Cancel()
                    cooldownTicker = nil
                end
                GLF:UpdateOfficerCooldownButtons()
            else
                GLF:UpdateOfficerCooldownButtons()
            end
        end)
    end
end

function GLF:UpdateOfficerCooldownButtons()
    local f = self.UI and self.UI.guildReqFrame
    if not f or not f.guildCards then return end
    local remaining = math.ceil((self.inviteCooldownEnd or 0) - GetTime())
    local inCooldown = remaining > 0

    local L = self.L
    for _, card in ipairs(f.guildCards) do
        if card:IsShown() and card.memberButtons then
            for _, btn in ipairs(card.memberButtons) do
                if btn:IsShown() then
                    if inCooldown then
                        btn:SetEnabledState(false)
                        btn:SetText(string.format(L["GUILD_REQ_SENT_COOLDOWN"] or "Kérelem elküldve... [%ds]", remaining))
                    else
                        btn:SetEnabledState(true)
                        if btn.originalLabel then
                            btn:SetText(btn.originalLabel)
                        end
                    end
                end
            end
        end
    end
end

-- ============================================================================
-- 1. Helper: Detect Candidate Guilds on Current Ruleset
-- ============================================================================
local HORDE_RACES = {
    Orc = true,
    Scourge = true,
    Undead = true,
    Tauren = true,
    Troll = true,
    BloodElf = true,
    Goblin = true,
}

local ALLIANCE_RACES = {
    Human = true,
    Dwarf = true,
    NightElf = true,
    Gnome = true,
    Draenei = true,
    Worgen = true,
}

function GLF:GetDetectedGuildsList()
    local myShort = self:GetPlayerShortName() or "Character"
    local myFaction = (UnitFactionGroup and UnitFactionGroup("player")) or "Alliance"
    local currentRealm = (self.GetCleanRealmName and self:GetCleanRealmName()) or GetRealmName()
    if not currentRealm or currentRealm == "" then
        currentRealm = (GetNormalizedRealmName and GetNormalizedRealmName())
    end
    if not currentRealm or currentRealm == "" then
        if self.db and self.db.accountCharacters and self.db.accountCharacters[myShort] then
            currentRealm = self.db.accountCharacters[myShort].realm
        end
    end
    if not currentRealm or currentRealm == "" then
        if self.db and self.db.accountGuilds then
            for _, g in pairs(self.db.accountGuilds) do
                if g and g.realm and g.realm ~= "" then
                    currentRealm = g.realm
                    break
                end
            end
        end
    end
    if not currentRealm or currentRealm == "" then
        local _, rName = self:GetRuleset()
        currentRealm = rName or "Normal"
    end

    local detectedGuilds = {}

    local function RegisterCandidateGuild(gName, rName, mainCandidate, invitersCandidate, guildFaction)
        if not gName or type(gName) ~= "string" or gName == "" or gName == "Pending-LocalGuild" or gName == "Solo-LocalGuild" or gName == "LocalGuild" then
            return
        end
        rName = (rName and type(rName) == "string" and rName ~= "" and rName ~= "Unknown") and rName or currentRealm
        if not rName or rName == "" or rName == "Unknown" then
            rName = currentRealm
        end
        if not self:IsSameRuleset(rName, currentRealm) then
            return
        end

        -- Faction filter: Never offer or suggest an opposite-faction guild to an unguilded character!
        if not guildFaction then
            if self.db and self.db.accountGuilds then
                local gKey1 = gName .. "-" .. rName
                local gKey2 = rName .. "-" .. gName
                local ag = self.db.accountGuilds[gKey1] or self.db.accountGuilds[gKey2] or self.db.accountGuilds[gName]
                if ag and ag.faction then
                    guildFaction = ag.faction
                end
            end
        end
        if not guildFaction and mainCandidate and self.db and self.db.accountCharacters then
            local mainInfo = self.db.accountCharacters[mainCandidate]
            if mainInfo then
                if mainInfo.faction then
                    guildFaction = mainInfo.faction
                elseif mainInfo.race then
                    if HORDE_RACES[mainInfo.race] then guildFaction = "Horde"
                    elseif ALLIANCE_RACES[mainInfo.race] then guildFaction = "Alliance" end
                end
            end
        end
        if not guildFaction and self.db and self.db.accountCharacters then
            for _, cInfo in pairs(self.db.accountCharacters) do
                if cInfo and cInfo.guildName == gName then
                    if cInfo.faction then
                        guildFaction = cInfo.faction
                        break
                    elseif cInfo.race then
                        if HORDE_RACES[cInfo.race] then guildFaction = "Horde"; break
                        elseif ALLIANCE_RACES[cInfo.race] then guildFaction = "Alliance"; break end
                    end
                end
            end
        end
        if not guildFaction and invitersCandidate and type(invitersCandidate) == "table" then
            for _, inviterData in pairs(invitersCandidate) do
                if type(inviterData) == "table" then
                    if inviterData.faction then
                        guildFaction = inviterData.faction
                        break
                    elseif inviterData.race then
                        if HORDE_RACES[inviterData.race] then guildFaction = "Horde"; break
                        elseif ALLIANCE_RACES[inviterData.race] then guildFaction = "Alliance"; break end
                    end
                end
            end
        end

        if guildFaction and myFaction and guildFaction ~= myFaction then
            return
        end

        local existing = detectedGuilds[gName]
        if not existing then
            existing = {
                guildName = gName,
                realm = rName,
                faction = guildFaction,
                mainName = nil,
                inviters = {},
            }
            detectedGuilds[gName] = existing
        end

        if rName and rName ~= "" and rName ~= "Unknown" and (not existing.realm or existing.realm == "" or existing.realm == "Unknown") then
            existing.realm = rName
        end

        if guildFaction and not existing.faction then
            existing.faction = guildFaction
        end

        if mainCandidate and mainCandidate ~= "" and not existing.mainName then
            existing.mainName = mainCandidate
        end

        if invitersCandidate and type(invitersCandidate) == "table" then
            for cName, m in pairs(invitersCandidate) do
                if cName and type(cName) == "string" and m and type(m) == "table" then
                    local cShort = self:ShortName(cName)
                    local isSelf = self:IsSamePlayer(cShort, myShort)
                    if not isSelf and self.Modules and self.Modules.AltManager and self.Modules.AltManager.IsMyAccountCharacter then
                        isSelf = self.Modules.AltManager:IsMyAccountCharacter(cShort)
                    end
                    if not isSelf and not existing.inviters[cShort] then
                        existing.inviters[cShort] = m
                    end
                end
            end
        end
    end

    -- 1. Scan primary accountGuilds
    if self.db and self.db.accountGuilds then
        for gKey, gData in pairs(self.db.accountGuilds) do
            if gData and type(gData) == "table" and gData.guildName and type(gData.guildName) == "string" and gData.guildName ~= "" then
                local r = (gData.realm and type(gData.realm) == "string" and gData.realm ~= "" and gData.realm ~= "Unknown") and gData.realm or currentRealm
                RegisterCandidateGuild(gData.guildName, r, gData.mainName, gData.inviters, gData.faction)
            end
        end
    end

    -- 2. Scan accountCharacters as fallback
    if self.db and self.db.accountCharacters then
        for charName, info in pairs(self.db.accountCharacters) do
            if info and type(info) == "table" and info.guildName and type(info.guildName) == "string" and info.guildName ~= "" and info.guildName ~= "Pending-LocalGuild" and info.guildName ~= "Solo-LocalGuild" then
                local r = (info.realm and type(info.realm) == "string" and info.realm ~= "" and info.realm ~= "Unknown") and info.realm or currentRealm
                local mainForG = nil
                if self.db.accountMain then
                    mainForG = self.db.accountMain[info.guildName .. "-" .. r] or self.db.accountMain[r .. "-" .. info.guildName] or self.db.accountMain[info.guildName]
                end
                local charFaction = info.faction
                if not charFaction and info.race then
                    if HORDE_RACES[info.race] then charFaction = "Horde"
                    elseif ALLIANCE_RACES[info.race] then charFaction = "Alliance" end
                end
                RegisterCandidateGuild(info.guildName, r, mainForG, nil, charFaction)
            end
        end
    end

    -- 3. Scan known guild databases in SavedVariables
    if self.db and self.db.guilds then
        for gKey, gdb in pairs(self.db.guilds) do
            if gKey and type(gKey) == "string" and not string.find(gKey, "Solo%-") and not string.find(gKey, "Pending%-") then
                local cleanG = string.match(gKey, "%-(.+)$") or gKey
                if cleanG and cleanG ~= "" and cleanG ~= "LocalGuild" and cleanG ~= "Solo-LocalGuild" and cleanG ~= "Pending-LocalGuild" then
                    local mainForG = self.db.accountMain and (self.db.accountMain[cleanG .. "-" .. currentRealm] or self.db.accountMain[currentRealm .. "-" .. cleanG] or self.db.accountMain[gKey] or self.db.accountMain[cleanG])
                    local gdbFaction = (type(gdb) == "table" and gdb.faction) or nil
                    RegisterCandidateGuild(cleanG, currentRealm, mainForG, gdb and type(gdb) == "table" and gdb.inviteCapableMembers, gdbFaction)
                end
            end
        end
    end

    local guildList = {}
    for _, dg in pairs(detectedGuilds) do
        table.insert(guildList, dg)
    end
    table.sort(guildList, function(a, b) return a.guildName < b.guildName end)

    return guildList, currentRealm
end

-- ============================================================================
-- 2. Unguilded Alt Detection Floating Toast Banner (Login)
-- ============================================================================
function GLF.UI:ShowUnguildedAltToast()
    if IsInGuild() then return end
    local myShort = GLF:GetPlayerShortName()
    if not myShort or myShort == "" or myShort == "Unknown" then return end

    GLF.db = GLF.db or {}
    GLF.db.dismissedAltToast = GLF.db.dismissedAltToast or {}
    if GLF.db.dismissedAltToast[myShort] then return end

    local guildList, currentRealm = GLF:GetDetectedGuildsList()
    if not guildList or #guildList == 0 then return end

    if GLF.PingKnownOfficers then
        GLF:PingKnownOfficers(false)
    end

    local toast = self.unguildedAltToast
    if not toast then
        toast = CreateFrame("Button", "GLF_UnguildedAltToast", UIParent)
        toast:SetSize(360, 72)
        toast:SetPoint("TOP", UIParent, "TOP", 0, -65)
        toast:SetFrameStrata("TOOLTIP")
        toast:SetClampedToScreen(true)
        toast:EnableMouse(true)
        toast:SetMovable(true)
        toast:RegisterForDrag("LeftButton")
        toast:SetScript("OnDragStart", toast.StartMoving)
        toast:SetScript("OnDragStop", toast.StopMovingOrSizing)
        Theme:ApplyPanelStyle(toast, { 0.08, 0.12, 0.18, 0.96 }, Theme.borderGold)

        local icon = toast:CreateTexture(nil, "ARTWORK")
        icon:SetSize(36, 36)
        icon:SetPoint("LEFT", toast, "LEFT", 12, 0)
        icon:SetTexture("Interface\\Icons\\INV_Crown_02")
        toast.icon = icon

        local iconBorder = toast:CreateTexture(nil, "OVERLAY")
        iconBorder:SetSize(38, 38)
        iconBorder:SetPoint("CENTER", icon, "CENTER", 0, 0)
        local gc = Theme.accentGold or Theme.borderGold or { 0.90, 0.72, 0.26 }
        iconBorder:SetColorTexture(gc[1], gc[2], gc[3], 0.35)

        local closeBtn = CreateFrame("Button", nil, toast)
        closeBtn:SetSize(22, 22)
        closeBtn:SetPoint("TOPRIGHT", toast, "TOPRIGHT", -4, -4)
        local closeText = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        closeText:SetPoint("CENTER")
        closeText:SetText("|cffA0AEC0x|r")
        closeBtn:SetScript("OnEnter", function() closeText:SetText("|cffFFFFFFx|r") end)
        closeBtn:SetScript("OnLeave", function() closeText:SetText("|cffA0AEC0x|r") end)
        closeBtn:SetScript("OnClick", function()
            toast:Hide()
            local sName = GLF:GetPlayerShortName()
            GLF.db.dismissedAltToast = GLF.db.dismissedAltToast or {}
            GLF.db.dismissedAltToast[sName] = true
        end)

        local title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        Theme:ApplyFont(title, 12)
        title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, -2)
        title:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
        title:SetJustifyH("LEFT")
        title:SetTextColor(Theme.gold[1], Theme.gold[2], Theme.gold[3], 1.0)
        toast.title = title

        local body = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(body, 11)
        body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
        body:SetPoint("BOTTOMRIGHT", toast, "BOTTOMRIGHT", -14, 8)
        body:SetJustifyH("LEFT")
        body:SetJustifyV("TOP")
        body:SetTextColor(Theme.textPrimary[1], Theme.textPrimary[2], Theme.textPrimary[3], 1.0)
        toast.body = body

        toast:SetScript("OnClick", function()
            toast:Hide()
            GLF.UI:ShowGuildRequiredPopup()
        end)

        self.unguildedAltToast = toast
    end

    local L = GLF.L
    toast.title:SetText(L["ALT_TOAST_TITLE"] or "Klán nélküli alt észlelve")
    toast.body:SetText(L["ALT_TOAST_BODY"] or "Úgy tünik, ez egy alt karaktered. Kattints ide a klánmeghívóhoz és a Main karakteredhez való csatoláshoz.")
    toast:Show()
    toast:Raise()
end

-- ============================================================================
-- 2. Guild Required & Multi-Guild Alt Invite Requester Popup
-- ============================================================================
function GLF.UI:ShowGuildRequiredPopup()
    local f = self.guildReqFrame
    if not f then
        f = CreateFrame("Frame", "GLFGuildRequiredFrame", UIParent)
        f:SetSize(540, 490)
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        f:SetFrameStrata("DIALOG")
        f:SetFrameLevel(100)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        Theme:ApplyPanelStyle(f, Theme.bgMain, Theme.borderGold)
        tinsert(UISpecialFrames, "GLFGuildRequiredFrame")
        self.guildReqFrame = f

        -- Header Bar
        local hdr = CreateFrame("Frame", nil, f)
        hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
        hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
        hdr:SetHeight(38)
        Theme:ApplyPanelStyle(hdr, { 0.08, 0.09, 0.12, 0.98 }, Theme.borderSubtle)
        f.hdr = hdr

        local hIcon = hdr:CreateTexture(nil, "ARTWORK")
        hIcon:SetSize(20, 20)
        hIcon:SetPoint("LEFT", hdr, "LEFT", 12, 0)
        hIcon:SetTexture("Interface\\Icons\\INV_Crown_02")
        f.hdrIcon = hIcon

        local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        title:SetPoint("LEFT", hIcon, "RIGHT", 8, 0)
        f.hdrTitle = title

        -- Close Button (X)
        local closeBtn = Widgets:CreateButton(hdr, "X", 26, 22, function() f:Hide() end)
        closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

        -- Quick Language Toggle Pill in Header (Next to X)
        local langBtn = CreateFrame("Button", nil, hdr)
        langBtn:SetSize(90, 22)
        langBtn:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
        Theme:ApplyPanelStyle(langBtn, Theme.bgCard, Theme.borderCyan)
        local langBtnTxt = langBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        langBtnTxt:SetPoint("CENTER", langBtn, "CENTER", 0, 0)
        langBtn.text = langBtnTxt
        f.langBtn = langBtn

        langBtn:SetScript("OnClick", function()
            local cur = GLF:GetLocale()
            local nextLoc = (cur == "huHU") and "deDE" or ((cur == "deDE") and "enUS" or "huHU")
            GLF:SetLocale(nextLoc)
            GLF.UI:ShowGuildRequiredPopup()
        end)

        -- Description banner at top
        local desc = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        desc:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 16, -12)
        desc:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -16, -12)
        desc:SetJustifyH("LEFT")
        Theme:ApplyFont(desc, 12)
        f.descText = desc

        -- First-Time Language Choice Box (Shown only if 0 guilds detected)
        local langChoiceBox = CreateFrame("Frame", nil, f)
        langChoiceBox:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -10)
        langChoiceBox:SetPoint("TOPRIGHT", desc, "BOTTOMRIGHT", 0, -10)
        langChoiceBox:SetHeight(76)
        Theme:ApplyPanelStyle(langChoiceBox, Theme.bgCard, Theme.borderSubtle)
        f.langChoiceBox = langChoiceBox

        local lcTitle = langChoiceBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lcTitle:SetPoint("TOPLEFT", langChoiceBox, "TOPLEFT", 14, -10)
        langChoiceBox.title = lcTitle

        local lcBtnHU = CreateFrame("Button", nil, langChoiceBox)
        lcBtnHU:SetSize(140, 34)
        lcBtnHU:SetPoint("TOPLEFT", lcTitle, "BOTTOMLEFT", 0, -6)
        Theme:ApplyPanelStyle(lcBtnHU, Theme.bgInput, Theme.borderSubtle)
        local lcHuTxt = lcBtnHU:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        lcHuTxt:SetPoint("CENTER", lcBtnHU, "CENTER", 0, 0)
        lcBtnHU.text = lcHuTxt
        langChoiceBox.btnHU = lcBtnHU

        lcBtnHU:SetScript("OnClick", function()
            GLF:SetLocale("huHU")
            GLF.UI:ShowGuildRequiredPopup()
        end)

        local lcBtnEN = CreateFrame("Button", nil, langChoiceBox)
        lcBtnEN:SetSize(140, 34)
        lcBtnEN:SetPoint("LEFT", lcBtnHU, "RIGHT", 10, 0)
        Theme:ApplyPanelStyle(lcBtnEN, Theme.bgInput, Theme.borderSubtle)
        local lcEnTxt = lcBtnEN:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        lcEnTxt:SetPoint("CENTER", lcBtnEN, "CENTER", 0, 0)
        lcBtnEN.text = lcEnTxt
        langChoiceBox.btnEN = lcBtnEN

        lcBtnEN:SetScript("OnClick", function()
            GLF:SetLocale("enUS")
            GLF.UI:ShowGuildRequiredPopup()
        end)

        local lcBtnDE = CreateFrame("Button", nil, langChoiceBox)
        lcBtnDE:SetSize(140, 34)
        lcBtnDE:SetPoint("LEFT", lcBtnEN, "RIGHT", 10, 0)
        Theme:ApplyPanelStyle(lcBtnDE, Theme.bgInput, Theme.borderSubtle)
        local lcDeTxt = lcBtnDE:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        lcDeTxt:SetPoint("CENTER", lcBtnDE, "CENTER", 0, 0)
        lcBtnDE.text = lcDeTxt
        langChoiceBox.btnDE = lcBtnDE

        lcBtnDE:SetScript("OnClick", function()
            GLF:SetLocale("deDE")
            GLF.UI:ShowGuildRequiredPopup()
        end)

        -- Scrollable Canvas for Multi-Guild Cards
        local canvas = Widgets:CreateScrollCanvas(f, 508, 330)
        canvas:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", -2, -10)
        f.scrollCanvas = canvas

        -- Bottom Bar Dismiss Button
        local dismissBtn = Widgets:CreateButton(f, "Bezárás", 110, 26, function() f:Hide() end)
        dismissBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 12)
        f.dismissBtn = dismissBtn
    end

    local L = GLF.L
    local myShort = GLF:GetPlayerShortName() or "Character"
    local guildList, currentRealm = GLF:GetDetectedGuildsList()
    local guildCount = #guildList
    local currentRulesetKey, currentRulesetName = GLF:GetRuleset(currentRealm)

    if not IsInGuild() and GLF.PingKnownOfficers then
        GLF:PingKnownOfficers(false)
    end

    -- Update header texts
    f.hdrTitle:SetText("|cffFFD700" .. (L["APP_TITLE"] or "GUILD LEDGER") .. "|r - |cff66CCFF" .. (L["GUILD_REQUIRED_TITLE"] or "Klán Szükséges") .. "|r")
    f.dismissBtn:SetText(L["BTN_CLOSE"] or "Bezárás")

    local curLoc = GLF:GetLocale()
    if curLoc == "huHU" then
        f.langBtn.text:SetText("|cff38D975[HU]|r |cffA0AEC0EN|r |cffA0AEC0DE|r")
    elseif curLoc == "deDE" then
        f.langBtn.text:SetText("|cffA0AEC0HU|r |cffA0AEC0EN|r |cff38D975[DE]|r")
    else
        f.langBtn.text:SetText("|cffA0AEC0HU|r |cff38D975[EN]|r |cffA0AEC0DE|r")
    end

    if guildCount == 0 then
        f.descText:SetText(string.format(L["GUILD_REQ_BANNER_NO_GUILDS"] or "A(z) '|cff66CCFF%s|r' karaktered jelenleg nincs klánban a(z) |cffFFD700[%s]|r szerveren.\n\nA Guild Ledger klán-központú rendszer: távoli bank, közös szakmák és csapatkeresö. Csatlakozz egy klánhoz a játékban az addon használatához!", myShort, currentRulesetName))

        -- Show Language Selection Box
        f.langChoiceBox.title:SetText(L["GUILD_REQ_FIRST_TIME_TITLE"] or "Válassz nyelvet:")
        Theme:ApplyPanelStyle(f.langChoiceBox.btnHU, (curLoc == "huHU") and { 0.14, 0.28, 0.38, 0.95 } or Theme.bgInput, (curLoc == "huHU") and Theme.borderCyan or Theme.borderSubtle)
        f.langChoiceBox.btnHU.text:SetText((curLoc == "huHU") and "|cff38D975[x] Magyar (HU)|r" or "|cff8892A0Magyar (HU)|r")

        Theme:ApplyPanelStyle(f.langChoiceBox.btnEN, (curLoc == "enUS") and { 0.14, 0.28, 0.38, 0.95 } or Theme.bgInput, (curLoc == "enUS") and Theme.borderCyan or Theme.borderSubtle)
        f.langChoiceBox.btnEN.text:SetText((curLoc == "enUS") and "|cff38D975[x] English (EN)|r" or "|cff8892A0English (EN)|r")

        if f.langChoiceBox.btnDE then
            Theme:ApplyPanelStyle(f.langChoiceBox.btnDE, (curLoc == "deDE") and { 0.14, 0.28, 0.38, 0.95 } or Theme.bgInput, (curLoc == "deDE") and Theme.borderCyan or Theme.borderSubtle)
            f.langChoiceBox.btnDE.text:SetText((curLoc == "deDE") and "|cff38D975[x] Deutsch (DE)|r" or "|cff8892A0Deutsch (DE)|r")
        end
        f.langChoiceBox:Show()

        f.scrollCanvas:ClearAllPoints()
        f.scrollCanvas:SetPoint("TOPLEFT", f.langChoiceBox, "BOTTOMLEFT", -2, -10)
        f.scrollCanvas:SetHeight(260)
    else
        f.descText:SetText(string.format(L["GUILD_REQ_BANNER_HAS_GUILDS"] or "A(z) '|cff66CCFF%s|r' karaktered jelenleg nincs klánban a(z) |cffFFD700[%s]|r szerveren.\nAz accountodon |cff38D975%d klánt|r találtunk. Kattints egy tisztre a meghívó kéréséhez:", myShort, currentRulesetName, guildCount))
        f.langChoiceBox:Hide()

        f.scrollCanvas:ClearAllPoints()
        f.scrollCanvas:SetPoint("TOPLEFT", f.descText, "BOTTOMLEFT", -2, -10)
        f.scrollCanvas:SetHeight(330)
    end

    -- Populate Scrollable Canvas with Guild Cards
    local content = f.scrollCanvas.content
    f.guildCards = f.guildCards or {}
    for _, card in ipairs(f.guildCards) do card:Hide() end

    local currentY = 0

    for gIdx, gInfo in ipairs(guildList) do
        local card = f.guildCards[gIdx]
        if not card then
            card = CreateFrame("Frame", nil, content)
            card:SetWidth(488)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            local gTitle = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
            gTitle:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -10)
            card.titleText = gTitle

            local gSub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            gSub:SetPoint("TOPLEFT", gTitle, "BOTTOMLEFT", 0, -3)
            card.subText = gSub

            card.memberButtons = {}
            f.guildCards[gIdx] = card
        end

        local _, rulesetDisplay = GLF:GetRuleset(gInfo.realm or currentRealm)
        card.titleText:SetText(string.format("|cffFFD700<%s>|r  |cff66CCFF[%s]|r", gInfo.guildName, rulesetDisplay or currentRulesetName))
        local membersTitle = L["GUILD_REQ_MEMBERS_TITLE"]
        if not membersTitle or membersTitle == "GUILD_REQ_MEMBERS_TITLE" then
            membersTitle = (curLoc == "huHU") and "Elérhetö tisztek (Max 5):" or "Online Officers (Max 5):"
        end

        local resolvedMain, isInferred = GLF:ResolveMainForGuild(gInfo.guildName, gInfo.realm or currentRealm)
        if resolvedMain and resolvedMain ~= "" then
            card.subText:SetText(string.format("|cff38D975" .. (L["GUILD_REQ_MAIN_TAG"] or "Main: %s") .. "|r  |  |cffA0AEC0" .. membersTitle .. "|r", resolvedMain))
        else
            card.subText:SetText("|cffA0AEC0" .. (L["GUILD_REQ_NO_MAIN_TAG"] or "(Nincs Main beállítva)") .. " | " .. membersTitle .. "|r")
        end

        local onlineCandidates = {}
        local seenNames = {}
        if gInfo.inviters then
            for cShort, m in pairs(gInfo.inviters) do
                local mName = m and m.name
                -- Just full name allowed to shown. No nicknames.
                if mName and string.find(mName, " ", 1, true) then
                    local lowerName = string.lower(mName)
                    if not seenNames[lowerName] and GLF.IsOfficerVerifiedOnline and GLF:IsOfficerVerifiedOnline(mName) then
                        seenNames[lowerName] = true
                        table.insert(onlineCandidates, m)
                    end
                end
            end
        end

        -- Sort online candidates: by rankIndex (GM 0, Officer 1, etc.), then by name
        table.sort(onlineCandidates, function(a, b)
            local aIdx = tonumber(a.rankIndex) or 99
            local bIdx = tonumber(b.rankIndex) or 99
            if aIdx ~= bIdx then return aIdx < bIdx end
            return tostring(a.name) < tostring(b.name)
        end)

        -- Limit to top 5 online members
        local maxShow = math.min(5, #onlineCandidates)
        for i = 1, maxShow do
            local m = onlineCandidates[i]
            local btn = card.memberButtons[i]
            if not btn then
                btn = Widgets:CreateButton(card, "", 460, 26, nil, true)
                card.memberButtons[i] = btn
            end

            local rankTitle = m.rank or m.rankName or "Officer"
            local rankTag = (rankTitle ~= "") and (" (" .. rankTitle .. ")") or ""
            local whisperFmt = L["GUILD_REQ_WHISPER_BTN"]
            if not whisperFmt or whisperFmt == "GUILD_REQ_WHISPER_BTN" or not string.find(whisperFmt, "%%s") then
                whisperFmt = (curLoc == "huHU") and "Suttogás: %s%s [Online]" or "Whisper: %s%s [Online]"
            end
            local normalLabel = string.format(whisperFmt, m.name, rankTag)
            btn.originalLabel = normalLabel

            local remaining = math.ceil((GLF.inviteCooldownEnd or 0) - GetTime())
            if remaining > 0 then
                btn:SetEnabledState(false)
                btn:SetText(string.format(L["GUILD_REQ_SENT_COOLDOWN"] or "Kérelem elküldve... [%ds]", remaining))
            else
                btn:SetEnabledState(true)
                btn:SetText(normalLabel)
            end

            btn:SetScript("OnClick", function()
                if (GLF.inviteCooldownEnd or 0) > GetTime() then return end

                local myFullName = (GLF.GetUnitFullName and GLF:GetUnitFullName("player"))
                    or UnitName("player")
                    or myShort

                local mainFullName = resolvedMain
                if mainFullName and mainFullName ~= "" and GLF.CanonicalMemberName then
                    mainFullName = GLF:CanonicalMemberName(mainFullName)
                end

                local whisperMsg
                if mainFullName and mainFullName ~= "" then
                    whisperMsg = string.format(L["INVITE_WHISPER_WITH_MAIN"] or "Szia! %s altja vagyok (%s), be tudnál hívni a <%s> klánba? Köszi!",
                        mainFullName, myFullName, gInfo.guildName)
                else
                    whisperMsg = string.format(L["INVITE_WHISPER_NO_MAIN"] or "Szia! Ez az alt karakterem (%s), be tudnál hívni a <%s> klánba? Köszi!",
                        myFullName, gInfo.guildName)
                end

                local gKey = gInfo.guildName .. "-" .. ((gInfo.realm and gInfo.realm ~= "") and gInfo.realm or currentRealm)
                GLF.db.pendingAltLinks = GLF.db.pendingAltLinks or {}
                GLF.db.pendingAltLinks[myShort] = {
                    guildKey  = gKey,
                    guildName = gInfo.guildName,
                    mainName  = mainFullName or "",
                    isInferredMain = isInferred and true or false,
                    targetOfficer = m.name,
                    timestamp = GetServerTime(),
                }

                -- Send structured silent addon message
                GLF:TrackOutgoingWhisperTarget(m.name)
                GLF.Compat.SendAddonMessage("GLF16", string.format("INV_REQ:%s:%s:%s", gInfo.guildName, mainFullName or "", whisperMsg), "WHISPER", m.name)

                -- Open normal chat whisper with the automated message pre-filled
                local whisperCmd = string.format("/w %s %s", m.name, whisperMsg)
                if ChatFrame_OpenChat then
                    ChatFrame_OpenChat(whisperCmd)
                else
                    local editBox = ChatFrameEditBox
                        or (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow())
                        or (DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox)
                    if editBox then
                        editBox:Show()
                        editBox:SetFocus()
                        editBox:SetText(whisperCmd)
                    end
                end

                -- Trigger 30s global cooldown across all cards
                GLF:TriggerOfficerInviteCooldown(30)
            end)

            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -50 - ((i - 1) * 30))
            btn:Show()
        end

        for i = maxShow + 1, #card.memberButtons do
            card.memberButtons[i]:Hide()
        end

        local cardHeight = 58
        if maxShow > 0 then
            cardHeight = 58 + (maxShow * 30) + 6
            if card.noMembersText then card.noMembersText:Hide() end
        else
            cardHeight = 88
            local noMembers = card.noMembersText
            if not noMembers then
                noMembers = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                noMembers:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -50)
                noMembers:SetPoint("RIGHT", card, "RIGHT", -14, 0)
                noMembers:SetJustifyH("LEFT")
                card.noMembersText = noMembers
            end
            local tipTxt = L["GUILD_REQ_NO_ONLINE_MEMBERS"]
            if not tipTxt or tipTxt == "GUILD_REQ_NO_ONLINE_MEMBERS" then
                tipTxt = (curLoc == "huHU") and "Jelenleg egyetlen meghívási joggal rendelkezö tiszt sincs online." or "No officers with invite rights are currently online."
            end
            local subTip = L["GUILD_REQ_NO_MEMBERS_TIP"]
            if not subTip or subTip == "GUILD_REQ_NO_MEMBERS_TIP" then
                subTip = (curLoc == "huHU") and "Lépj be a klánban lévö karaktereddel a meghívási joggal rendelkezö tagok frissítéséhez." or "Log into your guilded character to update members with invite rights."
            end
            noMembers:SetText("|cffE2E8F0" .. tipTxt .. "|r\n|cff8892A0" .. subTip .. "|r")
            noMembers:Show()
        end

        card:SetHeight(cardHeight)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -currentY)
        card:Show()

        currentY = currentY + cardHeight + 10
    end

    content:SetHeight(math.max(290, currentY + 10))
    f:Show()
end

-- ============================================================================
-- 2. First-Time Character Onboarding Wizard (Modern 4-Step Interactive Flow)
-- ============================================================================

function GLF.UI:ShowOnboardingWizard(force)
    if not IsInGuild() then
        self:ShowGuildRequiredPopup()
        return
    end

    local myShort = GLF:GetPlayerShortName()
    GLF.db.charSetupDone = GLF.db.charSetupDone or {}

    if not force and GLF.db.charSetupDone[myShort] then
        return -- Already completed setup for this character
    end

    if force then
        Onboarding.currentStep = 1
    end

    if self.onboardingFrame then
        self.onboardingFrame:Show()
        Onboarding:RenderCurrentStep()
        return
    end

    local f = CreateFrame("Frame", "GLFOnboardingFrame", UIParent)
    f:SetSize(560, 520)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(100)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Theme:ApplyPanelStyle(f, Theme.bgMain, Theme.borderGold)
    tinsert(UISpecialFrames, "GLFOnboardingFrame")
    self.onboardingFrame = f

    -- Header Bar
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    hdr:SetHeight(38)
    Theme:ApplyPanelStyle(hdr, { 0.08, 0.09, 0.12, 0.98 }, Theme.borderSubtle)
    f.hdr = hdr

    local icon = hdr:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    f.hdrIcon = icon

    local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    f.hdrTitle = title

    local closeBtn = Widgets:CreateButton(hdr, "X", 26, 22, function()
        f:Hide()
    end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    -- Step Indicator Navigation Tabs (4 Steps)
    local tabContainer = CreateFrame("Frame", nil, f)
    tabContainer:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 14, -10)
    tabContainer:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -14, -10)
    tabContainer:SetHeight(32)
    f.tabContainer = tabContainer

    Onboarding.stepTabs = {}
    local tabWidth = (560 - 28 - (3 * 8)) / 4 -- ~127px each
    for i = 1, 4 do
        local tab = CreateFrame("Button", nil, tabContainer)
        tab:SetSize(tabWidth, 30)
        tab:SetPoint("LEFT", tabContainer, "LEFT", (i - 1) * (tabWidth + 8), 0)
        Theme:ApplyPanelStyle(tab, Theme.bgCard, Theme.borderSubtle)

        local tabTxt = tab:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        tabTxt:SetPoint("CENTER", tab, "CENTER", 0, 0)
        tab.text = tabTxt
        tab.stepIndex = i

        tab:SetScript("OnClick", function()
            Onboarding.currentStep = i
            Onboarding:RenderCurrentStep()
        end)

        Onboarding.stepTabs[i] = tab
    end

    -- Step Content Area
    local body = CreateFrame("Frame", nil, f)
    body:SetPoint("TOPLEFT", tabContainer, "BOTTOMLEFT", 0, -10)
    body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 50)
    Theme:ApplyPanelStyle(body, Theme.bgCard, Theme.borderSubtle)
    f.body = body

    -- Footer Bar
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 10)
    footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 10)
    footer:SetHeight(36)
    f.footer = footer

    -- Skip Button (Subtle, on the left)
    local skipBtn = Widgets:CreateButton(footer, "Kihagyás", 130, 28, function()
        Onboarding:FinishOnboarding(true)
    end, false)
    skipBtn:SetPoint("LEFT", footer, "LEFT", 0, 0)
    f.skipBtn = skipBtn

    -- Step Indicator in the middle
    local stepCounter = footer:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    stepCounter:SetPoint("CENTER", footer, "CENTER", 0, 0)
    f.stepCounter = stepCounter

    -- Next / Finish Button (Right)
    local nextBtn = Widgets:CreateButton(footer, "Tovább ->", 130, 28, function()
        Onboarding:OnNextClicked()
    end, true)
    nextBtn:SetPoint("RIGHT", footer, "RIGHT", 0, 0)
    f.nextBtn = nextBtn

    -- Back Button (Left of Next)
    local backBtn = Widgets:CreateButton(footer, "<- Vissza", 90, 28, function()
        Onboarding:OnBackClicked()
    end, false)
    backBtn:SetPoint("RIGHT", nextBtn, "LEFT", -8, 0)
    f.backBtn = backBtn

    Onboarding:RenderCurrentStep()
    f:Show()
end

-- ============================================================================
-- Header & Tab State Synchronization
-- ============================================================================
function Onboarding:UpdateStepHeader()
    local f = GLF.UI.onboardingFrame
    if not f then return end

    local L = GLF.L
    f.hdrTitle:SetText("|cffFFD700" .. (L["APP_TITLE"] or "GUILD LEDGER") .. "|r - |cff66CCFF" .. (L["ONBOARDING_TITLE"] or "Gyors Beállító Varázsló") .. "|r")

    local tabLabels = {
        L["ONBOARDING_TAB_1"] or "1. Üdvözlet",
        L["ONBOARDING_TAB_2"] or "2. Szerepkör",
        L["ONBOARDING_TAB_3"] or "3. Szinkron",
        L["ONBOARDING_TAB_4"] or "4. Kész!",
    }

    for i = 1, 4 do
        local tab = self.stepTabs[i]
        if tab then
            tab.text:SetText(tabLabels[i] or ("Lépés " .. i))
            if i == self.currentStep then
                Theme:ApplyPanelStyle(tab, { 0.16, 0.22, 0.32, 0.95 }, Theme.borderGold)
                tab.text:SetTextColor(1, 0.84, 0, 1) -- Gold
            else
                Theme:ApplyPanelStyle(tab, Theme.bgCard, Theme.borderSubtle)
                tab.text:SetTextColor(0.65, 0.70, 0.75, 1) -- Muted
            end
        end
    end

    f.skipBtn:SetText(L["ONBOARDING_SKIP"] or "Beállítás kihagyása")
    f.stepCounter:SetText(string.format(L["ONBOARDING_STEP_OF"] or "%d / 4", self.currentStep))

    if self.currentStep == 1 then
        f.backBtn:Hide()
    else
        f.backBtn:Show()
        f.backBtn:SetText("<- " .. (L["BTN_BACK"] or "Vissza"))
    end

    if self.currentStep == 4 then
        f.nextBtn:SetText(L["ONBOARDING_S4_FINISH_BTN"] or "Addon megnyitása")
    else
        f.nextBtn:SetText((L["BTN_NEXT"] or "Tovább") .. " ->")
    end
end

-- ============================================================================
-- Main Router for Step Views
-- ============================================================================
function Onboarding:RenderCurrentStep()
    local f = GLF.UI.onboardingFrame
    if not f or not f.body then return end

    self:UpdateStepHeader()

    if f.body.step1 then f.body.step1:Hide() end
    if f.body.step2 then f.body.step2:Hide() end
    if f.body.step3 then f.body.step3:Hide() end
    if f.body.step4 then f.body.step4:Hide() end

    if self.currentStep == 1 then
        self:RenderStep1(f.body)
    elseif self.currentStep == 2 then
        self:RenderStep2(f.body)
    elseif self.currentStep == 3 then
        self:RenderStep3(f.body)
    elseif self.currentStep == 4 then
        self:RenderStep4(f.body)
    end
end

-- ============================================================================
-- STEP 1: Üdvözlés & Nyelvválasztás (Welcome & Language)
-- ============================================================================
function Onboarding:RenderStep1(body)
    local s = body.step1
    if not s then
        s = CreateFrame("Frame", nil, body)
        s:SetAllPoints()
        body.step1 = s

        -- Title
        local title = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        title:SetPoint("TOPLEFT", s, "TOPLEFT", 18, -18)
        title:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -18)
        title:SetJustifyH("LEFT")
        s.title = title

        -- Description
        local desc = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
        desc:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -10)
        desc:SetJustifyH("LEFT")
        Theme:ApplyFont(desc, 12)
        s.desc = desc

        -- 4 Core Features Cards (2x2 Grid)
        local featureBox = CreateFrame("Frame", nil, s)
        featureBox:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
        featureBox:SetPoint("RIGHT", s, "RIGHT", -18, 0)
        featureBox:SetHeight(120)
        Theme:ApplyPanelStyle(featureBox, Theme.bgMain, Theme.borderSubtle)
        s.featureBox = featureBox

        local featureIcons = {
            "Interface\\Icons\\INV_Helmet_08",
            "Interface\\Icons\\INV_Misc_Bag_08",
            "Interface\\Icons\\Trade_Engineering",
            "Interface\\Icons\\INV_Misc_Map02",
        }

        s.featureItems = {}
        for idx = 1, 4 do
            local item = CreateFrame("Frame", nil, featureBox)
            local row = math.floor((idx - 1) / 2)
            local col = (idx - 1) % 2
            item:SetSize(240, 50)
            item:SetPoint("TOPLEFT", featureBox, "TOPLEFT", 10 + (col * 250), -8 - (row * 54))

            local fIcon = item:CreateTexture(nil, "ARTWORK")
            fIcon:SetSize(32, 32)
            fIcon:SetPoint("LEFT", item, "LEFT", 0, 0)
            fIcon:SetTexture(featureIcons[idx])

            local fTitle = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fTitle:SetPoint("TOPLEFT", fIcon, "TOPRIGHT", 8, 2)

            local fDesc = item:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            fDesc:SetPoint("TOPLEFT", fTitle, "BOTTOMLEFT", 0, -2)
            fDesc:SetPoint("RIGHT", item, "RIGHT", 0, 0)
            fDesc:SetJustifyH("LEFT")

            s.featureItems[idx] = { frame = item, title = fTitle, desc = fDesc }
        end

        -- Language Selector Box
        local langBox = CreateFrame("Frame", nil, s)
        langBox:SetPoint("TOPLEFT", featureBox, "BOTTOMLEFT", 0, -16)
        langBox:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -18, 14)
        Theme:ApplyPanelStyle(langBox, Theme.bgMain, Theme.borderSubtle)
        s.langBox = langBox

        local langTitle = langBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        langTitle:SetPoint("TOPLEFT", langBox, "TOPLEFT", 14, -12)
        s.langTitle = langTitle

        -- Magyar Button
        local btnHU = CreateFrame("Button", nil, langBox)
        btnHU:SetSize(145, 40)
        btnHU:SetPoint("TOPLEFT", langTitle, "BOTTOMLEFT", 0, -10)
        Theme:ApplyPanelStyle(btnHU, Theme.bgCard, Theme.borderSubtle)

        local huTxt = btnHU:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        huTxt:SetPoint("CENTER", btnHU, "CENTER", 0, 0)
        btnHU.text = huTxt
        s.btnHU = btnHU

        btnHU:SetScript("OnClick", function()
            GLF:SetLocale("huHU")
            Onboarding:RenderCurrentStep()
        end)

        -- English Button
        local btnEN = CreateFrame("Button", nil, langBox)
        btnEN:SetSize(145, 40)
        btnEN:SetPoint("LEFT", btnHU, "RIGHT", 10, 0)
        Theme:ApplyPanelStyle(btnEN, Theme.bgCard, Theme.borderSubtle)

        local enTxt = btnEN:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        enTxt:SetPoint("CENTER", btnEN, "CENTER", 0, 0)
        btnEN.text = enTxt
        s.btnEN = btnEN

        btnEN:SetScript("OnClick", function()
            GLF:SetLocale("enUS")
            Onboarding:RenderCurrentStep()
        end)

        -- Deutsch Button
        local btnDE = CreateFrame("Button", nil, langBox)
        btnDE:SetSize(145, 40)
        btnDE:SetPoint("LEFT", btnEN, "RIGHT", 10, 0)
        Theme:ApplyPanelStyle(btnDE, Theme.bgCard, Theme.borderSubtle)

        local deTxt = btnDE:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        deTxt:SetPoint("CENTER", btnDE, "CENTER", 0, 0)
        btnDE.text = deTxt
        s.btnDE = btnDE

        btnDE:SetScript("OnClick", function()
            GLF:SetLocale("deDE")
            Onboarding:RenderCurrentStep()
        end)
    end

    local L = GLF.L
    s.title:SetText("|cffFFD700" .. (L["ONBOARDING_S1_TITLE"] or "Üdv a Guild Ledger: Forever-ben!") .. "|r")
    s.desc:SetText(L["ONBOARDING_S1_DESC"] or "A Guild Ledger egy teljes körü klán-menedzsment és közösségi segéd WoW: Forever-hez.")
    s.langTitle:SetText(L["ONBOARDING_S1_LANG_TITLE"] or "Válassz nyelvet:")

    for idx = 1, 4 do
        if s.featureItems[idx] then
            local fTitle = L["ONBOARDING_S1_F" .. idx .. "_TITLE"] or ""
            local fDesc = L["ONBOARDING_S1_F" .. idx .. "_DESC"] or ""
            s.featureItems[idx].title:SetText("|cffFFD700" .. fTitle .. "|r")
            s.featureItems[idx].desc:SetText(fDesc)
        end
    end

    local curLoc = GLF:GetLocale()
    Theme:ApplyPanelStyle(s.btnHU, (curLoc == "huHU") and { 0.14, 0.28, 0.38, 0.95 } or Theme.bgCard, (curLoc == "huHU") and Theme.borderCyan or Theme.borderSubtle)
    s.btnHU.text:SetText((curLoc == "huHU") and "|cff38D975[x] Magyar (HU)|r" or "|cff8892A0Magyar (HU)|r")

    Theme:ApplyPanelStyle(s.btnEN, (curLoc == "enUS") and { 0.14, 0.28, 0.38, 0.95 } or Theme.bgCard, (curLoc == "enUS") and Theme.borderCyan or Theme.borderSubtle)
    s.btnEN.text:SetText((curLoc == "enUS") and "|cff38D975[x] English (EN)|r" or "|cff8892A0English (EN)|r")

    if s.btnDE then
        Theme:ApplyPanelStyle(s.btnDE, (curLoc == "deDE") and { 0.14, 0.28, 0.38, 0.95 } or Theme.bgCard, (curLoc == "deDE") and Theme.borderCyan or Theme.borderSubtle)
        s.btnDE.text:SetText((curLoc == "deDE") and "|cff38D975[x] Deutsch (DE)|r" or "|cff8892A0Deutsch (DE)|r")
    end

    s:Show()
end

-- ============================================================================
-- STEP 2: Karakter szerepe (Main / Alt Selection)
-- ============================================================================
function Onboarding:RenderStep2(body)
    local s = body.step2
    local myShort = GLF:GetPlayerShortName()

    if not self.selectedRole then
        local accMain = GLF.Modules.AltManager and GLF.Modules.AltManager:GetMyAccountMain()
        if accMain and GLF:IsSamePlayer(accMain, myShort) then
            self.selectedRole = "MAIN"
        elseif accMain and accMain ~= "" and accMain ~= "Unknown" then
            self.selectedRole = "ALT"
            self.enteredMainName = accMain
        else
            self.selectedRole = "MAIN"
        end
    end

    if not s then
        s = CreateFrame("Frame", nil, body)
        s:SetAllPoints()
        body.step2 = s

        -- Title
        local title = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        title:SetPoint("TOPLEFT", s, "TOPLEFT", 18, -18)
        title:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -18)
        title:SetJustifyH("LEFT")
        s.title = title

        -- Description
        local desc = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
        desc:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -8)
        desc:SetJustifyH("LEFT")
        Theme:ApplyFont(desc, 12)
        s.desc = desc

        -- Main Choice Button
        local mainBtn = CreateFrame("Button", nil, s)
        mainBtn:SetSize(496, 56)
        mainBtn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
        Theme:ApplyPanelStyle(mainBtn, Theme.bgCard, Theme.borderSubtle)
        s.mainBtn = mainBtn

        local mIcon = mainBtn:CreateTexture(nil, "ARTWORK")
        mIcon:SetSize(36, 36)
        mIcon:SetPoint("LEFT", mainBtn, "LEFT", 12, 0)
        mIcon:SetTexture("Interface\\Icons\\Achievement_GuildPerk_MassResurrection")

        local mTitle = mainBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        mTitle:SetPoint("TOPLEFT", mIcon, "TOPRIGHT", 10, -2)
        mainBtn.title = mTitle

        local mDesc = mainBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        mDesc:SetPoint("TOPLEFT", mTitle, "BOTTOMLEFT", 0, -2)
        mainBtn.sub = mDesc

        mainBtn:SetScript("OnClick", function()
            Onboarding.selectedRole = "MAIN"
            Onboarding:RenderCurrentStep()
        end)

        -- Alt Choice Button
        local altBtn = CreateFrame("Button", nil, s)
        altBtn:SetSize(496, 56)
        altBtn:SetPoint("TOPLEFT", mainBtn, "BOTTOMLEFT", 0, -10)
        Theme:ApplyPanelStyle(altBtn, Theme.bgCard, Theme.borderSubtle)
        s.altBtn = altBtn

        local aIcon = altBtn:CreateTexture(nil, "ARTWORK")
        aIcon:SetSize(36, 36)
        aIcon:SetPoint("LEFT", altBtn, "LEFT", 12, 0)
        aIcon:SetTexture("Interface\\Icons\\Spell_Magic_LesserInvisibilty")

        local aTitle = altBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        aTitle:SetPoint("TOPLEFT", aIcon, "TOPRIGHT", 10, -2)
        altBtn.title = aTitle

        local aDesc = altBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        aDesc:SetPoint("TOPLEFT", aTitle, "BOTTOMLEFT", 0, -2)
        altBtn.sub = aDesc

        altBtn:SetScript("OnClick", function()
            Onboarding.selectedRole = "ALT"
            Onboarding:RenderCurrentStep()
        end)

        -- Dynamic Detail Container (Shows Confirmation or Alt Input)
        local detailContainer = CreateFrame("Frame", nil, s)
        detailContainer:SetPoint("TOPLEFT", altBtn, "BOTTOMLEFT", 0, -14)
        detailContainer:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -18, 14)
        Theme:ApplyPanelStyle(detailContainer, Theme.bgMain, Theme.borderSubtle)
        s.detailContainer = detailContainer

        -- Main confirmation text
        local confirmTxt = detailContainer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        confirmTxt:SetPoint("CENTER", detailContainer, "CENTER", 0, 0)
        s.confirmTxt = confirmTxt

        -- Alt configuration fields
        local altLabel = detailContainer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        altLabel:SetPoint("TOPLEFT", detailContainer, "TOPLEFT", 14, -14)
        s.altLabel = altLabel

        local editBox = Widgets:CreateEditBox(detailContainer, 260, 26, "")
        editBox:SetPoint("TOPLEFT", altLabel, "BOTTOMLEFT", 0, -8)
        s.editBox = editBox

        local verifyTxt = detailContainer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        verifyTxt:SetPoint("LEFT", editBox, "RIGHT", 12, 0)
        s.verifyTxt = verifyTxt

        local function CheckRosterMatch(inputName)
            if not inputName or inputName == "" then
                verifyTxt:SetText("")
                return
            end
            local cleanInput = GLF:ShortName(inputName)
            local num = GetNumGuildMembers() or 0
            local matched = false
            for i = 1, num do
                local name = GetGuildRosterInfo(i)
                if name and GLF:IsSamePlayer(GLF:ShortName(name), cleanInput) then
                    matched = true
                    break
                end
            end
            if matched then
                verifyTxt:SetText(string.format(GLF.L["ONBOARDING_S2_MAIN_VERIFIED"] or "|cff38D975Céhtag megerösítve:|r %s", cleanInput))
            else
                verifyTxt:SetText(GLF.L["ONBOARDING_S2_MAIN_NOT_FOUND"] or "|cffE5B842Nincs a névsorban|r")
            end
        end

        editBox.onTextChanged = function(text, userInput)
            local txt = text or ""
            txt = txt:gsub("^%s*(.-)%s*$", "%1")
            Onboarding.enteredMainName = txt
            CheckRosterMatch(txt)
        end

        -- Auto-Complete candidates from guild roster
        Widgets:AttachAutoComplete(editBox, function(prefix)
            local list = {}
            local num = GetNumGuildMembers() or 0
            local lowerPref = string.lower(prefix or "")
            for i = 1, num do
                local name = GetGuildRosterInfo(i)
                if name then
                    local sName = GLF:ShortName(name)
                    if not GLF:IsSamePlayer(sName, myShort) then
                        if lowerPref == "" or string.find(string.lower(sName), lowerPref, 1, true) then
                            table.insert(list, sName)
                        end
                    end
                end
            end
            return list
        end, function(selected)
            editBox:SetText(selected)
            Onboarding.enteredMainName = selected
            CheckRosterMatch(selected)
        end)
    end

    local L = GLF.L
    s.title:SetText("|cffFFD700" .. (L["ONBOARDING_S2_TITLE"] or "Ki ez a karakter?") .. "|r")
    s.desc:SetText(string.format(L["ONBOARDING_S2_DESC"] or "Állítsd be, hogy %s a Fö karaktered (Main), vagy egy Mellékkaraktered (Alt).", myShort))

    s.mainBtn.title:SetText(L["ONBOARDING_S2_MAIN_BTN"] or "Ez a Main karakterem (MAIN)")
    s.mainBtn.sub:SetText(L["ONBOARDING_S2_MAIN_SUB"] or "Elsödleges, fö karakterem ebben a klánban.")

    s.altBtn.title:SetText(L["ONBOARDING_S2_ALT_BTN"] or "Ez egy Alt karakter (ALT)")
    s.altBtn.sub:SetText(L["ONBOARDING_S2_ALT_SUB"] or "Mellékkarakter, van másik fö karakterem a klánban.")

    if s.editBox and s.editBox.placeholder then
        s.editBox.placeholder:SetText(L["ONBOARDING_S2_PLACEHOLDER"] or "Fö karakter neve...")
    end

    if self.selectedRole == "MAIN" then
        Theme:ApplyPanelStyle(s.mainBtn, { 0.14, 0.28, 0.38, 0.95 }, Theme.borderCyan)
        Theme:ApplyPanelStyle(s.altBtn, Theme.bgCard, Theme.borderSubtle)
        s.confirmTxt:SetText(string.format(L["ONBOARDING_S2_MAIN_CONFIRM"] or "|cff38D975Beállítva:|r %s lesz a Fö karaktered.", myShort))
        s.confirmTxt:Show()
        s.altLabel:Hide()
        s.editBox:Hide()
        s.verifyTxt:Hide()
    else
        Theme:ApplyPanelStyle(s.altBtn, { 0.14, 0.28, 0.38, 0.95 }, Theme.borderCyan)
        Theme:ApplyPanelStyle(s.mainBtn, Theme.bgCard, Theme.borderSubtle)
        s.confirmTxt:Hide()
        s.altLabel:SetText(L["ONBOARDING_S2_ENTER_MAIN"] or "Add meg a Fö karaktered (Main) nevét a céhben:")
        s.altLabel:Show()
        s.editBox:Show()
        s.verifyTxt:Show()

        if self.enteredMainName and self.enteredMainName ~= "" then
            s.editBox:SetText(self.enteredMainName)
        end
    end

    s:Show()
end

-- ============================================================================
-- STEP 3: Hogyan müködik a szinkronizálás? (P2P Decentralized Sync)
-- ============================================================================
function Onboarding:RenderStep3(body)
    local s = body.step3
    if not s then
        s = CreateFrame("Frame", nil, body)
        s:SetAllPoints()
        body.step3 = s

        -- Title
        local title = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        title:SetPoint("TOPLEFT", s, "TOPLEFT", 18, -18)
        title:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -18)
        title:SetJustifyH("LEFT")
        s.title = title

        -- Subtitle
        local desc = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
        desc:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -6)
        desc:SetJustifyH("LEFT")
        Theme:ApplyFont(desc, 12)
        s.desc = desc

        -- 3 Explanatory Cards
        local cardConfigs = {
            { key = "prof", icon = "Interface\\Icons\\Trade_Engineering" },
            { key = "bank", icon = "Interface\\Icons\\INV_Misc_Bag_08" },
            { key = "map", icon = "Interface\\Icons\\INV_Misc_Map02" },
        }

        s.cards = {}
        for idx, cfg in ipairs(cardConfigs) do
            local card = CreateFrame("Frame", nil, s)
            card:SetSize(496, 76)
            card:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -12 - ((idx - 1) * 82))
            Theme:ApplyPanelStyle(card, Theme.bgMain, Theme.borderSubtle)

            local cIcon = card:CreateTexture(nil, "ARTWORK")
            cIcon:SetSize(38, 38)
            cIcon:SetPoint("LEFT", card, "LEFT", 12, 0)
            cIcon:SetTexture(cfg.icon)

            local cTitle = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
            cTitle:SetPoint("TOPLEFT", cIcon, "TOPRIGHT", 10, 4)

            local cText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            cText:SetPoint("TOPLEFT", cTitle, "BOTTOMLEFT", 0, -3)
            cText:SetPoint("RIGHT", card, "RIGHT", -12, 0)
            cText:SetJustifyH("LEFT")

            card.title = cTitle
            card.desc = cText
            s.cards[cfg.key] = card

            -- Add interactive location sharing toggle to the Map card
            if cfg.key == "map" then
                local togglePill = Widgets:CreateTogglePill(card, "Helyzetmegosztás", 150, 24, GLF.db.settings.locationSharing ~= false, function(checked)
                    GLF.db.settings.locationSharing = checked
                end)
                togglePill:SetPoint("RIGHT", card, "RIGHT", -12, 0)
                card.togglePill = togglePill
                cText:SetPoint("RIGHT", togglePill, "LEFT", -10, 0)
            end
        end
    end

    local L = GLF.L
    s.title:SetText("|cffFFD700" .. (L["ONBOARDING_S3_TITLE"] or "Nincs szükség szerverre - minden magától frissül") .. "|r")
    s.desc:SetText(L["ONBOARDING_S3_SUB"] or "A Guild Ledger közvetlen játékos-játékos (P2P) kapcsolaton kommunikál. Így frissülnek az adataid:")

    if s.cards["prof"] then
        s.cards["prof"].title:SetText("|cffFFD700" .. (L["ONBOARDING_S3_PROF_TITLE"] or "Szakmák & Receptek") .. "|r")
        s.cards["prof"].desc:SetText(L["ONBOARDING_S3_PROF_DESC"] or "")
    end

    if s.cards["bank"] then
        s.cards["bank"].title:SetText("|cffFFD700" .. (L["ONBOARDING_S3_BANK_TITLE"] or "Távoli Guild Bank") .. "|r")
        s.cards["bank"].desc:SetText(L["ONBOARDING_S3_BANK_DESC"] or "")
    end

    if s.cards["map"] then
        s.cards["map"].title:SetText("|cffFFD700" .. (L["ONBOARDING_S3_MAP_TITLE"] or "Térképes Helyzetkövetés") .. "|r")
        s.cards["map"].desc:SetText(L["ONBOARDING_S3_MAP_DESC"] or "")
        if s.cards["map"].togglePill then
            s.cards["map"].togglePill:SetText(L["ONBOARDING_S3_MAP_TOGGLE"] or "Helyzetmegosztás")
            s.cards["map"].togglePill:SetChecked(GLF.db.settings.locationSharing ~= false)
        end
    end

    s:Show()
end

-- ============================================================================
-- STEP 4: Kész is vagy! (Quick Access & Community)
-- ============================================================================
function Onboarding:RenderStep4(body)
    local s = body.step4
    if not s then
        s = CreateFrame("Frame", nil, body)
        s:SetAllPoints()
        body.step4 = s

        -- Title
        local title = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        title:SetPoint("TOPLEFT", s, "TOPLEFT", 18, -18)
        title:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -18)
        title:SetJustifyH("LEFT")
        s.title = title

        -- Subtitle
        local desc = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
        desc:SetPoint("TOPRIGHT", s, "TOPRIGHT", -18, -6)
        desc:SetJustifyH("LEFT")
        Theme:ApplyFont(desc, 12)
        s.desc = desc

        -- Card 1: Quick Access
        local card1 = CreateFrame("Frame", nil, s)
        card1:SetSize(496, 92)
        card1:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -12)
        Theme:ApplyPanelStyle(card1, Theme.bgMain, Theme.borderSubtle)
        s.card1 = card1

        local icon1 = card1:CreateTexture(nil, "ARTWORK")
        icon1:SetSize(36, 36)
        icon1:SetPoint("LEFT", card1, "LEFT", 14, 0)
        icon1:SetTexture("Interface\\Icons\\INV_Gizmo_02")

        local title1 = card1:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        title1:SetPoint("TOPLEFT", icon1, "TOPRIGHT", 10, 4)
        card1.title = title1

        local text1 = card1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text1:SetPoint("TOPLEFT", title1, "BOTTOMLEFT", 0, -4)
        text1:SetPoint("RIGHT", card1, "RIGHT", -12, 0)
        text1:SetJustifyH("LEFT")
        card1.desc = text1

        -- Card 2: Discord & Community
        local card2 = CreateFrame("Frame", nil, s)
        card2:SetSize(496, 120)
        card2:SetPoint("TOPLEFT", card1, "BOTTOMLEFT", 0, -12)
        Theme:ApplyPanelStyle(card2, Theme.bgMain, Theme.borderSubtle)
        s.card2 = card2

        local icon2 = card2:CreateTexture(nil, "ARTWORK")
        icon2:SetSize(36, 36)
        icon2:SetPoint("TOPLEFT", card2, "TOPLEFT", 14, -14)
        icon2:SetTexture("Interface\\Icons\\Spell_Holy_PrayerOfSpirit")

        local title2 = card2:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        title2:SetPoint("TOPLEFT", icon2, "TOPRIGHT", 10, 2)
        card2.title = title2

        local text2 = card2:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text2:SetPoint("TOPLEFT", title2, "BOTTOMLEFT", 0, -4)
        text2:SetPoint("RIGHT", card2, "RIGHT", -12, 0)
        text2:SetJustifyH("LEFT")
        card2.desc = text2

        -- Copyable Discord URL EditBox
        local discordBox = Widgets:CreateEditBox(card2, 340, 26)
        discordBox:SetPoint("TOPLEFT", text2, "BOTTOMLEFT", 0, -10)
        discordBox:SetText("https://discord.gg/VF6DnWdg5z")
        discordBox:SetAutoFocus(false)
        discordBox:SetScript("OnEditFocusGained", function(self)
            self:HighlightText()
        end)
        s.discordBox = discordBox

        local copyTip = card2:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        copyTip:SetPoint("LEFT", discordBox, "RIGHT", 10, 0)
        s.copyTip = copyTip
    end

    local L = GLF.L
    s.title:SetText("|cffFFD700" .. (L["ONBOARDING_S4_TITLE"] or "Minden készen áll a játékra!") .. "|r")
    s.desc:SetText(L["ONBOARDING_S4_SUB"] or "A karaktered beállítása sikeresen befejezödött. Bármikor módosíthatod a beállításokat.")

    s.card1.title:SetText("|cffFFD700" .. (L["ONBOARDING_S4_ACCESS_TITLE"] or "Gyors Elérés & Parancsok") .. "|r")
    s.card1.desc:SetText(L["ONBOARDING_S4_ACCESS_DESC"] or "")

    s.card2.title:SetText("|cffFFD700" .. (L["ONBOARDING_S4_DISCORD_TITLE"] or "Közösség & Hibajelentés") .. "|r")
    s.card2.desc:SetText(L["ONBOARDING_S4_DISCORD_DESC"] or "")
    s.copyTip:SetText(L["ONBOARDING_S4_COPY_TIP"] or "Ctrl+C másoláshoz")

    s:Show()
end

-- ============================================================================
-- Navigation & Finalization Handlers
-- ============================================================================
function Onboarding:OnNextClicked()
    if self.currentStep < 4 then
        self.currentStep = self.currentStep + 1
        self:RenderCurrentStep()
    else
        self:FinishOnboarding(false)
    end
end

-- Support both OnPrevClicked and OnBackClicked
function Onboarding:OnBackClicked()
    if self.currentStep > 1 then
        self.currentStep = self.currentStep - 1
        self:RenderCurrentStep()
    end
end
Onboarding.OnPrevClicked = Onboarding.OnBackClicked

function Onboarding:FinishOnboarding(isSkip)
    local myShort = GLF:GetPlayerShortName()
    GLF.db.charSetupDone = GLF.db.charSetupDone or {}
    GLF.db.charSetupDone[myShort] = true

    if not isSkip then
        if self.selectedRole == "ALT" then
            local mainName = self.enteredMainName or ""
            mainName = mainName:gsub("^%s*(.-)%s*$", "%1")
            if #mainName > 0 then
                if GLF.Modules.AltManager then
                    GLF.Modules.AltManager:SetCharacterMain(myShort, mainName)
                end
            end
        elseif self.selectedRole == "MAIN" then
            if GLF.Modules.AltManager then
                GLF.Modules.AltManager:SetMyMainCharacter(myShort)
            end
        end
    end

    if GLF.UI.onboardingFrame then
        GLF.UI.onboardingFrame:Hide()
    end

    local titleStr = GLF.L["ONBOARDING_TITLE"] or "Gyors Beállítás"
    local finishMsg = isSkip and ("|cff38D975[Guild Ledger]|r " .. titleStr .. " átugorva.") or ("|cff38D975[Guild Ledger]|r " .. titleStr .. " sikeresen befejezödött! Üdv a céhben!")
    GLF:Print(finishMsg)
    GLF.UI:ToggleMainWindow("TREASURY")
end
