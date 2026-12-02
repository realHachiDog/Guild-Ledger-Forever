-- ============================================================================
-- Guild Ledger: Forever - UI/Views/AchievementView.lua
-- Guild Achievements & Leveling UI
-- Features:
--   1. Filterable Category & Search Achievement Catalog
--   2. Real-Time Progress Trackers & XP Badges
--   3. Dedicated Right Showcase Sidebar:
--      - Guild Level & Tier Shield Crest (Levels 1-60)
--      - Smooth XP Bar towards next Guild Level
--      - Honor Trophy Wall / Badges with Hover Tooltips & Jump-to-Detail Click
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local AchievementView = {
    selectedCategory = "ALL",
    searchFilter = "",
    achievementCards = {},
    trophyBadges = {},
    highlightedAchId = nil,
}
GLF.Views["ACHIEVEMENTS"] = AchievementView

function AchievementView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    self.frame = f

    -- ========================================================================
    -- Right Sidebar: Guild Progression & Trophy Wall (~240px wide)
    -- ========================================================================
    local showcase = CreateFrame("Frame", nil, f)
    showcase:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
    showcase:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)
    showcase:SetWidth(240)
    Theme:ApplyPanelStyle(showcase, Theme.bgSidebar, Theme.borderGold)
    self.showcase = showcase

    -- 1. Guild Level & Tier Crest Card (Top)
    local levelCard = CreateFrame("Frame", nil, showcase)
    levelCard:SetPoint("TOPLEFT", showcase, "TOPLEFT", 6, -6)
    levelCard:SetPoint("TOPRIGHT", showcase, "TOPRIGHT", -6, -6)
    levelCard:SetHeight(165)
    Theme:ApplyPanelStyle(levelCard, Theme.bgCard, Theme.borderSubtle)

    local shieldBg = levelCard:CreateTexture(nil, "BACKGROUND")
    shieldBg:SetSize(58, 58)
    shieldBg:SetPoint("CENTER", levelCard, "TOP", 0, -37)
    shieldBg:SetColorTexture(unpack(Theme.accentGold))
    levelCard.shieldBg = shieldBg

    local shieldIcon = levelCard:CreateTexture(nil, "ARTWORK")
    shieldIcon:SetSize(54, 54)
    shieldIcon:SetPoint("CENTER", shieldBg, "CENTER", 0, 0)
    shieldIcon:SetTexture("Interface\\Icons\\INV_Shield_05")
    shieldIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    levelCard.shieldIcon = shieldIcon

    local levelNumText = levelCard:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    levelNumText:SetPoint("TOP", shieldBg, "BOTTOM", 0, -6)
    levelNumText:SetText("|cffFFD700GUILD LEVEL 1|r")
    levelCard.levelNumText = levelNumText

    local tierTitleText = levelCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tierTitleText:SetPoint("TOP", levelNumText, "BOTTOM", 0, -2)
    tierTitleText:SetText("Novice Fellowship")
    levelCard.tierTitleText = tierTitleText

    local xpBar = Widgets:CreateProgressBar(levelCard, 210, 16)
    xpBar:SetPoint("BOTTOMLEFT", levelCard, "BOTTOMLEFT", 12, 10)
    xpBar:SetPoint("BOTTOMRIGHT", levelCard, "BOTTOMRIGHT", -12, 10)
    levelCard.xpBar = xpBar

    self.levelCard = levelCard

    -- 2. Honor Trophy Wall (Bottom)
    local trophyHeader = CreateFrame("Frame", nil, showcase)
    trophyHeader:SetPoint("TOPLEFT", levelCard, "BOTTOMLEFT", 0, -6)
    trophyHeader:SetPoint("TOPRIGHT", levelCard, "BOTTOMRIGHT", 0, -6)
    trophyHeader:SetHeight(44)
    Theme:ApplyPanelStyle(trophyHeader, Theme.bgCard, Theme.borderSubtle)

    local trophyTitle = trophyHeader:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    trophyTitle:SetPoint("TOPLEFT", trophyHeader, "TOPLEFT", 10, -7)
    trophyTitle:SetText("|cffE5B842" .. (L["ACH_TROPHY_WALL"] or "HONOR TROPHY WALL") .. "|r")

    local trophyCountText = trophyHeader:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    trophyCountText:SetPoint("TOPRIGHT", trophyHeader, "TOPRIGHT", -10, -7)
    trophyCountText:SetText("0 / 0")
    self.trophyCountText = trophyCountText

    local trophySub = trophyHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    trophySub:SetPoint("TOPLEFT", trophyTitle, "BOTTOMLEFT", 0, -3)
    trophySub:SetPoint("RIGHT", trophyHeader, "RIGHT", -10, 0)
    trophySub:SetJustifyH("LEFT")
    trophySub:SetText(L["ACH_TROPHY_SUB"] or "Unlocked badges | Click to inspect")
    trophySub:SetTextColor(unpack(Theme.textMuted))
    self.trophySub = trophySub

    local trophyCanvas = Widgets:CreateScrollCanvas(showcase, 228, 200)
    trophyCanvas:SetPoint("TOPLEFT", trophyHeader, "BOTTOMLEFT", 0, -4)
    trophyCanvas:SetPoint("BOTTOMRIGHT", showcase, "BOTTOMRIGHT", -6, 6)
    self.trophyCanvas = trophyCanvas

    -- ========================================================================
    -- Left / Main Viewport (Achievements Catalog)
    -- ========================================================================
    local mainArea = CreateFrame("Frame", nil, f)
    mainArea:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -8)
    mainArea:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 8)
    mainArea:SetPoint("RIGHT", showcase, "LEFT", -6, 0)
    self.mainArea = mainArea

    -- Top Category Tabs (2-Row Wrapped Bar for Clean Fitting)
    local categoryBar = CreateFrame("Frame", nil, mainArea)
    categoryBar:SetPoint("TOPLEFT", mainArea, "TOPLEFT", 0, 0)
    categoryBar:SetPoint("TOPRIGHT", mainArea, "TOPRIGHT", 0, 0)
    categoryBar:SetHeight(54)
    Theme:ApplyPanelStyle(categoryBar, Theme.bgCard, Theme.borderSubtle)
    self.categoryBar = categoryBar

    local catKeyMap = {
        ALL = "ACH_CAT_ALL",
        CLASSIC_DUNGEONS = "ACH_CAT_CLASSIC_DUNGEONS",
        FOREVER_DUNGEONS = "ACH_CAT_FOREVER_DUNGEONS",
        CHALLENGES = "ACH_CAT_CHALLENGES",
        RAIDS = "ACH_CAT_RAIDS",
        TREASURY = "ACH_CAT_TREASURY",
        PROFESSIONS = "ACH_CAT_PROFESSIONS",
        ROSTER = "ACH_CAT_ROSTER",
        PVP = "ACH_CAT_PVP",
    }

    self.categoryButtons = {}
    local row1X = 6
    local row2X = 6
    for idx, cat in ipairs(GLF.Data.ACHIEVEMENT_CATEGORIES) do
        local catBtn = CreateFrame("Button", nil, categoryBar)
        catBtn:SetHeight(22)

        local localizedCatName = (catKeyMap[cat.key] and L[catKeyMap[cat.key]]) or cat.name
        local btnText = catBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        btnText:SetPoint("CENTER", catBtn, "CENTER", 0, 0)
        btnText:SetText(localizedCatName)
        catBtn.btnText = btnText

        local textWidth = math.max(44, btnText:GetStringWidth() + 14)
        catBtn:SetWidth(textWidth)

        -- Row 1: First 5 tabs (All, Classic, Forever, Challenges, Raids)
        -- Row 2: Remaining 4 tabs (Treasury, Professions, Roster, PvP)
        if idx <= 5 then
            catBtn:SetPoint("TOPLEFT", categoryBar, "TOPLEFT", row1X, -4)
            row1X = row1X + textWidth + 4
        else
            catBtn:SetPoint("TOPLEFT", categoryBar, "TOPLEFT", row2X, -28)
            row2X = row2X + textWidth + 4
        end

        Theme:ApplyPanelStyle(catBtn, Theme.bgCard, Theme.borderSubtle)

        catBtn:SetScript("OnClick", function()
            if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
            self.selectedCategory = cat.key
            self.highlightedAchId = nil
            self:UpdateCategoryTabs()
            self:Refresh()
        end)

        self.categoryButtons[cat.key] = catBtn
    end

    -- Search Bar & Summary
    local filterBar = CreateFrame("Frame", nil, mainArea)
    filterBar:SetPoint("TOPLEFT", categoryBar, "BOTTOMLEFT", 0, -4)
    filterBar:SetPoint("TOPRIGHT", categoryBar, "BOTTOMRIGHT", 0, -4)
    filterBar:SetHeight(32)
    Theme:ApplyPanelStyle(filterBar, Theme.bgCard, Theme.borderSubtle)

    local searchLabel = filterBar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchLabel:SetPoint("LEFT", filterBar, "LEFT", 12, 0)
    searchLabel:SetText(L["ACH_SEARCH_LBL"] or "Search:")
    searchLabel:SetTextColor(unpack(Theme.textSecondary))

    local searchBox = Widgets:CreateEditBox(filterBar, 220, 24, L["ACH_SEARCH_PH"] or "Filter by name or keyword...")
    searchBox.onTextChanged = function(text)
        self.searchFilter = string.lower(text or "")
        self:Refresh()
    end
    searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 8, 0)
    self.searchBox = searchBox

    local summaryText = filterBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    summaryText:SetPoint("RIGHT", filterBar, "RIGHT", -12, 0)
    self.summaryText = summaryText

    -- Main Scroll Canvas for Achievements
    local achCanvas = Widgets:CreateScrollCanvas(mainArea, 480, 400)
    achCanvas:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -4)
    achCanvas:SetPoint("BOTTOMRIGHT", mainArea, "BOTTOMRIGHT", 0, 0)
    self.achCanvas = achCanvas

    -- Listen for internal achievement unlock notifications
    GLF:On("GLF_ACHIEVEMENT_UNLOCKED", function()
        self:Refresh()
    end)

    self:UpdateCategoryTabs()
    return f
