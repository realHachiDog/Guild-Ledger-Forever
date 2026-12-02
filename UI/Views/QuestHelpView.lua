-- ============================================================================
-- Guild Ledger: Forever - UI/Views/QuestHelpView.lua
-- Quest & Elite Assistance ("I Need Help") View
-- Features:
--   1. Quest Log Scanner Dropdown + Custom Free-Text Request
--   2. Category Selector (Elite, Quest Chain, PvP Assist, Escort, General)
--   3. Note with Strict 180-Character Limit & Live Counter
--   4. Dynamic Height Request Cards (72px to 108px)
--   5. Interactive Quest Details GameTooltip on Hover
--   6. One-Click Assist/Invite, Whisper, Announce, and Auto-Resolve
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local QuestHelpView = {
    selectedQuestIndex = "CUSTOM",
    selectedCategory = "ELITE",
    cards = {},
    activeQuests = {},
}
GLF.Views["QUEST_HELP"] = QuestHelpView

local CATEGORY_COLORS = {
    ELITE   = { r = 1.00, g = 0.49, b = 0.04, hex = "|cffFF7D0A", icon = "Interface\\Icons\\Spell_Shadow_DeathScream", titleKey = "HELP_CAT_ELITE", title = "Elite" },
    CHAIN   = { r = 0.20, g = 0.80, b = 1.00, hex = "|cff33CCFF", icon = "Interface\\Icons\\INV_Scroll_03", titleKey = "HELP_CAT_CHAIN", title = "Chain" },
    PVP     = { r = 0.96, g = 0.26, b = 0.21, hex = "|cffF54242", icon = "Interface\\Icons\\INV_Weapon_ShortBlade_05", titleKey = "HELP_CAT_PVP", title = "PvP" },
    ESCORT  = { r = 0.22, g = 0.85, b = 0.46, hex = "|cff38D975", icon = "Interface\\Icons\\INV_Shield_06", titleKey = "HELP_CAT_ESCORT", title = "Escort" },
    GENERAL = { r = 0.90, g = 0.78, b = 0.25, hex = "|cffE5B842", icon = "Interface\\Icons\\INV_Misc_QuestionMark", titleKey = "HELP_CAT_GENERAL", title = "General" },
}

local CATEGORIES = {
    { id = "ELITE",   icon = "Interface\\Icons\\Spell_Shadow_DeathScream", labelKey = "HELP_CAT_ELITE",   fallback = "Elite",   color = "|cffFF7D0A" },
    { id = "CHAIN",   icon = "Interface\\Icons\\INV_Scroll_03",             labelKey = "HELP_CAT_CHAIN",   fallback = "Chain",   color = "|cff66CCFF" },
    { id = "PVP",     icon = "Interface\\Icons\\INV_Weapon_ShortBlade_05", labelKey = "HELP_CAT_PVP",     fallback = "PvP",     color = "|cffF56565" },
    { id = "ESCORT",  icon = "Interface\\Icons\\INV_Shield_06",            labelKey = "HELP_CAT_ESCORT",  fallback = "Escort",  color = "|cff38D975" },
    { id = "GENERAL", icon = "Interface\\Icons\\INV_Misc_QuestionMark",     labelKey = "HELP_CAT_GENERAL", fallback = "General", color = "|cffD1D5DB" },
}

