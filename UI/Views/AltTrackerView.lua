-- ============================================================================
-- Guild Ledger: Forever - UI/Views/AltTrackerView.lua
-- 6th Tab: Guild Main & Alt Character Directory, Account Auto-Linker & Controls
-- High-Performance Virtual Scrolling Architecture (Fixed ~15-20 Card Object Pool)
-- Zero-Lag, Ultra-Low Memory (~2-3 MB) & Targeted Coordinate Micro-Updates
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local AltTrackerView = {
    searchQuery = "",
    onlineOnly = false,
    onlyWithAlts = false,
    unlinkedOnly = false,
    expandedMains = {},
    cardPool = {},
    currentGroups = {},
    totalHeight = 0,
}
GLF.Views["ALTS"] = AltTrackerView

function AltTrackerView:UpdateResponsiveSizes()
    if not self.frame or not self.listCanvas then return end
    local totalW = self.frame:GetWidth()
    if not totalW or totalW < 300 then return end
    self.listCanvas:SetWidth(totalW - 28)
end

function AltTrackerView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    self.frame = f

    -- ========================================================================
    -- Top Control & Account Main Setup Bar
    -- ========================================================================
    local topBar = CreateFrame("Frame", nil, f)
    topBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    topBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
    topBar:SetHeight(112)
    Theme:ApplyPanelStyle(topBar, Theme.bgCard, Theme.borderCyan)
    self.topBar = topBar

    -- Row 1: Account Main Status + 1-Click "Set Current Character as My Main"
    local myMainBadge = topBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(myMainBadge)
    myMainBadge:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -12)
    self.myMainBadge = myMainBadge

    local setMyMainBtn = Widgets:CreateButton(topBar, L["ALTS_SET_MY_MAIN"] or "Set Current Character as My Main", 225, 24, function()
        local myName = GLF:GetPlayerShortName()
        GLF.Modules.AltManager:SetMyMainCharacter(myName)
        AltTrackerView:Refresh()
    end, true)
    setMyMainBtn:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -8)
    self.setMyMainBtn = setMyMainBtn

    -- Row 2: Manual Link Bar (Link any Alt -> Main, great for own characters or Officers/GM)
    local linkLbl = topBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(linkLbl)
    linkLbl:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -44)
    linkLbl:SetText("|cffE5B842" .. (L["ALTS_LINK_PROMPT"] or "Link Alt -> Main:") .. "|r")
    self.linkLbl = linkLbl

    local altBox = Widgets:CreateEditBox(topBar, 145, 22, L["ALTS_ALT_NAME_PLACEHOLDER"] or "Alt Character Name...")
    altBox:SetPoint("LEFT", linkLbl, "RIGHT", 8, 0)
    self.altBox = altBox

    local arrowLbl = topBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    Theme:ApplyFont(arrowLbl)
    arrowLbl:SetPoint("LEFT", altBox, "RIGHT", 6, 0)
    arrowLbl:SetText("|cff66CCFF" .. (L["ALTS_ARROW_MAIN"] or "-> Main:") .. "|r")
    self.arrowLbl = arrowLbl

    local mainBox = Widgets:CreateEditBox(topBar, 145, 22, L["ALTS_MAIN_NAME_PLACEHOLDER"] or "Main Character Name...")
    mainBox:SetPoint("LEFT", arrowLbl, "RIGHT", 6, 0)
    self.mainBox = mainBox

    local useMeAltBtn = Widgets:CreateButton(topBar, L["ALTS_ME_AS_ALT"] or "Me as Alt", 76, 22, function()
        altBox:SetText(GLF:GetPlayerShortName())
    end)
    useMeAltBtn:SetPoint("LEFT", mainBox, "RIGHT", 6, 0)
    self.useMeAltBtn = useMeAltBtn

    local linkBtn = Widgets:CreateButton(topBar, L["ALTS_LINK_BTN"] or "+ Link Alt", 95, 22, function()
        local ok, err = GLF.Modules.AltManager:SetCharacterMain(altBox:GetText(), mainBox:GetText())
        if not ok then
            Widgets:ShowAlertDialog("|cffF56565ALT LINK ERROR|r", err or "Could not link characters.", "OK")
        else
            altBox:SetText("")
            AltTrackerView:Refresh()
        end
    end, true)
    linkBtn:SetPoint("LEFT", useMeAltBtn, "RIGHT", 6, 0)
    self.linkBtn = linkBtn

    -- Row 3: Search & Filter Pills + Summary Stats
    local searchLbl = topBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    Theme:ApplyFont(searchLbl)
    searchLbl:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -80)
    searchLbl:SetText(L["BTN_SEARCH"] or "Search:")
    self.searchLbl = searchLbl

    local searchBox = Widgets:CreateEditBox(topBar, 200, 22, L["ALTS_SEARCH_PLACEHOLDER"] or "Main or Alt character name...")
    searchBox:SetPoint("LEFT", searchLbl, "RIGHT", 8, 0)

    -- Debounced Search (200ms delay) to prevent UI hitching during fast typing
    local searchTimer = nil
    searchBox.onTextChanged = function(text, userInput)
        if searchTimer then
            searchTimer:Cancel()
            searchTimer = nil
        end
        searchTimer = C_Timer.NewTimer(0.20, function()
            searchTimer = nil
            AltTrackerView.searchQuery = text
            if AltTrackerView.listCanvas and AltTrackerView.listCanvas.scrollFrame then
                AltTrackerView.listCanvas.scrollFrame:SetVerticalScroll(0)
            end
            AltTrackerView:Refresh()
        end)
    end

    local onlineToggleBtn = Widgets:CreateButton(topBar, "[ ] " .. (L["ALTS_ONLINE_ONLY"] or "Online Only"), 110, 22, nil)
    onlineToggleBtn:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
    self.onlineToggleBtn = onlineToggleBtn

    local withAltsToggleBtn = Widgets:CreateButton(topBar, "[ ] " .. (L["ALTS_WITH_ALTS_ONLY"] or "Only With Alts"), 126, 22, nil)
    withAltsToggleBtn:SetPoint("LEFT", onlineToggleBtn, "RIGHT", 6, 0)
    self.withAltsToggleBtn = withAltsToggleBtn

    local unlinkedToggleBtn = Widgets:CreateButton(topBar, "[ ] " .. (L["ALTS_UNLINKED_ONLY"] or "Unlinked Only"), 136, 22, nil)
    unlinkedToggleBtn:SetPoint("LEFT", withAltsToggleBtn, "RIGHT", 6, 0)
    self.unlinkedToggleBtn = unlinkedToggleBtn

    local function UpdateFilterButtons()
        local onlineText = L["ALTS_ONLINE_ONLY"] or "Online Only"
        local withAltsText = L["ALTS_WITH_ALTS_ONLY"] or "Only With Alts"
        local unlinkedText = L["ALTS_UNLINKED_ONLY"] or "Unlinked Only"

        if AltTrackerView.onlineOnly then
            onlineToggleBtn.label:SetText("|cff38D975[x] " .. onlineText .. "|r")
            Theme:ApplyPanelStyle(onlineToggleBtn, Theme.bgCardHover, Theme.borderCyan)
        else
            onlineToggleBtn.label:SetText("|cff8892A0[ ] " .. onlineText .. "|r")
            Theme:ApplyPanelStyle(onlineToggleBtn, Theme.bgInput, Theme.borderSubtle)
        end

        if AltTrackerView.onlyWithAlts then
            withAltsToggleBtn.label:SetText("|cff66CCFF[x] " .. withAltsText .. "|r")
            Theme:ApplyPanelStyle(withAltsToggleBtn, Theme.bgCardHover, Theme.borderCyan)
        else
            withAltsToggleBtn.label:SetText("|cff8892A0[ ] " .. withAltsText .. "|r")
            Theme:ApplyPanelStyle(withAltsToggleBtn, Theme.bgInput, Theme.borderSubtle)
        end

        if AltTrackerView.unlinkedOnly then
            unlinkedToggleBtn.label:SetText("|cffFFD700[x] " .. unlinkedText .. "|r")
            Theme:ApplyPanelStyle(unlinkedToggleBtn, Theme.bgCardHover, Theme.borderCyan)
        else
            unlinkedToggleBtn.label:SetText("|cff8892A0[ ] " .. unlinkedText .. "|r")
            Theme:ApplyPanelStyle(unlinkedToggleBtn, Theme.bgInput, Theme.borderSubtle)
        end
    end
    self.UpdateFilterButtons = UpdateFilterButtons

    onlineToggleBtn:SetScript("OnClick", function()
        AltTrackerView.onlineOnly = not AltTrackerView.onlineOnly
        UpdateFilterButtons()
        AltTrackerView:Refresh()
    end)

    withAltsToggleBtn:SetScript("OnClick", function()
        AltTrackerView.onlyWithAlts = not AltTrackerView.onlyWithAlts
        if AltTrackerView.onlyWithAlts then
            AltTrackerView.unlinkedOnly = false
        end
        UpdateFilterButtons()
        AltTrackerView:Refresh()
    end)

    unlinkedToggleBtn:SetScript("OnClick", function()
        AltTrackerView.unlinkedOnly = not AltTrackerView.unlinkedOnly
        if AltTrackerView.unlinkedOnly then
            AltTrackerView.onlyWithAlts = false
        end
        UpdateFilterButtons()
        AltTrackerView:Refresh()
    end)
    UpdateFilterButtons()

    local statsSummaryBtn = CreateFrame("Button", nil, topBar)
    statsSummaryBtn:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", -12, 10)
    statsSummaryBtn:SetSize(360, 24)
    local statsSummary = statsSummaryBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(statsSummary)
    statsSummary:SetPoint("RIGHT", statsSummaryBtn, "RIGHT", 0, 0)
    self.statsSummary = statsSummary
    self.statsSummaryBtn = statsSummaryBtn

    statsSummaryBtn:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_TOPRIGHT")
        GameTooltip:AddLine("|cffE5B842" .. (L["ALTS_ROSTER_BREAKDOWN_TITLE"] or "Klan Main & Alt Leltar") .. "|r")
        GameTooltip:AddLine(" ")
        local countFmt = L["ALTS_TOOLTIP_COUNT_FMT"] or "%d"
        GameTooltip:AddDoubleLine(L["ALTS_TOOLTIP_TOTAL_CHARS"] or "Klan osszes tagja:", string.format("|cffFFFFFF" .. countFmt .. "|r", AltTrackerView.lastTotalMembers or 0))
        GameTooltip:AddDoubleLine(L["ALTS_TOOLTIP_TRUE_MAINS"] or "Valodi Fokarakterek (Mains):", string.format("|cff38D975" .. countFmt .. "|r", AltTrackerView.lastTotalMains or 0))
        GameTooltip:AddDoubleLine(L["ALTS_TOOLTIP_TOTAL_ALTS"] or "Osszes felismert Alt:", string.format("|cff66CCFF" .. countFmt .. "|r", (AltTrackerView.lastLinkedAlts or 0) + (AltTrackerView.lastUnlinkedAlts or 0)))
        GameTooltip:AddLine("--------------------------------", 0.5, 0.5, 0.5)
        GameTooltip:AddDoubleLine("  " .. (L["ALTS_TOOLTIP_LINKED_ALTS"] or "Mainhez bekotve:"), string.format("|cff38D975" .. countFmt .. "|r", AltTrackerView.lastLinkedAlts or 0))
        GameTooltip:AddDoubleLine("  " .. (L["ALTS_TOOLTIP_UNLINKED_ALTS"] or "Meg kapcsolatlan:"), string.format("|cffFFD700" .. countFmt .. "|r", AltTrackerView.lastUnlinkedAlts or 0))
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff8892A0" .. (L["ALTS_TOOLTIP_TIP"] or "Tipp: A '[x] Csak Kapcsolatlan' szurovel azonnal kilistazhatod a meg be nem kotott altokat!") .. "|r", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    statsSummaryBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- ========================================================================
    -- Main & Alt Directory Scroll Canvas (Virtual Scrolling Window)
    -- ========================================================================
    local listHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(listHdr)
    listHdr:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 0, -12)
    listHdr:SetText("|cffE5B842" .. (L["ALTS_HEADER"] or "GUILD MAIN & ALT CHARACTER DIRECTORY") .. "|r |cff8892A0" .. (L["ALTS_HEADER_SUB"] or "(Synced Across Guild)") .. "|r")
    self.listHdr = listHdr

    local listCanvas = Widgets:CreateScrollCanvas(f, 700, 405)
    listCanvas:SetPoint("TOPLEFT", listHdr, "BOTTOMLEFT", 0, -6)
    listCanvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.listCanvas = listCanvas

    -- Virtual Scrolling hook: OnVerticalScroll updates only the ~15 visible pooled cards!
    listCanvas.scrollFrame:HookScript("OnVerticalScroll", function()
        AltTrackerView:UpdateVisibleCards()
    end)

    -- Guild Armory Crawler Button (v1.7.0) - Only visible to Officers & Guild Master!
    local crawlBtn = Widgets:CreateButton(f, L["ALTS_CRAWL_GEAR"] or "Crawl Online Gear", 155, 22, function()
        AltTrackerView:PromptGuildCrawl()
    end)
    crawlBtn:SetPoint("BOTTOMRIGHT", listCanvas, "TOPRIGHT", 0, 4)
    self.crawlBtn = crawlBtn
    if not GLF:IsPlayerOfficerOrGM() then
        crawlBtn:Hide()
    end

    local elapsedThrottle = 0
    crawlBtn:SetScript("OnUpdate", function(btn, elapsed)
        elapsedThrottle = elapsedThrottle + elapsed
        if elapsedThrottle < 2.0 then return end
        elapsedThrottle = 0
        local isOfficer = GLF:IsPlayerOfficerOrGM()
        if not isOfficer then
            btn:Hide()
            return
        end
        btn:Show()
        local now = GetServerTime()
        if not now or now <= 0 then now = time() end
        local rem = (GLF.crawlCooldownUntil or 0) - now
        if rem > 0 then
            btn:SetEnabledState(false, string.format("Armory crawl cooldown active. Please wait %d seconds.", rem))
            btn:SetText(string.format("Crawl [%d:%02d]", math.floor(rem / 60), rem % 60))
        else
            btn:SetEnabledState(true)
            btn:SetText(L["ALTS_CRAWL_GEAR"] or "Crawl Online Gear")
        end
    end)

    f:SetScript("OnSizeChanged", function(frame)
        if not frame:IsShown() or (GLF.UI and GLF.UI._isResizing) then return end
        self:UpdateResponsiveSizes()
        self:Refresh()
    end)

    return f
