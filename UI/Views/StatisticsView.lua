-- ============================================================================
-- Guild Ledger: Forever - UI/Views/StatisticsView.lua
-- Comprehensive Guild Analytics, Demographics, Activity Charts & Roster Audit
-- Strictly matches existing GuildLedgerForever theme & architecture
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local StatisticsView = {
    selectedSubTab = "DEMOGRAPHICS", -- "DEMOGRAPHICS", "ACTIVITY", "AUDIT"
    activityMode = "ALL",            -- "ALL", "WEEKDAY", "WEEKEND"
    mainsOnly = false,
    maxLevelOnly = false,
    onlineOnly = false,
    classSortMode = "COUNT",         -- "COUNT", "LEVEL", "NAME", "ONLINE"
    selectedClass = nil,             -- nil for All Classes, or "WARRIOR", "MAGE", etc.
    lastDemoData = nil,
    excludedRanks = {},
    auditMinDays = 30,
    auditMaxLevel = 60,
    auditOnlyIfMainInactive = true,
    bars = {},
    classRows = {},
    levelBars = {},
    activityBars = {},
    auditRows = {},
}

GLF.Views["STATISTICS"] = StatisticsView

-- Class color map
local CLASS_COLORS = {
    WARRIOR = { 0.78, 0.61, 0.43 },
    PALADIN = { 0.96, 0.55, 0.73 },
    HUNTER  = { 0.67, 0.83, 0.45 },
    ROGUE   = { 1.00, 0.96, 0.41 },
    PRIEST  = { 1.00, 1.00, 1.00 },
    SHAMAN  = { 0.00, 0.44, 0.87 },
    MAGE    = { 0.25, 0.78, 0.92 },
    WARLOCK = { 0.53, 0.53, 0.93 },
    DRUID   = { 1.00, 0.49, 0.04 },
}

local CLASS_NAMES = {
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "SHAMAN", "MAGE", "WARLOCK", "DRUID"
}

local FALLBACK_ICON_COORDS = {
    WARRIOR = { 0, 0.25, 0, 0.25 },
    MAGE    = { 0.25, 0.49609375, 0, 0.25 },
    ROGUE   = { 0.49609375, 0.7421875, 0, 0.25 },
    DRUID   = { 0.7421875, 0.98828125, 0, 0.25 },
    HUNTER  = { 0, 0.25, 0.25, 0.5 },
    SHAMAN  = { 0.25, 0.49609375, 0.25, 0.5 },
    PRIEST  = { 0.49609375, 0.7421875, 0.25, 0.5 },
    WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 },
    PALADIN = { 0, 0.25, 0.5, 0.75 },
}

local function FmtMembers(cnt)
    cnt = cnt or 0
    local isHu = (GLF.GetLocale and GLF:GetLocale() == "huHU")
    if isHu then
        return string.format("%d %s", cnt, L["STATS_MEMBER_UNIT"] or "tag")
    else
        local unit = (cnt == 1) and (L["STATS_MEMBER_UNIT_SINGULAR"] or "member") or (L["STATS_MEMBER_UNIT"] or "members")
        return string.format("%d %s", cnt, unit)
    end
end

local function GetLocalizedMonthName(monthNum)
    local isHu = (GLF.GetLocale and GLF:GetLocale() == "huHU")
    if isHu then
        local hu = { "Január", "Február", "Március", "Április", "Május", "Június", "Július", "Augusztus", "Szeptember", "Október", "November", "December" }
        return hu[monthNum] or ""
    else
        local en = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }
        return en[monthNum] or ""
    end
end

local function GetLocalizedWeekdayName(wday)
    local isHu = (GLF.GetLocale and GLF:GetLocale() == "huHU")
    if isHu then
        local hu = { "Vasárnap", "Hétfő", "Kedd", "Szerda", "Csütörtök", "Péntek", "Szombat" }
        return hu[wday] or ""
    else
        local en = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
        return en[wday] or ""
    end
end

-- ============================================================================
-- View Creation
-- ============================================================================
function StatisticsView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    self.frame = f

    -- ========================================================================
    -- 1. Top KPI Summary Cards Bar
    -- ========================================================================
    local kpiBar = CreateFrame("Frame", nil, f)
    kpiBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
    kpiBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -10)
    kpiBar:SetHeight(48)
    Theme:ApplyPanelStyle(kpiBar, Theme.bgCard, Theme.borderSubtle)
    self.kpiBar = kpiBar

    local function CreateKPICard(parentFrame, xOff, width, titleText, fallbackValue)
        local card = CreateFrame("Frame", nil, parentFrame)
        card:SetPoint("LEFT", parentFrame, "LEFT", xOff, 0)
        card:SetSize(width, 42)

        local title = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        Theme:ApplyFont(title, 9)
        title:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -4)
        title:SetText(titleText)
        card.title = title

        local val = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        Theme:ApplyFont(val, 13)
        val:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 6, 4)
        val:SetText(fallbackValue)
        card.value = val

        return card
    end

    self.kpiTotal = CreateKPICard(kpiBar, 10, 115, L["STATS_KPI_TOTAL_MEMBERS"] or "TOTAL CHARS", "-")
    self.kpiMains = CreateKPICard(kpiBar, 130, 115, L["STATS_KPI_EST_MAINS"] or "EST. MAINS", "-")
    self.kpiAvgLvl = CreateKPICard(kpiBar, 250, 110, L["STATS_KPI_AVG_LEVEL"] or "GUILD AVG LVL", "-")
    self.kpiPeak = CreateKPICard(kpiBar, 365, 145, L["STATS_KPI_PRIME_TIME"] or "PEAK PRIME TIME", "-")
    
    -- Adoption KPI Card with Rich Tooltip
    local kpiAdoption = CreateKPICard(kpiBar, 515, 180, L["STATS_KPI_ADOPTION"] or "ADDON COVERAGE (14D)", "-")
    kpiAdoption:EnableMouse(true)
    kpiAdoption:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("|cffE5B842" .. (L["STATS_ADOPTION_TOOLTIP_TITLE"] or "Addon Coverage & Version Breakdown") .. "|r")
        local kpi = GLF.Modules.GuildAnalytics and GLF.Modules.GuildAnalytics:GetAdoptionKPI()
        if kpi then
            GameTooltip:AddLine(string.format("Active Mains using Guild Ledger: |cff38D975%d / %d (%d%%)|r", kpi.addonActiveMains, kpi.totalActiveMains, kpi.adoptionPct), 1, 1, 1)
            if kpi.newThisWeek > 0 then
                GameTooltip:AddLine(string.format("New Adoptions this Week: |cffFFD700+%d|r", kpi.newThisWeek), 1, 1, 1)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff8892A0" .. (L["STATS_ADOPTION_DESC"] or "14-day cumulative adoption among active guild mains. The top bar shows live concurrent online users right now.") .. "|r", 0.7, 0.7, 0.7, true)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff66CCFFDetected Versions in Guild:|r")
            for ver, count in pairs(kpi.versionCounts) do
                GameTooltip:AddLine(string.format("  | v%s: |cffFFFFFF%d members|r", ver, count), 0.85, 0.85, 0.85)
            end
        end
        GameTooltip:Show()
    end)
    kpiAdoption:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.kpiAdoption = kpiAdoption

    -- ========================================================================
    -- 2. Interactive Filter & Rank Toolbar
    -- ========================================================================
    local filterBar = CreateFrame("Frame", nil, f)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(32)
    Theme:ApplyPanelStyle(filterBar, Theme.bgCard, Theme.borderSubtle)
    self.filterBar = filterBar

    local filterLabel = filterBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    Theme:ApplyFont(filterLabel, 10)
    filterLabel:SetPoint("LEFT", filterBar, "LEFT", 10, 0)
    filterLabel:SetText("|cffE5B842" .. (L["STATS_FILTERS"] or "FILTERS:") .. "|r")

    -- Mains Only Toggle Pill
    local mainsOnlyBtn = Widgets:CreateButton(filterBar, L["STATS_FILTER_MAINS_ONLY"] or "Mains Only", 95, 22, function()
        self.mainsOnly = not self.mainsOnly
        self:UpdateFilterButtons()
        self:Refresh()
    end)
    mainsOnlyBtn:SetPoint("LEFT", filterLabel, "RIGHT", 10, 0)
    self.mainsOnlyBtn = mainsOnlyBtn

    -- Max Level (60) Toggle Pill
    local maxLvlBtn = Widgets:CreateButton(filterBar, L["STATS_FILTER_LVL60_ONLY"] or "Lvl 60 Only", 90, 22, function()
        self.maxLevelOnly = not self.maxLevelOnly
        self:UpdateFilterButtons()
        self:Refresh()
    end)
    maxLvlBtn:SetPoint("LEFT", mainsOnlyBtn, "RIGHT", 6, 0)
    self.maxLvlBtn = maxLvlBtn

    -- Online Only Toggle Pill
    local onlineBtn = Widgets:CreateButton(filterBar, L["STATS_FILTER_ONLINE_ONLY"] or "Online Only", 90, 22, function()
        self.onlineOnly = not self.onlineOnly
        self:UpdateFilterButtons()
        self:Refresh()
    end)
    onlineBtn:SetPoint("LEFT", maxLvlBtn, "RIGHT", 6, 0)
    self.onlineBtn = onlineBtn

    -- Rank Multi-Select Popover Menu
    local rankMenuBtn = Widgets:CreateButton(filterBar, L["STATS_FILTER_RANKS"] or "Filter Ranks v", 110, 22, function(btn)
        self:ToggleRankMenu(btn)
    end)
    rankMenuBtn:SetPoint("LEFT", onlineBtn, "RIGHT", 12, 0)
    self.rankMenuBtn = rankMenuBtn

    -- ========================================================================
    -- 3. Sub-Navigation Tabs Bar (Demographics vs Activity vs Roster Audit)
    -- ========================================================================
    local tabRow = CreateFrame("Frame", nil, f)
    tabRow:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tabRow:SetPoint("TOPRIGHT", filterBar, "BOTTOMRIGHT", 0, -6)
    tabRow:SetHeight(28)
    self.tabRow = tabRow

    local function CreateSubTab(text, onClick)
        local btn = CreateFrame("Button", nil, tabRow)
        btn:SetHeight(28)
        local t = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        Theme:ApplyFont(t, 11)
        t:SetPoint("CENTER", btn, "CENTER", 0, 0)
        t:SetText(text)
        t:SetTextColor(unpack(Theme.textSecondary))
        btn.tabText = t

        local w = math.max(130, t:GetStringWidth() + 28)
        btn:SetWidth(w)

        Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
        btn:SetScript("OnClick", onClick)
        return btn
    end

    local tabDemo = CreateSubTab(L["STATS_TAB_DEMOGRAPHICS"] or "Demographics & Classes", function()
        self:SelectSubTab("DEMOGRAPHICS")
    end)
    tabDemo:SetPoint("LEFT", tabRow, "LEFT", 0, 0)
    self.tabDemo = tabDemo

    local tabAct = CreateSubTab(L["STATS_TAB_ACTIVITY"] or "Activity & Prime Time", function()
        self:SelectSubTab("ACTIVITY")
    end)
    tabAct:SetPoint("LEFT", tabDemo, "RIGHT", 6, 0)
    self.tabAct = tabAct

    local tabAudit = CreateSubTab(L["STATS_TAB_AUDIT"] or "Roster Audit & Inactive", function()
        self:SelectSubTab("AUDIT")
    end)
    tabAudit:SetPoint("LEFT", tabAct, "RIGHT", 6, 0)
    self.tabAudit = tabAudit

    -- ========================================================================
    -- 4. Content Containers for Each Sub-Tab
    -- ========================================================================
    -- Sub-tab 1: Demographics Container
    local demoContainer = CreateFrame("Frame", nil, f)
    demoContainer:SetPoint("TOPLEFT", tabRow, "BOTTOMLEFT", 0, -6)
    demoContainer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.demoContainer = demoContainer
    self:BuildDemographicsUI(demoContainer)

    -- Sub-tab 2: Activity Container
    local actContainer = CreateFrame("Frame", nil, f)
    actContainer:SetPoint("TOPLEFT", tabRow, "BOTTOMLEFT", 0, -6)
    actContainer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    actContainer:Hide()
    self.actContainer = actContainer
    self:BuildActivityUI(actContainer)

    -- Sub-tab 3: Roster Audit Container
    local auditContainer = CreateFrame("Frame", nil, f)
    auditContainer:SetPoint("TOPLEFT", tabRow, "BOTTOMLEFT", 0, -6)
    auditContainer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    auditContainer:Hide()
    self.auditContainer = auditContainer
    self:BuildAuditUI(auditContainer)

    self:SelectSubTab("DEMOGRAPHICS")
    return f