-- ============================================================================
-- Main View Layout Construction
-- ============================================================================
function QuestHelpView:Create(parent)
    if self.frame then return self.frame end

    local frame = CreateFrame("Frame", "GuildLedgerForeverQuestHelpView", parent)
    frame:SetAllPoints(parent)
    self.frame = frame

    -- Top Header Panel: Request Composer
    local composer = CreateFrame("Frame", nil, frame)
    composer:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -10)
    composer:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -10)
    composer:SetHeight(136)
    composer:SetFrameLevel(frame:GetFrameLevel() + 5)
    Theme:ApplyPanelStyle(composer, Theme.bgCard, Theme.borderGold)
    self.composer = composer

    local compTitle = composer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    compTitle:SetPoint("TOPLEFT", composer, "TOPLEFT", 12, -10)
    compTitle:SetText("|cffE5B842" .. (L["HELP_HEADER"] or "I NEED HELP - POST A REQUEST") .. "|r")
    self.compTitle = compTitle

    local compSub = composer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    compSub:SetPoint("LEFT", compTitle, "RIGHT", 10, 0)
    compSub:SetText("|cff8892A0" .. (L["HELP_SUBTITLE"] or "Ask guildmates for assistance with tough quests, elites, or PvP defense") .. "|r")
    self.compSub = compSub

    -- 1. Quest Log Dropdown
    local questLabel = composer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    questLabel:SetPoint("TOPLEFT", composer, "TOPLEFT", 12, -34)
    questLabel:SetWidth(138)
    questLabel:SetJustifyH("LEFT")
    questLabel:SetText("|cffE5B842" .. (L["HELP_QUEST_TASK"] or "Quest / Task:") .. "|r")
    self.questLabel = questLabel

    local questDD = Widgets:CreateDropdown(composer, 220, 24, {
        { value = "CUSTOM", text = "|cff66CCFF" .. (L["HELP_CUSTOM_REQUEST"] or "[ Custom Request / Non-Quest ]") .. "|r" },
    }, "CUSTOM", function(val)
        self:OnQuestSelected(val)
    end)
    questDD:SetPoint("TOPLEFT", composer, "TOPLEFT", 155, -30)
    questDD:SetFrameLevel(composer:GetFrameLevel() + 2)
    self.questDD = questDD

    -- Refresh Quest Log button
    local refreshBtn = Widgets:CreateButton(composer, "|TInterface\\Buttons\\UI-RefreshButton:16:16:0:0|t", 24, 24, function()
        self:RefreshQuestDropdown()
    end)
    refreshBtn:SetPoint("LEFT", questDD, "RIGHT", 4, 0)
    refreshBtn:SetFrameLevel(composer:GetFrameLevel() + 2)
    refreshBtn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:AddLine("Refresh Quest Log", 1, 0.85, 0)
        GameTooltip:AddLine("Re-scans your active quest log for newly accepted quests.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    refreshBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Custom title input box (visible when CUSTOM is selected)
    local customInput = Widgets:CreateEditBox(composer, 265, 24, L["HELP_WHAT_NEED"] or "What do you need help with?...")
    customInput:SetPoint("LEFT", refreshBtn, "RIGHT", 6, 0)
    customInput:SetFrameLevel(composer:GetFrameLevel() + 2)
    customInput:SetMaxLetters(60)
    self.customInput = customInput

    -- 2. Category Selector Buttons
    local catLabel = composer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    catLabel:SetPoint("TOPLEFT", composer, "TOPLEFT", 12, -66)
    catLabel:SetWidth(138)
    catLabel:SetJustifyH("LEFT")
    catLabel:SetText("|cffE5B842" .. (L["HELP_CATEGORY"] or "Category:") .. "|r")
    self.catLabel = catLabel

    self.categoryButtons = {}
    for idx, cat in ipairs(CATEGORIES) do
        local catText = "|T" .. cat.icon .. ":13:13:0:0|t " .. (L[cat.labelKey] or cat.fallback)
        local btn = Widgets:CreateButton(composer, catText, 98, 22, function()
            self.selectedCategory = cat.id
            self:UpdateCategoryButtons()
        end)
        btn:SetPoint("TOPLEFT", composer, "TOPLEFT", 155 + (idx - 1) * 104, -64)
        btn:SetFrameLevel(composer:GetFrameLevel() + 2)
        btn.catID = cat.id
        btn.catDef = cat

        local ind = btn:CreateTexture(nil, "OVERLAY")
        ind:SetHeight(2)
        ind:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 3, 1)
        ind:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 1)
        ind:SetColorTexture(1.0, 0.82, 0.15, 1.0)
        ind:Hide()
        btn.activeIndicator = ind

        self.categoryButtons[cat.id] = btn
    end

    -- 3. Note EditBox (Strict 180 chars limit) + Live Character Counter
    local noteLabel = composer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    noteLabel:SetPoint("TOPLEFT", composer, "TOPLEFT", 12, -98)
    noteLabel:SetWidth(138)
    noteLabel:SetJustifyH("LEFT")
    noteLabel:SetText("|cffE5B842" .. (L["HELP_NOTE_LOC"] or "Note / Location:") .. "|r")
    self.noteLabel = noteLabel

    local noteInput = Widgets:CreateEditBox(composer, 355, 24, L["HELP_NOTE_PH"] or "e.g. Waiting at crypt entrance, need tank/dps! (Optional)")
    noteInput:SetPoint("TOPLEFT", composer, "TOPLEFT", 155, -94)
    noteInput:SetFrameLevel(composer:GetFrameLevel() + 2)
    noteInput:SetMaxLetters(180)
    self.noteInput = noteInput

    local charCounter = composer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    charCounter:SetPoint("LEFT", noteInput, "RIGHT", 8, 0)
    charCounter:SetText("|cff8892A0(0/180)|r")
    self.charCounter = charCounter

    noteInput.onTextChanged = function(text, userInput)
        local len = string.len(text or "")
        charCounter:SetText(string.format("|cff8892A0(%d/180)|r", len))
    end

    -- Post / Submit Button
    local postBtn = Widgets:CreateButton(composer, L["HELP_POST_BTN"] or "+ Post Request", 150, 26, function()
        self:SubmitPost()
    end, true)
    postBtn:SetPoint("BOTTOMRIGHT", composer, "BOTTOMRIGHT", -12, 10)
    postBtn:SetFrameLevel(composer:GetFrameLevel() + 2)
    self.postBtn = postBtn

    -- My Active Request Quick Controls (Repost / Resolve)
    local myControls = CreateFrame("Frame", nil, composer)
    myControls:SetPoint("RIGHT", postBtn, "LEFT", -8, 0)
    myControls:SetSize(210, 26)
    myControls:SetFrameLevel(composer:GetFrameLevel() + 2)
    myControls:Hide()
    self.myControls = myControls

    local announceBtn = Widgets:CreateButton(myControls, L["LFG_REPOST_BTN"] or "Repost", 96, 26, function()
        if GLF.Modules.QuestHelpManager then
            GLF.Modules.QuestHelpManager:AnnounceToGuild()
        end
    end)
    announceBtn:SetPoint("LEFT", myControls, "LEFT", 0, 0)
    announceBtn:SetFrameLevel(composer:GetFrameLevel() + 3)
    announceBtn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:AddLine("|cffE5B842Repost to Guild Chat|r")
        GameTooltip:AddLine("Broadcasts an announcement to Guild Chat and bumps your request.", 0.8, 0.8, 0.8)
        local rem = GLF.Modules.QuestHelpManager and GLF.Modules.QuestHelpManager:GetAnnounceCooldownRemaining() or 0
        if rem > 0 then
            GameTooltip:AddLine(string.format("Cooldown remaining: |cffFFD700%ds|r", rem), 1, 0.8, 0.2)
        else
            GameTooltip:AddLine("|cff38D975Ready to repost!|r")
        end
        GameTooltip:Show()
    end)
    announceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    announceBtn:SetScript("OnUpdate", function(selfBtn, elapsed)
        selfBtn.elapsed = (selfBtn.elapsed or 0) + elapsed
        if selfBtn.elapsed < 0.5 then return end
        selfBtn.elapsed = 0
        local rem = GLF.Modules.QuestHelpManager and GLF.Modules.QuestHelpManager:GetAnnounceCooldownRemaining() or 0
        if rem > 0 then
            selfBtn:SetText(string.format("%ds", rem))
            selfBtn:Disable()
            Theme:ApplyPanelStyle(selfBtn, Theme.bgInput, Theme.borderSubtle)
        else
            selfBtn:SetText(L["LFG_REPOST_BTN"] or "Repost")
            selfBtn:Enable()
            Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, Theme.borderGold)
        end
    end)

    local resolveBtn = Widgets:CreateButton(myControls, L["HELP_RESOLVE_BTN"] or "Resolve", 96, 26, function()
        if GLF.Modules.QuestHelpManager then
            GLF.Modules.QuestHelpManager:RemoveRequest(nil, "resolved")
        end
    end)
    resolveBtn:SetPoint("LEFT", announceBtn, "RIGHT", 6, 0)
    resolveBtn:SetFrameLevel(composer:GetFrameLevel() + 3)

    -- Bottom Requests Board (ScrollCanvas)
    local board = Widgets:CreateScrollCanvas(frame, 700, 360)
    board:SetPoint("TOPLEFT", composer, "BOTTOMLEFT", 0, -10)
    board:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 12)
    board:SetFrameLevel(frame:GetFrameLevel() + 1)
    self.board = board

    -- Hook View Show to refresh quest dropdown
    frame:SetScript("OnShow", function()
        self:RefreshQuestDropdown()
    end)

    frame:RegisterEvent("QUEST_LOG_UPDATE")
    frame:SetScript("OnEvent", function(selfFrame, event)
        if event == "QUEST_LOG_UPDATE" and frame:IsShown() then
            self:RefreshQuestDropdown()
        end
    end)

    self:UpdateCategoryButtons()
    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(frame)
    end
    return frame