end

-- ============================================================================
-- Virtual Scrolling Card Object Pool (Max ~15-20 frames created ever!)
-- ============================================================================
function AltTrackerView:GetOrCreateCard(index)
    local card = self.cardPool[index]
    if card then return card end

    local content = self.listCanvas.content
    card = CreateFrame("Frame", nil, content)
    card:SetPoint("LEFT", content, "LEFT", 2, 0)
    card:SetPoint("RIGHT", content, "RIGHT", -2, 0)
    Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

    -- Sleek text toggle button (+ / -) with zero broken texture artifacts!
    local expandBtn = Widgets:CreateButton(card, "+", 22, 22, nil)
    expandBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
    Theme:ApplyFont(expandBtn.label, 13)
    card.expandBtn = expandBtn

    card.inviteBtn = Widgets:CreateButton(card, L["BTN_INVITE"] or "Invite", 64, 20, nil)
    card.inviteBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -8)

    card.whisperBtn = Widgets:CreateButton(card, L["BTN_WHISPER"] or "Whisper", 64, 20, nil)
    card.whisperBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -80, -8)

    card.inspectBtn = Widgets:CreateButton(card, L["BTN_INSPECT"] or "Inspect", 64, 20, nil)
    card.inspectBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -148, -8)

    card.mapBtn = Widgets:CreateButton(card, "|TInterface\\Icons\\inv_misc_map02:13:13:0:0|t " .. (L["BTN_SHOW_ON_MAP"] or "Mutasd a térképen"), 140, 18, nil, true)
    card.mapBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -31)

    card.onlineStatus = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    Theme:ApplyFont(card.onlineStatus)
    card.onlineStatus:SetPoint("TOPLEFT", card, "TOPLEFT", 38, -32)
    card.onlineStatus:SetPoint("RIGHT", card.mapBtn, "LEFT", -10, 0)
    card.onlineStatus:SetJustifyH("LEFT")

    card.mainTitle = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(card.mainTitle)
    card.mainTitle:SetPoint("LEFT", card.expandBtn, "RIGHT", 8, 0)
    card.mainTitle:SetPoint("RIGHT", card.inspectBtn, "LEFT", -10, 0)
    card.mainTitle:SetJustifyH("LEFT")
    card.mainTitle:SetWordWrap(false)

    card.altRows = {}
    self.cardPool[index] = card
    return card
