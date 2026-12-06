-- ============================================================================
-- Guild Ledger: Forever - UI/Views/TreasuryView.lua
-- Guild Bank Ledger, Active Donation Campaign Banner & Ranked Leaderboard
-- Modern Remote Guild Bank Explorer (GLF2 P2P Sync, Dynamic Tabs, Item Search & Filters)
-- Fully Responsive Resizing (Both Columns & Item Grid Scale with Window!)
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local TreasuryView = {
    filterMode = "CAMPAIGN",
    selectedSubTab = "LEDGER",
    selectedBankTab = 1,
    bankSearchQuery = "",
    bankCategoryFilter = "ALL",
    leaderboardRows = {},
    txRows = {},
    bankItemPool = {},
    bankTabButtons = {},
    bankCategoryPills = {},
}
GLF.Views["TREASURY"] = TreasuryView

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62 }, -- Poor
    [1] = { 1.00, 1.00, 1.00 }, -- Common
    [2] = { 0.12, 1.00, 0.00 }, -- Uncommon
    [3] = { 0.00, 0.44, 0.87 }, -- Rare
    [4] = { 0.64, 0.21, 0.93 }, -- Epic
    [5] = { 1.00, 0.50, 0.00 }, -- Legendary
}

local function GetItemCategory(itemID, itemLink)
    if not itemID or itemID <= 0 then return "OTHER" end
    local itemType, itemEquipLoc, classID

    -- 1. Try synchronous instant query from local DBC (works immediately even without server cache)
    local instantFunc = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instantFunc then
        local ok, _, iType, _, equipLoc, _, cID = pcall(instantFunc, itemID)
        if ok then
            if cID then classID = cID end
            if iType then itemType = iType end
            if equipLoc then itemEquipLoc = equipLoc end
        end
    end

    -- 2. Try GetItemInfo (full cache fallback)
    if (not classID or not itemType) and GetItemInfo then
        local _, _, _, _, _, iType, _, _, equipLoc, _, _, cID = GetItemInfo(itemLink or itemID)
        if iType then itemType = iType end
        if equipLoc then itemEquipLoc = equipLoc end
        if cID then classID = cID end
    end

    local lowType = string.lower(itemType or "")

    if classID == 0 or lowType == "consumable" or string.find(lowType, "consum") or string.find(lowType, "potion") or string.find(lowType, "elixir") or string.find(lowType, "flask") or string.find(lowType, "food") or string.find(lowType, "bandage") or string.find(lowType, "scroll") then
        return "CONSUMABLE"
    elseif classID == 7 or lowType == "trade goods" or string.find(lowType, "trade") or string.find(lowType, "reagent") or string.find(lowType, "metal") or string.find(lowType, "herb") or string.find(lowType, "cloth") or string.find(lowType, "leather") or string.find(lowType, "part") or string.find(lowType, "elemental") or string.find(lowType, "enchant") or string.find(lowType, "material") or string.find(lowType, "device") or string.find(lowType, "explos") then
        return "TRADE_GOODS"
    elseif classID == 2 or classID == 4 or lowType == "weapon" or lowType == "armor" or string.find(lowType, "armor") or string.find(lowType, "weapon") or string.find(lowType, "shield") or (itemEquipLoc and itemEquipLoc ~= "" and itemEquipLoc ~= "INVTYPE_NON_EQUIP") then
        return "EQUIPMENT"
    end
    return "OTHER"
end

function TreasuryView:GetNumBankTabs()
    local bdb = (GLF.Modules.RemoteGuildBank and GLF.Modules.RemoteGuildBank.GetBankDB and GLF.Modules.RemoteGuildBank:GetBankDB())
    local liveNum = (GetNumGuildBankTabs and GetNumGuildBankTabs()) or 0
    local maxKey = 0
    if bdb and bdb.tabs then
        for k in pairs(bdb.tabs) do
            if type(k) == "number" and k > maxKey then
                maxKey = k
            end
        end
    end
    local dbNum = (bdb and bdb.numTabs) or maxKey
    local n = math.max(liveNum, dbNum, maxKey)
    if n < 1 then n = 1 end
    if n > 6 then n = 6 end
    return n
end

function TreasuryView:UpdateColumnWidths()
    if not self.frame or not self.lbCanvas or not self.txCanvas then return end
    local totalW = self.frame:GetWidth()
    if not totalW or totalW < 300 then return end

    local usableW = totalW - 28 - 14 -- left/right margins (14+14) and gap (14)
    local leftW = math.floor(usableW * 0.56)
    local rightW = usableW - leftW

    self.lbCanvas:SetWidth(leftW)
    self.txCanvas:SetWidth(rightW)

    if self.progBar then
        self.progBar:SetWidth(math.max(260, totalW - 230))
    end
end