end

-- ============================================================================
-- Category Button State
-- ============================================================================
function QuestHelpView:UpdateCategoryButtons()
    for catID, btn in pairs(self.categoryButtons or {}) do
        local cat = btn.catDef
        local catTitle = cat and (L[cat.labelKey] or cat.fallback) or catID
        local catIcon = cat and cat.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
        if catID == self.selectedCategory then
            Theme:ApplyPanelStyle(btn, { 0.16, 0.28, 0.44, 1.00 }, { 1.00, 0.82, 0.15, 1.00 })
            if btn.activeIndicator then btn.activeIndicator:Show() end
            btn:SetAlpha(1.0)
            if btn.label then
                btn.label:SetText("|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t " .. catTitle)
                btn.label:SetTextColor(1.00, 0.90, 0.35, 1.00)
            end
        else
            Theme:ApplyPanelStyle(btn, { 0.08, 0.09, 0.12, 0.70 }, Theme.borderSubtle)
            if btn.activeIndicator then btn.activeIndicator:Hide() end
            btn:SetAlpha(0.55)
            if btn.label then
                btn.label:SetText("|T" .. catIcon .. ":13:13:0:0|t " .. catTitle)
                btn.label:SetTextColor(0.65, 0.70, 0.78, 0.85)
            end
        end
    end
end