end

function AltTrackerView:GetOrCreateAltRow(card, aIdx)
    local altRow = card.altRows[aIdx]
    if altRow then return altRow end

    altRow = CreateFrame("Frame", nil, card)
    altRow:SetHeight(22)

    altRow.bullet = altRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(altRow.bullet)
    altRow.bullet:SetPoint("LEFT", altRow, "LEFT", 22, 0)
    altRow.bullet:SetPoint("RIGHT", altRow, "RIGHT", -260, 0)
    altRow.bullet:SetJustifyH("LEFT")

    altRow.unlinkBtn = Widgets:CreateButton(altRow, L["ALTS_UNLINK_BTN"] or "Unlink", 56, 18, nil)
    altRow.inviteBtn = Widgets:CreateButton(altRow, L["BTN_GUILD_INVITE"] or "Guild Invite", 84, 18, nil, true)
    altRow.whisperBtn = Widgets:CreateButton(altRow, L["BTN_WHISPER"] or "Whisper", 56, 18, nil)
    altRow.inspectBtn = Widgets:CreateButton(altRow, L["BTN_INSPECT"] or "Inspect", 54, 18, nil)
    altRow.mapBtn = Widgets:CreateButton(altRow, "|TInterface\\Icons\\inv_misc_map02:11:11:0:0|t " .. (L["BTN_MAP"] or "Térkép"), 58, 18, nil, true)

    card.altRows[aIdx] = altRow
    return altRow
end

-- ============================================================================
-- Data Binding to Card Widgets (Zero allocations, pure property re-use)
-- ============================================================================
local function SetupInspectButtonTooltip(btn)
    btn:SetScript("OnEnter", function(self)
        if not self.isEnabledState then
            if self.disabledReason then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffF56565" .. (L["INSPECT_DISABLED_TITLE"] or "Inspect Unavailable") .. "|r")
                GameTooltip:AddLine(self.disabledReason, 0.85, 0.85, 0.85, true)
                GameTooltip:Show()
            end
            return
        end
        Theme:ApplyPanelStyle(self, Theme.bgCardHover, Theme.borderGold)
    end)
    btn:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if not self.isEnabledState then return end
        Theme:ApplyPanelStyle(self, Theme.bgCard, Theme.borderSubtle)
    end)
end