end

-- ============================================================================
-- Sub-Tab 1: Demographics UI (Classes, Levels, Roles)
-- ============================================================================
function StatisticsView:BuildDemographicsUI(parent)
    -- Left Box: Class Breakdown & Sorting (Width: 50% split)
    local classBox = CreateFrame("Frame", nil, parent)
    classBox:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    classBox:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    classBox:SetPoint("TOPRIGHT", parent, "TOP", -4, 0)
    classBox:SetPoint("BOTTOMRIGHT", parent, "BOTTOM", -4, 0)
    Theme:ApplyPanelStyle(classBox, Theme.bgCard, Theme.borderSubtle)
    self.classBox = classBox

    local classHeader = classBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(classHeader, 11)
    classHeader:SetPoint("TOPLEFT", classBox, "TOPLEFT", 12, -8)
    classHeader:SetText("|cffE5B842" .. (L["STATS_CLASS_DISTRIBUTION"] or "CLASS BREAKDOWN") .. "|r")
    self.classHeader = classHeader

    local clearBracketBtn = Widgets:CreateButton(classBox, L["STATS_RESET_BRACKET_FILTER"] or "[x All Levels]", 115, 18, function()
        StatisticsView.selectedBracket = nil
        if StatisticsView.lastDemoData then
            StatisticsView:RenderDemographics(StatisticsView.lastDemoData)
        end
    end)
    clearBracketBtn:SetPoint("TOPRIGHT", classBox, "TOPRIGHT", -10, -8)
    clearBracketBtn:Hide()
    self.clearBracketBtn = clearBracketBtn

    -- Sort Toolbar (Count, Level, Name, Online)
    local sortBar = CreateFrame("Frame", nil, classBox)
    sortBar:SetPoint("TOPLEFT", classBox, "TOPLEFT", 10, -26)
    sortBar:SetPoint("RIGHT", classBox, "RIGHT", -10, 0)
    sortBar:SetHeight(20)

    local sortLbl = sortBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(sortLbl, 9)
    sortLbl:SetPoint("LEFT", sortBar, "LEFT", 2, 0)
    sortLbl:SetText("|cff8892A0" .. (L["STATS_SORT_LABEL"] or "Sort:") .. "|r")

    local function CreateSortBtn(label, mode, anchorTo, xOffset, width)
        local btn = Widgets:CreateButton(sortBar, label, width, 18, function()
            StatisticsView.classSortMode = mode
            StatisticsView:UpdateSortButtons()
            if StatisticsView.lastDemoData then
                StatisticsView:RenderDemographics(StatisticsView.lastDemoData)
            end
        end)
        btn:SetPoint("LEFT", anchorTo, "RIGHT", xOffset, 0)
        return btn
    end

    self.sortBtnCount  = CreateSortBtn(L["STATS_SORT_COUNT"] or "Count", "COUNT", sortLbl, 6, 54)
    self.sortBtnLevel  = CreateSortBtn(L["STATS_SORT_LEVEL"] or "Level", "LEVEL", self.sortBtnCount, 4, 52)
    self.sortBtnName   = CreateSortBtn(L["STATS_SORT_NAME"] or "Name", "NAME", self.sortBtnLevel, 4, 46)
    self.sortBtnOnline = CreateSortBtn(L["STATS_SORT_ONLINE"] or "Online", "ONLINE", self.sortBtnName, 4, 52)

    function self:UpdateSortButtons()
        local cur = self.classSortMode or "COUNT"
        local btns = {
            { btn = self.sortBtnCount, mode = "COUNT", text = L["STATS_SORT_COUNT"] or "Count" },
            { btn = self.sortBtnLevel, mode = "LEVEL", text = L["STATS_SORT_LEVEL"] or "Level" },
            { btn = self.sortBtnName,  mode = "NAME",  text = L["STATS_SORT_NAME"] or "Name" },
            { btn = self.sortBtnOnline, mode = "ONLINE", text = L["STATS_SORT_ONLINE"] or "Online" },
        }
        for _, b in ipairs(btns) do
            if b.btn and b.btn.label then
                if cur == b.mode then
                    b.btn.label:SetText("|cff38D975" .. b.text .. "|r")
                    Theme:ApplyPanelStyle(b.btn, Theme.bgCardHover, Theme.borderCyan)
                else
                    b.btn.label:SetText("|cff8892A0" .. b.text .. "|r")
                    Theme:ApplyPanelStyle(b.btn, Theme.bgInput, Theme.borderSubtle)
                end
            end
        end
    end
    self:UpdateSortButtons()

    -- 9 Interactive Class Row Cards
    self.classRows = {}
    self.bars = {}
    for _, classFile in ipairs(CLASS_NAMES) do
        local row = CreateFrame("Button", nil, classBox)
        row:SetHeight(24)
        row:SetPoint("LEFT", classBox, "LEFT", 6, 0)
        row:SetPoint("RIGHT", classBox, "RIGHT", -6, 0)
        Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

        -- Class Icon
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        local tCoords = (CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]) or FALLBACK_ICON_COORDS[classFile]
        if tCoords then
            icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
            icon:SetTexCoord(unpack(tCoords))
        else
            icon:Hide()
        end
        row.icon = icon

        -- Class Name Text
        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(nameTxt, 10)
        nameTxt:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        nameTxt:SetWidth(48)
        nameTxt:SetJustifyH("LEFT")
        local cHex = Theme.classHex[classFile] or "FFFFFF"
        nameTxt:SetText(string.format("|cff%s%s|r", cHex, classFile))
        row.nameTxt = nameTxt

        -- Standardized Progress Bar: BOLD & WIDE (180 px, height 16)
        local pBar = Widgets:CreateProgressBar(row, 180, 16)
        pBar:SetPoint("LEFT", row, "LEFT", 76, 0)
        pBar:SetWidth(180)
        local cRgb = CLASS_COLORS[classFile] or { 0.8, 0.8, 0.8 }
        pBar:SetCustomColor(cRgb[1], cRgb[2], cRgb[3])
        row.pBar = pBar
        self.bars[classFile] = { pBar = pBar }

        -- Stats Text (Count & Pct, online tag) in aligned right column
        local statTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(statTxt, 9)
        statTxt:SetPoint("LEFT", pBar, "RIGHT", 4, 0)
        statTxt:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        statTxt:SetJustifyH("RIGHT")
        statTxt:SetWordWrap(false)
        statTxt:SetText("0 (0%)")
        row.statTxt = statTxt

        -- Interactive Click: Toggle Drill-Down
        row:SetScript("OnClick", function()
            if StatisticsView.selectedClass == classFile then
                StatisticsView.selectedClass = nil
            else
                StatisticsView.selectedClass = classFile
                StatisticsView.selectedBracket = nil
            end
            if StatisticsView.lastDemoData then
                StatisticsView:RenderDemographics(StatisticsView.lastDemoData)
            end
        end)

        -- Hover Script: Rich Tooltip & Glow
        row:SetScript("OnEnter", function(btn)
            if StatisticsView.selectedClass ~= classFile then
                Theme:ApplyPanelStyle(btn, Theme.bgCardHover, Theme.borderGold)
            end
            GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
            local demo = StatisticsView.lastDemoData
            local cd = demo and demo.classDetails and demo.classDetails[classFile]
            if cd then
                local cHex = Theme.classHex[classFile] or "FFFFFF"
                GameTooltip:AddLine(string.format("|cff%s%s|r - " .. (L["STATS_CLASS_OVERVIEW"] or "Class Overview"), cHex, classFile))
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine(L["STATS_TOTAL_COUNT"] or "Total members:", string.format("|cffFFFFFF%d (%d%%)|r", cd.count, cd.pct))
                GameTooltip:AddDoubleLine(L["STATS_MAINS_VS_ALTS"] or "Mains vs Alts:", string.format("|cff38D975%d Main|r / |cff66CCFF%d Alt|r", cd.mainsCount, cd.altsCount))
                GameTooltip:AddDoubleLine(L["STATS_AVG_MEDIAN_LVL"] or "Avg / Median Level:", string.format("|cffFFD700Lv. %.1f|r (Med: |cffFFD700%d|r)", cd.avgLevel, cd.medianLevel))
                GameTooltip:AddDoubleLine(L["STATS_LVL_RANGE"] or "Level Range:", string.format("|cffFFFFFFLv. %d - %d|r", cd.minLevel, cd.maxLevel))
                GameTooltip:AddDoubleLine(L["STATS_LVL60_COUNT"] or "Raid Ready (Lv.60):", string.format("|cffFFD700%s|r", FmtMembers(cd.levelBrackets and cd.levelBrackets.b60 or 0)))
                GameTooltip:AddLine("--------------------------------", 0.5, 0.5, 0.5)
                if cd.onlineCount > 0 then
                    GameTooltip:AddLine(string.format("|cff38D975" .. (L["STATS_ONLINE_BRACKETS_TITLE"] or "Online Level Distribution:") .. " (%d)|r", cd.onlineCount))
                    local bOrder = {
                        { key = "b60",    label = "Lv. 60 (Raid)" },
                        { key = "b55_59", label = "Lv. 55-59" },
                        { key = "b50_54", label = "Lv. 50-54" },
                        { key = "b40_49", label = "Lv. 40-49" },
                        { key = "b30_39", label = "Lv. 30-39" },
                        { key = "b20_29", label = "Lv. 20-29" },
                        { key = "b1_19",  label = "Lv. 1-19" },
                    }
                    local anyBracket = false
                    for _, bInfo in ipairs(bOrder) do
                        local cnt = cd.onlineBrackets and cd.onlineBrackets[bInfo.key] or 0
                        if cnt > 0 then
                            anyBracket = true
                            GameTooltip:AddDoubleLine("  " .. bInfo.label, string.format("|cffFFD700%s|r", FmtMembers(cnt)), 0.85, 0.85, 0.85, 1, 0.85, 0)
                        end
                    end
                    if not anyBracket then
                        GameTooltip:AddLine("  " .. (L["STATS_NO_ONLINE"] or "No online members"), 0.7, 0.7, 0.7)
                    end
                else
                    GameTooltip:AddLine("|cff8892A0" .. (L["STATS_NO_ONLINE"] or "No members online right now.") .. "|r")
                end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cffFFD700" .. (L["STATS_CLASS_TOOLTIP_TIP"] or "Click to filter level demographics to this class!") .. "|r", 0.9, 0.8, 0.4, true)
            end
            GameTooltip:Show()
        end)

        row:SetScript("OnLeave", function(btn)
            if StatisticsView.selectedClass == classFile then
                Theme:ApplyPanelStyle(btn, Theme.bgCardHover, Theme.borderCyan)
            else
                Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
            end
            GameTooltip:Hide()
        end)

        self.classRows[classFile] = row
    end

    -- Roles Summary Card at bottom of Class Box (Width 330, Height 54)
    local rolesBox = CreateFrame("Frame", nil, classBox)
    rolesBox:SetPoint("BOTTOMLEFT", classBox, "BOTTOMLEFT", 10, 8)
    rolesBox:SetPoint("BOTTOMRIGHT", classBox, "BOTTOMRIGHT", -10, 8)
    rolesBox:SetHeight(54)
    Theme:ApplyPanelStyle(rolesBox, { 0.06, 0.08, 0.11, 0.96 }, Theme.borderSubtle)
    self.rolesBox = rolesBox

    local rolesHeader = rolesBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    Theme:ApplyFont(rolesHeader, 9)
    rolesHeader:SetPoint("TOPLEFT", rolesBox, "TOPLEFT", 8, -4)
    rolesHeader:SetText("|cffE5B842" .. (L["STATS_ROLES_TITLE"] or "ESTIMATED RAID ROLES") .. "|r")

    local function CreateRoleCard(anchorFrame, xOffset, width, label, colorHex)
        local c = CreateFrame("Frame", nil, rolesBox)
        if anchorFrame then
            c:SetPoint("TOPLEFT", anchorFrame, "TOPRIGHT", xOffset, 0)
        else
            c:SetPoint("TOPLEFT", rolesBox, "TOPLEFT", xOffset, -18)
        end
        if width > 0 then
            c:SetSize(width, 30)
        else
            c:SetPoint("RIGHT", rolesBox, "RIGHT", -6, 0)
            c:SetHeight(30)
        end
        Theme:ApplyPanelStyle(c, Theme.bgInput, Theme.borderSubtle)
        local t = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(t, 9)
        t:SetPoint("CENTER", c, "CENTER", 0, 0)
        c.txt = t
        c.label = label
        c.colorHex = colorHex
        return c
    end

    self.roleCardTank = CreateRoleCard(nil, 6, 88, "Tanks", "66CCFF")
    self.roleCardHeal = CreateRoleCard(self.roleCardTank, 4, 90, "Healers", "38D975")
    self.roleCardDPS  = CreateRoleCard(self.roleCardHeal, 4, 0, "DPS", "F56565")

    -- Right Box: Level Demographics & Drill-down (Width: 50% split)
    local levelBox = CreateFrame("Frame", nil, parent)
    levelBox:SetPoint("TOPLEFT", parent, "TOP", 4, 0)
    levelBox:SetPoint("BOTTOMLEFT", parent, "BOTTOM", 4, 0)
    levelBox:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    levelBox:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    Theme:ApplyPanelStyle(levelBox, Theme.bgCard, Theme.borderSubtle)
    self.levelBox = levelBox

    local lvlHeader = levelBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(lvlHeader, 11)
    lvlHeader:SetPoint("TOPLEFT", levelBox, "TOPLEFT", 12, -8)
    lvlHeader:SetText("|cffE5B842" .. (L["STATS_LEVEL_DISTRIBUTION"] or "LEVEL DEMOGRAPHICS") .. "|r")
    self.lvlHeader = lvlHeader

    local clearFilterBtn = Widgets:CreateButton(levelBox, L["STATS_RESET_CLASS_FILTER"] or "[x All Classes]", 115, 18, function()
        StatisticsView.selectedClass = nil
        if StatisticsView.lastDemoData then
            StatisticsView:RenderDemographics(StatisticsView.lastDemoData)
        end
    end)
    clearFilterBtn:SetPoint("TOPRIGHT", levelBox, "TOPRIGHT", -10, -8)
    clearFilterBtn:Hide()
    self.clearFilterBtn = clearFilterBtn

    -- 4 KPI Mini Cards Row at top of Level Box
    local kpiMiniBar = CreateFrame("Frame", nil, levelBox)
    kpiMiniBar:SetPoint("TOPLEFT", levelBox, "TOPLEFT", 10, -28)
    kpiMiniBar:SetPoint("TOPRIGHT", levelBox, "TOPRIGHT", -10, -28)
    kpiMiniBar:SetHeight(36)

    local function CreateMiniKPI(xOff, width, label)
        local card = CreateFrame("Frame", nil, kpiMiniBar)
        card:SetPoint("TOPLEFT", kpiMiniBar, "TOPLEFT", xOff, 0)
        card:SetSize(width, 36)
        Theme:ApplyPanelStyle(card, Theme.bgInput, Theme.borderSubtle)

        local lbl = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        Theme:ApplyFont(lbl, 8)
        lbl:SetPoint("TOPLEFT", card, "TOPLEFT", 4, -3)
        lbl:SetText(label)

        local val = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(val, 11)
        val:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 4, 3)
        val:SetText("-")
        card.val = val
        return card
    end

    self.kpiAvg = CreateMiniKPI(0, 75, L["STATS_KPI_LVL_AVG"] or "AVG LVL")
    self.kpiMed = CreateMiniKPI(78, 75, L["STATS_KPI_LVL_MED"] or "MEDIAN")
    self.kpiL60 = CreateMiniKPI(156, 75, L["STATS_KPI_LVL_60"] or "LVL 60")
    self.kpiL55 = CreateMiniKPI(234, 85, L["STATS_KPI_LVL_55"] or "PRE-RAID")

    -- 7 Level Brackets Rows (Interactive Buttons)
    local brackets = {
        { key = "b60",    label = "Lv. 60 (Raid)", isGold = true },
        { key = "b55_59", label = "Lv. 55-59 (Pre)", isGold = true },
        { key = "b50_54", label = "Lv. 50-54" },
        { key = "b40_49", label = "Lv. 40-49" },
        { key = "b30_39", label = "Lv. 30-39" },
        { key = "b20_29", label = "Lv. 20-29" },
        { key = "b1_19",  label = "Lv. 1-19" },
    }

    self.levelBars = {}
    local lOffset = -70
    for _, b in ipairs(brackets) do
        local row = CreateFrame("Button", nil, levelBox)
        row:SetPoint("TOPLEFT", levelBox, "TOPLEFT", 6, lOffset)
        row:SetPoint("RIGHT", levelBox, "RIGHT", -6, 0)
        row:SetHeight(24)
        Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

        local bLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(bLabel, 10)
        bLabel:SetPoint("LEFT", row, "LEFT", 4, 0)
        bLabel:SetWidth(84)
        bLabel:SetJustifyH("LEFT")
        bLabel:SetWordWrap(false)
        bLabel:SetText(b.isGold and ("|cffFFD700" .. b.label .. "|r") or b.label)

        -- Standardized Progress Bar: BOLD & WIDE (180 px, height 16) matching classBox!
        local pBar = Widgets:CreateProgressBar(row, 180, 16)
        pBar:SetPoint("LEFT", row, "LEFT", 94, 0)
        pBar:SetWidth(180)

        local cnt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(cnt, 10)
        cnt:SetPoint("LEFT", pBar, "RIGHT", 4, 0)
        cnt:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        cnt:SetJustifyH("RIGHT")
        cnt:SetWordWrap(false)
        cnt:SetText("0 (0%)")

        row:SetScript("OnClick", function()
            if StatisticsView.selectedBracket == b.key then
                StatisticsView.selectedBracket = nil
            else
                StatisticsView.selectedBracket = b.key
                StatisticsView.selectedClass = nil
            end
            if StatisticsView.lastDemoData then
                StatisticsView:RenderDemographics(StatisticsView.lastDemoData)
            end
        end)

        row:SetScript("OnEnter", function(btn)
            if StatisticsView.selectedBracket ~= b.key then
                Theme:ApplyPanelStyle(btn, Theme.bgCardHover, Theme.borderGold)
            end
        end)

        row:SetScript("OnLeave", function(btn)
            if StatisticsView.selectedBracket == b.key then
                Theme:ApplyPanelStyle(btn, Theme.bgCardHover, Theme.borderCyan)
            else
                Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
            end
        end)

        self.levelBars[b.key] = { row = row, pBar = pBar, cnt = cnt, bLabel = bLabel, isGold = b.isGold, origLabel = b.label }
        lOffset = lOffset - 28
    end

    -- Bottom Tip in Level Box
    local tipTxt = levelBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    Theme:ApplyFont(tipTxt, 9)
    tipTxt:SetPoint("BOTTOMLEFT", levelBox, "BOTTOMLEFT", 12, 10)
    tipTxt:SetPoint("RIGHT", levelBox, "RIGHT", -12, 0)
    tipTxt:SetJustifyH("LEFT")
    tipTxt:SetText("|cff8892A0" .. (L["STATS_DRILLDOWN_TIP"] or "Tip: Click a class on the left or level bracket on the right to drill down!") .. "|r")
    self.tipTxt = tipTxt