function TreasuryView:GetOrCreateBankItemButton(index)
    self.bankItemPool = self.bankItemPool or {}
    if self.bankItemPool[index] then
        return self.bankItemPool[index]
    end

    local btn = CreateFrame("Button", nil, self.bankCanvas.content)
    btn:SetSize(42, 42)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    bg:SetColorTexture(0.06, 0.08, 0.12, 0.95)
    btn.bg = bg

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.icon = icon

    local count = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
    count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
    btn.count = count

    local bTop = btn:CreateTexture(nil, "OVERLAY")
    bTop:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    bTop:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    bTop:SetHeight(2)
    local bBot = btn:CreateTexture(nil, "OVERLAY")
    bBot:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    bBot:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    bBot:SetHeight(2)
    local bLft = btn:CreateTexture(nil, "OVERLAY")
    bLft:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    bLft:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
    bLft:SetWidth(2)
    local bRgt = btn:CreateTexture(nil, "OVERLAY")
    bRgt:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    bRgt:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
    bRgt:SetWidth(2)
    btn.borders = { bTop, bBot, bLft, bRgt }
    btn.SetBorderColor = function(s, r, g, b, a)
        for _, bord in ipairs(s.borders) do
            bord:SetColorTexture(r, g, b, a or 1)
        end
    end

    btn:SetScript("OnEnter", function(s)
        if s.itemLink or s.itemID then
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            if s.itemLink then
                GameTooltip:SetHyperlink(s.itemLink)
            elseif s.itemID then
                if C_Item and C_Item.GetItemInfoInstant then
                    local _, _, _, _, _, _, _, _, _, _, itemLink = C_Item.GetItemInfoInstant(s.itemID)
                    if itemLink then
                        GameTooltip:SetHyperlink(itemLink)
                    else
                        GameTooltip:SetHyperlink("item:" .. s.itemID)
                    end
                else
                    GameTooltip:SetHyperlink("item:" .. s.itemID)
                end
            end
            if s.tabName then
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine("|cffE5B842Guild Bank:|r " .. s.tabName, (s.slot and ("Slot " .. s.slot) or ""), 0.9, 0.9, 0.9, 0.6, 0.6, 0.6)
            end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    btn:SetScript("OnClick", function(s)
        if s.itemLink and IsShiftKeyDown() and ChatEdit_InsertLink then
            ChatEdit_InsertLink(s.itemLink)
        end
    end)

    self.bankItemPool[index] = btn
    return btn
end

function TreasuryView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    self.frame = f

    -- ========================================================================
    -- Sub-Navigation Bar: Campaign Ledger vs Remote Guild Bank (GLF2)
    -- ========================================================================
    local subnavLedgerBtn = Widgets:CreateButton(f, L["TREASURY_TAB_LEDGER"] or "Campaign & Ledger Log", 185, 24, function()
        self:SelectSubTab("LEDGER")
    end)
    subnavLedgerBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -8)
    Theme:ApplyPanelStyle(subnavLedgerBtn, { 0.16, 0.26, 0.38, 0.98 }, Theme.borderGold)
    subnavLedgerBtn:SetText("|cffFFD700" .. (L["TREASURY_TAB_LEDGER"] or "Campaign & Ledger Log") .. "|r")
    self.subnavLedgerBtn = subnavLedgerBtn

    local subnavBankBtn = Widgets:CreateButton(f, L["TREASURY_TAB_REMOTE"] or "Remote Guild Bank", 215, 24, function()
        self:SelectSubTab("BANK")
    end)
    subnavBankBtn:SetPoint("LEFT", subnavLedgerBtn, "RIGHT", 8, 0)
    Theme:ApplyPanelStyle(subnavBankBtn, Theme.bgCard, Theme.borderSubtle)
    subnavBankBtn:SetText("|cff8892A0" .. (L["TREASURY_TAB_REMOTE"] or "Remote Guild Bank") .. "|r")
    self.subnavBankBtn = subnavBankBtn

    -- ========================================================================
    -- Top Campaign Banner Card
    -- ========================================================================
    local banner = CreateFrame("Frame", nil, f)
    banner:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -40)
    banner:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -40)
    banner:SetHeight(124)
    Theme:ApplyPanelStyle(banner, Theme.bgCard, Theme.borderGold)
    self.banner = banner

    local campBadge = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    campBadge:SetPoint("TOPLEFT", banner, "TOPLEFT", 14, -12)
    campBadge:SetText("|cffE5B842" .. (L["TREASURY_ACTIVE_CAMPAIGN"] or "[ACTIVE GUILD DONATION CAMPAIGN]") .. "|r")
    self.campBadge = campBadge

    local campTitle = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    campTitle:SetPoint("TOPLEFT", campBadge, "BOTTOMLEFT", 0, -4)
    campTitle:SetTextColor(unpack(Theme.textPrimary))
    self.campTitle = campTitle

    local campDesc = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    campDesc:SetPoint("TOPLEFT", campTitle, "BOTTOMLEFT", 0, -4)
    campDesc:SetPoint("RIGHT", banner, "RIGHT", -190, 0)
    campDesc:SetJustifyH("LEFT")
    campDesc:SetTextColor(unpack(Theme.textSecondary))
    self.campDesc = campDesc

    local progBar = Widgets:CreateProgressBar(banner, 460, 24)
    progBar:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 14, 12)
    self.progBar = progBar

    -- Right Side Stats inside Banner (Remaining Needed + Current Collected + Officer Controls)
    local remainLabel = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    remainLabel:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -16, -10)
    remainLabel:SetText("|cff8892A0" .. (L["TREASURY_REMAINING_LABEL"] or "REMAINING NEEDED:") .. "|r")
    self.remainLabel = remainLabel

    local remainValue = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    remainValue:SetPoint("TOPRIGHT", remainLabel, "BOTTOMRIGHT", 0, -2)
    self.remainValue = remainValue

    local currentLabel = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    currentLabel:SetPoint("TOPRIGHT", remainValue, "BOTTOMRIGHT", 0, -4)
    currentLabel:SetText("|cff8892A0" .. (L["TREASURY_CURRENT_GOAL_LBL"] or "CURRENT / GOAL:") .. "|r")
    self.currentLabel = currentLabel

    local currentValue = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    currentValue:SetPoint("TOPRIGHT", currentLabel, "BOTTOMRIGHT", 0, -2)
    self.currentValue = currentValue

    local editGoalBtn = Widgets:CreateButton(banner, L["TREASURY_EDIT_GOAL"] or "Edit Goal (Officer)", 155, 24, function()
        if self.editorDrawer:IsShown() then
            self.editorDrawer:Hide()
        else
            self.editorDrawer:Show()
            self.editorDrawer:Raise()
        end
    end, true)
    editGoalBtn:SetPoint("BOTTOMRIGHT", banner, "BOTTOMRIGHT", -14, 10)
    self.editGoalBtn = editGoalBtn

    -- ========================================================================
    -- Collapsible Officer Campaign & Manual Deposit Drawer
    -- ========================================================================
    local drawer = CreateFrame("Frame", nil, f)
    drawer:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -6)
    drawer:SetPoint("TOPRIGHT", banner, "BOTTOMRIGHT", 0, -6)
    drawer:SetHeight(82)
    drawer:SetFrameLevel(f:GetFrameLevel() + 15)
    Theme:ApplyPanelStyle(drawer, { 0.08, 0.10, 0.14, 0.99 }, Theme.borderCyan)
    drawer:Hide()
    self.editorDrawer = drawer

    local dTitleBox = Widgets:CreateEditBox(drawer, 210, 24, "Campaign Title (e.g. Bank Tab 4)")
    dTitleBox:SetPoint("TOPLEFT", drawer, "TOPLEFT", 10, -10)

    local dGoalBox = Widgets:CreateEditBox(drawer, 100, 24, "Goal (Gold)")
    dGoalBox:SetPoint("LEFT", dTitleBox, "RIGHT", 8, 0)

    local dDescBox = Widgets:CreateEditBox(drawer, 240, 24, "Description / Purpose...")
    dDescBox:SetPoint("LEFT", dGoalBox, "RIGHT", 8, 0)

    local saveCampBtn = Widgets:CreateButton(drawer, L["TREASURY_SET_NEW_GOAL"] or "Publish Goal", 110, 24, function()
        GLF.Modules.DonateManager:SetActiveCampaign(
            dTitleBox:GetText(),
            dDescBox:GetText(),
            tonumber(dGoalBox:GetText()) or 1000,
            false
        )
        drawer:Hide()
    end, true)
    saveCampBtn:SetPoint("LEFT", dDescBox, "RIGHT", 8, 0)

    -- Row 2 in Drawer: Manual Officer Credit (for Mail/Trade Donations)
    local mPlayerBox = Widgets:CreateEditBox(drawer, 150, 24, "Player Name (Mail/Trade)")
    mPlayerBox:SetPoint("BOTTOMLEFT", drawer, "BOTTOMLEFT", 10, 10)

    local mGoldBox = Widgets:CreateEditBox(drawer, 95, 24, "Gold Amount")
    mGoldBox:SetPoint("LEFT", mPlayerBox, "RIGHT", 8, 0)

    local mNoteBox = Widgets:CreateEditBox(drawer, 240, 24, "Note (e.g. Sent via Mail to GM)")
    mNoteBox:SetPoint("LEFT", mGoldBox, "RIGHT", 8, 0)

    local addManualBtn = Widgets:CreateButton(drawer, L["TREASURY_MANUAL_ADJUST"] or "+ Credit Deposit", 120, 24, function()
        local p = mPlayerBox:GetText()
        local g = tonumber(mGoldBox:GetText()) or 0
        if p ~= "" and g > 0 then
            GLF.Modules.BankScanner:AddManualAdjustment(p, g * 10000, mNoteBox:GetText(), "deposit")
            mPlayerBox:SetText("")
            mGoldBox:SetText("")
            drawer:Hide()
        end
    end)
    addManualBtn:SetPoint("LEFT", mNoteBox, "RIGHT", 8, 0)

    -- ========================================================================
    -- Left Column: Top Contributors Leaderboard (Ranked)
    -- ========================================================================
    local lbHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lbHeader:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -14)
    lbHeader:SetText("|cffE5B842" .. (L["TREASURY_CONTRIBUTORS"] or "CONTRIBUTOR RANKINGS") .. "|r")
    self.lbHeader = lbHeader

    local filterCampBtn = Widgets:CreateButton(f, L["TREASURY_FILTER_ACTIVE"] or "Active Goal", 90, 22, function()
        self.filterMode = "CAMPAIGN"
        self:Refresh()
    end)
    filterCampBtn:SetPoint("LEFT", lbHeader, "RIGHT", 12, 0)
    self.filterCampBtn = filterCampBtn

    local filterWeekBtn = Widgets:CreateButton(f, L["TREASURY_FILTER_7D"] or "7 Days", 70, 22, function()
        self.filterMode = "WEEKLY"
        self:Refresh()
    end)
    filterWeekBtn:SetPoint("LEFT", filterCampBtn, "RIGHT", 4, 0)
    self.filterWeekBtn = filterWeekBtn

    local filterAllBtn = Widgets:CreateButton(f, L["TREASURY_FILTER_ALL"] or "All Time", 76, 22, function()
        self.filterMode = "ALLTIME"
        self:Refresh()
    end)
    filterAllBtn:SetPoint("LEFT", filterWeekBtn, "RIGHT", 4, 0)
    self.filterAllBtn = filterAllBtn

    local lbCanvas = Widgets:CreateScrollCanvas(f, 385, 390)
    lbCanvas:SetPoint("TOPLEFT", lbHeader, "BOTTOMLEFT", 0, -8)
    lbCanvas:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
    self.lbCanvas = lbCanvas

    -- ========================================================================
    -- Right Column: Live Guild Bank Transaction Feed
    -- ========================================================================
    local txCanvas = Widgets:CreateScrollCanvas(f, 305, 390)
    txCanvas:SetPoint("TOPLEFT", lbCanvas, "TOPRIGHT", 14, 0)
    txCanvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.txCanvas = txCanvas

    local txHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    txHeader:SetPoint("BOTTOMLEFT", txCanvas, "TOPLEFT", 0, 8)
    txHeader:SetText("|cff66CCFF" .. (L["TREASURY_ACTIVITY_LOG"] or "GUILD BANK LEDGER LOG") .. "|r |cff8892A0" .. (L["TREASURY_ACTIVITY_SUB"] or "(Auto-Synced)") .. "|r")
    self.txHeader = txHeader

    -- ========================================================================
    -- Remote Guild Bank Viewer Container (GLF2 On-Demand Sync & Modern Catalog)
    -- ========================================================================
    local bankContainer = CreateFrame("Frame", nil, f)
    bankContainer:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -40)
    bankContainer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    bankContainer:Hide()
    self.bankContainer = bankContainer

    -- Row 1: Search Box & Category Filters & Status
    local bankSearchBox = Widgets:CreateEditBox(bankContainer, 190, 24, L["BANK_SEARCH_PLACEHOLDER"] or "Search bank items...")
    bankSearchBox:SetPoint("TOPLEFT", bankContainer, "TOPLEFT", 0, 0)
    bankSearchBox.onTextChanged = function(text)
        self.bankSearchQuery = strtrim(text or "")
        self:RenderRemoteBank()
    end
    self.bankSearchBox = bankSearchBox