function AltTrackerView:BindCardData(card, grp)
    card.currentMainName = grp.mainName
    card.grpData = grp

    local totalAltCount = grp._totalAltCount or #grp.alts
    local isExpanded = grp._isExpanded
    local hiddenAltCount = grp._hiddenAltCount or 0
    local visibleAlts = grp._visibleAlts or {}

    if totalAltCount > 0 then
        card.expandBtn:Show()
        card.mainTitle:ClearAllPoints()
        card.mainTitle:SetPoint("LEFT", card.expandBtn, "RIGHT", 8, 0)

        if isExpanded then
            card.expandBtn:SetText("-")
            Theme:ApplyPanelStyle(card.expandBtn, Theme.bgCardHover, Theme.borderGold)
        else
            card.expandBtn:SetText("+")
            Theme:ApplyPanelStyle(card.expandBtn, Theme.bgInput, Theme.borderSubtle)
        end

        local mainKey = grp.mainName
        card.expandBtn:SetScript("OnClick", function()
            self.expandedMains[mainKey] = not self.expandedMains[mainKey]
            self:Refresh()
        end)
        card.expandBtn:SetScript("OnEnter", function(btn)
            GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
            if isExpanded then
                GameTooltip:AddLine("|cffE5B842" .. (L["ALTS_COLLAPSE_TOOLTIP"] or "Kártya összecsukása") .. "|r")
                GameTooltip:AddLine(L["ALTS_COLLAPSE_DESC"] or "Kattints az offline altok elrejtéséhez.", 0.85, 0.85, 0.85)
            else
                GameTooltip:AddLine("|cff66CCFF" .. (L["ALTS_EXPAND_TOOLTIP"] or "Összes alt kibontása") .. "|r")
                GameTooltip:AddLine(string.format(L["ALTS_EXPAND_DESC"] or "Kattints mind a(z) %d kapcsolt alt megjelenítéséhez.", totalAltCount), 0.85, 0.85, 0.85)
            end
            GameTooltip:Show()
        end)
        card.expandBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    else
        card.expandBtn:Hide()
        card.mainTitle:ClearAllPoints()
        card.mainTitle:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
    end

    local altBadge
    if totalAltCount > 0 then
        if not isExpanded and hiddenAltCount > 0 then
            local fmt = L["ALTS_BADGE_HIDDEN"] or "(%d Alt | +%d rejtett)"
            altBadge = "  |cff66CCFF" .. string.format(fmt, totalAltCount, hiddenAltCount) .. "|r"
        else
            local fmt = L["ALTS_BADGE_TOTAL"] or "(%d Alt)"
            altBadge = "  |cff66CCFF" .. string.format(fmt, totalAltCount) .. "|r"
        end
    else
        if grp.isUnlinkedAlt then
            altBadge = "  |cff8892A0(" .. (L["ALTS_UNLINKED_DESC"] or "Nincs kapcsolt Main") .. ")|r"
        else
            altBadge = "  " .. (L["ALTS_NO_LINKED_ALTS"] or "|cff666666(Nincs kapcsolt alt)|r")
        end
    end

    local mainBadge = grp.isUnlinkedAlt and "|cffA0AEC0[ALT]|r" or "|cffE5B842[MAIN]|r"
    card.mainTitle:SetText(string.format(
        "%s %s |cff8892A0(Lv.%d | %s)|r%s",
        mainBadge, Theme:ColorizeClass(grp.mainName, grp.mainClass), grp.mainLevel or 60, grp.mainRank or "Member", altBadge
    ))

    local bridge = GLF.Modules.LocationSyncBridge
    local mainOnlineTag = string.format("| %s (%s)", L["STATUS_ONLINE"] or "Online", L["ALTS_MAIN_TAG"] or "Main")
    if grp.mainOnline then
        local locStr = bridge and bridge:FormatMemberLocation(grp.mainName)
        if not locStr or locStr == "" then
            locStr = (grp.mainZone and grp.mainZone ~= "") and grp.mainZone or nil
        end
        if locStr then
            card.onlineStatus:SetText(string.format("|cff38D975%s|r - |cffFFD100%s|r", mainOnlineTag, locStr))
        else
            card.onlineStatus:SetText(string.format("|cff38D975%s|r", mainOnlineTag))
        end
    elseif grp.anyOnline and grp.activeOnlineChar then
        local locStr = bridge and bridge:FormatMemberLocation(grp.activeOnlineChar)
        local altOnlineTag = string.format("| %s (%s)", L["STATUS_ONLINE"] or "Online", grp.activeOnlineChar)
        if locStr then
            card.onlineStatus:SetText(string.format("|cff66CCFF%s|r - |cffFFD100%s|r", altOnlineTag, locStr))
        else
            card.onlineStatus:SetText(string.format("|cff66CCFF%s|r", altOnlineTag))
        end
    else
        card.onlineStatus:SetText(string.format("|cff666666| %s|r", L["STATUS_OFFLINE"] or "Offline"))
    end

    card.onlineStatus:EnableMouse(true)
    local curActiveChar = grp.mainOnline and grp.mainName or (grp.anyOnline and grp.activeOnlineChar)
    local curMainClass = grp.mainClass
    card.onlineStatus:SetScript("OnEnter", function(lbl)
        if not curActiveChar then return end
        local locData = bridge and bridge:GetMemberLocation(curActiveChar)
        if not locData then return end
        GameTooltip:SetOwner(lbl, "ANCHOR_TOP")
        GameTooltip:AddLine(Theme:ColorizeClass(curActiveChar, curMainClass) .. " |cff8892A0" .. (L["ALTS_LOCATION_TOOLTIP"] or "Helyzet") .. "|r")
        if locData.precise and locData.x and locData.y then
            GameTooltip:AddDoubleLine(L["LOC_TOOLTIP_ZONE"] or "Zone:", locData.zoneName or (L["LOC_UNKNOWN"] or "Unknown"), 0.9, 0.9, 0.9, 1, 0.82, 0)
            local liveTag = L["LOC_TOOLTIP_LIVE"] or "Live"
            GameTooltip:AddDoubleLine(L["LOC_TOOLTIP_COORDS"] or "Coordinates:", string.format("%.1f, %.1f (%s)", locData.x * 100, locData.y * 100, liveTag), 0.9, 0.9, 0.9, 0.4, 0.8, 1)
            local age = math.floor(GetTime() - (locData.updatedAt or GetTime()))
            local syncFmt = L["LOC_TOOLTIP_SYNC_FMT"] or "OpenMapLoc sync (%ds)"
            GameTooltip:AddDoubleLine(L["LOC_TOOLTIP_SOURCE"] or "Source:", string.format(syncFmt, age), 0.6, 0.6, 0.6, 0.5, 0.5, 0.5)
        else
            GameTooltip:AddDoubleLine(L["LOC_TOOLTIP_ZONE"] or "Zone:", locData.zoneName or (L["LOC_UNKNOWN"] or "Unknown"), 0.9, 0.9, 0.9, 1, 0.82, 0)
            GameTooltip:AddDoubleLine(L["LOC_TOOLTIP_SOURCE"] or "Source:", L["LOC_TOOLTIP_ROSTER"] or "Guild Roster", 0.6, 0.6, 0.6, 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
    end)
    card.onlineStatus:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Inspect Button state
    local mainCached = GLF.GetCachedInspectEntry and GLF.GetCachedInspectEntry(grp.mainName)
    local hasMainGear = (mainCached and mainCached.slots and next(mainCached.slots))
    local isMainOnline = grp.mainOnline or GLF:IsSamePlayer(grp.mainName, GLF:GetPlayerShortName())
    local isMe = GLF:IsSamePlayer(grp.mainName, GLF:GetPlayerShortName())

    local mainVer = GLF:GetAddonUserVersion(grp.mainName)
    local isMainV17 = isMe or (mainVer and GLF.CompareVersions and GLF:CompareVersions(mainVer, "1.7.0") >= 0)

    local nowTime = GetServerTime()
    if not nowTime or nowTime <= 0 then nowTime = time() end

    card.inspectBtn:ClearAllPoints()
    card.inspectBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -148, -8)

    if hasMainGear then
        -- Stored data exists: Keep button active as requested by user
        if isMainOnline and isMainV17 then
            card.inspectBtn:SetWidth(64)
            card.inspectBtn:SetEnabledState(true)
            card.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")
            SetupInspectButtonTooltip(card.inspectBtn)
        else
            card.inspectBtn:SetWidth(104)
            card.inspectBtn:SetEnabledState(true)
            card.inspectBtn:SetText(L["BTN_INSPECT_STORED"] or "Inspect [Tárolt]")
            card.inspectBtn:SetScript("OnEnter", function(btn)
                GameTooltip:SetOwner(btn, "ANCHOR_TOP")
                local diff = nowTime - (mainCached.updatedAt or 0)
                local timeStr = (diff < 60) and "Épp most" or ((diff < 3600) and string.format("%d perce", math.floor(diff / 60)) or ((diff < 86400) and string.format("%d órája", math.floor(diff / 3600)) or string.format("%d napja", math.floor(diff / 86400))))
                GameTooltip:AddLine(L["ALTS_STORED_PROFILE_TITLE"] or "Mentett profil elérhető", 1, 0.85, 0.2)
                GameTooltip:AddLine(string.format("Elérhető egy korábban mentett felszerelés profil innen: %s.", timeStr), 0.85, 0.85, 0.85, true)
                GameTooltip:AddLine("|cff38D975Kattints a mentett felszerelés és talentek megtekintéséhez.|r", 0.7, 0.9, 0.7)
                GameTooltip:Show()
            end)
            card.inspectBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
    else
        -- No stored data exists
        if isMainOnline and isMainV17 then
            card.inspectBtn:SetWidth(64)
            card.inspectBtn:SetEnabledState(true)
            card.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")
            SetupInspectButtonTooltip(card.inspectBtn)
        else
            local reason
            if not isMainOnline then
                reason = L["ALTS_OFFLINE_NO_GEAR"] or "A karakter offline (nincs mentett profil)."
            elseif not mainVer or mainVer == "" then
                reason = L["ALTS_NO_ADDON_INSPECT"] or "A játékos nem használja a Guild Ledger addont (v1.7.0+ szükséges)."
            else
                reason = string.format(L["ALTS_OLD_ADDON_INSPECT"] or "A játékos régebbi addont használ: v%s (v1.7.0+ szükséges).", mainVer)
            end
            card.inspectBtn:SetWidth(64)
            card.inspectBtn:SetEnabledState(false, reason)
            card.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")
            SetupInspectButtonTooltip(card.inspectBtn)
        end
    end

    card.mainTitle:ClearAllPoints()
    if totalAltCount > 0 then
        card.mainTitle:SetPoint("LEFT", card.expandBtn, "RIGHT", 8, 0)
    else
        card.mainTitle:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
    end
    card.mainTitle:SetPoint("RIGHT", card.inspectBtn, "LEFT", -10, 0)
    card.mainTitle:SetJustifyH("LEFT")
    card.mainTitle:SetWordWrap(false)

    -- Show on Map button
    local showMainMapBtn = false
    local mainLocData = nil
    if grp.mainOnline and bridge then
        mainLocData = bridge:GetMemberLocation(grp.mainName)
        if mainLocData and mainLocData.precise and mainLocData.mapID and mainLocData.x and mainLocData.y then
            showMainMapBtn = true
        end
    end

    if showMainMapBtn and mainLocData then
        card.mapBtn:ClearAllPoints()
        card.mapBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -31)
        card.mapBtn:Show()
        card.mapBtn:SetScript("OnClick", function()
            if GLF.LocationBridge then
                GLF.LocationBridge:ShowOnMap(mainLocData.mapID, mainLocData.x, mainLocData.y)
            end
        end)
        card.mapBtn:SetScript("OnEnter", function(btn)
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:AddLine("|TInterface\\Icons\\inv_misc_map02:14:14:0:0|t " .. (L["BTN_SHOW_ON_MAP"] or "Mutasd a térképen"), 1, 0.85, 0.2)
            GameTooltip:AddLine(string.format("Világtérkép megnyitása és %s megkeresése itt: %s (%.1f, %.1f).", grp.mainName, mainLocData.zoneName or "Zóna", mainLocData.x * 100, mainLocData.y * 100), 0.9, 0.9, 0.9, true)
            if GLF.LocationBridge and GLF.LocationBridge:IsOpenMapActive() then
                GameTooltip:AddLine("|cff38D975OpenMap aktív:|r Folyamatos zoom a koordinátákra.", 0.7, 0.9, 0.7)
            end
            GameTooltip:Show()
        end)
        card.mapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

        card.onlineStatus:ClearAllPoints()
        card.onlineStatus:SetPoint("TOPLEFT", card, "TOPLEFT", (totalAltCount > 0 and 38 or 12), -32)
        card.onlineStatus:SetPoint("RIGHT", card.mapBtn, "LEFT", -10, 0)
        card.onlineStatus:SetJustifyH("LEFT")
    else
        card.mapBtn:Hide()
        card.onlineStatus:ClearAllPoints()
        card.onlineStatus:SetPoint("TOPLEFT", card, "TOPLEFT", (totalAltCount > 0 and 38 or 12), -32)
        card.onlineStatus:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -32)
        card.onlineStatus:SetJustifyH("LEFT")
    end

    card.inspectBtn:SetScript("OnClick", function()
        if not card.inspectBtn.isEnabledState then return end
        if GLF.UI and GLF.UI.ShowInspectModal then
            GLF.UI:ShowInspectModal(grp.mainName)
        end
    end)

    local targetChar = grp.activeOnlineChar or grp.mainName
    card.whisperBtn:SetScript("OnClick", function()
        ChatFrame_OpenChat("/w " .. targetChar .. " ")
    end)
    card.inviteBtn:SetScript("OnClick", function()
        GLF.Compat.InviteUnit(targetChar)
    end)

    -- Render visible Alt rows
    for aIdx, alt in ipairs(visibleAlts) do
        local altRow = self:GetOrCreateAltRow(card, aIdx)
        altRow.currentAltName = alt.name
        altRow.altData = alt

        altRow:ClearAllPoints()
        altRow:SetPoint("TOPLEFT", card, "TOPLEFT", 0, -54 - ((aIdx - 1) * 24))
        altRow:SetPoint("TOPRIGHT", card, "TOPRIGHT", 0, -54 - ((aIdx - 1) * 24))

        local onlineDot = ""
        if alt.isCrossFaction then
            if alt.isBNetOnline or alt.online then
                onlineDot = "  |cff38D975[Online (BNet)]|r"
            end
        else
            if alt.isBNetOnline then
                onlineDot = "  |cff38D975[Online (BNet)]|r"
            else
                onlineDot = alt.online and "  |cff38D975[Online]|r" or "  |cff666666[Offline]|r"
            end
        end
        local locStr = (alt.online and not alt.isBNetOnline and bridge) and bridge:FormatMemberLocation(alt.name)
        local zoneDisplay = locStr or (alt.zone and alt.zone ~= "" and alt.zone)
        local zoneInfo = (zoneDisplay and zoneDisplay ~= "") and (" | |cffFFD100" .. zoneDisplay .. "|r") or ""

        if alt.inGuild then
            altRow.bullet:SetText(string.format(
                "|cff66CCFF-> [Alt]|r %s |cff8892A0(Lv.%d | %s%s)|r%s",
                Theme:ColorizeClass(alt.name, alt.class), alt.level or 1, alt.rankName or "Alt", zoneInfo, onlineDot
            ))
        else
            local tag = alt.badgeText or "|cffE5B842[Unguilded Alt]|r"
            altRow.bullet:SetText(string.format(
                "|cff66CCFF-> [Alt]|r %s |cff8892A0(Lv.%d)|r %s%s%s",
                Theme:ColorizeClass(alt.name, alt.class), alt.level or 1, tag, zoneInfo, onlineDot
            ))
        end

        local canUnlink = GLF.Modules.AltManager:CanManageCharacter(alt.name, grp.mainName)
            or GLF.Modules.AltManager:IsMyAccountCharacter(grp.mainName)
        local canInviteToGuild = (not alt.inGuild) and (not alt.isCrossFaction) and alt.online and GLF:CanPlayerInviteToGuild()

        local rightOffset = -12

        if canUnlink then
            altRow.unlinkBtn:ClearAllPoints()
            altRow.unlinkBtn:SetPoint("RIGHT", altRow, "RIGHT", rightOffset, 0)
            altRow.unlinkBtn:Show()
            altRow.unlinkBtn:SetScript("OnClick", function()
                GLF.Modules.AltManager:UnlinkCharacter(alt.name)
                AltTrackerView:Refresh()
            end)
            rightOffset = rightOffset - 52 - 6
        else
            altRow.unlinkBtn:Hide()
        end

        if canInviteToGuild then
            local aName = alt.name
            altRow.inviteBtn:ClearAllPoints()
            altRow.inviteBtn:SetPoint("RIGHT", altRow, "RIGHT", rightOffset, 0)
            altRow.inviteBtn:Show()
            altRow.inviteBtn:SetScript("OnClick", function()
                GLF.Compat.GuildInvite(aName)
                GLF:Print(string.format("Invited '|cff66CCFF%s|r' to the guild.", aName))
            end)
            rightOffset = rightOffset - 80 - 6
        else
            altRow.inviteBtn:Hide()
        end

        if alt.online and not alt.isCrossFaction then
            local aName = alt.name
            altRow.whisperBtn:ClearAllPoints()
            altRow.whisperBtn:SetPoint("RIGHT", altRow, "RIGHT", rightOffset, 0)
            altRow.whisperBtn:Show()
            altRow.whisperBtn:SetScript("OnClick", function()
                ChatFrame_OpenChat("/w " .. aName .. " ")
            end)
            rightOffset = rightOffset - 56 - 6
        else
            altRow.whisperBtn:Hide()
        end

        local aName = alt.name
        local altCached = GLF.GetCachedInspectEntry and GLF.GetCachedInspectEntry(aName)
        local hasAltGear = (altCached and altCached.slots and next(altCached.slots))
        local isAltOnline = alt.online or GLF:IsSamePlayer(aName, GLF:GetPlayerShortName())
        local isAltMe = GLF:IsSamePlayer(aName, GLF:GetPlayerShortName())

        local altVer = GLF:GetAddonUserVersion(aName)
        local isAltV17 = isAltMe or (altVer and GLF.CompareVersions and GLF:CompareVersions(altVer, "1.7.0") >= 0)

        local nowAltTime = GetServerTime()
        if not nowAltTime or nowAltTime <= 0 then nowAltTime = time() end

        if alt.isCrossFaction then
            altRow.inspectBtn:Hide()
        else
            altRow.inspectBtn:ClearAllPoints()
            altRow.inspectBtn:SetPoint("RIGHT", altRow, "RIGHT", rightOffset, 0)

            if hasAltGear then
                -- Stored data exists: Keep button active as requested by user
                if isAltOnline and isAltV17 then
                    altRow.inspectBtn:SetWidth(54)
                    altRow.inspectBtn:SetEnabledState(true)
                    altRow.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")
                    SetupInspectButtonTooltip(altRow.inspectBtn)
                    rightOffset = rightOffset - 54 - 6
                else
                    altRow.inspectBtn:SetWidth(98)
                    altRow.inspectBtn:SetEnabledState(true)
                    altRow.inspectBtn:SetText(L["BTN_INSPECT_STORED"] or "Inspect [Tárolt]")
                    altRow.inspectBtn:SetScript("OnEnter", function(btn)
                        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
                        local diff = nowAltTime - (altCached.updatedAt or 0)
                        local timeStr = (diff < 60) and "Épp most" or ((diff < 3600) and string.format("%d perce", math.floor(diff / 60)) or ((diff < 86400) and string.format("%d órája", math.floor(diff / 3600)) or string.format("%d napja", math.floor(diff / 86400))))
                        GameTooltip:AddLine(L["ALTS_STORED_PROFILE_TITLE"] or "Mentett profil elérhető", 1, 0.85, 0.2)
                        GameTooltip:AddLine(string.format("Elérhető egy korábban mentett felszerelés profil innen: %s.", timeStr), 0.85, 0.85, 0.85, true)
                        GameTooltip:AddLine("|cff38D975Kattints a mentett felszerelés és talentek megtekintéséhez.|r", 0.7, 0.9, 0.7)
                        GameTooltip:Show()
                    end)
                    altRow.inspectBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
                    rightOffset = rightOffset - 98 - 6
                end
            else
                -- No stored data exists
                if isAltOnline and isAltV17 then
                    altRow.inspectBtn:SetWidth(54)
                    altRow.inspectBtn:SetEnabledState(true)
                    altRow.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")
                    SetupInspectButtonTooltip(altRow.inspectBtn)
                    rightOffset = rightOffset - 54 - 6
                else
                    local reason
                    if not isAltOnline then
                        reason = L["ALTS_OFFLINE_NO_GEAR"] or "A karakter offline (nincs mentett profil)."
                    elseif not altVer or altVer == "" then
                        reason = L["ALTS_NO_ADDON_INSPECT"] or "A játékos nem használja a Guild Ledger addont (v1.7.0+ szükséges)."
                    else
                        reason = string.format(L["ALTS_OLD_ADDON_INSPECT"] or "A játékos régebbi addont használ: v%s (v1.7.0+ szükséges).", altVer)
                    end
                    altRow.inspectBtn:SetWidth(54)
                    altRow.inspectBtn:SetEnabledState(false, reason)
                    altRow.inspectBtn:SetText(L["BTN_INSPECT"] or "Inspect")
                    SetupInspectButtonTooltip(altRow.inspectBtn)
                    rightOffset = rightOffset - 54 - 6
                end
            end

            altRow.inspectBtn:Show()
            altRow.inspectBtn:SetScript("OnClick", function()
                if not altRow.inspectBtn.isEnabledState then return end
                if GLF.UI and GLF.UI.ShowInspectModal then
                    GLF.UI:ShowInspectModal(aName)
                end
            end)
        end

        local altLoc = (alt.online and not alt.isCrossFaction and bridge) and bridge:GetMemberLocation(aName)
        if alt.online and not alt.isCrossFaction and altLoc and altLoc.precise and altLoc.mapID and altLoc.x and altLoc.y then
            altRow.mapBtn:ClearAllPoints()
            altRow.mapBtn:SetPoint("RIGHT", altRow, "RIGHT", rightOffset, 0)
            altRow.mapBtn:Show()
            altRow.mapBtn:SetScript("OnClick", function()
                if GLF.LocationBridge then
                    GLF.LocationBridge:ShowOnMap(altLoc.mapID, altLoc.x, altLoc.y)
                end
            end)
            altRow.mapBtn:SetScript("OnEnter", function(btn)
                GameTooltip:SetOwner(btn, "ANCHOR_TOP")
                GameTooltip:AddLine("|TInterface\\Icons\\inv_misc_map02:14:14:0:0|t " .. (L["BTN_SHOW_ON_MAP"] or "Mutasd a térképen"), 1, 0.85, 0.2)
                GameTooltip:AddLine(string.format("Világtérkép megnyitása és %s megkeresése itt: %s (%.1f, %.1f).", aName, altLoc.zoneName or "Zóna", altLoc.x * 100, altLoc.y * 100), 0.9, 0.9, 0.9, true)
                if GLF.LocationBridge and GLF.LocationBridge:IsOpenMapActive() then
                    GameTooltip:AddLine("|cff38D975OpenMap aktív:|r Folyamatos zoom a koordinátákra.", 0.7, 0.9, 0.7)
                end
                GameTooltip:Show()
            end)
            altRow.mapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            rightOffset = rightOffset - 58 - 6
        else
            altRow.mapBtn:Hide()
        end

        altRow.bullet:ClearAllPoints()
        altRow.bullet:SetPoint("LEFT", altRow, "LEFT", 22, 0)
        altRow.bullet:SetPoint("RIGHT", altRow, "RIGHT", rightOffset - 8, 0)
        altRow.bullet:SetJustifyH("LEFT")
        altRow.bullet:SetWordWrap(false)

        altRow:EnableMouse(true)
        local curAlt = alt
        altRow:SetScript("OnEnter", function(selfRow)
            GameTooltip:SetOwner(selfRow, "ANCHOR_RIGHT")
            GameTooltip:AddLine(Theme:ColorizeClass(curAlt.name, curAlt.class) .. " |cff8892A0(Alt)|r")
            GameTooltip:AddLine(string.format("Szint %d %s", curAlt.level or 1, curAlt.class or "Karakter"), 1, 1, 1)
            local statusTitle = L["LOC_STATUS_TITLE"] or "Guild Status:"
            if curAlt.isCrossFaction then
                local icon = curAlt.crossFactionIcon or ""
                local fName = curAlt.crossFactionName or "Ellentétes Frakció"
                local colorCode = (fName == "Horde") and "cffE53E3E" or "cff3182CE"
                GameTooltip:AddLine(string.format("%s %s |%s%s Alt|r", statusTitle, icon, colorCode, fName))
                GameTooltip:AddLine(string.format("Ez a karakter az ellentétes (%s) frakcióhoz tartozik (nincs a céhben).", fName), 0.8, 0.8, 0.8, true)
            elseif curAlt.inGuild then
                GameTooltip:AddLine(statusTitle .. " |cff38D975Guild Member|r (" .. (curAlt.rankName or "Member") .. ")")
            elseif curAlt.guildStatus == "OTHER_GUILD" then
                local otherDesc = string.format(L["LOC_STATUS_OTHER"] or "In Another Guild: <%s>", curAlt.otherGuild or (L["LOC_UNKNOWN"] or "Unknown"))
                GameTooltip:AddLine(statusTitle .. " |cff9F7AEA" .. otherDesc .. "|r")
                GameTooltip:AddLine(L["LOC_STATUS_OTHER_DESC"] or "This character belongs to another guild on this realm.", 0.8, 0.8, 0.8, true)
            elseif curAlt.guildStatus == "PENDING" then
                GameTooltip:AddLine(statusTitle .. " |cff38D975" .. (L["LOC_STATUS_PENDING"] or "Pending Invite") .. "|r")
                GameTooltip:AddLine(L["LOC_STATUS_PENDING_DESC"] or "Awaiting guild invite / join.", 0.8, 0.8, 0.8, true)
            else
                GameTooltip:AddLine(statusTitle .. " |cffE5B842" .. (L["LOC_STATUS_UNGUILDED"] or "Unguilded Alt") .. "|r")
            end
            local presenceLabel = L["LOC_PRESENCE"] or "Presence:"
            if curAlt.isCrossFaction then
                if curAlt.isBNetOnline or curAlt.online then
                    GameTooltip:AddDoubleLine(presenceLabel, "|cff38D975Online (Battle.net)|r", 0.9, 0.9, 0.9, 0.22, 0.85, 0.46)
                    if curAlt.zone and curAlt.zone ~= "" then
                        GameTooltip:AddDoubleLine(L["LOC_POSITION"] or "Position:", "|cffFFD100" .. curAlt.zone .. "|r", 0.9, 0.9, 0.9, 1, 0.82, 0)
                    end
                end
            else
                if curAlt.isBNetOnline then
                    GameTooltip:AddDoubleLine(presenceLabel, "|cff38D975Online (Battle.net)|r", 0.9, 0.9, 0.9, 0.22, 0.85, 0.46)
                    if curAlt.zone and curAlt.zone ~= "" then
                        GameTooltip:AddDoubleLine(L["LOC_POSITION"] or "Position:", "|cffFFD100" .. curAlt.zone .. "|r", 0.9, 0.9, 0.9, 1, 0.82, 0)
                    end
                elseif curAlt.online then
                    local locData = bridge and bridge:GetMemberLocation(curAlt.name)
                    if locData and locData.precise and locData.x and locData.y then
                        GameTooltip:AddDoubleLine(presenceLabel, "|cff38D975Online|r", 0.9, 0.9, 0.9, 0.22, 0.85, 0.46)
                        GameTooltip:AddDoubleLine(L["LOC_POSITION"] or "Position:", string.format("|cffFFD100%s (%.1f, %.1f)|r", locData.zoneName or (L["LOC_UNKNOWN"] or "Unknown"), locData.x * 100, locData.y * 100), 0.9, 0.9, 0.9, 1, 0.82, 0)
                        local age = math.floor(GetTime() - (locData.updatedAt or GetTime()))
                        local syncFmt = L["LOC_TOOLTIP_SYNC_FMT"] or "OpenMapLoc sync (%ds)"
                        GameTooltip:AddDoubleLine(L["LOC_TOOLTIP_SOURCE"] or "Source:", string.format(syncFmt, age), 0.6, 0.6, 0.6, 0.4, 0.8, 1)
                    else
                        local zName = (locData and locData.zoneName) or curAlt.zone or (L["LOC_UNKNOWN"] or "Unknown")
                        GameTooltip:AddDoubleLine(presenceLabel, "|cff38D975Online|r (" .. zName .. ")", 0.9, 0.9, 0.9, 0.22, 0.85, 0.46)
                    end
                else
                    GameTooltip:AddLine(presenceLabel .. " |cff666666Offline|r")
                end
            end
            GameTooltip:Show()
        end)
        altRow:SetScript("OnLeave", function() GameTooltip:Hide() end)

        altRow:Show()
    end

    for k = #visibleAlts + 1, #card.altRows do
        card.altRows[k]:Hide()
    end