end

-- ============================================================================
-- Sub-Tab 2: Activity UI (24-Hour Prime Time Chart & Day Splits)
-- ============================================================================
function StatisticsView:BuildActivityUI(parent)
    local topRow = CreateFrame("Frame", nil, parent)
    topRow:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    topRow:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    topRow:SetHeight(32)

    self.activitySubView = self.activitySubView or "PRIME" -- "PRIME" or "CALENDAR"

    -- Sub-View Switcher (24h Prime Time vs Aktivitási Naptár)
    local subTabPrime = Widgets:CreateButton(topRow, L["STATS_SUB_PRIME_TIME"] or "24h Prime Time", 130, 22, function()
        self.activitySubView = "PRIME"
        self:UpdateActivitySubTabs()
    end)
    subTabPrime:SetPoint("LEFT", topRow, "LEFT", 4, 0)
    self.subTabPrime = subTabPrime

    local subTabCal = Widgets:CreateButton(topRow, L["STATS_SUB_CALENDAR"] or "Aktivitási Naptár", 140, 22, function()
        self.activitySubView = "CALENDAR"
        self:UpdateActivitySubTabs()
    end)
    subTabCal:SetPoint("LEFT", subTabPrime, "RIGHT", 6, 0)
    self.subTabCal = subTabCal

    -- Weekday vs Weekend Filter Buttons anchored from RIGHT to prevent overflow
    local modeWkndBtn = Widgets:CreateButton(topRow, L["STATS_MODE_WEEKEND"] or "Weekends (Sat-Sun)", 125, 22, function()
        self.activityMode = "WEEKEND"
        self:UpdateActivityButtons()
        self:Refresh()
    end)
    modeWkndBtn:SetPoint("RIGHT", topRow, "RIGHT", -4, 0)
    self.modeWkndBtn = modeWkndBtn

    local modeWeekBtn = Widgets:CreateButton(topRow, L["STATS_MODE_WEEKDAY"] or "Weekdays (Mon-Fri)", 125, 22, function()
        self.activityMode = "WEEKDAY"
        self:UpdateActivityButtons()
        self:Refresh()
    end)
    modeWeekBtn:SetPoint("RIGHT", modeWkndBtn, "LEFT", -4, 0)
    self.modeWeekBtn = modeWeekBtn

    local modeAllBtn = Widgets:CreateButton(topRow, L["STATS_MODE_ALL"] or "All 7 Days", 80, 22, function()
        self.activityMode = "ALL"
        self:UpdateActivityButtons()
        self:Refresh()
    end)
    modeAllBtn:SetPoint("RIGHT", modeWeekBtn, "LEFT", -4, 0)
    self.modeAllBtn = modeAllBtn

    -- 1. Standard 24-Hour Prime Time Chart Frame
    local chartBox = CreateFrame("Frame", nil, parent)
    chartBox:SetPoint("TOPLEFT", topRow, "BOTTOMLEFT", 0, -4)
    chartBox:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 48)
    Theme:ApplyPanelStyle(chartBox, Theme.bgCard, Theme.borderSubtle)
    self.chartBox = chartBox

    -- 24 Column Bars
    self.activityBars = {}
    for h = 0, 23 do
        local col = CreateFrame("Frame", nil, chartBox)
        col:SetSize(22, 180)
        col:EnableMouse(true)

        local barBg = col:CreateTexture(nil, "BACKGROUND")
        barBg:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 2, 20)
        barBg:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT", -2, 20)
        barBg:SetHeight(0)
        barBg:SetColorTexture(0.20, 0.60, 0.90, 0.85)
        col.barBg = barBg

        local lbl = col:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        Theme:ApplyFont(lbl, 8)
        lbl:SetPoint("BOTTOM", col, "BOTTOM", 0, 4)
        lbl:SetText(string.format("%02d", h))
        col.lbl = lbl

        col:SetScript("OnEnter", function(b)
            GameTooltip:SetOwner(b, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format("|cffE5B842Time Slot: %02d:00 - %02d:59|r", h, h))
            GameTooltip:AddDoubleLine(
                L["STATS_ACT_UNIQUE_MEMBERS"] or "Unique Active Members:",
                string.format("|cffFFFFFF%s|r", FmtMembers(b.count or 0)),
                0.9, 0.9, 0.9, 1, 1, 1
            )
            GameTooltip:AddLine("|cff8892A0" .. (L["STATS_ACT_HOURLY_DESC"] or "Distinct members online during this 1-hour window.") .. "|r", 0.7, 0.7, 0.7, true)
            if b.isPeak then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cffFFD700* " .. (L["STATS_ACT_PEAK_TAG"] or "Peak Guild Prime Time") .. "|r", 1, 0.9, 0)
            end
            GameTooltip:Show()
            b.barBg:SetColorTexture(1.0, 0.85, 0.20, 1.0)
        end)
        col:SetScript("OnLeave", function(b)
            GameTooltip:Hide()
            if b.isPeak then
                b.barBg:SetColorTexture(0.92, 0.72, 0.20, 0.95)
            else
                b.barBg:SetColorTexture(0.20, 0.60, 0.90, 0.85)
            end
        end)

        self.activityBars[h] = col
    end

    -- Bottom Summary Footer
    local summaryBox = CreateFrame("Frame", nil, parent)
    summaryBox:SetPoint("TOPLEFT", chartBox, "BOTTOMLEFT", 0, -4)
    summaryBox:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    Theme:ApplyPanelStyle(summaryBox, Theme.bgCard, Theme.borderSubtle)
    self.summaryBox = summaryBox

    local sumText = summaryBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(sumText, 10)
    sumText:SetPoint("CENTER", summaryBox, "CENTER", 0, 0)
    self.sumText = sumText

    -- 2. Activity Calendar Container Frame
    local calContainer = CreateFrame("Frame", nil, parent)
    calContainer:SetPoint("TOPLEFT", topRow, "BOTTOMLEFT", 0, -4)
    calContainer:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    calContainer:Hide()
    self.calContainer = calContainer

    -- Calendar Top Controls Bar (Month Navigation & Heatmap Legend)
    local calTopBar = CreateFrame("Frame", nil, calContainer)
    calTopBar:SetPoint("TOPLEFT", calContainer, "TOPLEFT", 0, 0)
    calTopBar:SetPoint("TOPRIGHT", calContainer, "TOPRIGHT", 0, 0)
    calTopBar:SetHeight(28)
    Theme:ApplyPanelStyle(calTopBar, Theme.bgCard, Theme.borderSubtle)

    local prevMonthBtn = Widgets:CreateButton(calTopBar, "<", 24, 20, function()
        self.calMonth = (self.calMonth or tonumber(date("%m"))) - 1
        self.calYear = self.calYear or tonumber(date("%Y"))
        if self.calMonth < 1 then
            self.calMonth = 12
            self.calYear = self.calYear - 1
        end
        self:RenderCalendar()
    end)
    prevMonthBtn:SetPoint("LEFT", calTopBar, "LEFT", 6, 0)

    local calMonthTitle = calTopBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Theme:ApplyFont(calMonthTitle, 11)
    calMonthTitle:SetPoint("LEFT", prevMonthBtn, "RIGHT", 6, 0)
    calMonthTitle:SetWidth(130)
    calMonthTitle:SetJustifyH("CENTER")
    self.calMonthTitle = calMonthTitle

    local nextMonthBtn = Widgets:CreateButton(calTopBar, ">", 24, 20, function()
        self.calMonth = (self.calMonth or tonumber(date("%m"))) + 1
        self.calYear = self.calYear or tonumber(date("%Y"))
        if self.calMonth > 12 then
            self.calMonth = 1
            self.calYear = self.calYear + 1
        end
        self:RenderCalendar()
    end)
    nextMonthBtn:SetPoint("LEFT", calMonthTitle, "RIGHT", 6, 0)

    local todayBtn = Widgets:CreateButton(calTopBar, L["STATS_CAL_TODAY"] or "Ma", 44, 20, function()
        self.calYear = tonumber(date("%Y"))
        self.calMonth = tonumber(date("%m"))
        self.selectedCalDate = date("%Y-%m-%d")
        self:RenderCalendar()
    end)
    todayBtn:SetPoint("LEFT", nextMonthBtn, "RIGHT", 6, 0)

    local calLegend = calTopBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(calLegend, 8)
    calLegend:SetPoint("RIGHT", calTopBar, "RIGHT", -8, 0)
    calLegend:SetText("|cff8892A0" .. (L["STATS_CAL_LEGEND"] or "Aktivitas:") .. "|r |cff3A6EA5[x]|r " .. (L["STATS_CAL_LOW"] or "Csendes") .. "  |cff2A9D8F[x]|r " .. (L["STATS_CAL_MED"] or "Atlag") .. "  |cff38D975[x]|r " .. (L["STATS_CAL_HIGH"] or "Magas") .. "  |cffFFD700[x]|r " .. (L["STATS_CAL_PEAK"] or "Csucs"))

    -- Calendar Left: 7-Column Month Grid
    local calGrid = CreateFrame("Frame", nil, calContainer)
    calGrid:SetPoint("TOPLEFT", calTopBar, "BOTTOMLEFT", 0, -4)
    calGrid:SetPoint("BOTTOMLEFT", calContainer, "BOTTOMLEFT", 0, 0)
    calGrid:SetWidth(365)
    Theme:ApplyPanelStyle(calGrid, Theme.bgCard, Theme.borderSubtle)
    self.calGrid = calGrid

    local isHu = (GLF.GetLocale and GLF:GetLocale() == "huHU")
    local dayNames = isHu
        and { "Hét", "Ked", "Sze", "Csü", "Pén", "Szo", "Vas" }
        or { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
    local colW = 50
    local cellH = 38
    for c = 1, 7 do
        local dHeader = calGrid:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        Theme:ApplyFont(dHeader, 8)
        dHeader:SetPoint("TOPLEFT", calGrid, "TOPLEFT", 6 + (c - 1) * (colW + 1), -6)
        dHeader:SetSize(colW, 14)
        dHeader:SetJustifyH("CENTER")
        dHeader:SetText(dayNames[c])
    end

    self.calCells = {}
    for idx = 1, 42 do
        local rowIdx = math.floor((idx - 1) / 7)
        local colIdx = (idx - 1) % 7

        local cell = CreateFrame("Button", nil, calGrid)
        cell:SetSize(colW, cellH)
        cell:SetPoint("TOPLEFT", calGrid, "TOPLEFT", 6 + colIdx * (colW + 1), -22 - rowIdx * (cellH + 2))
        Theme:ApplyPanelStyle(cell, Theme.bgInput, Theme.borderSubtle)

        local cellBg = cell:CreateTexture(nil, "BACKGROUND")
        cellBg:SetAllPoints(cell)
        cellBg:SetColorTexture(0.08, 0.10, 0.14, 0.6)
        cell.bg = cellBg

        local dayNumTxt = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(dayNumTxt, 9)
        dayNumTxt:SetPoint("TOPLEFT", cell, "TOPLEFT", 3, -2)
        dayNumTxt:SetText("")
        cell.dayNumTxt = dayNumTxt

        local cntTxt = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(cntTxt, 9)
        cntTxt:SetPoint("BOTTOM", cell, "BOTTOM", 0, 4)
        cntTxt:SetText("")
        cell.cntTxt = cntTxt

        cell:SetScript("OnClick", function(btn)
            if btn.dateKey then
                self.selectedCalDate = btn.dateKey
                self:RenderCalendar()
            end
        end)

        cell:SetScript("OnEnter", function(btn)
            if not btn.dateKey then return end
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:AddLine("|cffE5B842" .. btn.dateKey .. "|r")
            if btn.uniqueCount and btn.uniqueCount > 0 then
                GameTooltip:AddDoubleLine(L["STATS_CAL_DAY_ACTIVE"] or "Unique Active Members:", string.format("|cff38D975%s|r", FmtMembers(btn.uniqueCount)))
                if btn.dayAct and btn.dayAct.peakCount > 0 then
                    GameTooltip:AddDoubleLine(L["STATS_CAL_DAY_PEAK"] or "Daily Prime Time:", string.format("|cffFFD700%02d:00 - %02d:59|r (%s)", btn.dayAct.peakHour, btn.dayAct.peakHour, FmtMembers(btn.dayAct.peakCount)))
                end
            else
                GameTooltip:AddLine("|cff8892A0" .. (L["STATS_CAL_NO_DATA"] or "No activity recorded for this day.") .. "|r")
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff66CCFF" .. (L["STATS_CAL_DAY_TIP"] or "Click any day in the calendar to view its hourly breakdown.") .. "|r", 0.8, 0.8, 0.8, true)
            if Theme and Theme.ApplyFontToTooltip then
                Theme:ApplyFontToTooltip(GameTooltip)
            end
            GameTooltip:Show()
            Theme:ApplyPanelStyle(btn, nil, Theme.borderGold)
        end)

        cell:SetScript("OnLeave", function(btn)
            GameTooltip:Hide()
            if btn.dateKey == self.selectedCalDate then
                Theme:ApplyPanelStyle(btn, nil, Theme.borderGold)
            else
                Theme:ApplyPanelStyle(btn, nil, Theme.borderSubtle)
            end
        end)

        self.calCells[idx] = cell
    end

    -- Calendar Right: Day Detail & Hourly Chart
    local calDetail = CreateFrame("Frame", nil, calContainer)
    calDetail:SetPoint("TOPLEFT", calGrid, "TOPRIGHT", 6, 0)
    calDetail:SetPoint("BOTTOMRIGHT", calContainer, "BOTTOMRIGHT", 0, 0)
    Theme:ApplyPanelStyle(calDetail, Theme.bgCard, Theme.borderSubtle)
    self.calDetail = calDetail

    local detailDateTitle = calDetail:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Theme:ApplyFont(detailDateTitle, 11)
    detailDateTitle:SetPoint("TOPLEFT", calDetail, "TOPLEFT", 10, -8)
    detailDateTitle:SetText("|cffE5B842" .. (L["STATS_CAL_DAY_DETAIL"] or "Napi Reszletek") .. "|r")
    self.detailDateTitle = detailDateTitle

    local detailSubtitle = calDetail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(detailSubtitle, 9)
    detailSubtitle:SetPoint("TOPLEFT", detailDateTitle, "BOTTOMLEFT", 0, -4)
    detailSubtitle:SetText("-")
    self.detailSubtitle = detailSubtitle

    local calDetailChart = CreateFrame("Frame", nil, calDetail)
    calDetailChart:SetPoint("TOPLEFT", detailSubtitle, "BOTTOMLEFT", 0, -8)
    calDetailChart:SetPoint("BOTTOMRIGHT", calDetail, "BOTTOMRIGHT", -10, 36)
    Theme:ApplyPanelStyle(calDetailChart, Theme.bgInput, Theme.borderSubtle)
    self.calDetailChart = calDetailChart

    self.calDetailBars = {}
    for h = 0, 23 do
        local col = CreateFrame("Frame", nil, calDetailChart)
        col:SetSize(12, 110)
        col:EnableMouse(true)

        local barBg = col:CreateTexture(nil, "BACKGROUND")
        barBg:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 1, 14)
        barBg:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT", -1, 14)
        barBg:SetHeight(0)
        barBg:SetColorTexture(0.20, 0.65, 0.90, 0.85)
        col.barBg = barBg

        local lbl = col:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        Theme:ApplyFont(lbl, 7)
        lbl:SetPoint("BOTTOM", col, "BOTTOM", 0, 1)
        lbl:SetText(string.format("%02d", h))
        col.lbl = lbl

        col:SetScript("OnEnter", function(b)
            GameTooltip:SetOwner(b, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format("|cffE5B842" .. (L["STATS_ACT_TIMESLOT"] or "Time Slot:") .. " %02d:00 - %02d:59|r", h, h))
            GameTooltip:AddDoubleLine(L["STATS_ACT_UNIQUE_MEMBERS"] or "Unique Active Members:", string.format("|cffFFFFFF%s|r", FmtMembers(b.count or 0)), 0.9, 0.9, 0.9, 1, 1, 1)
            if b.isPeak then
                GameTooltip:AddLine("|cffFFD700* " .. (L["STATS_ACT_PEAK_TAG"] or "Peak Guild Prime Time") .. "|r", 1, 0.9, 0)
            end
            if Theme and Theme.ApplyFontToTooltip then
                Theme:ApplyFontToTooltip(GameTooltip)
            end
            GameTooltip:Show()
            b.barBg:SetColorTexture(1.0, 0.85, 0.20, 1.0)
        end)
        col:SetScript("OnLeave", function(b)
            GameTooltip:Hide()
            if b.isPeak then
                b.barBg:SetColorTexture(0.95, 0.75, 0.20, 1.0)
            elseif (b.count or 0) > 0 then
                b.barBg:SetColorTexture(0.20, 0.65, 0.90, 0.85)
            end
        end)

        self.calDetailBars[h] = col
    end

    local detailTip = calDetail:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    Theme:ApplyFont(detailTip, 8)
    detailTip:SetPoint("BOTTOMLEFT", calDetail, "BOTTOMLEFT", 10, 8)
    detailTip:SetPoint("BOTTOMRIGHT", calDetail, "BOTTOMRIGHT", -10, 8)
    detailTip:SetJustifyH("LEFT")
    detailTip:SetText("|cff8892A0" .. (L["STATS_CAL_DAY_TIP"] or "Kattints egy napra a naptarban az oras bontas megtekintesehez.") .. "|r")

    function self:UpdateActivitySubTabs()
        if self.activitySubView == "CALENDAR" then
            if self.chartBox then self.chartBox:Hide() end
            if self.summaryBox then self.summaryBox:Hide() end
            if self.modeAllBtn then self.modeAllBtn:Hide() end
            if self.modeWeekBtn then self.modeWeekBtn:Hide() end
            if self.modeWkndBtn then self.modeWkndBtn:Hide() end
            if self.calContainer then self.calContainer:Show() end

            Theme:ApplyPanelStyle(self.subTabCal, Theme.bgCardHover, Theme.borderGold)
            if self.subTabCal.label then self.subTabCal.label:SetText("|cffFFD700" .. (L["STATS_SUB_CALENDAR"] or "Aktivitasi Naptar") .. "|r") end

            Theme:ApplyPanelStyle(self.subTabPrime, Theme.bgInput, Theme.borderSubtle)
            if self.subTabPrime.label then self.subTabPrime.label:SetText("|cff8892A0" .. (L["STATS_SUB_PRIME_TIME"] or "24h Prime Time") .. "|r") end

            self:RenderCalendar()
        else
            if self.calContainer then self.calContainer:Hide() end
            if self.chartBox then self.chartBox:Show() end
            if self.summaryBox then self.summaryBox:Show() end
            if self.modeAllBtn then self.modeAllBtn:Show() end
            if self.modeWeekBtn then self.modeWeekBtn:Show() end
            if self.modeWkndBtn then self.modeWkndBtn:Show() end

            Theme:ApplyPanelStyle(self.subTabPrime, Theme.bgCardHover, Theme.borderGold)
            if self.subTabPrime.label then self.subTabPrime.label:SetText("|cffFFD700" .. (L["STATS_SUB_PRIME_TIME"] or "24h Prime Time") .. "|r") end

            Theme:ApplyPanelStyle(self.subTabCal, Theme.bgInput, Theme.borderSubtle)
            if self.subTabCal.label then self.subTabCal.label:SetText("|cff8892A0" .. (L["STATS_SUB_CALENDAR"] or "Aktivitasi Naptar") .. "|r") end

            local GA = GLF.Modules.GuildAnalytics
            if GA then
                self:RenderActivity(GA:GetActivityAnalytics(self.activityMode))
            end
        end
    end
    self:UpdateActivitySubTabs()