-- ============================================================================
-- Quest Log Dropdown Population
-- ============================================================================
function QuestHelpView:RefreshQuestDropdown()
    if not self.questDD or not GLF.Modules.QuestHelpManager then return end

    local entries = GLF.Modules.QuestHelpManager:GetActiveQuestLogEntries()
    self.activeQuests = entries or {}

    -- Sort quests by Zone alphabetically, then by Level, then by Title
    table.sort(self.activeQuests, function(a, b)
        local za = a.zone or "General"
        local zb = b.zone or "General"
        if za ~= zb then
            return za < zb
        end
        if (a.level or 0) ~= (b.level or 0) then
            return (a.level or 0) < (b.level or 0)
        end
        return (a.title or "") < (b.title or "")
    end)

    local L = GLF.L or {}
    local items = {
        { value = "CUSTOM", text = "|cff66CCFF" .. (L["HELP_CUSTOM_REQUEST"] or "[ Custom Request / Non-Quest ]") .. "|r" },
    }

    for _, q in ipairs(self.activeQuests) do
        local eliteTag = q.isElite and "|cffFF7D0A[Elite]|r " or ""
        local groupStr = (q.suggestedGroup and q.suggestedGroup > 1) and string.format(" | %dp", q.suggestedGroup) or ""
        local zoneTag = (q.zone and q.zone ~= "" and q.zone ~= "General") and string.format("|cff66CCFF[%s]|r ", q.zone) or ""
        table.insert(items, {
            value = tostring(q.questID or q.index),
            questRef = q,
            text = string.format("%s%s|cffFFD700%s|r |cff8892A0(Lv %d%s)|r", zoneTag, eliteTag, q.title, q.level, groupStr),
        })
    end

    self.questDD:SetItems(items)

    -- Default to CUSTOM request as requested
    self.selectedQuestIndex = self.selectedQuestIndex or "CUSTOM"
    self.questDD:SetValue(self.selectedQuestIndex, true)
end

function QuestHelpView:OnQuestSelected(val)
    self.selectedQuestIndex = val
    if val == "CUSTOM" then
        self.customInput:Show()
        self.selectedCategory = "GENERAL"
    else
        self.customInput:Hide()
        -- Auto-detect category from quest info
        local matched = nil
        for _, q in ipairs(self.activeQuests) do
            if tostring(q.questID or q.index) == tostring(val) then
                matched = q
                break
            end
        end
        if matched then
            if matched.isElite or (matched.suggestedGroup and matched.suggestedGroup > 1) then
                self.selectedCategory = "ELITE"
            else
                self.selectedCategory = "GENERAL"
            end
        end
    end
    self:UpdateCategoryButtons()
end

-- ============================================================================
-- Form Submission
-- ============================================================================
function QuestHelpView:SubmitPost()
    if not GLF.Modules.QuestHelpManager then return end

    local qTitle = "Help Request"
    local qLevel = UnitLevel("player") or 1
    local qID = 0
    local isElite = (self.selectedCategory == "ELITE")
    local suggestedGroup = isElite and 3 or 0
    local zone = GetZoneText() or ""
    local qDesc = ""
    local qObjectives = ""

    if self.selectedQuestIndex == "CUSTOM" then
        local customTxt = self.customInput:GetText()
        if not customTxt or string.gsub(customTxt, "%s+", "") == "" then
            GLF:Print("|cffF56565[I need help]|r Please enter a title for your custom request.")
            return
        end
        qTitle = customTxt
    else
        local matched = nil
        for _, q in ipairs(self.activeQuests) do
            if tostring(q.questID or q.index) == tostring(self.selectedQuestIndex) then
                matched = q
                break
            end
        end
        if matched then
            qTitle = matched.title
            qLevel = matched.level
            qID = matched.questID
            isElite = matched.isElite or (self.selectedCategory == "ELITE")
            suggestedGroup = matched.suggestedGroup
            zone = matched.zone
            qDesc = matched.questDesc
            qObjectives = table.concat(matched.objectives or {}, "\n")
        else
            qTitle = "Quest Assist"
        end
    end

    local noteTxt = self.noteInput:GetText() or ""

    local postData = {
        questID = qID,
        questTitle = qTitle,
        questLevel = qLevel,
        isElite = isElite,
        suggestedGroup = suggestedGroup,
        zone = zone,
        category = self.selectedCategory or "GENERAL",
        note = noteTxt,
        questDesc = qDesc,
        questObjectives = qObjectives,
    }

    local success, err = GLF.Modules.QuestHelpManager:PostHelpRequest(postData)
    if success then
        GLF:Print(string.format("|cff38D975[I need help]|r Posted request for |cffFFD700%s|r!", qTitle))
        self:Refresh()
    end
end

function QuestHelpView:UpdateLocaleTexts()
    local L = GLF.L
    if self.compTitle then self.compTitle:SetText("|cffE5B842" .. (L["HELP_HEADER"] or "I NEED HELP - POST A REQUEST") .. "|r") end
    if self.compSub then self.compSub:SetText("|cff8892A0" .. (L["HELP_SUBTITLE"] or "Ask guildmates for assistance with tough quests, elites, or PvP defense") .. "|r") end
    if self.questLabel then self.questLabel:SetText("|cffE5B842" .. (L["HELP_QUEST_TASK"] or "Quest / Task:") .. "|r") end
    if self.catLabel then self.catLabel:SetText("|cffE5B842" .. (L["HELP_CATEGORY"] or "Category:") .. "|r") end
    if self.noteLabel then self.noteLabel:SetText("|cffE5B842" .. (L["HELP_NOTE_LOC"] or "Note / Location:") .. "|r") end
    if self.categoryButtons then
        for _, cat in ipairs(CATEGORIES) do
            local btn = self.categoryButtons[cat.id]
            if btn and btn.label then
                local catText = "|T" .. cat.icon .. ":13:13:0:0|t " .. (L[cat.labelKey] or cat.fallback)
                btn.label:SetText(catText)
            end
        end
    end