end

-- ============================================================================
-- Virtual Scrolling Viewport Update (Only ~8-12 cards rendered at any time)
-- ============================================================================
function AltTrackerView:UpdateVisibleCards()
    if not self.listCanvas or not self.listCanvas.scrollFrame or not self.currentGroups then return end
    local scrollFrame = self.listCanvas.scrollFrame
    local scrollOffset = scrollFrame:GetVerticalScroll() or 0
    local viewH = scrollFrame:GetHeight() or 405
    local content = self.listCanvas.content

    local minY = scrollOffset - 40
    local maxY = scrollOffset + viewH + 40

    local groups = self.currentGroups
    local cardIdx = 0

    for i = 1, #groups do
        local grp = groups[i]
        local topY = grp._y or 0
        local botY = topY + (grp._h or 54)

        if botY >= minY and topY <= maxY then
            cardIdx = cardIdx + 1
            local card = self:GetOrCreateCard(cardIdx)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -topY)
            card:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -topY)
            card:SetHeight(grp._h)

            self:BindCardData(card, grp)
            card:Show()
        elseif topY > maxY then
            break
        end
    end

    for k = cardIdx + 1, #self.cardPool do
        self.cardPool[k]:Hide()
    end
end

-- ============================================================================
-- Targeted Micro-Update for Incoming Live Coordinates (0% CPU, No Redraw)
-- ============================================================================
function AltTrackerView:UpdateMemberLocationInUI(cleanSender)
    if not (self.frame and self.frame:IsShown()) then return end
    if not cleanSender or cleanSender == "" then return end

    local bridge = GLF.Modules.LocationSyncBridge
    for i = 1, #self.cardPool do
        local card = self.cardPool[i]
        if card:IsShown() and card.currentMainName then
            if GLF:IsSamePlayer(card.currentMainName, cleanSender) then
                local locData = bridge and bridge:GetMemberLocation(cleanSender)
                if locData then
                    local locStr = bridge:FormatMemberLocation(cleanSender)
                    local mainOnlineTag = string.format("| %s (%s)", L["STATUS_ONLINE"] or "Online", L["ALTS_MAIN_TAG"] or "Main")
                    if locStr and locStr ~= "" then
                        card.onlineStatus:SetText(string.format("|cff38D975%s|r - |cffFFD100%s|r", mainOnlineTag, locStr))
                    else
                        card.onlineStatus:SetText(string.format("|cff38D975%s|r", mainOnlineTag))
                    end
                    if locData.precise and locData.mapID and locData.x and locData.y then
                        card.mapBtn:Show()
                    end
                end
                return
            end
            if card.altRows then
                for aIdx = 1, #card.altRows do
                    local altRow = card.altRows[aIdx]
                    if altRow:IsShown() and altRow.currentAltName and GLF:IsSamePlayer(altRow.currentAltName, cleanSender) then
                        local locData = bridge and bridge:GetMemberLocation(cleanSender)
                        if locData then
                            local locStr = bridge:FormatMemberLocation(cleanSender)
                            local zoneInfo = (locStr and locStr ~= "") and (" | |cffFFD100" .. locStr .. "|r") or ""
                            local onlineDot = "|cff38D975[Online]|r"
                            local curAlt = altRow.altData
                            if curAlt then
                                if curAlt.inGuild then
                                    altRow.bullet:SetText(string.format(
                                        "|cff66CCFF-> [Alt]|r %s |cff8892A0(Lv.%d | %s%s)|r  %s",
                                        Theme:ColorizeClass(curAlt.name, curAlt.class), curAlt.level or 1, curAlt.rankName or "Alt", zoneInfo, onlineDot
                                    ))
                                else
                                    local tag = curAlt.badgeText or "|cffE5B842[Unguilded Alt]|r"
                                    altRow.bullet:SetText(string.format(
                                        "|cff66CCFF-> [Alt]|r %s |cff8892A0(Lv.%d)|r %s%s  %s",
                                        Theme:ColorizeClass(curAlt.name, curAlt.class), curAlt.level or 1, tag, zoneInfo, onlineDot
                                    ))
                                end
                            end
                            if locData.precise and locData.mapID and locData.x and locData.y then
                                altRow.mapBtn:Show()
                            end
                        end
                        return
                    end
                end
            end
        end
    end