end

-- ============================================================================
-- Sub-Tab 3: Roster Audit UI (Drama-Preventing Main Protection & Export)
-- ============================================================================
function StatisticsView:BuildAuditUI(parent)
    local toolBar = CreateFrame("Frame", nil, parent)
    toolBar:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    toolBar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    toolBar:SetHeight(32)

    -- Filter Pills: 30d, 60d, 90d
    local d30 = Widgets:CreateButton(toolBar, "30+ Days", 70, 22, function()
        self.auditMinDays = 30
        self:UpdateAuditButtons()
        self:Refresh()
    end)
    d30:SetPoint("LEFT", toolBar, "LEFT", 4, 0)
    self.d30 = d30

    local d60 = Widgets:CreateButton(toolBar, "60+ Days", 70, 22, function()
        self.auditMinDays = 60
        self:UpdateAuditButtons()
        self:Refresh()
    end)
    d60:SetPoint("LEFT", d30, "RIGHT", 4, 0)
    self.d60 = d60

    local d90 = Widgets:CreateButton(toolBar, "90+ Days", 70, 22, function()
        self.auditMinDays = 90
        self:UpdateAuditButtons()
        self:Refresh()
    end)
    d90:SetPoint("LEFT", d60, "RIGHT", 4, 0)
    self.d90 = d90

    -- Drama Preventer Toggle Pill: Protect Alts if Main is Active!
    local protMainBtn = Widgets:CreateButton(toolBar, L["STATS_AUDIT_PROTECT_MAINS"] or "[x] Protect if Main is Active", 190, 22, function()
        self.auditOnlyIfMainInactive = not self.auditOnlyIfMainInactive
        self:UpdateAuditButtons()
        self:Refresh()
    end)
    protMainBtn:SetPoint("LEFT", d90, "RIGHT", 10, 0)
    self.protMainBtn = protMainBtn

    -- Export to Clipboard Button
    local exportBtn = Widgets:CreateButton(toolBar, L["STATS_AUDIT_EXPORT"] or "Export List (Ctrl+C)", 140, 22, function()
        self:OpenExportModal()
    end, true)
    exportBtn:SetPoint("RIGHT", toolBar, "RIGHT", -4, 0)

    -- Table Header
    local tableHeader = CreateFrame("Frame", nil, parent)
    tableHeader:SetPoint("TOPLEFT", toolBar, "BOTTOMLEFT", 0, -4)
    tableHeader:SetPoint("TOPRIGHT", toolBar, "BOTTOMRIGHT", 0, -4)
    tableHeader:SetHeight(22)
    Theme:ApplyPanelStyle(tableHeader, { 0.10, 0.13, 0.18, 0.95 }, Theme.borderSubtle)

    local function CreateColHeader(text, xOff, width)
        local h = tableHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        Theme:ApplyFont(h, 9)
        h:SetPoint("LEFT", tableHeader, "LEFT", xOff, 0)
        h:SetWidth(width)
        h:SetJustifyH("LEFT")
        h:SetText(text)
        return h
    end

    CreateColHeader("Character", 12, 110)
    CreateColHeader("Lvl", 125, 35)
    CreateColHeader("Rank", 165, 80)
    CreateColHeader("Offline Time", 250, 85)
    CreateColHeader("Linked Main / Alt Status", 340, 160)
    CreateColHeader("Public Note", 505, 180)

    -- Scroll Canvas
    local auditCanvas = Widgets:CreateScrollCanvas(parent, 690, 310)
    auditCanvas:SetPoint("TOPLEFT", tableHeader, "BOTTOMLEFT", 0, -2)
    auditCanvas:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    self.auditCanvas = auditCanvas