end

-- ============================================================================
-- View Refresh & Dynamic Card Rendering (Bounds: 72px min, 108px max)
-- ============================================================================
function QuestHelpView:Refresh()
    if not self.frame or not self.board then return end
    if not GLF.Modules.QuestHelpManager then return end
    self:UpdateLocaleTexts()

    local requests = GLF.Modules.QuestHelpManager:GetActiveRequests()
    local myName = GLF:ShortName(GLF:GetPlayerShortName())
    local myReq = GLF.Modules.QuestHelpManager:GetMyActiveRequest()

    -- Update Top Composer State for Existing Request
    if myReq then
        self.postBtn:SetText(L["HELP_UPDATE_BTN"] or "Update Request")
        self.myControls:Show()
    else
        self.postBtn:SetText(L["HELP_POST_BTN"] or "+ Post Request")
        self.myControls:Hide()
    end

    local content = self.board.content
    for _, card in ipairs(self.cards) do
        card:Hide()
    end

    self.board:SetEmptyState(#requests == 0,
        L["HELP_EMPTY_STATE"] or "No active guild help requests right now.\nHave a tough elite, chain quest, or need backup?\nFill out the form above and click '+ Post Request'!")

    local currentY = 0

    for i, req in ipairs(requests) do
        local card = self.cards[i]
        if not card then
            card = CreateFrame("Frame", nil, content)
            card:SetPoint("LEFT", content, "LEFT", 2, 0)
            card:SetPoint("RIGHT", content, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            -- Left vertical color accent stripe
            local accent = card:CreateTexture(nil, "OVERLAY")
            accent:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
            accent:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
            accent:SetWidth(4)
            card.accent = accent

            -- Modern Category / Quest Icon Box (40x40)
            local iconBox = CreateFrame("Frame", nil, card)
            iconBox:SetSize(40, 40)
            iconBox:SetPoint("LEFT", card, "LEFT", 12, 0)
            Theme:ApplyPanelStyle(iconBox, { 0.04, 0.05, 0.08, 0.95 }, Theme.borderSubtle)
            card.iconBox = iconBox

            local icon = iconBox:CreateTexture(nil, "ARTWORK")
            icon:SetPoint("TOPLEFT", iconBox, "TOPLEFT", 2, -2)
            icon:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -2, 2)
            card.icon = icon

            -- Header Line: Requester Name & Level
            local headerLine = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
            headerLine:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 12, -1)
            card.headerLine = headerLine

            -- Category Badge / Pill
            local catBadge = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            catBadge:SetPoint("LEFT", headerLine, "RIGHT", 8, 0)
            card.catBadge = catBadge

            -- Time ago string
            local timeLine = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            timeLine:SetPoint("LEFT", catBadge, "RIGHT", 6, 0)
            card.timeLine = timeLine

            -- Quest Button / Tooltip Anchor
            local questBadge = CreateFrame("Button", nil, card)
            questBadge:SetHeight(18)
            questBadge:SetPoint("TOPLEFT", headerLine, "BOTTOMLEFT", 0, -4)
            questBadge:SetPoint("RIGHT", card, "RIGHT", -185, 0)

            local questText = questBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            questText:SetAllPoints(questBadge)
            questText:SetJustifyH("LEFT")
            questText:SetWordWrap(false)
            questBadge.questText = questText
            card.questBadge = questBadge

            -- Note box (Dynamic 1-2 line wrap)
            local noteText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            noteText:SetPoint("TOPLEFT", questBadge, "BOTTOMLEFT", 0, -3)
            noteText:SetPoint("RIGHT", card, "RIGHT", -185, 0)
            noteText:SetJustifyH("LEFT")
            noteText:SetWordWrap(true)
            card.noteText = noteText

            -- Action Buttons (Right Aligned)
            -- Assist / Invite Button
            local assistBtn = Widgets:CreateButton(card, L["HELP_ASSIST_BTN"] or "Assist", 86, 22)
            assistBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)
            card.assistBtn = assistBtn

            -- GPS Route Button (left of Assist)
            local gpsBtn = Widgets:CreateButton(card, "|cff66CCFFGPS|r", 54, 22)
            gpsBtn:SetPoint("RIGHT", assistBtn, "LEFT", -4, 0)
            Theme:ApplyPanelStyle(gpsBtn, { 0.08, 0.16, 0.24, 0.95 }, Theme.borderCyan)
            card.gpsBtn = gpsBtn

            -- Clickable Live Travel ETA Badge (under GPS button -> opens World Map on requester)
            local etaBtn = CreateFrame("Button", nil, card)
            etaBtn._glfFrame = true
            etaBtn:SetSize(54, 20)
            etaBtn:SetPoint("TOP", gpsBtn, "BOTTOM", 0, -3)
            local etaText = etaBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if Theme and Theme.ApplyFont then Theme:ApplyFont(etaText) end
            etaText:SetAllPoints(etaBtn)
            etaText:SetJustifyH("CENTER")
            etaBtn.text = etaText
            local etaHl = etaBtn:CreateTexture(nil, "HIGHLIGHT")
            etaHl:SetAllPoints()
            etaHl:SetColorTexture(0.4, 0.8, 1.0, 0.14)
            card.etaBtn = etaBtn

            -- Whisper Button
            local whisperBtn = Widgets:CreateButton(card, L["BTN_WHISPER"] or "Whisper", 86, 20)
            whisperBtn:SetPoint("TOP", assistBtn, "BOTTOM", 0, -3)
            card.whisperBtn = whisperBtn

            -- Inspect Button
            local inspectBtn = Widgets:CreateButton(card, L["BTN_INSPECT"] or "Inspect", 86, 20)
            inspectBtn:SetPoint("TOP", whisperBtn, "BOTTOM", 0, -3)
            card.inspectBtn = inspectBtn

            -- Creator Controls: Repost & Mark as Resolved
            local announceBtn = Widgets:CreateButton(card, L["LFG_REPOST_BTN"] or "Repost", 86, 22)
            announceBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)
            card.announceBtn = announceBtn

            announceBtn:SetScript("OnEnter", function(b)
                GameTooltip:SetOwner(b, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffE5B842" .. (L["LFG_REPOST_TOOLTIP"] or "Repost to Guild Chat") .. "|r")
                GameTooltip:AddLine("Broadcasts an announcement to Guild Chat and bumps your request.", 0.8, 0.8, 0.8)
                local rem = GLF.Modules.QuestHelpManager and GLF.Modules.QuestHelpManager:GetAnnounceCooldownRemaining() or 0
                if rem > 0 then
                    GameTooltip:AddLine(string.format("Cooldown remaining: |cffFFD700%ds|r", rem), 1, 0.8, 0.2)
                else
                    GameTooltip:AddLine("|cff38D975Ready to repost!|r")
                end
                GameTooltip:Show()
            end)
            announceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            announceBtn:SetScript("OnUpdate", function(selfBtn, elapsed)
                selfBtn.elapsed = (selfBtn.elapsed or 0) + elapsed
                if selfBtn.elapsed < 0.5 then return end
                selfBtn.elapsed = 0
                local rem = GLF.Modules.QuestHelpManager and GLF.Modules.QuestHelpManager:GetAnnounceCooldownRemaining() or 0
                if rem > 0 then
                    selfBtn:SetText(string.format("%ds", rem))
                    selfBtn:Disable()
                    Theme:ApplyPanelStyle(selfBtn, Theme.bgInput, Theme.borderSubtle)
                else
                    selfBtn:SetText(L["LFG_REPOST_BTN"] or "Repost")
                    selfBtn:Enable()
                    Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, Theme.borderGold)
                end
            end)

            local resolveBtn = Widgets:CreateButton(card, L["HELP_RESOLVE_BTN"] or "Resolved", 86, 22)
            resolveBtn:SetPoint("TOP", announceBtn, "BOTTOM", 0, -4)
            card.resolveBtn = resolveBtn

            -- Officer / GM Remove ("X")
            local removeBtn = Widgets:CreateButton(card, "|cffF56565X|r", 22, 22)
            removeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6)
            card.removeBtn = removeBtn

            self.cards[i] = card
        end

        local isMyOwn = (GLF:ShortName(req.requester) == myName)
        local isOfficer = (GLF.IsPlayerOfficerOrGM and GLF:IsPlayerOfficerOrGM()) or false

        -- Category visuals & accent color
        local catInfo = CATEGORY_COLORS[req.category or "GENERAL"] or CATEGORY_COLORS.GENERAL
        card.accent:SetColorTexture(catInfo.r, catInfo.g, catInfo.b, 1)
        Theme:ApplyPanelStyle(card.iconBox, { 0.04, 0.05, 0.08, 0.95 }, { catInfo.r, catInfo.g, catInfo.b, 0.85 })
        card.icon:SetTexture(catInfo.icon)

        -- Dynamic Card Height calculation
        local hasNote = req.note and req.note ~= ""
        local cardH = hasNote and 96 or 82
        if hasNote and string.len(req.note) > 75 then
            cardH = 108
        end
        card:SetHeight(cardH)
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -currentY)

        -- Header text
        local colorizedName = Theme:ColorizeClass(req.requester or "Member", req.class or "WARRIOR")
        card.headerLine:SetText(string.format("%s |cff8892A0(Lv %d)|r", colorizedName, req.level or 1))

        -- Category pill styling
        local catName = L[catInfo.titleKey] or catInfo.title or req.category or "GENERAL"
        card.catBadge:SetText(string.format("[%s%s|r]", catInfo.hex, string.upper(catName)))

        -- Time ago
        local ageSec = math.max(0, GetServerTime() - (req.createdAt or GetServerTime()))
        local timeAgoStr = (ageSec < 60) and (L["TIME_JUST_NOW"] or "just now") or (math.floor(ageSec / 60) .. "m ago")
        card.timeLine:SetText("|cff8892A0- " .. timeAgoStr .. "|r")

        -- Quest text & Tooltip
        local eliteMark = req.isElite and "|cffFF7D0A[Elite]|r " or ""
        local zoneStr = (req.zone and req.zone ~= "") and (" |cff66CCFF- " .. req.zone .. "|r") or ""
        local qLabel = L["HELP_QUEST_TASK"] or "Quest:"
        card.questBadge.questText:SetText(string.format("%s %s|cffFFD700%s|r |cff8892A0(Lv %d)|r%s",
            qLabel, eliteMark, req.questTitle, req.questLevel, zoneStr))

        card.questBadge:SetScript("OnEnter", function(b)
            GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
            GameTooltip:AddLine(req.questTitle, 1, 0.85, 0)
            GameTooltip:AddLine(string.format("Level %d %s | Zone: %s",
                req.questLevel, req.isElite and "(Elite)" or "", req.zone or "Any"), 0.7, 0.7, 0.7)

            if req.suggestedGroup and req.suggestedGroup > 1 then
                GameTooltip:AddLine(string.format("Suggested Players: %d", req.suggestedGroup), 0.4, 0.8, 1)
            end

            if (req.questObjectives and req.questObjectives ~= "") or (req.questDesc and req.questDesc ~= "") then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Objectives / Details:", 0.9, 0.9, 0.9)
                local txt = (req.questObjectives and req.questObjectives ~= "") and req.questObjectives or req.questDesc
                GameTooltip:AddLine(txt, 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        card.questBadge:SetScript("OnLeave", function() GameTooltip:Hide() end)

        -- Note
        if hasNote then
            card.noteText:SetText(string.format("|cffC4CFDE\"%s\"|r", req.note))
            card.noteText:Show()
        else
            card.noteText:Hide()
        end

        -- Subtle card hover highlight with category glow
        card:SetScript("OnEnter", function()
            Theme:ApplyPanelStyle(card, Theme.bgCardHover, { catInfo.r, catInfo.g, catInfo.b, 0.50 })
        end)
        card:SetScript("OnLeave", function()
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)
        end)

        -- Action Buttons Configuration
        if isMyOwn then
            card.assistBtn:Hide()
            card.whisperBtn:Hide()
            card.inspectBtn:Hide()
            if card.gpsBtn then card.gpsBtn:Hide() end
            if card.etaBtn then card.etaBtn:Hide() end
            card.announceBtn:SetText(L["LFG_REPOST_BTN"] or "Repost")
            card.announceBtn:Show()
            card.resolveBtn:SetText(L["HELP_RESOLVE_BTN"] or "Resolved")
            card.resolveBtn:Show()
            card.removeBtn:Hide()

            card.announceBtn:SetScript("OnClick", function()
                if GLF.Modules.QuestHelpManager then
                    GLF.Modules.QuestHelpManager:AnnounceToGuild()
                end
            end)

            card.resolveBtn:SetScript("OnClick", function()
                if GLF.Modules.QuestHelpManager then
                    GLF.Modules.QuestHelpManager:RemoveRequest(nil, "resolved")
                end
            end)
        else
            card.announceBtn:Hide()
            card.resolveBtn:Hide()

            if isOfficer then
                card.removeBtn:Show()
                card.removeBtn:ClearAllPoints()
                card.removeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -8)

                card.assistBtn:ClearAllPoints()
                card.assistBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -32, -8)

                card.removeBtn:SetScript("OnClick", function()
                    Widgets:ShowConfirmDialog(
                        "|cffF56565REMOVE HELP REQUEST|r",
                        string.format("Are you sure you want to remove the help request by |cffFFD700%s|r?", req.requester),
                        "Yes, Remove",
                        function()
                            if GLF.Modules.QuestHelpManager then
                                GLF.Modules.QuestHelpManager:RemoveRequest(req.requester, "officer_removed")
                            end
                        end
                    )
                end)
            else
                card.removeBtn:Hide()
                card.assistBtn:ClearAllPoints()
                card.assistBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, -8)
            end

            card.whisperBtn:ClearAllPoints()
            card.whisperBtn:SetPoint("TOP", card.assistBtn, "BOTTOM", 0, -3)

            card.inspectBtn:ClearAllPoints()
            card.inspectBtn:SetPoint("TOP", card.whisperBtn, "BOTTOM", 0, -3)

            card.assistBtn:SetText(L["HELP_ASSIST_BTN"] or "Assist")
            card.whisperBtn:SetText(L["BTN_WHISPER"] or "Whisper")
            card.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")

            card.assistBtn:Show()
            card.whisperBtn:Show()
            card.inspectBtn:Show()

            local reqName = req.requester
            local reqQuestTitle = req.questTitle

            -- Live Travel Route & ETA to Requester
            local router = GLF.Modules and GLF.Modules.MultimodalRouter
            local bestPlan, _, _, _, rMapID, rMX, rMY = nil, nil, nil, nil, nil, nil, nil
            if router and router.EstimateRouteToMember then
                bestPlan, _, _, _, rMapID, rMX, rMY = router:EstimateRouteToMember(reqName)
            end

            if card.gpsBtn then
                card.gpsBtn:ClearAllPoints()
                card.gpsBtn:SetPoint("RIGHT", card.assistBtn, "LEFT", -4, 0)
                if bestPlan then
                    card.gpsBtn:Enable()
                    Theme:ApplyPanelStyle(card.gpsBtn, { 0.08, 0.16, 0.24, 0.95 }, Theme.borderCyan)
                else
                    card.gpsBtn:Enable()
                    Theme:ApplyPanelStyle(card.gpsBtn, Theme.bgCard, Theme.borderSubtle)
                end
                card.gpsBtn:Show()
                card.gpsBtn:SetScript("OnClick", function()
                    if router and router.RouteToMember then
                        router:RouteToMember(reqName, reqQuestTitle, false)
                    end
                end)
                card.gpsBtn:SetScript("OnEnter", function(b)
                    GameTooltip:SetOwner(b, "ANCHOR_TOP")
                    GameTooltip:ClearLines()
                    GameTooltip:AddLine("|cff66CCFFGPS:|r " .. tostring(reqName), 1, 1, 1)
                    if bestPlan and bestPlan.steps then
                        local mins = math.max(1, math.floor((bestPlan.totalSec or 0) / 60 + 0.5))
                        GameTooltip:AddLine(string.format("|cff38D975~%d min|r", mins), 0.7, 0.95, 0.7)
                        for idx, st in ipairs(bestPlan.steps) do
                            GameTooltip:AddLine(string.format("  %d. %s", idx, st.text or ""), 0.85, 0.85, 0.85, true)
                        end
                    else
                        GameTooltip:AddLine("Click to plan route to this guildmate.", 0.8, 0.8, 0.8, true)
                    end
                    GameTooltip:Show()
                end)
                card.gpsBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            end

            if card.etaBtn then
                card.etaBtn:ClearAllPoints()
                card.etaBtn:SetPoint("TOP", card.gpsBtn, "BOTTOM", 0, -3)
                if bestPlan and bestPlan.totalSec then
                    local mins = math.max(1, math.floor(bestPlan.totalSec / 60 + 0.5))
                    local col = (mins <= 3) and "|cff38D975" or ((mins <= 8) and "|cff66CCFF" or "|cffE5B842")
                    card.etaBtn.text:SetText(string.format("%s~%dm|r", col, mins))
                    card.etaBtn:Show()
                    card.etaBtn:SetScript("OnClick", function()
                        if rMapID and rMX and rMY and GLF.LocationBridge and GLF.LocationBridge.ShowOnMap then
                            GLF.LocationBridge:ShowOnMap(rMapID, rMX, rMY)
                        end
                    end)
                    card.etaBtn:SetScript("OnEnter", function(b)
                        GameTooltip:SetOwner(b, "ANCHOR_TOP")
                        GameTooltip:ClearLines()
                        GameTooltip:AddLine(string.format("|cffE5B842%s|r (~%d min)", tostring(reqName), mins), 1, 1, 1)
                        if bestPlan.steps then
                            for idx, st in ipairs(bestPlan.steps) do
                                GameTooltip:AddLine(string.format("  %d. %s", idx, st.text or ""), 0.85, 0.85, 0.85, true)
                            end
                        end
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("|cff38D975Click:|r Show on World Map", 0.6, 0.8, 1)
                        GameTooltip:Show()
                    end)
                    card.etaBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
                else
                    card.etaBtn:Hide()
                end
            end

            card.inspectBtn:SetScript("OnClick", function()
                if GLF.UI and GLF.UI.ShowInspectModal then
                    GLF.UI:ShowInspectModal(reqName)
                end
            end)

            card.assistBtn:SetScript("OnClick", function()
                if GLF.Compat and GLF.Compat.InviteUnit then
                    GLF.Compat.InviteUnit(req.requester)
                    GLF:Print(string.format("|cff38D975[I need help]|r Sent group invite to |cffFFD700%s|r!", req.requester))
                elseif InviteUnit then
                    InviteUnit(req.requester)
                    GLF:Print(string.format("|cff38D975[I need help]|r Sent group invite to |cffFFD700%s|r!", req.requester))
                end
                if (not GLF.db or not GLF.db.settings or GLF.db.settings.helpAutoGpsOnAssist ~= false) and router and router.RouteToMember then
                    router:RouteToMember(reqName, reqQuestTitle, true)
                end
            end)

            card.whisperBtn:SetScript("OnClick", function()
                if ChatFrame_OpenChat then
                    ChatFrame_OpenChat("/w " .. req.requester .. " Hey! I can help you with " .. req.questTitle .. "! ")
                end
            end)
        end

        card:Show()
        currentY = currentY + cardH + 6
    end

    content:SetHeight(math.max(currentY + 10, 100))
end