end

function AltTrackerView:UpdateLocaleTexts()
    local L = GLF.L
    if self.linkLbl then self.linkLbl:SetText("|cffE5B842" .. (L["ALTS_LINK_PROMPT"] or "Link Alt -> Main:") .. "|r") end
    if self.arrowLbl then self.arrowLbl:SetText("|cff66CCFF" .. (L["ALTS_ARROW_MAIN"] or "-> Main:") .. "|r") end
    if self.searchLbl then self.searchLbl:SetText(L["BTN_SEARCH"] or "Search:") end
    if self.setMyMainBtn and self.setMyMainBtn.label then self.setMyMainBtn.label:SetText(L["ALTS_SET_MY_MAIN"] or "Set Current Character as My Main") end
    if self.useMeAltBtn and self.useMeAltBtn.label then self.useMeAltBtn.label:SetText(L["ALTS_ME_AS_ALT"] or "Me as Alt") end
    if self.linkBtn and self.linkBtn.label then self.linkBtn.label:SetText(L["ALTS_LINK_BTN"] or "+ Link Alt") end
    if self.listHdr then self.listHdr:SetText("|cffE5B842" .. (L["ALTS_HEADER"] or "GUILD MAIN & ALT CHARACTER DIRECTORY") .. "|r |cff8892A0" .. (L["ALTS_HEADER_SUB"] or "(Synced Across Guild)") .. "|r") end
    if self.UpdateFilterButtons then self.UpdateFilterButtons() end