local categories = {
        { key = "ALL",         labelKey = "BTN_ALL_ITEM",    fallback = "All Items",   width = 76 },
        { key = "CONSUMABLE",  labelKey = "BTN_CONSUMABLES", fallback = "Consumables", width = 88 },
        { key = "TRADE_GOODS", labelKey = "BTN_TRADE_GOODS", fallback = "Trade Goods", width = 86 },
        { key = "EQUIPMENT",   labelKey = "BTN_EQUIPMENT",   fallback = "Equipment",   width = 78 },
        { key = "OTHER",       labelKey = "BTN_MISC",        fallback = "Misc",        width = 50 },
    }

    self.bankCategoryPills = {}
    local prevPill = bankSearchBox
    for _, cat in ipairs(categories) do
        local pill = Widgets:CreateButton(bankContainer, L[cat.labelKey] or cat.fallback, cat.width, 24, function()
            self.bankCategoryFilter = cat.key
            self:RenderRemoteBank()
        end)
        pill.labelKey = cat.labelKey
        pill.fallbackLabel = cat.fallback
        pill:SetPoint("LEFT", prevPill, "RIGHT", 6, 0)
        self.bankCategoryPills[cat.key] = pill
        prevPill = pill
    end

    local bankStatusText = bankContainer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bankStatusText:SetPoint("TOPRIGHT", bankContainer, "TOPRIGHT", -4, -4)
    self.bankStatusText = bankStatusText

    local bankCounterText = bankContainer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    bankCounterText:SetPoint("RIGHT", bankStatusText, "LEFT", -14, 0)
    self.bankCounterText = bankCounterText

    -- Row 2: Dynamic Tab Selector Buttons
    self.bankTabButtons = {}

    -- Tab 0: All Tabs
    local allTabsBtn = Widgets:CreateButton(bankContainer, L["BANK_ALL_TABS"] or "All Tabs", 84, 24, function()
        self.selectedBankTab = 0
        if GLF.Modules.RemoteGuildBank then
            GLF.Modules.RemoteGuildBank:CheckAutoRefresh(0)
        end
        self:RenderRemoteBank()
    end)
    allTabsBtn:SetPoint("TOPLEFT", bankSearchBox, "BOTTOMLEFT", 0, -8)
    self.bankTabButtons[0] = allTabsBtn

    local prevTabBtn = allTabsBtn
    for t = 1, 6 do
        local tabLabel = string.format(L["BANK_TAB_NUM"] or "Tab %d", t)
        local tabBtn = Widgets:CreateButton(bankContainer, tabLabel, 102, 24, function()
            self.selectedBankTab = t
            if GLF.Modules.RemoteGuildBank then
                GLF.Modules.RemoteGuildBank:CheckAutoRefresh(t)
            end
            self:RenderRemoteBank()
        end)
        tabBtn:SetPoint("LEFT", prevTabBtn, "RIGHT", 6, 0)
        self.bankTabButtons[t] = tabBtn
        prevTabBtn = tabBtn
    end

    -- Row 3: Modern Scrollable Item Catalog Canvas
    local bankCanvas = Widgets:CreateScrollCanvas(bankContainer, 710, 370)
    bankCanvas:SetPoint("TOPLEFT", allTabsBtn, "BOTTOMLEFT", 0, -8)
    bankCanvas:SetPoint("BOTTOMRIGHT", bankContainer, "BOTTOMRIGHT", 0, 0)
    self.bankCanvas = bankCanvas

    f:SetScript("OnSizeChanged", function(frame)
        if not frame:IsShown() or (GLF.UI and GLF.UI._isResizing) then return end
        self:UpdateColumnWidths()
        if self.selectedSubTab == "BANK" then
            self:RenderRemoteBank()
        else
            self:Refresh()
        end
    end)

    return f