end

-- ============================================================================
-- Sub-Tab Navigation & Button States
-- ============================================================================
function StatisticsView:SelectSubTab(tabKey)
    self.selectedSubTab = tabKey
    if tabKey == "DEMOGRAPHICS" then
        self.demoContainer:Show()
        self.actContainer:Hide()
        self.auditContainer:Hide()
        Theme:ApplyPanelStyle(self.tabDemo, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
        self.tabDemo.tabText:SetTextColor(unpack(Theme.accentGold))
        Theme:ApplyPanelStyle(self.tabAct, Theme.bgCard, Theme.borderSubtle)
        self.tabAct.tabText:SetTextColor(unpack(Theme.textSecondary))
        Theme:ApplyPanelStyle(self.tabAudit, Theme.bgCard, Theme.borderSubtle)
        self.tabAudit.tabText:SetTextColor(unpack(Theme.textSecondary))
    elseif tabKey == "ACTIVITY" then
        self.demoContainer:Hide()
        self.actContainer:Show()
        self.auditContainer:Hide()
        Theme:ApplyPanelStyle(self.tabAct, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
        self.tabAct.tabText:SetTextColor(unpack(Theme.accentGold))
        Theme:ApplyPanelStyle(self.tabDemo, Theme.bgCard, Theme.borderSubtle)
        self.tabDemo.tabText:SetTextColor(unpack(Theme.textSecondary))
        Theme:ApplyPanelStyle(self.tabAudit, Theme.bgCard, Theme.borderSubtle)
        self.tabAudit.tabText:SetTextColor(unpack(Theme.textSecondary))
    else
        self.demoContainer:Hide()
        self.actContainer:Hide()
        self.auditContainer:Show()
        Theme:ApplyPanelStyle(self.tabAudit, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
        self.tabAudit.tabText:SetTextColor(unpack(Theme.accentGold))
        Theme:ApplyPanelStyle(self.tabDemo, Theme.bgCard, Theme.borderSubtle)
        self.tabDemo.tabText:SetTextColor(unpack(Theme.textSecondary))
        Theme:ApplyPanelStyle(self.tabAct, Theme.bgCard, Theme.borderSubtle)
        self.tabAct.tabText:SetTextColor(unpack(Theme.textSecondary))
    end
    self:Refresh()
end

function StatisticsView:UpdateFilterButtons()
    if self.mainsOnlyBtn then
        if self.mainsOnly then
            Theme:ApplyPanelStyle(self.mainsOnlyBtn, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
            self.mainsOnlyBtn.text:SetTextColor(unpack(Theme.accentGold))
        else
            Theme:ApplyPanelStyle(self.mainsOnlyBtn, Theme.bgCard, Theme.borderSubtle)
            self.mainsOnlyBtn.text:SetTextColor(unpack(Theme.textSecondary))
        end
    end
    if self.maxLvlBtn then
        if self.maxLevelOnly then
            Theme:ApplyPanelStyle(self.maxLvlBtn, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
            self.maxLvlBtn.text:SetTextColor(unpack(Theme.accentGold))
        else
            Theme:ApplyPanelStyle(self.maxLvlBtn, Theme.bgCard, Theme.borderSubtle)
            self.maxLvlBtn.text:SetTextColor(unpack(Theme.textSecondary))
        end
    end
    if self.onlineBtn then
        if self.onlineOnly then
            Theme:ApplyPanelStyle(self.onlineBtn, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
            self.onlineBtn.text:SetTextColor(unpack(Theme.accentGold))
        else
            Theme:ApplyPanelStyle(self.onlineBtn, Theme.bgCard, Theme.borderSubtle)
            self.onlineBtn.text:SetTextColor(unpack(Theme.textSecondary))
        end
    end
end

function StatisticsView:UpdateActivityButtons()
    local btns = {
        ALL = self.modeAllBtn,
        WEEKDAY = self.modeWeekBtn,
        WEEKEND = self.modeWkndBtn,
    }
    for k, b in pairs(btns) do
        if b then
            if k == self.activityMode then
                Theme:ApplyPanelStyle(b, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
                b.text:SetTextColor(unpack(Theme.accentGold))
            else
                Theme:ApplyPanelStyle(b, Theme.bgCard, Theme.borderSubtle)
                b.text:SetTextColor(unpack(Theme.textSecondary))
            end
        end
    end
end

function StatisticsView:UpdateAuditButtons()
    local pills = {
        [30] = self.d30,
        [60] = self.d60,
        [90] = self.d90,
    }
    for days, btn in pairs(pills) do
        if btn then
            if days == self.auditMinDays then
                Theme:ApplyPanelStyle(btn, { 0.22, 0.17, 0.06, 0.95 }, Theme.borderGold)
                btn.text:SetTextColor(unpack(Theme.accentGold))
            else
                Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
                btn.text:SetTextColor(unpack(Theme.textSecondary))
            end
        end
    end

    if self.protMainBtn then
        if self.auditOnlyIfMainInactive then
            Theme:ApplyPanelStyle(self.protMainBtn, { 0.12, 0.22, 0.14, 0.95 }, Theme.statusGreen)
            self.protMainBtn.text:SetText("|cff38D975[x] Protect if Main is Active|r")
        else
            Theme:ApplyPanelStyle(self.protMainBtn, Theme.bgCard, Theme.borderSubtle)
            self.protMainBtn.text:SetText("|cff8892A0[ ] Protect if Main is Active|r")
        end
    end
end

-- ============================================================================
-- Rank Filter Popover Menu
-- ============================================================================
function StatisticsView:ToggleRankMenu(anchorBtn)
    if self.rankMenu and self.rankMenu:IsShown() then
        self.rankMenu:Hide()
        return
    end

    if not self.rankMenu then
        local menu = CreateFrame("Frame", nil, self.frame)
        menu:SetSize(160, 200)
        menu:SetFrameLevel(self.frame:GetFrameLevel() + 30)
        Theme:ApplyPanelStyle(menu, { 0.08, 0.10, 0.14, 0.98 }, Theme.borderGold)
        self.rankMenu = menu

        menu.title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        Theme:ApplyFont(menu.title, 10)
        menu.title:SetPoint("TOPLEFT", menu, "TOPLEFT", 10, -8)
        menu.title:SetText("|cffE5B842Include Ranks:|r")

        menu.checkButtons = {}
    end

    self.rankMenu:ClearAllPoints()
    self.rankMenu:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -4)

    local numRanks = GuildControlGetNumRanks and GuildControlGetNumRanks() or 5
    local y = -28
    for i = 1, numRanks do
        local rName = GuildControlGetRankName(i) or ("Rank " .. i)
        local btn = self.rankMenu.checkButtons[i]
        if not btn then
            btn = CreateFrame("Button", nil, self.rankMenu)
            btn:SetSize(140, 20)
            btn.t = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(btn.t, 9)
            btn.t:SetPoint("LEFT", btn, "LEFT", 4, 0)
            btn.t:SetJustifyH("LEFT")
            self.rankMenu.checkButtons[i] = btn
        end

        btn:SetPoint("TOPLEFT", self.rankMenu, "TOPLEFT", 10, y)
        local isExcluded = self.excludedRanks[i - 1]
        btn.t:SetText(isExcluded and ("|cff8892A0[ ] " .. rName .. "|r") or ("|cff38D975[x] " .. rName .. "|r"))

        btn:SetScript("OnClick", function()
            self.excludedRanks[i - 1] = not self.excludedRanks[i - 1]
            local exc = self.excludedRanks[i - 1]
            btn.t:SetText(exc and ("|cff8892A0[ ] " .. rName .. "|r") or ("|cff38D975[x] " .. rName .. "|r"))
            self:Refresh()
        end)

        btn:Show()
        y = y - 22
    end

    self.rankMenu:SetHeight(math.abs(y) + 10)
    self.rankMenu:Show()
end

-- ============================================================================
-- Data Refresh & Rendering
-- ============================================================================
function StatisticsView:Refresh()
    if not self.frame or not self.frame:IsShown() then return end
    local GA = GLF.Modules.GuildAnalytics
    if not GA then return end

    -- 1. Update Top KPI Cards
    local kpi = GA:GetAdoptionKPI()
    local demo = GA:GetDemographics({
        excludedRanks = self.excludedRanks,
        mainsOnly = self.mainsOnly,
        maxLevelOnly = self.maxLevelOnly,
        onlineOnly = self.onlineOnly,
    })

    if self.kpiTotal then self.kpiTotal.value:SetText(tostring(demo.total or 0)) end
    if self.kpiMains then self.kpiMains.value:SetText(tostring(kpi.totalGuildMains or kpi.totalActiveMains or 0)) end
    if self.kpiAvgLvl then self.kpiAvgLvl.value:SetText(string.format("%.1f", demo.avgLevel or 0)) end
    if self.kpiAdoption then
        self.kpiAdoption.value:SetText(string.format("|cff38D975%d / %d (%d%%)|r", kpi.addonActiveMains, kpi.totalActiveMains, kpi.adoptionPct))
    end

    -- 2. Render Active Sub-Tab
    if self.selectedSubTab == "DEMOGRAPHICS" then
        self:RenderDemographics(demo)
    elseif self.selectedSubTab == "ACTIVITY" then
        if self.activitySubView == "CALENDAR" then
            self:RenderCalendar()
        else
            self:RenderActivity(GA:GetActivityAnalytics(self.activityMode))
        end
    elseif self.selectedSubTab == "AUDIT" then
        self:RenderAudit(GA:GetRosterAudit({
            minDaysOffline = self.auditMinDays,
            maxLevel = self.auditMaxLevel,
            onlyIfMainInactive = self.auditOnlyIfMainInactive,
        }))
    end
end

function StatisticsView:RenderDemographics(demo)
    if not demo then return end
    self.lastDemoData = demo
    local total = math.max(1, demo.total or 1)
    local classDetails = demo.classDetails or {}

    -- Bracket Labels Map for header display
    local bracketLabels = {
        b60     = "Level 60",
        b55_59  = "Level 55-59 (Pre-Raid)",
        b50_54  = "Level 50-54",
        b40_49  = "Level 40-49",
        b30_39  = "Level 30-39",
        b20_29  = "Level 20-29",
        b1_19   = "Level 1-19",
    }

    local activeBracketData = nil
    local activeBracketTotal = total
    if self.selectedBracket and demo.bracketClassBreakdown and demo.bracketClassBreakdown[self.selectedBracket] then
        activeBracketData = demo.bracketClassBreakdown[self.selectedBracket]
        activeBracketTotal = math.max(1, activeBracketData.total or 1)
        local bLbl = bracketLabels[self.selectedBracket] or self.selectedBracket
        if self.classHeader then
            self.classHeader:SetText(string.format("|cffE5B842%s|r |cff38D975[%s]|r |cff8892A0(%s)|r", (L["STATS_CLASS_DISTRIBUTION"] or "CLASS BREAKDOWN"), bLbl, FmtMembers(activeBracketData.total or 0)))
        end
        if self.clearBracketBtn then self.clearBracketBtn:Show() end
    else
        if self.classHeader then
            self.classHeader:SetText("|cffE5B842" .. (L["STATS_CLASS_DISTRIBUTION"] or "CLASS BREAKDOWN") .. "|r")
        end
        if self.clearBracketBtn then self.clearBracketBtn:Hide() end
    end

    -- 1. Sort Classes based on self.classSortMode
    local sortedClasses = {}
    for _, c in ipairs(CLASS_NAMES) do
        table.insert(sortedClasses, c)
    end

    local mode = self.classSortMode or "COUNT"
    table.sort(sortedClasses, function(a, b)
        local cdA = classDetails[a]
        local cdB = classDetails[b]
        local cntA, cntB, onA, onB
        if activeBracketData then
            local bClsA = activeBracketData.classes and activeBracketData.classes[a]
            local bClsB = activeBracketData.classes and activeBracketData.classes[b]
            cntA = bClsA and bClsA.count or 0
            cntB = bClsB and bClsB.count or 0
            onA  = bClsA and bClsA.onlineCount or 0
            onB  = bClsB and bClsB.onlineCount or 0
        else
            cntA = cdA and cdA.count or 0
            cntB = cdB and cdB.count or 0
            onA  = cdA and cdA.onlineCount or 0
            onB  = cdB and cdB.onlineCount or 0
        end
        local lvlA = cdA and cdA.avgLevel or 0
        local lvlB = cdB and cdB.avgLevel or 0

        if mode == "COUNT" then
            if cntA ~= cntB then return cntA > cntB end
            return a < b
        elseif mode == "LEVEL" then
            if lvlA ~= lvlB then return lvlA > lvlB end
            return cntA > cntB
        elseif mode == "ONLINE" then
            if onA ~= onB then return onA > onB end
            return cntA > cntB
        else -- "NAME"
            return a < b
        end
    end)

    -- 2. Render each class row at its sorted position
    for idx, classFile in ipairs(sortedClasses) do
        local row = self.classRows[classFile]
        if row then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.classBox, "TOPLEFT", 6, -50 - (idx - 1) * 26)
            row:SetPoint("RIGHT", self.classBox, "RIGHT", -6, 0)
            row:SetHeight(24)

            local cd = classDetails[classFile]
            local cRgb = CLASS_COLORS[classFile] or { 0.8, 0.8, 0.8 }
            row.pBar:SetCustomColor(cRgb[1], cRgb[2], cRgb[3])

            local cnt, onCnt, pct, onPct
            if activeBracketData then
                local bCls = activeBracketData.classes and activeBracketData.classes[classFile]
                cnt = bCls and bCls.count or 0
                onCnt = bCls and bCls.onlineCount or 0
                pct = math.floor((cnt / activeBracketTotal) * 100)
                onPct = (onCnt / activeBracketTotal) * 100
                local onTag = (onCnt > 0) and string.format(" |cff38D975%d on|r", onCnt) or ""
                row.statTxt:SetText(string.format("%d (%d%%)%s", cnt, pct, onTag))
            else
                cnt = cd and cd.count or (demo.classes[classFile] or 0)
                onCnt = cd and cd.onlineCount or 0
                pct = math.floor((cnt / total) * 100)
                onPct = (onCnt / total) * 100
                local onTag = (onCnt > 0) and string.format(" |cff38D975%d on|r", onCnt) or ""
                local medTag = (cd and cd.medianLevel and cd.medianLevel > 0) and string.format(" |cff8892A0m.%d|r", cd.medianLevel) or ""
                row.statTxt:SetText(string.format("%d (%d%%)%s%s", cnt, pct, medTag, onTag))
            end

            -- Dual layer progress: background = total class ratio, foreground = online ratio
            row.pBar:SetDualProgress(pct, onPct, "")

            if self.selectedClass == classFile then
                Theme:ApplyPanelStyle(row, Theme.bgCardHover, Theme.borderCyan)
            else
                Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)
            end
        end
    end

    -- 3. Update Roles Summary Box
    local r = demo.roles or { tank = 0, healer = 0, melee = 0, ranged = 0 }
    local totalRoles = math.max(1, r.tank + r.healer + r.melee + r.ranged)
    local tPct = math.floor((r.tank / totalRoles) * 100)
    local hPct = math.floor((r.healer / totalRoles) * 100)
    local dPct = 100 - tPct - hPct

    if self.roleCardTank and self.roleCardTank.txt then
        self.roleCardTank.txt:SetText(string.format("|cff66CCFFTank:|r %d (%d%%)", r.tank, tPct))
    end
    if self.roleCardHeal and self.roleCardHeal.txt then
        self.roleCardHeal.txt:SetText(string.format("|cff38D975Heal:|r %d (%d%%)", r.healer, hPct))
    end
    if self.roleCardDPS and self.roleCardDPS.txt then
        self.roleCardDPS.txt:SetText(string.format("|cffF56565DPS:|r %d (%d%%) [M:%d R:%d]", (r.melee + r.ranged), dPct, r.melee, r.ranged))
    end

    -- 4. Update Right Box (Level Demographics & Drill-down)
    local targetBrackets = demo.levelBrackets
    local targetTotal = total
    local targetAvg = demo.avgLevel or 0
    local targetMed = demo.medianLevel or 0
    local targetL60 = demo.levelBrackets and demo.levelBrackets.b60 or 0
    local targetL55 = demo.levelBrackets and demo.levelBrackets.b55_59 or 0
    local targetColor = nil

    if self.selectedClass then
        local cd = classDetails[self.selectedClass]
        if cd then
            targetBrackets = cd.levelBrackets
            targetTotal = math.max(1, cd.count)
            targetAvg = cd.avgLevel or 0
            targetMed = cd.medianLevel or 0
            targetL60 = cd.levelBrackets.b60 or 0
            targetL55 = cd.levelBrackets.b55_59 or 0
            targetColor = CLASS_COLORS[self.selectedClass]

            local cHex = Theme.classHex[self.selectedClass] or "FFFFFF"
            self.lvlHeader:SetText(string.format("|cff%s%s " .. (L["STATS_LEVEL_DISTRIBUTION"] or "LEVEL DEMOGRAPHICS") .. "|r |cff8892A0(%s)|r", cHex, self.selectedClass, FmtMembers(cd.count)))
            self.clearFilterBtn:Show()
        end
    else
        self.lvlHeader:SetText("|cffE5B842" .. (L["STATS_LEVEL_DISTRIBUTION"] or "LEVEL DEMOGRAPHICS & BRACKETS") .. "|r |cff8892A0[" .. (L["STATS_ALL_CLASSES"] or "All Classes") .. "]|r")
        self.clearFilterBtn:Hide()
    end

    -- Update KPI Mini Cards
    if self.kpiAvg and self.kpiAvg.val then
        self.kpiAvg.val:SetText(string.format("|cffFFD700Lv. %.1f|r", targetAvg))
    end
    if self.kpiMed and self.kpiMed.val then
        self.kpiMed.val:SetText(string.format("|cffFFD700Lv. %d|r", targetMed))
    end
    if self.kpiL60 and self.kpiL60.val then
        self.kpiL60.val:SetText(string.format("|cff38D975%s|r", FmtMembers(targetL60)))
    end
    if self.kpiL55 and self.kpiL55.val then
        self.kpiL55.val:SetText(string.format("|cff66CCFF%s|r", FmtMembers(targetL55)))
    end

    -- Render 7 Level Brackets
    for bKey, bRow in pairs(self.levelBars) do
        local cnt = targetBrackets[bKey] or 0
        local pct = math.floor((cnt / targetTotal) * 100)
        bRow.pBar:SetProgress(pct, "")
        bRow.pBar:SetCustomColor(targetColor)
        bRow.cnt:SetText(string.format("%d (%d%%)", cnt, pct))

        -- Highlight selected bracket row if active
        if bRow.row then
            if self.selectedBracket == bKey then
                Theme:ApplyPanelStyle(bRow.row, Theme.bgCardHover, Theme.borderCyan)
            else
                Theme:ApplyPanelStyle(bRow.row, Theme.bgCard, Theme.borderSubtle)
            end
        end
    end
end

function StatisticsView:RenderActivity(actData)
    local peak = math.max(1, actData.peakCount or 1)
    if self.kpiPeak then
        self.kpiPeak.value:SetText(string.format("|cffFFD700%02d:00|r (%d %s)", actData.peakHour, actData.peakCount, L["STATS_ACTIVE_SUFFIX"] or "active"))
    end

    local chartW = self.chartBox:GetWidth() or 680
    local colW = math.floor((chartW - 20) / 24)
    local maxBarH = 150

    for h = 0, 23 do
        local col = self.activityBars[h]
        if col then
            local count = actData.hourly[h] or 0
            col.count = count
            col.isPeak = (h == actData.peakHour and count > 0)
            col:SetWidth(colW)
            col:ClearAllPoints()
            col:SetPoint("BOTTOMLEFT", self.chartBox, "BOTTOMLEFT", 10 + (h * colW), 10)

            local barH = math.floor((count / peak) * maxBarH)
            col.barBg:SetHeight(barH)

            if col.isPeak then
                col.barBg:SetColorTexture(0.92, 0.72, 0.20, 0.95)
            else
                col.barBg:SetColorTexture(0.20, 0.60, 0.90, 0.85)
            end
        end
    end

    if self.sumText then
        self.sumText:SetText(string.format(
            (L["STATS_ACT_SAMPLED_FMT"] or "Sampled over %d day(s). Guild Prime Time: |cffFFD700%02d:00 - %02d:59 Local Time|r (%d unique active members)."),
            actData.daysSampled, actData.peakHour, actData.peakHour, actData.peakCount
        ))
    end
end

function StatisticsView:RenderCalendar()
    local GA = GLF.Modules.GuildAnalytics
    if not GA then return end

    self.calYear = self.calYear or tonumber(date("%Y"))
    self.calMonth = self.calMonth or tonumber(date("%m"))
    local mData = GA:GetMonthActivity(self.calYear, self.calMonth)

    local mName = GetLocalizedMonthName(self.calMonth)
    if self.calMonthTitle then
        self.calMonthTitle:SetText(string.format("|cffE5B842%s %d|r", mName, self.calYear))
    end

    local firstDayEpoch = time({ year = self.calYear, month = self.calMonth, day = 1, hour = 12 })
    local dt = date("*t", firstDayEpoch)
    local startCol = (dt.wday == 1) and 7 or (dt.wday - 1)

    local daysInMonth = 31
    if self.calMonth == 4 or self.calMonth == 6 or self.calMonth == 9 or self.calMonth == 11 then
        daysInMonth = 30
    elseif self.calMonth == 2 then
        local isLeap = (self.calYear % 4 == 0 and (self.calYear % 100 ~= 0 or self.calYear % 400 == 0))
        daysInMonth = isLeap and 29 or 28
    end

    local monthMax = math.max(1, mData.monthMax or 1)
    local todayStr = date("%Y-%m-%d")

    if not self.selectedCalDate then
        self.selectedCalDate = todayStr
    end

    for idx = 1, 42 do
        local cell = self.calCells and self.calCells[idx]
        if cell then
            local dayNum = idx - startCol + 1
            if dayNum >= 1 and dayNum <= daysInMonth then
                cell:Show()
                local dKey = string.format("%04d-%02d-%02d", self.calYear, self.calMonth, dayNum)
                cell.dateKey = dKey
                cell.dayNum = dayNum
                cell.dayNumTxt:SetText(tostring(dayNum))

                local dayAct = mData.days and mData.days[dayNum]
                local uCount = dayAct and dayAct.totalUnique or 0
                cell.uniqueCount = uCount
                cell.dayAct = dayAct

                if uCount > 0 then
                    cell.cntTxt:SetText(tostring(uCount))
                    local ratio = uCount / monthMax
                    if ratio > 0.85 then
                        cell.bg:SetColorTexture(0.85, 0.65, 0.15, 0.90)
                        cell.dayNumTxt:SetTextColor(1, 0.95, 0.6)
                        cell.cntTxt:SetTextColor(1, 1, 1)
                    elseif ratio > 0.60 then
                        cell.bg:SetColorTexture(0.18, 0.68, 0.38, 0.85)
                        cell.dayNumTxt:SetTextColor(0.8, 1, 0.8)
                        cell.cntTxt:SetTextColor(0.9, 1, 0.9)
                    elseif ratio > 0.30 then
                        cell.bg:SetColorTexture(0.15, 0.48, 0.72, 0.80)
                        cell.dayNumTxt:SetTextColor(0.8, 0.9, 1)
                        cell.cntTxt:SetTextColor(0.85, 0.95, 1)
                    else
                        cell.bg:SetColorTexture(0.15, 0.28, 0.42, 0.75)
                        cell.dayNumTxt:SetTextColor(0.7, 0.8, 0.9)
                        cell.cntTxt:SetTextColor(0.7, 0.8, 0.9)
                    end
                else
                    cell.cntTxt:SetText("-")
                    cell.bg:SetColorTexture(0.08, 0.10, 0.14, 0.60)
                    cell.dayNumTxt:SetTextColor(0.45, 0.50, 0.55)
                    cell.cntTxt:SetTextColor(0.35, 0.40, 0.45)
                end

                if cell.dateKey == self.selectedCalDate then
                    Theme:ApplyPanelStyle(cell, nil, Theme.borderGold)
                elseif cell.dateKey == todayStr then
                    Theme:ApplyPanelStyle(cell, nil, Theme.borderCyan)
                else
                    Theme:ApplyPanelStyle(cell, nil, Theme.borderSubtle)
                end
            else
                cell:Hide()
            end
        end
    end

    self:RenderDayDetail()
end

function StatisticsView:RenderDayDetail()
    local dKey = self.selectedCalDate or date("%Y-%m-%d")
    local GA = GLF.Modules.GuildAnalytics
    local dayAct = GA and GA:GetDayActivity(dKey)

    local y, m, d = string.match(dKey, "^(%d+)-(%d+)-(%d+)$")
    y = tonumber(y) or 2026
    m = tonumber(m) or 11
    d = tonumber(d) or 25

    local epoch = time({ year = y, month = m, day = d, hour = 12 })
    local dt = date("*t", epoch)
    local wName = GetLocalizedWeekdayName(dt.wday)
    local mName = GetLocalizedMonthName(m)

    if self.detailDateTitle then
        if GLF.locale == "huHU" then
            self.detailDateTitle:SetText(string.format("|cffE5B842%04d. %s %d. (%s)|r", y, mName, d, wName))
        else
            self.detailDateTitle:SetText(string.format("|cffE5B842%s, %s %d, %04d|r", wName, mName, d, y))
        end
    end

    if dayAct and dayAct.totalUnique > 0 then
        if self.detailSubtitle then
            self.detailSubtitle:SetText(string.format(
                "|cffFFFFFF%s " .. (L["STATS_ACTIVE_SUFFIX"] or "active") .. "|r | " .. (L["STATS_PEAK_LABEL"] or "Peak:") .. " |cffFFD700%02d:00 - %02d:59|r (%s)",
                FmtMembers(dayAct.totalUnique), dayAct.peakHour, dayAct.peakHour, FmtMembers(dayAct.peakCount)
            ))
        end

        local peak = math.max(1, dayAct.peakCount or 1)
        local chartW = self.calDetailChart and (self.calDetailChart:GetWidth() or 300) or 300
        local colW = math.floor((chartW - 12) / 24)
        local maxH = 85

        for h = 0, 23 do
            local col = self.calDetailBars and self.calDetailBars[h]
            if col then
                local cnt = dayAct.hourly[h] or 0
                col.count = cnt
                col.isPeak = (h == dayAct.peakHour and cnt > 0)
                col:SetWidth(colW)
                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", self.calDetailChart, "BOTTOMLEFT", 6 + (h * colW), 14)

                local barH = math.floor((cnt / peak) * maxH)
                col.barBg:SetHeight(barH)

                if col.isPeak then
                    col.barBg:SetColorTexture(0.95, 0.75, 0.20, 1.0)
                elseif cnt > 0 then
                    col.barBg:SetColorTexture(0.20, 0.65, 0.90, 0.85)
                else
                    col.barBg:SetHeight(0)
                end
            end
        end
    else
        if self.detailSubtitle then
            self.detailSubtitle:SetText("|cff8892A0" .. (L["STATS_CAL_NO_DATA"] or "Erre a napra nincs rogzitett aktivitasi adat.") .. "|r")
        end
        for h = 0, 23 do
            local col = self.calDetailBars and self.calDetailBars[h]
            if col then
                col.count = 0
                col.isPeak = false
                col.barBg:SetHeight(0)
            end
        end
    end
end

function StatisticsView:RenderAudit(inactiveList)
    if not self.auditCanvas then return end
    self.lastAuditList = inactiveList

    local child = self.auditCanvas.child or self.auditCanvas
    local y = -4
    local rowH = 22

    for _, r in ipairs(self.auditRows) do r:Hide() end

    for idx, item in ipairs(inactiveList) do
        local row = self.auditRows[idx]
        if not row then
            row = CreateFrame("Frame", nil, child)
            row:SetHeight(rowH)

            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints(row)

            row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.name, 10)
            row.name:SetPoint("LEFT", row, "LEFT", 12, 0)
            row.name:SetWidth(110)
            row.name:SetJustifyH("LEFT")

            row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.level, 10)
            row.level:SetPoint("LEFT", row, "LEFT", 125, 0)
            row.level:SetWidth(35)

            row.rank = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.rank, 9)
            row.rank:SetPoint("LEFT", row, "LEFT", 165, 0)
            row.rank:SetWidth(80)

            row.days = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.days, 9)
            row.days:SetPoint("LEFT", row, "LEFT", 250, 0)
            row.days:SetWidth(85)

            row.main = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.main, 9)
            row.main:SetPoint("LEFT", row, "LEFT", 340, 0)
            row.main:SetWidth(160)

            row.note = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            Theme:ApplyFont(row.note, 9)
            row.note:SetPoint("LEFT", row, "LEFT", 505, 0)
            row.note:SetPoint("RIGHT", row, "RIGHT", -10, 0)
            row.note:SetJustifyH("LEFT")

            self.auditRows[idx] = row
        end

        row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, y)
        row:SetPoint("RIGHT", child, "RIGHT", 0, 0)

        if idx % 2 == 0 then
            row.bg:SetColorTexture(0.06, 0.08, 0.11, 0.6)
        else
            row.bg:SetColorTexture(0.03, 0.04, 0.06, 0.6)
        end

        local cHex = Theme.classHex[item.class] or "FFFFFF"
        row.name:SetText(string.format("|cff%s%s|r", cHex, item.name))
        row.level:SetText(tostring(item.level))
        row.rank:SetText("|cff8892A0" .. item.rankName .. "|r")
        row.days:SetText(string.format("|cffF56565%d days|r", math.floor(item.daysOffline)))

        if item.mainName then
            if item.isMainActive then
                row.main:SetText(string.format("|cff38D975[Main Active: %s]|r", item.mainName))
            else
                row.main:SetText(string.format("|cffF56565[Main Offline: %s]|r", item.mainName))
            end
        else
            row.main:SetText("|cff8892A0[No Alt Link]|r")
        end

        row.note:SetText(item.note ~= "" and item.note or "-")
        row:Show()
        y = y - rowH
    end

    if child.SetHeight then
        child:SetHeight(math.abs(y) + 20)
    end