end

-- ============================================================================
-- Main Refresh Cycle (Pre-calculates virtual layout offsets in O(n))
-- ============================================================================
function AltTrackerView:Refresh()
    if not self.frame or not self.listCanvas then return end
    self:UpdateResponsiveSizes()
    self:UpdateLocaleTexts()

    if self.crawlBtn then
        if not GLF:IsPlayerOfficerOrGM() then
            self.crawlBtn:Hide()
        else
            self.crawlBtn:Show()
        end
    end

    -- Passive sync request if we haven't requested fresh guild mappings recently
    if not self.lastAutoRequested or (GetTime() - self.lastAutoRequested) > 120 then
        self.lastAutoRequested = GetTime()
        if GLF.Modules.AltManager and GLF.Modules.AltManager.RequestAltMappings then
            GLF.Modules.AltManager:RequestAltMappings()
        end
    end

    local myName = GLF:GetPlayerShortName()
    local myAccountMain = GLF.Modules.AltManager:GetMyAccountMain()
    local myAccountChars = GLF.Modules.AltManager:GetMyAccountCharacters()

    if myAccountMain and myAccountMain ~= "" then
        local isCurrentMain = GLF:IsSamePlayer(myName, myAccountMain)
        local statusTag = isCurrentMain and ("|cff38D975(" .. (L["ALTS_PLAYING_MAIN"] or "Playing on Main") .. ")|r") or string.format("|cff66CCFF(" .. (L["ALTS_PLAYING_ALT"] or "Playing on Alt") .. ": %s)|r", myName)
        local trackedText = string.format(L["ALTS_TRACKED_COUNT"] or "[%d char(s) tracked on account]", #myAccountChars)
        self.myMainBadge:SetText(string.format("|cffE5B842" .. (L["ALTS_MY_ACCOUNT"] or "My Account Main:") .. "|r |cffFFFFFF%s|r %s  |cff8892A0%s|r",
            myAccountMain, statusTag, trackedText))
        if self.mainBox and self.mainBox:GetText() == "" then
            self.mainBox:SetText(myAccountMain)
        end
    else
        self.myMainBadge:SetText("|cffE5B842" .. (L["ALTS_MY_ACCOUNT"] or "My Account Main:") .. "|r |cffF6AD55Not set yet|r")
    end

    local groups, totalTrueMains, totalLinkedAlts, totalUnlinkedAlts, totalMembers = GLF.Modules.AltManager:GetGroupedMainsAndAlts(
        self.searchQuery,
        self.onlineOnly,
        self.onlyWithAlts,
        self.unlinkedOnly
    )

    self.lastTotalMains = totalTrueMains
    self.lastLinkedAlts = totalLinkedAlts
    self.lastUnlinkedAlts = totalUnlinkedAlts
    self.lastTotalMembers = totalMembers

    local statsFmt = L["ALTS_STATS_SUMMARY_OPT3"] or "%d Fokarakter | %d Kapcsolt Alt | %d Kapcsolatlan"
    self.statsSummary:SetText(string.format(statsFmt, totalTrueMains, totalLinkedAlts, totalUnlinkedAlts))

    self.listCanvas:SetEmptyState(#groups == 0, L["ALTS_EMPTY_STATE"] or "No matching characters found.\nTry clearing your search or unchecking '[x] Only With Alts'!")

    -- Pre-calculate layout offsets for each item in O(n)
    local totalY = 0
    local activeSearch = string.lower(strtrim(self.searchQuery or ""))

    for i = 1, #groups do
        local grp = groups[i]
        local totalAltCount = #grp.alts
        local isExpanded = self.expandedMains[grp.mainName] and true or false

        local visibleAlts = {}
        for _, alt in ipairs(grp.alts) do
            local matchesSearch = (activeSearch ~= "" and string.find(string.lower(alt.name), activeSearch, 1, true))
            if isExpanded or alt.online or alt._searchMatch or matchesSearch then
                table.insert(visibleAlts, alt)
            end
        end

        local shownAltCount = #visibleAlts
        local cardHeight = 54 + (shownAltCount > 0 and (shownAltCount * 24 + 6) or 0)

        grp._y = totalY
        grp._h = cardHeight
        grp._visibleAlts = visibleAlts
        grp._isExpanded = isExpanded
        grp._totalAltCount = totalAltCount
        grp._hiddenAltCount = totalAltCount - shownAltCount

        totalY = totalY + cardHeight + 6
    end

    self.currentGroups = groups
    self.totalHeight = totalY
    self.listCanvas.content:SetHeight(math.max(400, totalY + 10))

    -- Clamp scroll range if totalHeight shrunk
    local scrollFrame = self.listCanvas.scrollFrame
    local curScroll = scrollFrame:GetVerticalScroll() or 0
    local maxScroll = math.max(0, totalY - (scrollFrame:GetHeight() or 405))
    if curScroll > maxScroll then
        scrollFrame:SetVerticalScroll(maxScroll)
    end

    -- Update only visible cards
    self:UpdateVisibleCards()
end

-- ============================================================================
-- Officer Guild Equipment Crawl Confirmation Modal
-- Displays cold-start vs incremental info and user count before triggering
-- ============================================================================
function AltTrackerView:PromptGuildCrawl()
    if not GLF:IsPlayerOfficerOrGM() then
        if Widgets and Widgets.ShowAlertDialog then
            Widgets:ShowAlertDialog("|cffF56565OFFICER PERMISSION REQUIRED|r", GLF.OFFICER_ONLY_REASON, "OK")
        end
        return
    end

    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    local rem = (GLF.crawlCooldownUntil or 0) - now
    if rem > 0 then
        if Widgets and Widgets.ShowAlertDialog then
            Widgets:ShowAlertDialog("|cffFFD700CRAWL COOLDOWN ACTIVE|r", string.format("Armory crawl was recently executed.\nPlease wait %d seconds before initiating a new crawl.", rem), "OK")
        end
        return
    end

    local gdb = GLF:GetGuildDB()
    local sinceTimestamp = (gdb and gdb.syncState and gdb.syncState.lastArmoryCrawlTime) or 0
    local addonCount = GLF.GetOnlineArmoryCompatibleUserCount and GLF:GetOnlineArmoryCompatibleUserCount() or GLF:GetOnlineAddonUserCount()
    local isCold = (sinceTimestamp == 0)
    local windowSec = isCold and math.min(110, math.max(25, math.floor(addonCount * 0.25))) or 35

    local title = "|cffFFD700GUILD ARMORY CRAWL|r"
    local body = ""
    if isCold then
        body = string.format(
            "Initiate |cff38D975Cold Start|r guild equipment crawl?\n\n" ..
            "Online v1.7.0+ Addon Users: |cff38D975%d|r\n" ..
            "Response Window: |cff66CCFF%d seconds|r\n\n" ..
            "Since no previous data exists, all online members on v1.7.0+ will send their gear and talent profiles with randomized jitter.",
            addonCount, windowSec
        )
    else
        local ageStr = GLF:FormatRelativeTime(sinceTimestamp)
        body = string.format(
            "Initiate |cff66CCFFIncremental|r guild equipment crawl?\n\n" ..
            "Last Crawl: |cffFFD700%s|r\n" ..
            "Online v1.7.0+ Addon Users: |cff38D975%d|r\n" ..
            "Response Window: |cff66CCFF%d seconds|r\n\n" ..
            "Only online members whose gear or talents changed since the last crawl will send updates.",
            ageStr, addonCount, windowSec
        )
    end

    if Widgets and Widgets.ShowConfirmDialog then
        Widgets:ShowConfirmDialog(title, body, "Start Crawl", function()
            if GLF.ArmoryCrawler and GLF.ArmoryCrawler.StartGuildCrawl then
                GLF.ArmoryCrawler:StartGuildCrawl()
            end
            if AltTrackerView.Refresh then
                AltTrackerView:Refresh()
            end
        end)
    end
end

-- ============================================================================
-- Live Location Updates Observer (Targeted micro-update, ZERO full redraw)
-- ============================================================================
GLF:On("GLF_MEMBER_LOCATION_UPDATED", function(cleanSender)
    AltTrackerView:UpdateMemberLocationInUI(cleanSender)
end)