end

function TreasuryView:SelectSubTab(subTab)
    self.selectedSubTab = subTab
    local numTabs = self:GetNumBankTabs()

    if subTab == "BANK" then
        if GetCurrentGuildBankTab and (_G.GuildBankFrame and _G.GuildBankFrame:IsShown()) then
            local cur = GetCurrentGuildBankTab()
            if cur and cur >= 1 and cur <= numTabs then
                self.selectedBankTab = cur
            end
        end

        self.banner:Hide()
        self.lbCanvas:Hide()
        self.txCanvas:Hide()
        if self.lbHeader then self.lbHeader:Hide() end
        if self.txHeader then self.txHeader:Hide() end
        if self.filterCampBtn then self.filterCampBtn:Hide() end
        if self.filterWeekBtn then self.filterWeekBtn:Hide() end
        if self.filterAllBtn then self.filterAllBtn:Hide() end
        self.bankContainer:Show()
        local bankLabel = string.format(L["TREASURY_TAB_REMOTE_COUNT"] or "Remote Guild Bank (%d Tabs)", numTabs)
        local ledgerLabel = L["TREASURY_TAB_LEDGER"] or "Campaign & Ledger Log"
        Theme:ApplyPanelStyle(self.subnavBankBtn, { 0.16, 0.26, 0.38, 0.98 }, Theme.borderGold)
        self.subnavBankBtn:SetText("|cffFFD700" .. bankLabel .. "|r")
        Theme:ApplyPanelStyle(self.subnavLedgerBtn, Theme.bgCard, Theme.borderSubtle)
        self.subnavLedgerBtn:SetText("|cff8892A0" .. ledgerLabel .. "|r")

        -- Trigger silent auto-refresh if tab data is stale
        if GLF.Modules.RemoteGuildBank then
            GLF.Modules.RemoteGuildBank:CheckAutoRefresh(self.selectedBankTab)
        end

        self:RenderRemoteBank()
    else
        self.bankContainer:Hide()
        self.banner:Show()
        self.lbCanvas:Show()
        self.txCanvas:Show()
        if self.lbHeader then self.lbHeader:Show() end
        if self.txHeader then self.txHeader:Show() end
        if self.filterCampBtn then self.filterCampBtn:Show() end
        if self.filterWeekBtn then self.filterWeekBtn:Show() end
        if self.filterAllBtn then self.filterAllBtn:Show() end
        local bankLabel = string.format(L["TREASURY_TAB_REMOTE_COUNT"] or "Remote Guild Bank (%d Tabs)", numTabs)
        local ledgerLabel = L["TREASURY_TAB_LEDGER"] or "Campaign & Ledger Log"
        Theme:ApplyPanelStyle(self.subnavLedgerBtn, { 0.16, 0.26, 0.38, 0.98 }, Theme.borderGold)
        self.subnavLedgerBtn:SetText("|cffFFD700" .. ledgerLabel .. "|r")
        Theme:ApplyPanelStyle(self.subnavBankBtn, Theme.bgCard, Theme.borderSubtle)
        self.subnavBankBtn:SetText("|cff8892A0" .. bankLabel .. "|r")
        self:Refresh()
    end