end

-- ============================================================================
-- Export to Clipboard Modal (EditBox with HighlightText)
-- ============================================================================
function StatisticsView:OpenExportModal()
    if not self.exportModal then
        local m = CreateFrame("Frame", nil, self.frame)
        m:SetSize(450, 320)
        m:SetPoint("CENTER", self.frame, "CENTER", 0, 0)
        m:SetFrameLevel(self.frame:GetFrameLevel() + 50)
        Theme:ApplyPanelStyle(m, { 0.05, 0.07, 0.10, 0.98 }, Theme.borderGold)
        self.exportModal = m

        local title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        Theme:ApplyFont(title, 12)
        title:SetPoint("TOPLEFT", m, "TOPLEFT", 14, -12)
        title:SetText("|cffFFD700" .. (L["STATS_EXPORT_MODAL_TITLE"] or "Export Inactive Members List") .. "|r")

        local hint = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(hint, 9)
        hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        hint:SetText(L["STATS_EXPORT_MODAL_HINT"] or "Press Ctrl+C to copy the pre-selected text to your clipboard:")

        local scroll = CreateFrame("ScrollFrame", nil, m, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -8)
        scroll:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", -28, 44)

        local eb = CreateFrame("EditBox", nil, scroll)
        eb:SetMultiLine(true)
        eb:SetSize(390, 200)
        eb:SetAutoFocus(false)
        Theme:ApplyFont(eb, 10)
        eb:SetTextColor(0.9, 0.9, 0.9, 1)
        scroll:SetScrollChild(eb)
        m.eb = eb

        local closeBtn = Widgets:CreateButton(m, "Close", 90, 24, function()
            m:Hide()
        end)
        closeBtn:SetPoint("BOTTOMRIGHT", m, "BOTTOMRIGHT", -14, 10)
    end

    local lines = {}
    table.insert(lines, string.format("Guild Ledger: Forever - Inactive Members Report (>= %d days offline)", self.auditMinDays))
    table.insert(lines, "Generated: " .. date("!%Y-%m-%d %H:%M UTC"))
    table.insert(lines, "------------------------------------------------------------")

    local list = self.lastAuditList or {}
    for _, item in ipairs(list) do
        local altStr = item.mainName and (" (Main: " .. item.mainName .. ")") or ""
        table.insert(lines, string.format("- %s [Lvl %d %s, Rank: %s, Offline: %d days]%s",
            item.name, item.level, item.class, item.rankName, math.floor(item.daysOffline), altStr))
    end

    self.exportModal.eb:SetText(table.concat(lines, "\n"))
    self.exportModal:Show()
    self.exportModal.eb:SetFocus()
    self.exportModal.eb:HighlightText()
end