end

function AchievementView:UpdateCategoryTabs()
    for catKey, btn in pairs(self.categoryButtons) do
        if catKey == self.selectedCategory then
            Theme:ApplyPanelStyle(btn, { 0.24, 0.19, 0.07, 0.95 }, Theme.borderGold)
            btn.btnText:SetTextColor(unpack(Theme.accentGold))
        else
            Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
            btn.btnText:SetTextColor(unpack(Theme.textSecondary))
        end
    end
end

-- ============================================================================
-- Refresh UI Viewport
-- ============================================================================
function AchievementView:Refresh()
    if not self.frame then return end

    local gdb = GLF:GetGuildDB()
    if not gdb then return end
    if not gdb.achievements then
        gdb.achievements = {
            rev = 0,
            completed = {},
            counters = {},
            totalXP = 0,
            cachedLevel = 1,
        }
    end

    local AM = GLF.Modules.AchievementManager
    if not AM then return end

    -- Ensure canvas contents are visible
    if self.achCanvas and self.achCanvas.content then
        self.achCanvas.content:Show()
    end
    if self.trophyCanvas and self.trophyCanvas.content then
        self.trophyCanvas.content:Show()
    end

    -- 1. Refresh Guild Level & Tier Card
    local level, inLevel, needed, pct, totalXP = AM:RecalculateGuildXP()
    local tier = GLF.Data.GetTierForLevel(level)

    self.levelCard.shieldIcon:SetTexture(tier.shield or "Interface\\Icons\\INV_Shield_05")
    self.levelCard.levelNumText:SetText(string.format("|cff%sGUILD LEVEL %d|r", tier.color or "FFD700", level))
    self.levelCard.tierTitleText:SetText(string.format("Tier %d: %s", tier.tier, tier.title))

    if level >= GLF.Data.MAX_GUILD_LEVEL then
        self.levelCard.xpBar:SetProgress(100, "|cffFFD700MAX GUILD LEVEL|r")
    else
        local inLevelStr = GLF:FormatNumber(inLevel)
        local neededStr = GLF:FormatNumber(needed)
        local barLabel = string.format("%s / %s XP (%d%%)", inLevelStr, neededStr, math.floor(pct * 100))
        self.levelCard.xpBar:SetProgress(pct * 100, barLabel)
    end

    -- 2. Build Unlocked Trophy Badges Wall
    local unlockedList = {}
    for _, ach in ipairs(GLF.Data.Achievements) do
        if AM:IsCompleted(ach.id) then
            local info = AM:GetCompletionInfo(ach.id)
            table.insert(unlockedList, {
                def = ach,
                info = info,
            })
        end
    end

    -- Sort trophies by completion timestamp (newest first)
    table.sort(unlockedList, function(a, b)
        return (a.info and a.info.completedAt or 0) > (b.info and b.info.completedAt or 0)
    end)

    self.trophyCountText:SetText(string.format("|cff38D975%d|r / %d", #unlockedList, #GLF.Data.Achievements))

    -- Render Trophy Badges Grid (4 columns, ~46px per cell)
    for _, btn in ipairs(self.trophyBadges) do btn:Hide() end

    local tCols = 4
    local tSize = 38
    local tPad = 7
    local tStartX = 8
    local tStartY = -8

    for idx, item in ipairs(unlockedList) do
        local btn = self.trophyBadges[idx]
        if not btn then
            btn = CreateFrame("Button", nil, self.trophyCanvas.content)
            btn:SetSize(tSize, tSize)

            local goldBg = btn:CreateTexture(nil, "BACKGROUND")
            goldBg:SetAllPoints(btn)
            goldBg:SetColorTexture(unpack(Theme.accentGold))
            btn.goldBg = goldBg

            local icon = btn:CreateTexture(nil, "ARTWORK")
            icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
            icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            btn.icon = icon

            btn:SetScript("OnEnter", function(b)
                if not b.achDef then return end
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                GameTooltip:AddLine(string.format("|cffFFD700%s|r", b.achDef.title))
                local xpStr = GLF:FormatNumber(b.achDef.xp)
                GameTooltip:AddLine(string.format("|cff66CCFF+%s Guild XP|r", xpStr))
                GameTooltip:AddLine(b.achDef.description, 0.9, 0.9, 0.9, true)
                if b.achInfo then
                    local dateStr = GLF:FormatRelativeTime(b.achInfo.completedAt)
                    local byStr = b.achInfo.earnedBy or "Guild"
                    GameTooltip:AddLine(string.format("|cff38D975Unlocked: %s by %s|r", dateStr, byStr), 0.7, 0.9, 0.7)
                end
                GameTooltip:AddLine("|cffE5B842<Click to jump to details>|r", 0.7, 0.7, 0.7)
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            btn:SetScript("OnClick", function(b)
                if not b.achDef then return end
                if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end

                -- Clear search filter so the target card is never hidden
                self.searchFilter = ""
                if self.searchBox then
                    self.searchBox:SetText("")
                    if self.searchBox.placeholder then
                        self.searchBox.placeholder:Show()
                    end
                end

                -- Jump to the achievement's specific category (or ALL)
                self.selectedCategory = b.achDef.category or "ALL"
                self:UpdateCategoryTabs()
                self.highlightedAchId = b.achDef.id
                self:Refresh()
            end)

            self.trophyBadges[idx] = btn
        end

        local col = (idx - 1) % tCols
        local row = math.floor((idx - 1) / tCols)
        btn:SetPoint("TOPLEFT", self.trophyCanvas.content, "TOPLEFT", tStartX + col * (tSize + tPad), tStartY - row * (tSize + tPad))
        btn.icon:SetTexture(item.def.icon or "Interface\\Icons\\INV_Misc_GroupLooking")
        btn.achDef = item.def
        btn.achInfo = item.info
        btn:Show()
    end

    local totalTrophyRows = math.ceil(#unlockedList / tCols)
    self.trophyCanvas.content:SetHeight(math.max(180, totalTrophyRows * (tSize + tPad) + 20))
    self.trophyCanvas:SetEmptyState(#unlockedList == 0, "No trophies unlocked yet.\nComplete dungeon runs & guild tasks to fill the wall!")

    -- 3. Filter & Render Main Achievement Cards
    local filteredAchievements = {}
    for _, ach in ipairs(GLF.Data.Achievements) do
        local catMatch = (self.selectedCategory == "ALL") or (ach.category == self.selectedCategory)
        local searchMatch = true
        if self.searchFilter ~= "" then
            local combined = string.lower((ach.title or "") .. " " .. (ach.description or ""))
            searchMatch = string.find(combined, self.searchFilter, 1, true) ~= nil
        end
        if catMatch and searchMatch then
            table.insert(filteredAchievements, ach)
        end
    end

    self.summaryText:SetText(string.format("Showing %d achievements | Total XP: |cffFFD700%s|r", #filteredAchievements, GLF:FormatNumber(totalXP)))

    -- Recycle cards
    for _, card in ipairs(self.achievementCards) do card:Hide() end

    local cardY = -6
    local cardHeight = 84
    local cardWidth = self.achCanvas.content:GetWidth() or 460
    local targetScrollOffset = nil

    for idx, ach in ipairs(filteredAchievements) do
        local card = self.achievementCards[idx]
        if not card then
            card = CreateFrame("Frame", nil, self.achCanvas.content)
            card:SetHeight(cardHeight)

            local iconBg = card:CreateTexture(nil, "BACKGROUND")
            iconBg:SetSize(44, 44)
            iconBg:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
            card.iconBg = iconBg

            local icon = card:CreateTexture(nil, "ARTWORK")
            icon:SetSize(40, 40)
            icon:SetPoint("CENTER", iconBg, "CENTER", 0, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            card.icon = icon

            local checkmark = card:CreateTexture(nil, "OVERLAY")
            checkmark:SetSize(20, 20)
            checkmark:SetPoint("BOTTOMRIGHT", iconBg, "BOTTOMRIGHT", 4, -4)
            checkmark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
            card.checkmark = checkmark

            local titleText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
            titleText:SetPoint("TOPLEFT", iconBg, "TOPRIGHT", 12, 0)
            titleText:SetPoint("RIGHT", card, "RIGHT", -120, 0)
            titleText:SetJustifyH("LEFT")
            card.titleText = titleText

            local descText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            descText:SetPoint("TOPLEFT", titleText, "BOTTOMLEFT", 0, -2)
            descText:SetPoint("RIGHT", card, "RIGHT", -120, 0)
            descText:SetJustifyH("LEFT")
            card.descText = descText

            local statusLine = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            statusLine:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 68, 12)
            statusLine:SetPoint("RIGHT", card, "RIGHT", -120, 0)
            statusLine:SetJustifyH("LEFT")
            card.statusLine = statusLine

            local progressBar = Widgets:CreateProgressBar(card, 220, 14)
            progressBar:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 68, 12)
            progressBar:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -120, 12)
            card.progressBar = progressBar

            local xpBadge = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            xpBadge:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -10)
            card.xpBadge = xpBadge

            local statusTag = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            statusTag:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 12)
            card.statusTag = statusTag

            self.achievementCards[idx] = card
        end

        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", self.achCanvas.content, "TOPLEFT", 6, cardY)
        card:SetPoint("TOPRIGHT", self.achCanvas.content, "TOPRIGHT", -6, cardY)
        card:SetHeight(cardHeight)

        local isDone = AM:IsCompleted(ach.id)
        local curVal, maxVal, _ = AM:GetProgress(ach.id)
        local compInfo = AM:GetCompletionInfo(ach.id)

        card.icon:SetTexture(ach.icon or "Interface\\Icons\\INV_Misc_GroupLooking")
        card.titleText:SetText(ach.title)
        card.descText:SetText(ach.description)

        local xpStr = GLF:FormatNumber(ach.xp)
        card.xpBadge:SetText(string.format("|cff66CCFF+%s XP|r", xpStr))

        -- Visual Styling based on Completion
        if isDone then
            Theme:ApplyPanelStyle(card, { 0.10, 0.14, 0.10, 0.95 }, { 0.22, 0.55, 0.28, 1.00 })
            card.icon:SetDesaturated(false)
            card.iconBg:SetColorTexture(0.22, 0.75, 0.28, 1.0)
            card.checkmark:Show()
            card.titleText:SetTextColor(unpack(Theme.accentGold))
            card.progressBar:Hide()
            card.statusLine:Show()

            local dateStr = compInfo and GLF:FormatRelativeTime(compInfo.completedAt) or "Earlier"
            local byStr = compInfo and compInfo.earnedBy or "Guild"
            card.statusLine:SetText(string.format("|cff38D975Unlocked %s by %s|r", dateStr, byStr))
            card.statusTag:SetText("|cff38D975[COMPLETED]|r")
        else
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)
            card.icon:SetDesaturated(true)
            card.iconBg:SetColorTexture(0.2, 0.2, 0.2, 0.8)
            card.checkmark:Hide()
            card.titleText:SetTextColor(unpack(Theme.textPrimary))
            card.statusLine:Hide()

            if maxVal > 1 then
                card.progressBar:Show()
                local pct = math.min(1.0, curVal / maxVal)
                local barText
                if ach.type == "TREASURY_GOLD" then
                    local curGold = math.floor(curVal / 10000)
                    local maxGold = math.floor(maxVal / 10000)
                    barText = string.format("%s Gold / %s Gold (%d%%)", GLF:FormatNumber(curGold), GLF:FormatNumber(maxGold), math.floor(pct * 100))
                else
                    barText = string.format("%s / %s (%d%%)", GLF:FormatNumber(curVal), GLF:FormatNumber(maxVal), math.floor(pct * 100))
                end
                card.progressBar:SetProgress(pct * 100, barText)
            else
                card.progressBar:Hide()
            end

            card.statusTag:SetText("|cff718096[IN PROGRESS]|r")
        end

        -- Golden flash if highlighted from Trophy wall
        if self.highlightedAchId == ach.id then
            targetScrollOffset = math.max(0, (idx - 1) * (cardHeight + 6))
            Theme:ApplyPanelStyle(card, { 0.28, 0.22, 0.08, 0.98 }, { 1.0, 0.85, 0.2, 1.0 })
        end

        card:Show()
        cardY = cardY - cardHeight - 6
    end

    self.achCanvas.content:SetHeight(math.max(200, math.abs(cardY) + 20))
    self.achCanvas:SetEmptyState(#filteredAchievements == 0, "No achievements match this category or search.")

    if targetScrollOffset and self.achCanvas and self.achCanvas.scrollFrame then
        local sf = self.achCanvas.scrollFrame
        C_Timer.After(0.02, function()
            local maxScroll = math.max(0, (self.achCanvas.content:GetHeight() or 0) - sf:GetHeight())
            local clampOffset = math.min(targetScrollOffset, maxScroll)
            local sb = sf.ScrollBar or (sf:GetName() and _G[sf:GetName() .. "ScrollBar"])
            if sb and sb.SetValue then
                sb:SetValue(clampOffset)
            end
            sf:SetVerticalScroll(clampOffset)
        end)
    end
end