end

function TreasuryView:RenderRemoteBank()
    if not self.bankContainer or not self.bankContainer:IsShown() then return end
    local numTabs = self:GetNumBankTabs()
    local activeTab = self.selectedBankTab or 1
    if activeTab > numTabs and numTabs > 0 then
        activeTab = numTabs
        self.selectedBankTab = activeTab
    end

    local bdb = (GLF.Modules.RemoteGuildBank and GLF.Modules.RemoteGuildBank.GetBankDB and GLF.Modules.RemoteGuildBank:GetBankDB())

    -- Update Sub-Navigation button label
    local bankLabel = string.format(L["TREASURY_TAB_REMOTE_COUNT"] or "Remote Guild Bank (%d Tabs)", numTabs)
    self.subnavBankBtn:SetText("|cffFFD700" .. bankLabel .. "|r")

    -- Style Category Filter Pills
    local activeCat = self.bankCategoryFilter or "ALL"
    for catKey, pill in pairs(self.bankCategoryPills) do
        if catKey == activeCat then
            Theme:ApplyPanelStyle(pill, { 0.18, 0.28, 0.42, 0.98 }, Theme.borderGold)
            pill.label:SetTextColor(unpack(Theme.accentGold))
        else
            Theme:ApplyPanelStyle(pill, Theme.bgCard, Theme.borderSubtle)
            pill.label:SetTextColor(unpack(Theme.textSecondary))
        end
    end

    -- Style Tab 0 (All Tabs)
    local allBtn = self.bankTabButtons[0]
    local allTabsText = L["BANK_ALL_TABS"] or "All Tabs"
    if allBtn then
        if activeTab == 0 then
            Theme:ApplyPanelStyle(allBtn, { 0.18, 0.28, 0.42, 0.98 }, Theme.borderGold)
            allBtn:SetText("|cffFFD700" .. allTabsText .. "|r")
        else
            Theme:ApplyPanelStyle(allBtn, Theme.bgCard, Theme.borderSubtle)
            allBtn:SetText("|cff8892A0" .. allTabsText .. "|r")
        end
    end

    -- Style Tabs 1..6 (Show ONLY unlocked tabs!)
    for t = 1, 6 do
        local btn = self.bankTabButtons[t]
        if btn then
            if t <= numTabs then
                local tData = bdb and bdb.tabs and bdb.tabs[t]
                local liveName, liveIcon = nil, nil
                if GetGuildBankTabInfo then
                    liveName, liveIcon = GetGuildBankTabInfo(t)
                end

                local fallbackTabName = string.format(L["BANK_TAB_NUM"] or "Tab %d", t)
                local name = (liveName and liveName ~= "" and liveName) or (tData and tData.name and tData.name ~= "" and tData.name) or fallbackTabName
                local icon = liveIcon or (tData and tData.icon)
                local iconStr = (icon and icon ~= "") and string.format("|T%s:13:13:0:0|t ", icon) or ""
                local label = iconStr .. name

                if t == activeTab then
                    Theme:ApplyPanelStyle(btn, { 0.18, 0.28, 0.42, 0.98 }, Theme.borderGold)
                    btn:SetText("|cffFFD700" .. label .. "|r")
                else
                    Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
                    btn:SetText("|cff8892A0" .. label .. "|r")
                end
                btn:Show()
            else
                btn:Hide()
            end
        end
    end

    -- Update header status line
    if activeTab == 0 then
        self.bankStatusText:SetText(string.format(L["BANK_TOTAL_TABS"] or "Total Tabs: %d (Guild Bank)", numTabs))
    else
        local tabData = bdb and bdb.tabs and bdb.tabs[activeTab]
        if tabData and tabData.lastUpdated and tabData.lastUpdated > 0 then
            local diff = time() - tabData.lastUpdated
            local timeStr = (diff < 60) and "Just now" or ((diff < 3600) and string.format("%dm ago", math.floor(diff / 60)) or string.format("%dh ago", math.floor(diff / 3600)))
            self.bankStatusText:SetText(string.format(L["BANK_SYNCED_TIME"] or "Synced: %s (by %s)", timeStr, tabData.updatedBy or "Guild"))
        else
            self.bankStatusText:SetText(string.format("|cff8892A0%s|r", L["BANK_NOT_YET_SCANNED"] or "Not yet scanned"))
        end
    end

    -- Collect and filter items
    local query = string.lower(strtrim(self.bankSearchQuery or ""))
    local catFilter = self.bankCategoryFilter or "ALL"

    local itemsToShow = {}
    local tabsToInspect = {}
    if activeTab == 0 then
        for t = 1, numTabs do table.insert(tabsToInspect, t) end
    else
        table.insert(tabsToInspect, activeTab)
    end

    local hasAnyDataForTab = false
    for _, t in ipairs(tabsToInspect) do
        local tData = bdb and bdb.tabs and bdb.tabs[t]
        if tData and tData.lastUpdated and tData.lastUpdated > 0 then
            hasAnyDataForTab = true
        end
        local tabName = (tData and tData.name and tData.name ~= "") and tData.name or ("Tab " .. t)
        local tItems = (tData and tData.items) or {}
        for slot = 1, 98 do
            local it = tItems[slot]
            if it and (it.texture or (it.id and it.id > 0)) then
                -- Proactively resolve item info / links if not yet cached locally
                if (not it.name or it.name == "" or not it.texture) and it.id and it.id > 0 then
                    if C_Item and C_Item.RequestLoadItemDataByID then
                        C_Item.RequestLoadItemDataByID(it.id)
                    end
                    if GetItemInfo then
                        local iName, iLink, iQual, _, _, _, _, _, _, iTex = GetItemInfo(it.id)
                        if iName and iName ~= "" then
                            it.name = iName
                            it.link = iLink or it.link
                            it.quality = iQual or it.quality
                            if iTex then it.texture = iTex end
                        end
                    end
                end

                local matchSearch = true
                if query ~= "" then
                    local itemName = it.name
                    if (not itemName or itemName == "") and it.link then
                        itemName = string.match(it.link, "%[(.+)%]")
                    end
                    if (not itemName or itemName == "") and it.id and GetItemInfo then
                        itemName = GetItemInfo(it.id)
                        if itemName and itemName ~= "" then
                            it.name = itemName
                        end
                    end
                    itemName = string.lower(itemName or "")
                    local idStr = tostring(it.id or "")
                    matchSearch = (string.find(itemName, query, 1, true) ~= nil) or (string.find(idStr, query, 1, true) ~= nil)
                end

                local matchCat = true
                if matchSearch and catFilter ~= "ALL" then
                    local cat = GetItemCategory(it.id, it.link)
                    matchCat = (cat == catFilter)
                end

                if matchSearch and matchCat then
                    table.insert(itemsToShow, {
                        slot = slot,
                        tab = t,
                        tabName = tabName,
                        id = it.id,
                        link = it.link,
                        quality = it.quality or 1,
                        texture = it.texture,
                        count = it.count or 1,
                        name = it.name,
                    })
                end
            end
        end
    end

    -- Hide all existing buttons in pool
    if self.bankItemPool then
        for _, b in ipairs(self.bankItemPool) do
            b:Hide()
        end
    end

    -- Handle Empty States cleanly
    if #itemsToShow == 0 then
        if activeTab > 0 and not hasAnyDataForTab then
            self.bankCanvas:SetEmptyState(true, "This Guild Bank tab has not been scanned yet.\n\nVisit a Guild Banker NPC to scan it, or wait for online members to sync.")
        elseif query ~= "" or catFilter ~= "ALL" then
            self.bankCanvas:SetEmptyState(true, "No items found matching current search and filters.")
        else
            self.bankCanvas:SetEmptyState(true, "This Guild Bank tab is empty.")
        end
        if self.bankCounterText then
            self.bankCounterText:SetText("|cff8892A0" .. (L["BANK_0_ITEMS"] or "0 items") .. "|r")
        end
        return
    end

    self.bankCanvas:SetEmptyState(false)
    if self.bankCounterText then
        self.bankCounterText:SetText(string.format("|cff66CCFF" .. (L["BANK_ITEMS_COUNT"] or "%d items") .. "|r", #itemsToShow))
    end

    local canvasW = self.bankCanvas:GetWidth()
    if not canvasW or canvasW < 100 then canvasW = 680 end
    local slotSize = 42
    local slotGap = 6
    local cols = math.floor((canvasW - 28) / (slotSize + slotGap))
    if cols < 6 then cols = 6 end
    if cols > 16 then cols = 16 end

    for i, itemData in ipairs(itemsToShow) do
        local btn = self:GetOrCreateBankItemButton(i)
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", self.bankCanvas.content, "TOPLEFT", 6 + col * (slotSize + slotGap), -6 - row * (slotSize + slotGap))

        btn.itemID = (itemData.id and itemData.id > 0) and itemData.id or nil
        btn.itemLink = itemData.link or (btn.itemID and ("item:" .. btn.itemID)) or nil
        btn.tabName = itemData.tabName
        btn.slot = itemData.slot

        local tex = itemData.texture
        if not tex and btn.itemID then
            if C_Item and C_Item.GetItemIconByID then
                tex = C_Item.GetItemIconByID(btn.itemID)
            end
            if not tex and GetItemIcon then
                tex = GetItemIcon(btn.itemID)
            end
        end
        if tex then
            btn.icon:SetTexture(tex)
            btn.icon:Show()
        else
            btn.icon:Hide()
        end

        if itemData.count and itemData.count > 1 then
            btn.count:SetText(tostring(itemData.count))
            btn.count:Show()
        else
            btn.count:Hide()
        end

        local q = itemData.quality
        if (not q or q <= 1) and btn.itemLink and GetItemInfo then
            local _, _, qual = GetItemInfo(btn.itemLink)
            if qual then q = qual end
        end
        local qColor = QUALITY_COLORS[q or 1] or QUALITY_COLORS[1]
        btn:SetBorderColor(qColor[1], qColor[2], qColor[3], 1)

        btn:Show()
    end

    local totalRows = math.floor((#itemsToShow - 1) / cols) + 1
    self.bankCanvas.content:SetHeight(math.max(380, 16 + totalRows * (slotSize + slotGap)))
end

-- Refresh bank view when background P2P update arrives
GLF:On("GLF_REMOTE_BANK_UPDATED", function()
    if TreasuryView.frame and TreasuryView.frame:IsShown() and TreasuryView.selectedSubTab == "BANK" then
        TreasuryView:RenderRemoteBank()
    end
end)

function TreasuryView:UpdateLocaleTexts()
    local L = GLF.L
    if self.subnavLedgerBtn and self.subnavLedgerBtn.label then
        local color = (self.selectedSubTab == "LEDGER") and "|cffFFD700" or "|cff8892A0"
        self.subnavLedgerBtn:SetText(color .. (L["TREASURY_TAB_LEDGER"] or "Campaign & Ledger Log") .. "|r")
    end
    if self.subnavBankBtn and self.subnavBankBtn.label then
        local gdb = GLF:GetGuildDB()
        local numTabs = (gdb and gdb.remoteBank and gdb.remoteBank.tabs and #gdb.remoteBank.tabs) or 0
        local color = (self.selectedSubTab == "BANK") and "|cffFFD700" or "|cff8892A0"
        local bankLabel = (numTabs > 0)
            and string.format(L["TREASURY_TAB_REMOTE_COUNT"] or "Remote Guild Bank (%d Tabs)", numTabs)
            or (L["TREASURY_TAB_REMOTE"] or "Remote Guild Bank")
        self.subnavBankBtn:SetText(color .. bankLabel .. "|r")
    end
    if self.lbHeader then self.lbHeader:SetText("|cffE5B842" .. (L["TREASURY_CONTRIBUTORS"] or "CONTRIBUTOR RANKINGS") .. "|r") end
    if self.txHeader then self.txHeader:SetText("|cff66CCFF" .. (L["TREASURY_ACTIVITY_LOG"] or "GUILD BANK LEDGER LOG") .. "|r |cff8892A0" .. (L["TREASURY_ACTIVITY_SUB"] or "(Auto-Synced)") .. "|r") end
    if self.filterCampBtn and self.filterCampBtn.label then self.filterCampBtn.label:SetText(L["TREASURY_FILTER_ACTIVE"] or "Active Goal") end
    if self.filterWeekBtn and self.filterWeekBtn.label then self.filterWeekBtn.label:SetText(L["TREASURY_FILTER_7D"] or "7 Days") end
    if self.filterAllBtn and self.filterAllBtn.label then self.filterAllBtn.label:SetText(L["TREASURY_FILTER_ALL"] or "All Time") end
    if self.editGoalBtn and self.editGoalBtn.label then self.editGoalBtn.label:SetText(L["TREASURY_EDIT_GOAL"] or "Edit Goal (Officer)") end
    if self.campBadge then self.campBadge:SetText("|cffE5B842" .. (L["TREASURY_ACTIVE_CAMPAIGN"] or "[ACTIVE GUILD DONATION CAMPAIGN]") .. "|r") end
    if self.remainLabel then self.remainLabel:SetText("|cff8892A0" .. (L["TREASURY_REMAINING_LABEL"] or "REMAINING NEEDED:") .. "|r") end
    if self.currentLabel then self.currentLabel:SetText("|cff8892A0" .. (L["TREASURY_CURRENT_GOAL_LBL"] or "CURRENT / GOAL:") .. "|r") end
    if self.bankCategoryPills then
        for _, pill in pairs(self.bankCategoryPills) do
            if pill and pill.label and pill.labelKey then
                pill.label:SetText(L[pill.labelKey] or pill.fallbackLabel or "")
            end
        end
    end
end

function TreasuryView:Refresh()
    if not self.banner then return end
    self:UpdateColumnWidths()
    self:UpdateLocaleTexts()

    local mode = self.filterMode or "CAMPAIGN"
    local function StyleFilterBtn(btn, isSelected, labelText)
        if not btn then return end
        if isSelected then
            Theme:ApplyPanelStyle(btn, { 0.16, 0.26, 0.38, 0.98 }, Theme.borderGold)
            btn:SetText("|cffFFD700" .. labelText .. "|r")
            btn:SetAlpha(1.0)
        else
            Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
            btn:SetText("|cff8892A0" .. labelText .. "|r")
            btn:SetAlpha(0.75)
        end
    end

    StyleFilterBtn(self.filterCampBtn, mode == "CAMPAIGN", L["TREASURY_FILTER_ACTIVE"] or "Active Goal")
    StyleFilterBtn(self.filterWeekBtn, mode == "WEEKLY", L["TREASURY_FILTER_7D"] or "7 Days")
    StyleFilterBtn(self.filterAllBtn, mode == "ALLTIME", L["TREASURY_FILTER_ALL"] or "All-Time")

    local data = GLF.Modules.DonateManager:GetLeaderboardAndSummary(mode)
    local camp = data.campaign

    if data.hasActiveGoal then
        self.campTitle:SetText(camp and camp.title or (L["HEADER_ACTIVE_GOAL"] or "Guild Treasury Goal"))
        self.campDesc:SetText(camp and camp.description or "")
        self.remainValue:SetText(data.remainingCopper > 0 and GLF:FormatMoney(data.remainingCopper) or ("|cff38D975" .. (L["TREASURY_GOAL_REACHED"] or "GOAL REACHED!") .. "|r"))
        if self.currentValue then
            self.currentValue:SetText(string.format("%s / %s", GLF:FormatMoney(data.collectedCopper), GLF:FormatMoney(data.goalCopper)))
        end
        local collFmt = L["TREASURY_COLLECTED_FMT"] or "Collected: %s / %s (%d%%)"
        self.progBar:SetProgress(
            data.progressPercent,
            string.format(collFmt, GLF:FormatMoney(data.collectedCopper), GLF:FormatMoney(data.goalCopper), math.floor(data.progressPercent or 0))
        )
    else
        self.campTitle:SetText(L["HEADER_NO_ACTIVE_GOAL"] or "No Active Guild Goal")
        self.campDesc:SetText(L["HEADER_NO_ACTIVE_GOAL"] or "No guild savings goal is currently active.")
        self.remainValue:SetText("-")
        if self.currentValue then
            self.currentValue:SetText(L["HEADER_NO_ACTIVE_GOAL"] or "No Active Goal")
        end
        self.progBar:SetProgress(0, "No active goal set")
    end

    if GLF:IsPlayerOfficerOrGM() then
        self.editGoalBtn:SetEnabledState(true)
    else
        self.editGoalBtn:SetEnabledState(false, GLF.OFFICER_ONLY_REASON)
        if self.editorDrawer and self.editorDrawer:IsShown() then
            self.editorDrawer:Hide()
        end
    end

    -- Populate Ranked Contributors (Fluid Row Widths)
    local lbContent = self.lbCanvas.content
    for _, row in ipairs(self.leaderboardRows) do row:Hide() end

    local emptyMsg = "No donations recorded yet.\nOpen the Guild Bank in-game or use 'Edit Goal (Officer)' -> '+ Credit Deposit' to log contributions!"
    if mode == "CAMPAIGN" then
        emptyMsg = "No donations recorded for the active goal yet.\nDeposit gold into the Guild Bank to appear on this goal's leaderboard!"
    elseif mode == "WEEKLY" then
        emptyMsg = "No donations recorded in the last 7 days."
    elseif mode == "ALLTIME" then
        emptyMsg = "No donations recorded in guild history."
    end
    self.lbCanvas:SetEmptyState(#data.leaderboard == 0, emptyMsg)

    for i, entry in ipairs(data.leaderboard) do
        local row = self.leaderboardRows[i]
        if not row then
            row = CreateFrame("Frame", nil, lbContent)
            row:SetHeight(32)
            row:SetPoint("LEFT", lbContent, "LEFT", 2, 0)
            row:SetPoint("RIGHT", lbContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

            row.rankText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            Theme:ApplyFont(row.rankText)
            row.rankText:SetPoint("LEFT", row, "LEFT", 10, 0)

            row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            Theme:ApplyFont(row.nameText)
            row.nameText:SetPoint("LEFT", row, "LEFT", 44, 0)

            row.amountText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            Theme:ApplyFont(row.amountText)
            row.amountText:SetPoint("RIGHT", row, "RIGHT", -10, 0)

            self.leaderboardRows[i] = row
        end

        row:SetPoint("TOPLEFT", lbContent, "TOPLEFT", 2, -((i - 1) * 35))
        local medal = (i == 1 and "|cffFFD700#1|r") or (i == 2 and "|cffC0C0C0#2|r") or (i == 3 and "|cffCD7F32#3|r") or ("|cff8892A0#" .. i .. "|r")
        row.rankText:SetText(medal)

        local altCountBadge = ""
        if (entry.contributorCharsCount or 1) > 1 then
            local extraAlts = entry.contributorCharsCount - 1
            altCountBadge = string.format(" |cff66CCFF(+%d alt%s)|r", extraAlts, extraAlts > 1 and "s" or "")
        end
        local depFmt = L["TREASURY_DEPOSITS_COUNT"] or "%d deposits"
        row.nameText:SetText(string.format("%s%s |cff8892A0(" .. depFmt .. ")|r", Theme:ColorizeClass(entry.player, entry.class), altCountBadge, entry.depositCount))
        row.amountText:SetText(GLF:FormatMoney(entry.totalDonated))

        row:EnableMouse(true)
        row:SetScript("OnEnter", function(selfRow)
            if entry.altBreakdown and (entry.contributorCharsCount or 1) > 1 then
                GameTooltip:SetOwner(selfRow, "ANCHOR_RIGHT")
                GameTooltip:AddLine(string.format("|cffE5B842%s|r - Combined Contributions", entry.player))
                for charName, charAmt in pairs(entry.altBreakdown) do
                    local tag = GLF:IsSamePlayer(charName, entry.player) and "|cffE5B842(Main)|r" or "|cff66CCFF(Alt)|r"
                    GameTooltip:AddDoubleLine(charName .. " " .. tag, GLF:FormatMoney(charAmt), 0.9, 0.9, 0.9, 1, 1, 1)
                end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        row:Show()
    end
    lbContent:SetHeight(math.max(380, #data.leaderboard * 35 + 10))

    -- Populate Recent Bank Transactions (Fluid Row Widths)
    local txContent = self.txCanvas.content
    for _, row in ipairs(self.txRows) do row:Hide() end

    local maxTx = math.min(60, #data.recentTransactions)
    self.txCanvas:SetEmptyState(maxTx == 0, "Guild Bank Log is empty.\nWhen any member with the addon opens the Guild Bank, transactions sync automatically!")

    for i = 1, maxTx do
        local tx = data.recentTransactions[i]
        local row = self.txRows[i]
        if not row then
            row = CreateFrame("Frame", nil, txContent)
            row:SetHeight(36)
            row:SetPoint("LEFT", txContent, "LEFT", 2, 0)
            row:SetPoint("RIGHT", txContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

            row.topText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.topText)
            row.topText:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -5)

            row.subText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            Theme:ApplyFont(row.subText)
            row.subText:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 5)

            row.amtText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.amtText)
            row.amtText:SetPoint("RIGHT", row, "RIGHT", -8, 0)

            self.txRows[i] = row
        end

        row:SetPoint("TOPLEFT", txContent, "TOPLEFT", 2, -((i - 1) * 39))
        local isDep = (tx.type == "deposit")
        local depTag = L["TREASURY_DEPOSIT_TAG"] or "+DEPOSIT"
        local withTag = L["TREASURY_WITHDRAW_TAG"] or "-WITHDRAW"
        local badge = isDep and ("|cff38D975" .. depTag .. "|r") or (tx.type == "repair" and "|cffF6AD55REPAIR|r" or ("|cffF56565" .. withTag .. "|r"))
        row.topText:SetText(string.format("%s | |cffFFFFFF%s|r", badge, tx.player or "Unknown"))
        row.subText:SetText(string.format("%s (via %s)", GLF:FormatRelativeTime(tx.timestamp), tx.recordedBy or "Bank"))
        row.amtText:SetText(GLF:FormatMoney(tx.amount))
        row:Show()
    end
    txContent:SetHeight(math.max(380, maxTx * 39 + 10))
end