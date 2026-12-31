-- ============================================================================
-- Guild Ledger: Forever - UI/MainFrame.lua
-- Polestar-Style Resizable Master Window, Sidebar Navigation & Minimap Button
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local NAV_ITEMS = {
    { id = "TREASURY",    titleKey = "NAV_TREASURY",     subKey = "NAV_TREASURY_SUB",     title = "Treasury & Donate", subtitle = "Bank Ledger & Goals",    icon = "Interface\\Icons\\INV_Misc_Coin_02" },
    { id = "DUNGEONS",    titleKey = "NAV_LFG",          subKey = "NAV_LFG_SUB",          title = "Group Finder",      subtitle = "Dungeons & PvP",         icon = "Interface\\Icons\\achievement_arena_2v2_1" },
    { id = "QUEST_HELP",  titleKey = "NAV_HELP",         subKey = "NAV_HELP_SUB",         title = "I Need Help",       subtitle = "Quest & Elite Assist",   icon = "Interface\\Icons\\inv_first_aid_70_medicalkit" },
    { id = "ACHIEVEMENTS",titleKey = "NAV_ACHIEVEMENTS", subKey = "NAV_ACHIEVEMENTS_SUB", title = "Achievements",      subtitle = "Guild Level & Badges",   icon = "Interface\\Icons\\INV_Shield_06" },
    { id = "RAIDS",       titleKey = "NAV_RAIDS",        subKey = "NAV_RAIDS_SUB",        title = "Raids & Lockouts",  subtitle = "Locked until Dec",       icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01", isLocked = true, lockReason = "Raids are currently locked on WoW: Forever until December." },
    { id = "PROFESSIONS", titleKey = "NAV_PROFESSIONS",  subKey = "NAV_PROFESSIONS_SUB",  title = "Professions",       subtitle = "Guild Recipe Catalog",   icon = "Interface\\Icons\\Trade_BlackSmithing" },
    { id = "WORKORDERS",  titleKey = "NAV_WORKORDERS",   subKey = "NAV_WORKORDERS_SUB",   title = "Work Orders",       subtitle = "Crafting Requests",      icon = "Interface\\Icons\\INV_Scroll_03" },
    { id = "ALTS",        titleKey = "NAV_ALTS",         subKey = "NAV_ALTS_SUB",         title = "Main & Alts",       subtitle = "Guild Alt Directory",    icon = "Interface\\Icons\\INV_Misc_GroupLooking" },
    { id = "STATISTICS",  titleKey = "NAV_STATISTICS",   subKey = "NAV_STATISTICS_SUB",   title = "Guild Statistics",  subtitle = "Demographics & Charts",  icon = "Interface\\Icons\\INV_Misc_Book_09" },
}

function GLF.UI:CreateMainFrame()
    if self.mainFrame then return self.mainFrame end

    local savedW = math.max(920, (GLF.db and GLF.db.settings and GLF.db.settings.windowWidth) or 950)
    local savedH = math.max(600, (GLF.db and GLF.db.settings and GLF.db.settings.windowHeight) or 630)

    local f = CreateFrame("Frame", "GuildLedgerForeverMainFrame", UIParent)
    f:SetSize(savedW, savedH)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(920, 600, 1450, 950)
    elseif f.SetMinResize then
        f:SetMinResize(920, 600)
        f:SetMaxResize(1450, 950)
    end
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnShow", function()
        if not f._firstShowFontWarmed then
            f._firstShowFontWarmed = true
            if C_Timer and C_Timer.After then
                C_Timer.After(0.05, function()
                    if GLF.UI and GLF.UI.UpdateAllLocalizedTexts then
                        GLF.UI:UpdateAllLocalizedTexts()
                    end
                end)
            end
        end
        if GLF.UI.UpdateHeaderStatus then
            GLF.UI:UpdateHeaderStatus()
        end
        if GLF.UI.UpdateHeaderUpdateTab then
            GLF.UI:UpdateHeaderUpdateTab()
        end
        if GLF.UI.UpdateWorkOrdersBadge then
            GLF.UI:UpdateWorkOrdersBadge()
        end
    end)
    f:SetScript("OnHide", function()
        Widgets:CloseActiveDropdown()
        collectgarbage("step", 500)
    end)
    f:Hide()

    Theme:ApplyPanelStyle(f, Theme.bgMain, Theme.borderGold)
    tinsert(UISpecialFrames, "GuildLedgerForeverMainFrame")

    -- ========================================================================
    -- Header Update Ribbon / Folder Tab (Shows when newer addon version is detected)
    -- ========================================================================
    local updateTab = CreateFrame("Frame", nil, f)
    updateTab:SetSize(250, 22)
    updateTab:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 28, -1)
    updateTab:SetFrameLevel(f:GetFrameLevel() + 5)
    Theme:ApplyPanelStyle(updateTab, { 0.10, 0.14, 0.20, 0.98 }, { 1.00, 0.82, 0.15, 1.00 })
    updateTab:Hide()
    f.updateTab = updateTab

    -- ========================================================================
    -- GPU-Accelerated Winter Snowfall & Accumulating 1px Snowdrift (Dec 1 - Jan 31)
    -- 0 Lua OnUpdate! Runs purely on WoW's C++ GPU AnimationGroup engine.
    -- ========================================================================
    do
        local STRIP_H = 96
        local FLAKE_COUNT = 48
        local SIDE_COUNT = 14
        local SNOW_COLORS = {
            { 0.92, 0.97, 1.00, 0.82 },
            { 0.72, 0.88, 1.00, 0.68 },
            { 1.00, 1.00, 1.00, 0.78 },
        }

        local snowStrip = CreateFrame("Frame", nil, f)
        snowStrip:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 1, -1)
        snowStrip:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -1, -1)
        snowStrip:SetHeight(STRIP_H)
        snowStrip:SetClipsChildren(true)
        snowStrip:EnableMouse(false)

        local sideL = CreateFrame("Frame", nil, f)
        sideL:SetPoint("TOPRIGHT", f, "TOPLEFT", 2, STRIP_H)
        sideL:SetSize(54, STRIP_H + 220)
        sideL:SetClipsChildren(true)
        sideL:EnableMouse(false)

        local sideR = CreateFrame("Frame", nil, f)
        sideR:SetPoint("TOPLEFT", f, "TOPRIGHT", -2, STRIP_H)
        sideR:SetSize(54, STRIP_H + 220)
        sideR:SetClipsChildren(true)
        sideR:EnableMouse(false)

        local snowDrift = CreateFrame("Frame", nil, snowStrip)
        snowDrift:SetPoint("BOTTOMLEFT", snowStrip, "BOTTOMLEFT", 0, 0)
        snowDrift:SetPoint("BOTTOMRIGHT", snowStrip, "BOTTOMRIGHT", 0, 0)
        snowDrift:SetHeight(16)
        snowDrift:SetClipsChildren(true)
        snowDrift:EnableMouse(false)

        local snowCols, snowHeights = {}, {}
        local snowBinCount, snowStripW = 0, savedW
        local flakes, sideFlakes = {}, {}

        local function IsWinterSeason()
            local st = GLF.db and GLF.db.settings
            if st and st.seasonalEffects == false then
                return false
            end
            local mode = (st and st.seasonalThemeMode) or "auto"
            if mode == "off" then return false end
            if mode == "winter" then return true end
            if not date then return false end
            local t = date("*t")
            return t and (t.month == 12 or t.month == 1)
        end

        local function IsSnowDriftEnabled()
            local st = GLF.db and GLF.db.settings
            return not (st and st.seasonalSnowDrift == false)
        end

        local function GetSnowCap(b)
            local edgeDist = math.min(b - 1, snowBinCount - b)
            local taperBins = 26
            local taper = 1.0
            if edgeDist < taperBins then
                taper = math.sin((edgeDist / taperBins) * (math.pi * 0.5))
            end
            local baseCap = 8.5 + math.sin(b * 0.035) * 2.2 + math.cos(b * 0.017) * 1.4
            return baseCap * taper
        end

        local function UpdateSnowCol(idx)
            local col = snowCols[idx]
            if not col then return end
            local h = snowHeights[idx] or 0
            if h <= 0.15 then
                col:Hide()
                return
            end
            col:SetHeight(h)
            local alpha = math.min(0.95, 0.55 + (h / 10.0) * 0.40)
            col:SetVertexColor(0.93, 0.97, 1.00, alpha)
            col:Show()
        end

        local function DepositSnowAtX(landX)
            if not snowDrift:IsShown() or snowBinCount <= 0 or snowStripW <= 0 then return end
            local idx = math.floor((landX / snowStripW) * snowBinCount) + 1
            idx = math.max(1, math.min(snowBinCount, idx))
            local radius = 26
            for offset = -radius, radius do
                local b = idx + offset
                if b >= 1 and b <= snowBinCount then
                    local t = offset / radius
                    local w = 0.55 * math.exp(-3.2 * t * t)
                    local nh = math.min(GetSnowCap(b), (snowHeights[b] or 0) + w)
                    if nh ~= snowHeights[b] then
                        snowHeights[b] = nh
                        UpdateSnowCol(b)
                    end
                end
            end
            local lo = math.max(2, idx - radius)
            local hi = math.min(snowBinCount - 1, idx + radius)
            for b = lo, hi do
                local avg = ((snowHeights[b - 1] or 0) + (snowHeights[b] or 0) * 2 + (snowHeights[b + 1] or 0)) * 0.25
                snowHeights[b] = math.min(GetSnowCap(b), avg)
                UpdateSnowCol(b)
            end
        end

        local function InitSnowDrift(stripW, resetHeights)
            snowStripW = stripW
            local count = math.max(400, math.ceil(stripW))
            snowBinCount = count
            for i = 1, #snowCols do snowCols[i]:Hide() end
            for i = 1, count do
                local col = snowCols[i]
                if not col then
                    col = snowDrift:CreateTexture(nil, "ARTWORK")
                    col:SetTexture("Interface\\Buttons\\WHITE8x8")
                    if col.SetSnapToPixelGrid then col:SetSnapToPixelGrid(true) end
                    if col.SetTexelSnappingBias then col:SetTexelSnappingBias(0) end
                    snowCols[i] = col
                end
                col:ClearAllPoints()
                col:SetPoint("BOTTOMLEFT", snowDrift, "BOTTOMLEFT", i - 1, 0)
                col:SetWidth(1)
                if resetHeights then snowHeights[i] = 0 end
                UpdateSnowCol(i)
            end
            snowDrift:Show()
        end

        local function StopWinterSnow()
            for i = 1, #flakes do if flakes[i].ag then flakes[i].ag:Stop() end end
            for i = 1, #sideFlakes do if sideFlakes[i].ag then sideFlakes[i].ag:Stop() end end
        end

        local function StartWinterSnow(resetDrift)
            StopWinterSnow()
            if not IsWinterSeason() then
                snowStrip:Hide(); sideL:Hide(); sideR:Hide(); snowDrift:Hide()
                return
            end
            snowStrip:Show(); sideL:Show(); sideR:Show()
            local stripW = math.max(900, (f:GetWidth() or savedW) - 2)
            if IsSnowDriftEnabled() then
                InitSnowDrift(stripW, resetDrift ~= false)
            else
                snowDrift:Hide()
            end

            for i = 1, FLAKE_COUNT do
                local p = flakes[i]
                if not p then
                    local tex = snowStrip:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup()
                    ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    p = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut, landX = 0, dx = 0 }
                    ag:SetScript("OnLoop", function()
                        if not f:IsShown() then return end
                        DepositSnowAtX(p.landX)
                        local sw = math.max(900, (f:GetWidth() or savedW) - 2)
                        local newX = 8 + math.random() * math.max(10, sw - 16)
                        p.landX = math.max(4, math.min(sw - 4, newX + p.dx))
                        p.tex:ClearAllPoints()
                        p.tex:SetPoint("TOPLEFT", snowStrip, "TOPLEFT", newX, -2)
                    end)
                    flakes[i] = p
                end
                local xPos = 8 + ((i - 0.5) / FLAKE_COUNT) * (stripW - 16)
                local sz = 2.5 + (((i * 23) % 11) / 10) * 2.0
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 4.0 + (((i * 17) % 13) / 12) * 3.4
                local dx = -14 + (((i * 29) % 17) / 16) * 34
                local delay = (((i * 41) % 23) / 23) * dur
                p.dx = dx
                p.landX = math.max(4, math.min(stripW - 4, xPos + dx))
                p.tex:ClearAllPoints()
                p.tex:SetPoint("TOPLEFT", snowStrip, "TOPLEFT", xPos, -2)
                p.tex:SetSize(sz, sz)
                p.tex:SetBlendMode("ADD")
                p.tex:SetVertexColor(col[1], col[2], col[3], col[4])
                p.tex:SetAlpha(0)
                p.tex:Show()
                p.tr:SetOffset(dx, -(STRIP_H - 4))
                p.tr:SetDuration(dur); p.tr:SetStartDelay(delay)
                p.aIn:SetDuration(dur * 0.25); p.aIn:SetStartDelay(delay)
                p.aOut:SetDuration(dur * 0.35); p.aOut:SetStartDelay(delay + dur * 0.65)
                if f:IsShown() then p.ag:Play() end
            end

            for i = 1, SIDE_COUNT do
                local isLeft = (i % 2 == 1)
                local host = isLeft and sideL or sideR
                local sp = sideFlakes[i]
                if not sp then
                    local tex = host:CreateTexture(nil, "OVERLAY")
                    tex:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
                    local ag = tex:CreateAnimationGroup()
                    ag:SetLooping("REPEAT")
                    local tr = ag:CreateAnimation("Translation"); tr:SetOrder(1)
                    local aIn = ag:CreateAnimation("Alpha"); aIn:SetOrder(1); aIn:SetFromAlpha(0); aIn:SetToAlpha(1)
                    local aOut = ag:CreateAnimation("Alpha"); aOut:SetOrder(1); aOut:SetFromAlpha(1); aOut:SetToAlpha(0)
                    sp = { tex = tex, ag = ag, tr = tr, aIn = aIn, aOut = aOut }
                    sideFlakes[i] = sp
                end
                local xPos = isLeft and (14 + (((i * 19) % 13) / 12) * 32) or (6 + (((i * 23) % 13) / 12) * 32)
                local dx = (isLeft and -1 or 1) * (8 + (((i * 17) % 11) / 10) * 16)
                local sz = 2.5 + (((i * 29) % 11) / 10) * 2.0
                local col = SNOW_COLORS[((i - 1) % #SNOW_COLORS) + 1]
                local dur = 6.2 + (((i * 13) % 11) / 10) * 3.4
                local delay = (((i * 31) % 19) / 19) * dur
                sp.tex:ClearAllPoints()
                sp.tex:SetPoint("TOPLEFT", host, "TOPLEFT", xPos, -8)
                sp.tex:SetSize(sz, sz)
                sp.tex:SetBlendMode("ADD")
                sp.tex:SetVertexColor(col[1], col[2], col[3], col[4] * 0.85)
                sp.tex:SetAlpha(0)
                sp.tex:Show()
                sp.tr:SetOffset(dx, -260)
                sp.tr:SetDuration(dur); sp.tr:SetStartDelay(delay)
                sp.aIn:SetDuration(dur * 0.20); sp.aIn:SetStartDelay(delay)
                sp.aOut:SetDuration(dur * 0.50); sp.aOut:SetStartDelay(delay + dur * 0.50)
                if f:IsShown() then sp.ag:Play() end
            end
        end

        f._refreshWinterSnow = function(resetDrift)
            if f:IsShown() then
                StartWinterSnow(resetDrift == true)
            end
        end

        f:HookScript("OnShow", function() StartWinterSnow(true) end)
        f:HookScript("OnHide", StopWinterSnow)
    end

    local tabText = updateTab:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tabText:SetPoint("CENTER", updateTab, "CENTER", 0, 0)
    tabText:SetText("|TInterface\\Icons\\INV_Misc_Gift_01:13:13:0:0|t |cff38D975Update Available:|r |cffFFD700v" .. (GLF.version or "1.7.4") .. "|r |cff8892A0on CurseForge|r")
    updateTab.tabText = tabText

    -- ========================================================================
    -- Bottom-Right Resize Grip Handle
    -- ========================================================================
    local resizeBtn = CreateFrame("Button", nil, f)
    resizeBtn:SetSize(18, 18)
    resizeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    resizeBtn:SetFrameLevel(f:GetFrameLevel() + 30)
    resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeBtn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    resizeBtn:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            GLF.UI._isResizing = true
            f:StartSizing("BOTTOMRIGHT")
        end
    end)
    resizeBtn:SetScript("OnMouseUp", function()
        GLF.UI._isResizing = false
        f:StopMovingOrSizing()
        if GLF.db and GLF.db.settings then
            GLF.db.settings.windowWidth = math.floor(f:GetWidth())
            GLF.db.settings.windowHeight = math.floor(f:GetHeight())
        end
        if f._refreshWinterSnow then f._refreshWinterSnow() end
        local active = GLF.Views[GLF.UI.activeViewId]
        if active then
            if active.UpdateColumnWidths then pcall(active.UpdateColumnWidths, active) end
            if active.UpdateResponsiveSizes then pcall(active.UpdateResponsiveSizes, active) end
            if active.selectedSubTab == "BANK" and active.RenderRemoteBank then
                pcall(active.RenderRemoteBank, active)
            elseif active.Refresh then
                pcall(active.Refresh, active)
            end
        end
    end)

    -- ========================================================================
    -- Top Header Bar
    -- ========================================================================
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    header:SetHeight(44)
    Theme:ApplyPanelStyle(header, Theme.bgHeader, Theme.borderSubtle)

    local logoIcon = header:CreateTexture(nil, "ARTWORK")
    logoIcon:SetSize(26, 26)
    logoIcon:SetPoint("LEFT", header, "LEFT", 14, 0)
    logoIcon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")

    local titleText = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("LEFT", logoIcon, "RIGHT", 10, 0)
    titleText:SetText(string.format("|cffE5B842GUILD LEDGER|r : |cff66CCFFFOREVER|r |cff718096v%s|r", GLF.version or "1.1.0"))

    local guildBadge = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    guildBadge:SetPoint("LEFT", titleText, "RIGHT", 14, 0)
    f.guildBadge = guildBadge

    -- Close Button
    local closeBtn = Widgets:CreateButton(header, "X", 28, 26, function()
        f:Hide()
    end)
    closeBtn:SetPoint("RIGHT", header, "RIGHT", -10, 0)

    -- Sync & Online Status Header Pill
    local syncStatusBtn = CreateFrame("Button", nil, header)
    syncStatusBtn:SetPoint("RIGHT", closeBtn, "LEFT", -14, 0)
    syncStatusBtn:SetHeight(24)
    syncStatusBtn:SetWidth(150)

    -- Developer Debug Suite Header Button (Master Developer Only & DevSuite Loaded!)
    local devBtn = Widgets:CreateButton(header, "|TInterface\\Icons\\inv_misc_summerfest_brazierblue:14:14:0:0|t  |cff00FFB0Dev Debug|r", 124, 26, function()
        if GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.ToggleControlCenter then
            GLF.Modules.DevSimulator:ToggleControlCenter()
        elseif GLF.Modules.DevSuite and GLF.Modules.DevSuite.ToggleControlCenter then
            GLF.Modules.DevSuite:ToggleControlCenter()
        end
    end)
    devBtn:SetPoint("RIGHT", syncStatusBtn, "LEFT", -12, 0)
    Theme:ApplyPanelStyle(devBtn, { 0.10, 0.16, 0.22, 0.95 }, Theme.borderCyan)
    f.devBtn = devBtn
    
    -- Check if private GuildLedger_DevSuite companion addon is loaded
    local isDevLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("GuildLedger_DevSuite"))
        or (IsAddOnLoaded and IsAddOnLoaded("GuildLedger_DevSuite"))
    if not (isDevLoaded and GLF.IsMasterDeveloper and GLF:IsMasterDeveloper()) then
        devBtn:Hide()
    end

    local syncStatusText = syncStatusBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    syncStatusText:SetPoint("RIGHT", syncStatusBtn, "RIGHT", 0, 0)
    syncStatusText:SetTextColor(unpack(Theme.textSecondary))
    f.syncStatusText = syncStatusText
    f.syncStatusBtn = syncStatusBtn

    syncStatusBtn:EnableMouse(true)
    syncStatusBtn:SetScript("OnClick", function()
        GLF.UI:ShowOnlineAddonUsersPopup()
    end)
    syncStatusBtn:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine("|cffE5B842Guild Presence & Addon Sync|r")
        GameTooltip:AddLine(string.format("Total Guild Members Online: |cffFFFFFF%d|r", GLF.UI.lastOnlineCount or 0), 1, 1, 1)
        local addonCnt = GLF.UI.lastAddonCount or 0
        local totalOnline = math.max(1, GLF.UI.lastOnlineCount or 1)
        local pct = math.floor((addonCnt / totalOnline) * 100)
        GameTooltip:AddLine(string.format("Live Online Addon Users: |cff38D975%d|r |cff8892A0(%d%% of currently online)|r", addonCnt, pct), 1, 1, 1)
        GameTooltip:AddLine("|cff8892A0(14-day cumulative adoption is shown on the Statistics tab)|r", 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("Last Guild Sync: |cff66CCFF" .. (GLF.UI.lastSyncAge or "Just now") .. "|r", 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffFFD700Click to open Online Directory & Member Versions|r", 0.9, 0.9, 0.9)
        GameTooltip:Show()
    end)
    syncStatusBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- ========================================================================
    -- Left Navigation Sidebar (Polestar Style)
    -- ========================================================================
    local sidebar = CreateFrame("Frame", nil, f)
    sidebar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
    sidebar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    sidebar:SetWidth(205)
    Theme:ApplyPanelStyle(sidebar, Theme.bgSidebar, Theme.borderSubtle)
    f.sidebar = sidebar

    self.navButtons = {}
    for idx, item in ipairs(NAV_ITEMS) do
        local navBtn = CreateFrame("Button", nil, sidebar)
        navBtn:SetSize(193, 38)
        navBtn:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 6, -6 - ((idx - 1) * 41))
        Theme:ApplyPanelStyle(navBtn, Theme.bgCard, Theme.borderSubtle)

        local ic = navBtn:CreateTexture(nil, "ARTWORK")
        ic:SetSize(26, 26)
        ic:SetPoint("LEFT", navBtn, "LEFT", 10, 0)
        ic:SetTexture(item.icon)

        local t1 = navBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        Theme:ApplyFont(t1, 12)
        t1:SetPoint("TOPLEFT", ic, "TOPRIGHT", 10, -2)
        t1:SetPoint("RIGHT", navBtn, "RIGHT", -32, 0)
        t1:SetHeight(16)
        t1:SetJustifyH("LEFT")
        t1:SetJustifyV("MIDDLE")
        t1:SetWordWrap(false)
        t1:SetText(L[item.titleKey] or item.title or "Tab")
        navBtn.titleText = t1

        local t2 = navBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        Theme:ApplyFont(t2, 10)
        t2:SetPoint("TOPLEFT", t1, "BOTTOMLEFT", 0, -1)
        t2:SetPoint("RIGHT", navBtn, "RIGHT", -32, 0)
        t2:SetHeight(14)
        t2:SetJustifyH("LEFT")
        t2:SetJustifyV("MIDDLE")
        t2:SetWordWrap(false)
        t2:SetText(L[item.subKey] or item.subtitle or "")
        t2:SetTextColor(unpack(Theme.textSecondary))
        navBtn.subText = t2
        navBtn.item = item

        -- Clean vertical gold accent strip on the left (active tab indicator)
        local activeIndicator = navBtn:CreateTexture(nil, "OVERLAY")
        activeIndicator:SetSize(3, 34)
        activeIndicator:SetPoint("LEFT", navBtn, "LEFT", 1, 0)
        activeIndicator:SetColorTexture(unpack(Theme.accentGold))
        activeIndicator:Hide()
        navBtn.activeIndicator = activeIndicator

        if item.isLocked then
            navBtn.isLocked = true
            navBtn.lockReason = item.lockReason
            Theme:ApplyPanelStyle(navBtn, { 0.08, 0.09, 0.12, 0.70 }, Theme.borderSubtle)
            ic:SetDesaturated(true)
            ic:SetVertexColor(0.5, 0.5, 0.5, 0.7)
            t1:SetTextColor(0.5, 0.5, 0.5, 0.8)
            local subText = (item.subKey and L[item.subKey]) or item.subtitle or "Locked"
            t2:SetText("|cffF56565[Locked]|r " .. subText)

            local lockIcon = navBtn:CreateTexture(nil, "OVERLAY")
            lockIcon:SetSize(16, 16)
            lockIcon:SetPoint("RIGHT", navBtn, "RIGHT", -10, 0)
            lockIcon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
            lockIcon:SetTexCoord(0, 0.875, 0, 0.875)
            navBtn.lockIcon = lockIcon

            navBtn:SetScript("OnEnter", function(b)
                GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                local lockTitle = (item.titleKey and L[item.titleKey]) or item.title or "Locked Feature"
                GameTooltip:AddLine("|cffF56565" .. lockTitle .. " (Locked)|r")
                GameTooltip:AddLine(item.lockReason or "This feature is currently locked.", 0.85, 0.85, 0.85, true)
                GameTooltip:Show()
            end)
            navBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
            navBtn:SetScript("OnClick", function()
                GLF:Print("|cffF56565" .. (item.lockReason or "Raids are currently locked on WoW: Forever.") .. "|r")
            end)
        else
            navBtn:SetScript("OnClick", function()
                if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
                self:SelectView(item.id)
            end)
        end

        self.navButtons[item.id] = navBtn

        local function CreateSidebarBadge(parentBtn)
            local badge = CreateFrame("Frame", nil, parentBtn)
            badge:SetSize(18, 18)
            badge:SetPoint("RIGHT", parentBtn, "RIGHT", -8, 0)
            badge:SetFrameLevel(parentBtn:GetFrameLevel() + 10)

            local bg = badge:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(badge)
            bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_circle_red.tga")
            badge.bg = bg

            local numText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            numText:SetPoint("CENTER", badge, "CENTER", 0, 0)
            numText:SetTextColor(1, 1, 1, 1)
            Theme:ApplyFont(numText)
            badge.numText = numText

            badge:Hide()
            parentBtn.badge = badge
            return badge
        end

        if item.id == "WORKORDERS" then
            self.workOrdersBadge = CreateSidebarBadge(navBtn)
        elseif item.id == "DUNGEONS" then
            self.groupFinderBadge = CreateSidebarBadge(navBtn)
        elseif item.id == "QUEST_HELP" then
            self.questHelpBadge = CreateSidebarBadge(navBtn)
        end
    end

    -- ========================================================================
    -- Sidebar Bottom Section: Settings Button (Positioned at bottom, y=6)
    -- ========================================================================
    local settingsBtn = CreateFrame("Button", nil, sidebar)
    settingsBtn:SetSize(193, 38)
    settingsBtn:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 6)
    Theme:ApplyPanelStyle(settingsBtn, Theme.bgCard, Theme.borderSubtle)

    local sIcon = settingsBtn:CreateTexture(nil, "ARTWORK")
    sIcon:SetSize(24, 24)
    sIcon:SetPoint("LEFT", settingsBtn, "LEFT", 10, 0)
    sIcon:SetTexture("Interface\\Icons\\Trade_Engineering")

    local sTitle = settingsBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(sTitle, 12)
    sTitle:SetPoint("TOPLEFT", sIcon, "TOPRIGHT", 10, -2)
    sTitle:SetPoint("RIGHT", settingsBtn, "RIGHT", -20, 0)
    sTitle:SetHeight(16)
    sTitle:SetJustifyH("LEFT")
    sTitle:SetJustifyV("MIDDLE")
    sTitle:SetWordWrap(false)
    sTitle:SetText(L["NAV_SETTINGS"] or "Settings")
    settingsBtn.titleText = sTitle

    local sSub = settingsBtn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    Theme:ApplyFont(sSub, 10)
    sSub:SetPoint("TOPLEFT", sTitle, "BOTTOMLEFT", 0, -1)
    sSub:SetPoint("RIGHT", settingsBtn, "RIGHT", -20, 0)
    sSub:SetHeight(14)
    sSub:SetJustifyH("LEFT")
    sSub:SetJustifyV("MIDDLE")
    sSub:SetWordWrap(false)
    sSub:SetText(L["NAV_SETTINGS_SUB"] or "Alerts & Preferences")
    sSub:SetTextColor(unpack(Theme.textSecondary))
    settingsBtn.subText = sSub

    local sIndicator = settingsBtn:CreateTexture(nil, "OVERLAY")
    sIndicator:SetSize(3, 30)
    sIndicator:SetPoint("LEFT", settingsBtn, "LEFT", 1, 0)
    sIndicator:SetColorTexture(unpack(Theme.accentGold))
    sIndicator:Hide()
    settingsBtn.activeIndicator = sIndicator

    settingsBtn:SetScript("OnClick", function()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
        self:SelectView("SETTINGS")
    end)
    self.navButtons["SETTINGS"] = settingsBtn

    -- Sidebar Mini Guild Level & Achievements Box (Above Mini Campaign Goal)
    local miniLevelBox = CreateFrame("Button", nil, sidebar)
    miniLevelBox:SetHeight(68)
    Theme:ApplyPanelStyle(miniLevelBox, Theme.bgCard, Theme.borderSubtle)
    f.miniLevelBox = miniLevelBox

    local mlHeader = miniLevelBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mlHeader:SetPoint("TOPLEFT", miniLevelBox, "TOPLEFT", 8, -6)
    mlHeader:SetText("|TInterface\\Icons\\INV_Shield_06:12:12:0:0|t |cffE5B842" .. (L["HEADER_GUILD_LEVEL"] or "GUILD LEVEL") .. "|r")
    f.miniLevelHeader = mlHeader

    local mlAchCount = miniLevelBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mlAchCount:SetPoint("TOPRIGHT", miniLevelBox, "TOPRIGHT", -8, -6)
    mlAchCount:SetText("|cff66CCFF0/0|r |cff8892A0Achs|r")
    f.miniAchCount = mlAchCount

    local mlTitle = miniLevelBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mlTitle:SetPoint("TOPLEFT", mlHeader, "BOTTOMLEFT", 0, -2)
    mlTitle:SetPoint("RIGHT", miniLevelBox, "RIGHT", -8, 0)
    mlTitle:SetJustifyH("LEFT")
    f.miniLevelTitle = mlTitle

    local mlBar = Widgets:CreateProgressBar(miniLevelBox, 173, 14)
    mlBar:SetPoint("BOTTOMLEFT", miniLevelBox, "BOTTOMLEFT", 8, 6)
    mlBar:SetPoint("BOTTOMRIGHT", miniLevelBox, "BOTTOMRIGHT", -8, 6)
    f.miniLevelBar = mlBar

    miniLevelBox:SetScript("OnEnter", function(b)
        Theme:ApplyPanelStyle(b, Theme.bgCardHover, Theme.borderSubtle)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffE5B842Guild Level & Achievements|r")
        local gdb = GLF:GetGuildDB()
        local gLevel = (gdb and gdb.achievements and gdb.achievements.cachedLevel) or 1
        local totalXP = (gdb and gdb.achievements and gdb.achievements.totalXP) or 0
        local doneCount = 0
        for _ in pairs(gdb and gdb.achievements and gdb.achievements.completed or {}) do
            doneCount = doneCount + 1
        end
        local totalAch = (GLF.Data and GLF.Data.Achievements and #GLF.Data.Achievements) or 45
        GameTooltip:AddLine(string.format("Current Guild Level: |cffFFFFFF%d|r", gLevel), 1, 1, 1)
        GameTooltip:AddLine(string.format("Completed Achievements: |cff66CCFF%d / %d|r", doneCount, totalAch), 1, 1, 1)
        GameTooltip:AddLine(string.format("Total Guild XP Earned: |cffFFD700%s XP|r", GLF:FormatNumber(totalXP)), 1, 1, 1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to view Guild Achievements, Leveling Perks & Badges.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    miniLevelBox:SetScript("OnLeave", function(b)
        Theme:ApplyPanelStyle(b, Theme.bgCard, Theme.borderSubtle)
        GameTooltip:Hide()
    end)
    miniLevelBox:SetScript("OnClick", function()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
        self:SelectView("ACHIEVEMENTS")
    end)

    -- Sidebar Mini Campaign Summary Box at Bottom (Pushed up above Settings button)
    local miniGoalBox = CreateFrame("Button", nil, sidebar)
    miniGoalBox:SetHeight(68)
    Theme:ApplyPanelStyle(miniGoalBox, Theme.bgCard, Theme.borderSubtle)

    local mgHeader = miniGoalBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mgHeader:SetPoint("TOPLEFT", miniGoalBox, "TOPLEFT", 8, -6)
    mgHeader:SetText("|TInterface\\Icons\\INV_Misc_Coin_02:12:12:0:0|t |cffE5B842" .. (L["HEADER_ACTIVE_GOAL"] or "ACTIVE GUILD GOAL") .. "|r")
    f.miniGoalHeader = mgHeader

    local mgTitle = miniGoalBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mgTitle:SetPoint("TOPLEFT", mgHeader, "BOTTOMLEFT", 0, -2)
    mgTitle:SetPoint("RIGHT", miniGoalBox, "RIGHT", -8, 0)
    mgTitle:SetJustifyH("LEFT")
    f.miniGoalTitle = mgTitle

    local mgBar = Widgets:CreateProgressBar(miniGoalBox, 173, 14)
    mgBar:SetPoint("BOTTOMLEFT", miniGoalBox, "BOTTOMLEFT", 8, 6)
    mgBar:SetPoint("BOTTOMRIGHT", miniGoalBox, "BOTTOMRIGHT", -8, 6)
    f.miniGoalBar = mgBar

    miniGoalBox:SetScript("OnEnter", function(b)
        Theme:ApplyPanelStyle(b, Theme.bgCardHover, Theme.borderSubtle)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffE5B842Active Guild Goal|r")
        GameTooltip:AddLine("Click to view the full Treasury & Campaign goal progress.", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end)
    miniGoalBox:SetScript("OnLeave", function(b)
        Theme:ApplyPanelStyle(b, Theme.bgCard, Theme.borderSubtle)
        GameTooltip:Hide()
    end)
    miniGoalBox:SetScript("OnClick", function()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
        self:SelectView("TREASURY")
    end)

    -- Dynamic Sidebar Auto-Responsive Layout (Protects against any vertical button collision)
    local function UpdateSidebarLayout()
        local h = sidebar:GetHeight() or 550
        local topOccupied = 6 + (#NAV_ITEMS * 41)
        local bottomElements = 50 -- settings button (38px) + bottom padding (was 88 with layerSyncBox)
        local avail = h - topOccupied - bottomElements

        if avail >= 126 then
            -- Full Mode: Both mini-boxes visible with full height & progress bars (grounded neatly at bottom)
            miniLevelBox:Show()
            miniGoalBox:Show()
            miniLevelBox:SetHeight(58)
            miniGoalBox:SetHeight(58)
            miniGoalBox:ClearAllPoints()
            miniGoalBox:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 50)
            miniGoalBox:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 50)
            miniLevelBox:ClearAllPoints()
            miniLevelBox:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 112)
            miniLevelBox:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 112)
            mlBar:Show()
            mgBar:Show()
            mlAchCount:Show()
            mlTitle:ClearAllPoints()
            mlTitle:SetPoint("TOPLEFT", mlHeader, "BOTTOMLEFT", 0, -2)
            mlTitle:SetPoint("RIGHT", miniLevelBox, "RIGHT", -8, 0)
            mgTitle:ClearAllPoints()
            mgTitle:SetPoint("TOPLEFT", mgHeader, "BOTTOMLEFT", 0, -2)
            mgTitle:SetPoint("RIGHT", miniGoalBox, "RIGHT", -8, 0)
        elseif avail >= 64 then
            -- Sleek Compact Mode: 28px slim cards (no progress bars, tooltips remain fully active)
            miniLevelBox:Show()
            miniGoalBox:Show()
            miniLevelBox:SetHeight(28)
            miniGoalBox:SetHeight(28)
            miniGoalBox:ClearAllPoints()
            miniGoalBox:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 50)
            miniGoalBox:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 50)
            miniLevelBox:ClearAllPoints()
            miniLevelBox:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 82)
            miniLevelBox:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 82)
            mlBar:Hide()
            mgBar:Hide()
            mlAchCount:Hide()
            mlTitle:ClearAllPoints()
            mlTitle:SetPoint("LEFT", mlHeader, "RIGHT", 6, 0)
            mlTitle:SetPoint("RIGHT", miniLevelBox, "RIGHT", -8, 0)
            mgTitle:ClearAllPoints()
            mgTitle:SetPoint("LEFT", mgHeader, "RIGHT", 6, 0)
            mgTitle:SetPoint("RIGHT", miniGoalBox, "RIGHT", -8, 0)
        else
            -- Very low height: Hide mini-boxes completely so navigation buttons NEVER overlap
            miniLevelBox:Hide()
            miniGoalBox:Hide()
        end
    end

    sidebar:SetScript("OnSizeChanged", UpdateSidebarLayout)
    UpdateSidebarLayout()

    -- ========================================================================
    -- Main Content Viewport (Flexibly anchored to fill resized window)
    -- ========================================================================
    local contentHost = CreateFrame("Frame", nil, f)
    contentHost:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 0, 0)
    contentHost:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    f.contentHost = contentHost

    self.mainFrame = f
    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(f)
    end
    if self.UpdateAllLocalizedTexts then
        self:UpdateAllLocalizedTexts()
    end
    if self.UpdateMajorUpdateLockOverlay then
        self:UpdateMajorUpdateLockOverlay()
    end
    return f
end

-- ============================================================================
-- Major Version Sunset Lock Overlay (v1.x -> v2.0.0+ Clean Non-Intrusive Gate)
-- Covers sidebar + content area inside MainFrame while keeping top-bar Close/Drag active
-- ============================================================================
function GLF.UI:UpdateMajorUpdateLockOverlay()
    if not self.mainFrame then return end
    local isLocked, targetVer = GLF.IsMajorUpdateLocked and GLF:IsMajorUpdateLocked()
    if not isLocked then
        if self.mainFrame.sunsetLockOverlay then
            self.mainFrame.sunsetLockOverlay:Hide()
        end
        return
    end

    targetVer = targetVer or "2.0.0"
    local L = GLF.L or {}
    local overlay = self.mainFrame.sunsetLockOverlay

    if not overlay then
        overlay = CreateFrame("Frame", nil, self.mainFrame)
        overlay:SetPoint("TOPLEFT", self.mainFrame, "TOPLEFT", 2, -62)
        overlay:SetPoint("BOTTOMRIGHT", self.mainFrame, "BOTTOMRIGHT", -2, 2)
        overlay:SetFrameLevel(self.mainFrame:GetFrameLevel() + 50)
        overlay:EnableMouse(true)

        local dim = overlay:CreateTexture(nil, "BACKGROUND")
        dim:SetAllPoints()
        dim:SetColorTexture(0.03, 0.04, 0.07, 0.94)

        local card = CreateFrame("Frame", nil, overlay)
        card:SetSize(460, 268)
        card:SetPoint("CENTER", overlay, "CENTER", 0, 6)
        Theme:ApplyPanelStyle(card, { 0.09, 0.11, 0.16, 0.98 }, Theme.borderGold)

        local topStripe = card:CreateTexture(nil, "ARTWORK")
        topStripe:SetHeight(3)
        topStripe:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
        topStripe:SetPoint("TOPRIGHT", card, "TOPRIGHT", -1, -1)
        topStripe:SetColorTexture(0.90, 0.72, 0.26, 0.95)

        local icon = card:CreateTexture(nil, "ARTWORK")
        icon:SetSize(42, 42)
        icon:SetPoint("TOP", card, "TOP", 0, -22)
        icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if card.CreateMaskTexture then
            local mask = card:CreateMaskTexture()
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(icon)
            icon:AddMaskTexture(mask)
        end

        local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOP", icon, "BOTTOM", 0, -10)
        title:SetTextColor(1.0, 0.84, 0.28)
        overlay.titleText = title

        local verBadge = CreateFrame("Frame", nil, card)
        verBadge:SetSize(320, 26)
        verBadge:SetPoint("TOP", title, "BOTTOM", 0, -10)
        Theme:ApplyPanelStyle(verBadge, { 0.05, 0.06, 0.10, 0.95 }, Theme.borderSubtle)

        local verText = verBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        verText:SetPoint("CENTER", verBadge, "CENTER", 0, 0)
        overlay.verText = verText

        local desc = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        desc:SetPoint("TOPLEFT", card, "TOPLEFT", 28, -142)
        desc:SetPoint("TOPRIGHT", card, "TOPRIGHT", -28, -142)
        desc:SetJustifyH("CENTER")
        desc:SetSpacing(3)
        desc:SetTextColor(0.86, 0.89, 0.94)
        overlay.descText = desc

        local hint = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -10)
        hint:SetPoint("TOPRIGHT", desc, "BOTTOMRIGHT", 0, -10)
        hint:SetJustifyH("CENTER")
        hint:SetSpacing(2)
        hint:SetTextColor(0.60, 0.67, 0.76)
        overlay.hintText = hint

        local closeBtn = Widgets:CreateButton(card, L["SUNSET_LOCK_CLOSE"] or "Close Window", 148, 30, function()
            if GLF.UI and GLF.UI.mainFrame then
                GLF.UI.mainFrame:Hide()
            end
        end)
        closeBtn:SetPoint("BOTTOM", card, "BOTTOM", 0, 16)
        overlay.closeBtn = closeBtn

        if Theme and Theme.ApplyFontToHierarchy then
            Theme:ApplyFontToHierarchy(overlay)
        end
        self.mainFrame.sunsetLockOverlay = overlay
    end

    overlay.titleText:SetText(L["SUNSET_LOCK_TITLE"] or "MAJOR UPDATE REQUIRED")
    overlay.verText:SetText(string.format(
        L["SUNSET_LOCK_VERSIONS"] or "Installed: |cffF56565v%s|r    ->    Required: |cff38D975v%s|r",
        tostring(GLF.version or "1.7.5"),
        tostring(targetVer)
    ))
    overlay.descText:SetText(string.format(
        L["SUNSET_LOCK_DESC"] or "Your guild has upgraded to Guild Ledger v%s with the new protocol. Older 1.x versions are paused to protect guild sync integrity.",
        tostring(targetVer)
    ))
    overlay.hintText:SetText(L["SUNSET_LOCK_HINT"] or "Please update Guild Ledger: Forever via CurseForge (or your addon manager) and reload your game to continue.")
    if overlay.closeBtn and overlay.closeBtn.SetText then
        overlay.closeBtn:SetText(L["SUNSET_LOCK_CLOSE"] or "Close Window")
    end

    overlay:Show()
end

function GLF.UI:EnsureViewCreated(viewId)
    local view = GLF.Views[viewId]
    if not view then return nil end

    if not view.frame and type(view.Create) == "function" then
        local ok, frameOrErr = pcall(view.Create, view, self.mainFrame.contentHost)
        if ok and frameOrErr then
            view.frame = frameOrErr
            Theme:ApplyPanelStyle(view.frame, Theme.bgMain, Theme.borderSubtle)
            if Theme and Theme.ApplyFontToHierarchy then
                Theme:ApplyFontToHierarchy(view.frame)
            end
            view.frame:Hide()
        else
            GLF:Print("UI View Create Error [" .. tostring(viewId) .. "]: " .. tostring(frameOrErr))
        end
    end
    return view
end

function GLF.UI:UpdateHeaderUpdateTab(newVersion)
    if not self.mainFrame or not self.mainFrame.updateTab then return end
    local ver = newVersion or GLF.latestKnownVersion
    if GLF.hasUpdateAvailable and ver then
        self.mainFrame.updateTab.tabText:SetText(string.format(
            "|TInterface\\Icons\\INV_Misc_Gift_01:13:13:0:0|t |cff38D975Update Available:|r |cffFFD700v%s|r |cff8892A0on CurseForge|r",
            ver
        ))
        local txtW = self.mainFrame.updateTab.tabText:GetStringWidth() or 220
        self.mainFrame.updateTab:SetWidth(math.max(220, txtW + 24))
        self.mainFrame.updateTab:Show()
    else
        self.mainFrame.updateTab:Hide()
    end
end

function GLF.UI:UpdateAllLocalizedTexts()
    local L = GLF.L
    if self.mainFrame then
        if self.navButtons then
            for _, item in ipairs(NAV_ITEMS) do
                local btn = self.navButtons[item.id]
                if btn then
                    if btn.titleText then
                        btn.titleText:SetText(L[item.titleKey] or item.title or "Tab")
                    end
                    if btn.subText then
                        if btn.isLocked then
                            local subText = (item.subKey and L[item.subKey]) or item.subtitle or "Locked"
                            btn.subText:SetText("|cffF56565[Locked]|r " .. subText)
                        else
                            btn.subText:SetText(L[item.subKey] or item.subtitle or "")
                        end
                    end
                end
            end

            local settingsBtn = self.navButtons["SETTINGS"]
            if settingsBtn then
                if settingsBtn.titleText then
                    settingsBtn.titleText:SetText(L["NAV_SETTINGS"] or "Settings")
                end
                if settingsBtn.subText then
                    settingsBtn.subText:SetText(L["NAV_SETTINGS_SUB"] or "Alerts & Preferences")
                end
            end
        end

        if self.mainFrame.miniLevelHeader then
            self.mainFrame.miniLevelHeader:SetText("|TInterface\\Icons\\INV_Shield_06:12:12:0:0|t |cffE5B842" .. (L["HEADER_GUILD_LEVEL"] or "GUILD LEVEL") .. "|r")
        end
        if self.mainFrame.miniGoalHeader then
            self.mainFrame.miniGoalHeader:SetText("|TInterface\\Icons\\INV_Misc_Coin_02:12:12:0:0|t |cffE5B842" .. (L["HEADER_ACTIVE_GOAL"] or "ACTIVE GUILD GOAL") .. "|r")
        end
    end

    -- Update all views that have created frames
    for _, view in pairs(GLF.Views or {}) do
        if view and view.frame then
            if type(view.UpdateLocaleTexts) == "function" then
                pcall(view.UpdateLocaleTexts, view)
            end
            if view.frame:IsShown() and type(view.Refresh) == "function" then
                pcall(view.Refresh, view)
            end
        end
    end
end

function GLF.UI:ApplyBadgeValue(badge, count)
    if not badge then return end
    count = tonumber(count) or 0
    if count > 0 then
        badge.numText:SetText(tostring(count))
        if Theme and Theme.ApplyFont then
            Theme:ApplyFont(badge.numText)
        end
        if count > 9 then
            badge:SetSize(24, 18)
            if badge.bg then
                badge.bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_pill_red.tga")
            end
        else
            badge:SetSize(18, 18)
            if badge.bg then
                badge.bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_circle_red.tga")
            end
        end
        badge:Show()
    else
        badge:Hide()
    end
end

function GLF.UI:UpdateSidebarBadges()
    -- 1. Work Orders
    local woCount = 0
    if GLF.Modules.WorkOrders and GLF.Modules.WorkOrders.GetOpenOrderCount then
        woCount = GLF.Modules.WorkOrders:GetOpenOrderCount()
    end
    self:ApplyBadgeValue(self.workOrdersBadge, woCount)

    -- 2. Group Finder (Active open dungeon parties + PvP listings + scheduled runs)
    local lfgCount = 0
    if GLF.Views and GLF.Views["DUNGEONS"] and GLF.Views["DUNGEONS"].GetUnseenCounts then
        local _, _, _, total = GLF.Views["DUNGEONS"]:GetUnseenCounts()
        lfgCount = total or 0
    else
        local dgCount = 0
        local pvpCount = 0
        local schedCount = 0

        if GLF.Modules.LFGManager then
            if GLF.Modules.LFGManager.GetActiveListings then
                local dgGroups = GLF.Modules.LFGManager:GetActiveListings()
                if dgGroups then
                    for _, g in ipairs(dgGroups) do
                        local count = g.memberCount or (g.members and #g.members) or 1
                        local isFull = (count >= 5) or (not g.needTank and not g.needHealer and not g.needDPS)
                        if not isFull then dgCount = dgCount + 1 end
                    end
                end
            end
            if GLF.Modules.LFGManager.GetActivePvPListings then
                local pvpGroups = GLF.Modules.LFGManager:GetActivePvPListings()
                if pvpGroups then
                    for _, g in ipairs(pvpGroups) do
                        local count = g.memberCount or (g.members and #g.members) or 1
                        local maxSize = g.maxSize or 10
                        local isFull = (count >= maxSize) or (not g.needTank and not g.needHealer and not g.needDPS)
                        if not isFull then pvpCount = pvpCount + 1 end
                    end
                end
            end
        end

        if GLF.Modules.ScheduledRunsManager and GLF.Modules.ScheduledRunsManager.GetActiveRuns then
            local schedList = GLF.Modules.ScheduledRunsManager:GetActiveRuns()
            local now = GetServerTime()
            if not now or now <= 0 then now = time() end
            if schedList then
                for _, run in ipairs(schedList) do
                    if not run.deleted and (run.startTime or 0) > now then
                        schedCount = schedCount + 1
                    end
                end
            end
        end

        lfgCount = dgCount + pvpCount + schedCount
    end
    self:ApplyBadgeValue(self.groupFinderBadge, lfgCount)

    -- 3. I Need Help (Active quest & elite help requests)
    local qhCount = 0
    if GLF.Modules.QuestHelpManager and GLF.Modules.QuestHelpManager.GetActiveRequests then
        local reqs = GLF.Modules.QuestHelpManager:GetActiveRequests()
        qhCount = (reqs and #reqs) or 0
    end
    self:ApplyBadgeValue(self.questHelpBadge, qhCount)
end

function GLF.UI:UpdateSidebarLayerWidget()
    -- Disabled: Blizzard restricted targeted layering addons on WoW: Forever
end

function GLF.UI:UpdateWorkOrdersBadge()
    self:UpdateSidebarBadges()
end

function GLF.UI:UpdateHeaderStatus()
    if not self.mainFrame or not self.mainFrame:IsShown() then return end
    if self._isUpdatingHeader then return end
    self._isUpdatingHeader = true
    self:UpdateHeaderUpdateTab()
    self:UpdateSidebarBadges()
    self:UpdateSidebarLayerWidget()
    local gdb = GLF:GetGuildDB()
    local guildName = GetGuildInfo("player") or "Local / Testing Guild"

    local roleCode, rankTitle, isDev = GLF:GetPlayerGuildRole()
    local roleTag
    if isDev or (GLF.IsMasterDeveloper and GLF:IsMasterDeveloper()) then
        if rankTitle and rankTitle ~= "" and rankTitle ~= "Developer" and rankTitle ~= "Developer (Guild Master)" and rankTitle ~= "Local Guild Master" then
            roleTag = string.format("|cff66CCFF[Developer]|r |cffA0AEC0(%s)|r", rankTitle)
        else
            roleTag = "|cff66CCFF[Developer]|r"
        end
    elseif roleCode == "GM" then
        roleTag = string.format("|cffFFD700[Guild Master: %s]|r", rankTitle)
    elseif roleCode == "OFFICER" then
        roleTag = string.format("|cffE5B842[Officer: %s]|r", rankTitle)
    else
        roleTag = string.format("|cff8892A0[%s]|r", rankTitle)
    end
    local gLevel = (gdb and gdb.achievements and gdb.achievements.cachedLevel) or 1
    local rKey, rName = GLF:GetRuleset()
    local rColor = "66CCFF"
    if rKey == "PvP" then rColor = "F56565"
    elseif rKey == "RP" then rColor = "ED8936"
    elseif rKey == "RP-PvP" then rColor = "9F7AEA"
    end
    local rulesetTag = string.format("|cff%s[%s]|r", rColor, rName)
    self.mainFrame.guildBadge:SetText(string.format("<|cffFFFFFF%s|r> |cffFFD700[Level %d]|r %s %s", guildName, gLevel, rulesetTag, roleTag))

    local onlineMembers = GLF:GetOnlineGuildMembers()
    local onlineCount = #onlineMembers
    local addonCount = 0
    local addonUsers = {}
    local myShort = GLF:GetPlayerShortName()

    for _, m in ipairs(onlineMembers) do
        local mName = m.name or (m.fullName and GLF:ShortName(m.fullName))
        if mName then
            local isMe = GLF:IsSamePlayer(mName, myShort)
            if isMe or GLF:IsAddonUser(mName, true) or (m.fullName and GLF:IsAddonUser(m.fullName, true)) then
                addonCount = addonCount + 1
                local display = Theme:ColorizeClass(mName, m.class)
                if isMe then
                    display = display .. " |cff8892A0(You)|r"
                end
                table.insert(addonUsers, display)
            end
        end
    end

    if IsInGuild() and addonCount == 0 and myShort then
        addonCount = 1
        local _, myClass = UnitClass("player")
        table.insert(addonUsers, Theme:ColorizeClass(myShort, myClass) .. " |cff8892A0(You)|r")
    end

    local syncAge = GLF:FormatRelativeTime(gdb.syncState.lastSyncTimestamp)

    self.lastOnlineCount = onlineCount
    self.lastAddonCount = addonCount
    self.lastAddonUserNames = addonUsers
    self.lastSyncAge = syncAge

    self.mainFrame.syncStatusText:SetText(string.format(
        "|cff38D975[Online: %d]|r | |cffFFD700[Addon: %d]|r | Sync: %s",
        onlineCount, addonCount, syncAge
    ))
    if self.mainFrame.syncStatusBtn then
        self.mainFrame.syncStatusBtn:SetWidth(self.mainFrame.syncStatusText:GetStringWidth() + 10)
    end

    if self.mainFrame.devBtn then
        local isDevLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("GuildLedger_DevSuite"))
            or (IsAddOnLoaded and IsAddOnLoaded("GuildLedger_DevSuite"))
        if isDevLoaded and GLF.IsMasterDeveloper and GLF:IsMasterDeveloper() then
            self.mainFrame.devBtn:Show()
        else
            self.mainFrame.devBtn:Hide()
        end
    end

    if GLF.Modules.DonateManager then
        local ok, summary = pcall(GLF.Modules.DonateManager.GetLeaderboardAndSummary, GLF.Modules.DonateManager, "CAMPAIGN")
        if ok and summary then
            if summary.hasActiveGoal then
                self.mainFrame.miniGoalTitle:SetText(summary.campaign and summary.campaign.title or "Guild Goal")
                self.mainFrame.miniGoalBar:SetProgress(
                    summary.progressPercent,
                    string.format("%s / %s", GLF:FormatMoney(summary.collectedCopper, true), GLF:FormatMoney(summary.goalCopper, true))
                )
            else
                self.mainFrame.miniGoalTitle:SetText(L["HEADER_NO_ACTIVE_GOAL"] or "No Active Goal")
                self.mainFrame.miniGoalBar:SetProgress(0, "-")
            end
        end
    end

    if GLF.Modules.AchievementManager and self.mainFrame.miniLevelBox then
        local AM = GLF.Modules.AchievementManager
        local level, inLevel, needed, pct, totalXP = AM:RecalculateGuildXP()
        local tier = GLF.Data and GLF.Data.GetTierForLevel and GLF.Data.GetTierForLevel(level)
        local tierTitle = (tier and tier.title) or "Guild"

        self.mainFrame.miniLevelTitle:SetText(string.format("|cffFFFFFFLevel %d|r |cff8892A0(%s)|r", level, tierTitle))

        local gdb = GLF:GetGuildDB()
        local doneCount = 0
        for _ in pairs(gdb and gdb.achievements and gdb.achievements.completed or {}) do
            doneCount = doneCount + 1
        end
        local totalAch = (GLF.Data and GLF.Data.Achievements and #GLF.Data.Achievements) or 45
        self.mainFrame.miniAchCount:SetText(string.format("|cff66CCFF%d/%d|r |cff8892A0Achs|r", doneCount, totalAch))

        if level >= (GLF.Data and GLF.Data.MAX_GUILD_LEVEL or 25) then
            self.mainFrame.miniLevelBar:SetProgress(100, "|cffFFD700MAX LEVEL|r")
        else
            local inLevelStr = GLF:FormatNumber(inLevel)
            local neededStr = GLF:FormatNumber(needed)
            local barLabel = string.format("%s / %s XP (%d%%)", inLevelStr, neededStr, math.floor(pct * 100))
            self.mainFrame.miniLevelBar:SetProgress(pct * 100, barLabel)
        end
    end

    self._isUpdatingHeader = false
end

function GLF.UI:SelectView(viewId)
    if not self.mainFrame then self:CreateMainFrame() end
    Widgets:CloseActiveDropdown()
    self.activeViewId = viewId

    for id, btn in pairs(self.navButtons) do
        if btn.isLocked then
            Theme:ApplyPanelStyle(btn, { 0.08, 0.09, 0.12, 0.70 }, Theme.borderSubtle)
            if btn.titleText then btn.titleText:SetTextColor(0.5, 0.5, 0.5, 0.8) end
            if btn.activeIndicator then btn.activeIndicator:Hide() end
        elseif id == viewId then
            Theme:ApplyPanelStyle(btn, { 0.16, 0.19, 0.25, 0.98 }, { 0.38, 0.32, 0.18, 0.85 })
            if btn.titleText then btn.titleText:SetTextColor(unpack(Theme.accentGold)) end
            if btn.activeIndicator then btn.activeIndicator:Show() end
        else
            Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
            if btn.titleText then btn.titleText:SetTextColor(unpack(Theme.textPrimary)) end
            if btn.activeIndicator then btn.activeIndicator:Hide() end
        end
    end

    for id, view in pairs(GLF.Views) do
        if view.frame and id ~= viewId then
            view.frame:Hide()
        end
    end

    local targetView = self:EnsureViewCreated(viewId)
    if targetView and targetView.frame then
        targetView.frame:Show()
        targetView.frame:Raise()
        if type(targetView.Refresh) == "function" then
            local ok, err = pcall(targetView.Refresh, targetView)
            if not ok then
                GLF:Print("UI View Refresh Error [" .. tostring(viewId) .. "]: " .. tostring(err))
            end
        end
    end
end

function GLF.UI:OpenView(viewId)
    if not self.mainFrame then
        self:CreateMainFrame()
    end
    self.mainFrame:Show()
    self.mainFrame:Raise()
    self:SelectView(viewId or "TREASURY")
    if self.UpdateMajorUpdateLockOverlay then
        self:UpdateMajorUpdateLockOverlay()
    end
end

function GLF.UI:ToggleMainWindow(defaultView)
    if not IsInGuild() then
        self:ShowGuildRequiredPopup()
        return
    end

    local myShort = GLF:GetPlayerShortName()
    if GLF.db and GLF.db.charSetupDone and not GLF.db.charSetupDone[myShort] then
        self:ShowOnboardingWizard(false)
        return
    end

    if not self.mainFrame then
        self:CreateMainFrame()
    end

    if self.mainFrame:IsShown() then
        if defaultView and self.activeViewId ~= defaultView then
            self:SelectView(defaultView)
        else
            self.mainFrame:Hide()
        end
    else
        self.mainFrame:Show()
        self:SelectView(defaultView or self.activeViewId or "TREASURY")
        if self.UpdateMajorUpdateLockOverlay then
            self:UpdateMajorUpdateLockOverlay()
        end
    end
end

-- ============================================================================
-- High-Visibility Draggable Minimap Button (Works with Square & Round Minimaps)
-- ============================================================================
function GLF.UI:CreateMinimapButton()
    if self.minimapBtn then return end

    local parentFrame = Minimap or UIParent
    local btn = CreateFrame("Button", "GuildLedgerForeverMinimapButton", parentFrame)
    btn:SetSize(32, 32)
    btn:SetFrameStrata("HIGH")
    btn:SetFrameLevel(25)
    btn:SetToplevel(true)

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", btn, "TOPLEFT", 7, -5)
    bg:SetTexture(136467) -- Circular Interface\Minimap\UI-Minimap-Background (no square corners!)

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetSize(18, 18)
    tex:SetPoint("CENTER", btn, "CENTER", 0, 1)
    tex:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if btn.CreateMaskTexture then
        local mask = btn:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(tex)
        tex:AddMaskTexture(mask)
    end

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    local function UpdatePosition()
        local angle = math.rad((GLF.db and GLF.db.settings and GLF.db.settings.minimapAngle) or 205)
        local radius = 80
        if Minimap and Minimap:GetWidth() and Minimap:GetWidth() > 50 then
            radius = (Minimap:GetWidth() / 2) + 8
        end
        local x = math.cos(angle) * radius
        local y = math.sin(angle) * radius
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", parentFrame, "CENTER", x, y)
    end

    btn:RegisterForClicks("AnyUp")
    btn:RegisterForDrag("LeftButton")

    local function StopMinimapDrag(selfBtn)
        selfBtn.isDragging = false
        selfBtn:SetScript("OnUpdate", nil)
    end

    btn:SetScript("OnDragStart", function(selfBtn)
        selfBtn.isDragging = true
        selfBtn:SetScript("OnUpdate", function(sb)
            if not sb.isDragging or (IsMouseButtonDown and not IsMouseButtonDown("LeftButton")) then
                StopMinimapDrag(sb)
                return
            end
            local mx, my = parentFrame:GetCenter()
            if not mx or not my then return end
            local px, py = GetCursorPosition()
            local scale = parentFrame:GetEffectiveScale() or 1
            px, py = px / scale, py / scale
            if GLF.db and GLF.db.settings then
                GLF.db.settings.minimapAngle = math.deg(math.atan2(py - my, px - mx)) % 360
            end
            UpdatePosition()
        end)
    end)
    btn:SetScript("OnDragStop", StopMinimapDrag)
    btn:SetScript("OnMouseUp", StopMinimapDrag)
    btn:SetScript("OnHide", StopMinimapDrag)
    btn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            GLF.UI:ToggleMainWindow("DUNGEONS")
        else
            GLF.UI:ToggleMainWindow()
        end
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(string.format("|cffE5B842Guild Ledger: Forever|r |cff38D975v%s|r", GLF.version or "1.1.0"))
        GameTooltip:AddLine("|cffFFFFFFLeft-Click:|r Open / Close Guild Ledger", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("|cffFFFFFFRight-Click:|r Open Guild Dungeon Finder", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("|cff8892A0Drag with Left-Click to move around Minimap|r", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    UpdatePosition()
    btn:Show()
    self.minimapBtn = btn
end

-- ============================================================================
-- Communities Tab (Disabled to prevent Blizzard UI Taint)
-- ============================================================================
function GLF.UI:AttachCommunitiesSideTab()
    -- Intentionally disabled on WoW: Forever 16001 to prevent Blizzard CommunitiesFrame Action Blocked / Taint errors.
    -- The addon is fully accessible via Minimap Button, /glf slash commands, and hotkeys.
    return
end

-- ============================================================================
-- Chat Rank Badge Integration (GM, Officer, Member Crests)
-- Uses the official Blizzard ChatFrame_AddMessageEventFilter API (100% Taint-Free!)
-- Never modifies ChatFrame objects or AddMessage methods directly, preventing
-- any protected table iteration errors ("attempt to iterate a table that cannot be accessed while tainted").
-- ============================================================================

local CHAT_EVENTS_TO_FILTER = {
    "CHAT_MSG_GUILD",
    "CHAT_MSG_OFFICER",
}

local function GLF_ChatBadgeEventFilter(frame, event, msg, author, ...)
    if not GLF.db or not GLF.db.settings or GLF.db.settings.chatBadgeEnabled == false then
        return false, msg, author, ...
    end
    if not author or author == "" or not msg or type(msg) ~= "string" or msg == "" then
        return false, msg, author, ...
    end

    local short = GLF:ShortName(author)
    local badge = GLF.GetCachedChatBadge and GLF:GetCachedChatBadge(short)
    if badge then
        -- Avoid duplicating badge if message was already filtered
        if not string.find(msg, "achievement_pvp_", 1, true)
            and not string.find(msg, "inv_misc_summerfest_brazierblue", 1, true)
            and not string.find(msg, "INV_Shield_04", 1, true) then
            msg = badge .. msg
        end
    end

    return false, msg, author, ...
end

function GLF.UI:InitChatBadges()
    if self.chatBadgesInitialized then return end
    self.chatBadgesInitialized = true

    -- Register 100% taint-free Blizzard Chat Event Filters
    if ChatFrame_AddMessageEventFilter then
        for _, ev in ipairs(CHAT_EVENTS_TO_FILTER) do
            ChatFrame_AddMessageEventFilter(ev, GLF_ChatBadgeEventFilter)
        end
    end

    -- Seed known addon user for current player
    local myShort = GLF:GetPlayerShortName()
    if myShort then
        GLF:RegisterAddonUser(myShort)
    end

    if GLF.RebuildChatBadgeCache then
        GLF:RebuildChatBadgeCache()
    end
end

function GLF.UI:Init()
    self:CreateMinimapButton()
    self:InitChatBadges()

    GLF:On("GLF_LOCALE_CHANGED", function()
        if GLF.UI and GLF.UI.UpdateAllLocalizedTexts then
            GLF.UI:UpdateAllLocalizedTexts()
        end
    end)

    SLASH_GUILDLEDGERFOREVER1 = "/glf"
    SLASH_GUILDLEDGERFOREVER2 = "/guildledger"
    SlashCmdList["GUILDLEDGERFOREVER"] = function(msg)
        local cmd, rest = string.match(msg or "", "^%s*(%S+)%s*(.-)%s*$")
        cmd = string.lower(cmd or "")
        if cmd == "missingloc" or cmd == "loc" or cmd == "locale" then
            local missing = GLF.GetMissingLocales and GLF:GetMissingLocales("huHU") or {}
            GLF:Print(string.format("|cffE5B842[i18n Locale Check]|r Active: |cff66CCFF%s|r | Missing huHU keys: |cff%s%d|r",
                GLF:GetLocale(), (#missing == 0 and "38D975" or "F56565"), #missing))
            if #missing > 0 then
                for idx, k in ipairs(missing) do
                    if idx <= 15 then
                        DEFAULT_CHAT_FRAME:AddMessage(string.format("  |cffF56565[Missing]|r %s", k))
                    end
                end
                if #missing > 15 then
                    DEFAULT_CHAT_FRAME:AddMessage(string.format("  ... and %d more keys.", #missing - 15))
                end
            else
                DEFAULT_CHAT_FRAME:AddMessage("  |cff38D975All master enUS keys are translated in huHU!|r")
            end
            return
        elseif cmd == "icon" or cmd == "icons" or cmd == "testicon" then
            if rest and rest ~= "" then
                GLF:Print("|cffFFD700--- Icon Elönézet Teszt ---|r")
                for iconName in string.gmatch(rest, "[^%s,]+") do
                    local clean = string.gsub(iconName, "^[iI]nterface\\[iI]cons\\", "")
                    clean = string.gsub(clean, "%.blp$", "")
                    DEFAULT_CHAT_FRAME:AddMessage(string.format("  |TInterface\\Icons\\%s:24:24:0:0|t  |cff00FFB0%s|r", clean, clean))
                end
            else
                GLF:Print("Használat: |cff00FFB0/glf icon <icon1> [icon2] ...|r (pl: |cffFFFFFF/glf icon inv_banner_01 inv_banner_02|r)")
            end
            return
        elseif cmd == "update" or cmd == "testupdate" then
            local testVer = (rest and rest ~= "") and strtrim(rest) or "1.7.4"
            GLF.hasUpdateAvailable = true
            GLF.latestKnownVersion = testVer
            if GLF.UI and GLF.UI.UpdateHeaderUpdateTab then
                GLF.UI:UpdateHeaderUpdateTab(testVer)
            end
            GLF:Print(string.format("|cff38D975[Test Update]|r Simulating newer version |cffFFD700v%s|r! Header tab updated.", testVer))
            if GLF.UI.mainFrame and not GLF.UI.mainFrame:IsShown() then
                GLF.UI.mainFrame:Show()
            end
            return
        elseif cmd == "dump" or cmd == "dumproster" then
            if GLF.DumpRosterSnapshot then
                GLF:DumpRosterSnapshot()
            elseif GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.DumpRosterSnapshot then
                GLF.Modules.DevSimulator:DumpRosterSnapshot()
            end
            return
        elseif cmd == "mem" or cmd == "memory" or cmd == "ram" then
            if GLF.Modules and GLF.Modules.DevSimulator then
                local isGC = (rest and string.lower(strtrim(rest)) == "gc")
                GLF.Modules.DevSimulator:PrintMemoryUsage(isGC)
            end
            return
        elseif cmd == "sim" then
            if GLF.Modules and GLF.Modules.DevSimulator then
                GLF.Modules.DevSimulator:HandleCommand(rest)
            end
            return
        elseif cmd == "testach" or (cmd == "test" and string.lower(strtrim(rest)) == "ach") then
            if GLF.Modules.AchievementManager and GLF.Modules.AchievementManager.ShowAchievementToast then
                GLF.Modules.AchievementManager:ShowAchievementToast({
                    id = "ACH_D_RFK",
                    title = "Razorfen Kraul: Guild Run",
                    description = "Defeat Charlga Razorflank in Razorfen Kraul with a guild group.",
                    xp = 1000,
                    icon = "Interface\\Icons\\INV_Misc_Bone_04",
                }, (GLF.GetPlayerShortName and GLF:GetPlayerShortName()) or "Guild Team")
            end
            return
        elseif cmd == "testp2" then
            if not (GLF.Codec and GLF.Codec.CompressPayload and GLF.Codec.DecompressPayload) then
                GLF:Print("|cffF56565[P2 Test]|r Codec.CompressPayload not loaded!")
                return
            end
            local sample = "ver=1.7.5;prof=Blacksmithing:300;recipes="
            for i = 1, 35 do
                sample = sample .. string.format("Arcanite Reaper #%d,Thorium Helm #%d,", i, i)
            end
            local encoded, wasComp = GLF.Codec.CompressPayload(sample)
            local decoded, hadMarker = GLF.Codec.DecompressPayload(encoded)
            local exact = (decoded == sample)
            local pct = math.floor((1 - (#encoded / math.max(1, #sample))) * 100 + 0.5)
            local dedup1 = GLF.SyncEngine and GLF.SyncEngine._IsDuplicatePayload and GLF.SyncEngine._IsDuplicatePayload("TestPeer", "PROF", sample)
            local dedup2 = GLF.SyncEngine and GLF.SyncEngine._IsDuplicatePayload and GLF.SyncEngine._IsDuplicatePayload("TestPeer", "PROF", sample)
            GLF:Print(string.format("|cff66CCFF[GLF2 Dual-Stack Test]|r Raw: %d B -> Encoded: %d B (%s, %d%% saved) | RoundTrip: %s | Dedup: %s -> %s",
                #sample, #encoded, wasComp and "~Z compressed" or "~R raw", pct,
                exact and "|cff38D975PASS|r" or "|cffF56565FAIL|r",
                tostring(dedup1), (dedup2 == true) and "|cff38D975BLOCKED|r" or "|cffF56565FAIL|r"))
            return
        elseif cmd == "teststate" then
            if not (GLF.SyncEngine and GLF.SyncEngine.EncodeMap) then
                GLF:Print("|cffF56565[STATE Test]|r SyncEngine not loaded!")
                return
            end
            local gdb = GLF:GetGuildDB()
            if not gdb then
                GLF:Print("|cffF56565[STATE Test]|r No Guild DB loaded!")
                return
            end
            local MAX_CHUNK = 230
            local function MeasureState(label, mapTbl)
                local rawWire = GLF.SyncEngine:EncodeMap(mapTbl)
                local rawFull = "STATE|" .. rawWire
                local rawChunks = math.max(1, math.ceil(#rawFull / MAX_CHUNK))
                local rawColor = (rawChunks == 1) and "|cff38D975" or "|cffF56565"

                local p2Str = "N/A"
                if GLF.Codec and GLF.Codec.CompressPayload then
                    local enc, wasComp = GLF.Codec.CompressPayload(rawWire)
                    local p2Full = "STATE|" .. enc
                    local p2Chunks = math.max(1, math.ceil(#p2Full / MAX_CHUNK))
                    local p2Color = (p2Chunks == 1) and "|cff38D975" or "|cffF56565"
                    local wireMax = math.min(#p2Full, MAX_CHUNK) + 11 -- "abcdef|1|1|" = 11 B header
                    p2Str = string.format("%s%d/%d B (%d ch, %s, frame=%d/255 B)|r",
                        p2Color, #p2Full, MAX_CHUNK, p2Chunks, wasComp and "~Z" or "~R", wireMax)
                end
                GLF:Print(string.format("|cff66CCFF[STATE %s]|r GLF16: %s%d/%d B (%d ch)|r | GLF2: %s",
                    label, rawColor, #rawFull, MAX_CHUNK, rawChunks, p2Str))
            end

            local baseMap = {
                ver = GLF.version or "1.7.5",
                txTime = gdb.syncState.lastLedgerTxTime or 0,
                txCount = gdb.syncState.ledgerCount or 0,
                bankBal = gdb.treasury.bankBalanceCopper or 0,
                bankBalTs = gdb.treasury.bankBalanceUpdatedAt or 0,
                campRev = gdb.treasury.activeCampaign.updatedAt or 0,
                raidsRev = gdb.syncState.raidsRev or 0,
                profRev = gdb.syncState.professionsRev or 0,
                ordRev = gdb.syncState.ordersRev or 0,
                altsRev = gdb.syncState.altsRev or 0,
                achRev = (gdb.achievements and gdb.achievements.rev) or 0,
                badgesRev = (gdb.settings and gdb.settings.rankBadgesRev) or 0,
                layer = (GLF.Modules.LayerManager and GLF.Modules.LayerManager:GetCurrentLayer()) or 1,
                shard = (GLF.Modules.LayerManager and GLF.Modules.LayerManager:GetCurrentShard()) or nil,
                zone = (GetRealZoneText and GetRealZoneText()) or "",
                reason = "HEARTBEAT",
            }
            MeasureState("Live (polRev=0)", baseMap)

            local withPol = {}
            for k, v in pairs(baseMap) do withPol[k] = v end
            withPol.pol = "42:a3f9c1"
            MeasureState("Live + pol", withPol)

            -- Realistic worst-case: all distinct random-looking 10-digit timestamps (hardest for deflate)
            local worstCase = {
                ver = "1.7.5",
                txTime = 1796231051,
                txCount = 12543,
                bankBal = 987654321,
                bankBalTs = 1795842917,
                campRev = 1794108362,
                raidsRev = 1793927481,
                profRev = 1792651094,
                ordRev = 1791483726,
                altsRev = 1790376258,
                achRev = 1789541839,
                badgesRev = 1788294613,
                layer = 4,
                shard = 12,
                zone = "Eastern Plaguelands",
                reason = "LOGIN_JITTERED",
                pol = "999:a3f9c1",
            }
            MeasureState("Worst-Case (distinct TS) + pol", worstCase)
            return
        elseif cmd == "testpolicy" then
            local PM = GLF.PolicyManager
            if not PM then
                GLF:Print("|cffF56565[Policy Test]|r PolicyManager not loaded!")
                return
            end
            local sample = {
                rev = 7,
                updatedAt = GetServerTime and GetServerTime() or 1796231051,
                updatedBy = "GuildMaster",
                hash = "",
                rankMasks = {
                    [0] = PM.ALL_PERMS_MASK,
                    [1] = PM.DEFAULT_OFFICER_MASK,
                    [2] = PM.DEFAULT_MEMBER_MASK,
                },
                userAllow = { ["trustedmember"] = PM.PERMS.CAMP_SET },
                userDeny  = { ["trollguy"] = PM.PERMS.WORDER_POST + PM.PERMS.LFG_POST },
            }
            local wire = PM:SerializePolicy(sample)
            local decoded, err = PM:DeserializePolicy(wire)
            local okRoundTrip = (decoded ~= nil and decoded.rev == 7 and decoded.hash == sample.hash)

            -- Tamper test: modify bitmask without updating hash -> must be rejected!
            local tamperedWire = string.gsub(wire, "rev=7", "rev=8")
            local _, tamperErr = PM:DeserializePolicy(tamperedWire)
            local okTamperBlocked = (tamperErr == "hash_mismatch")

            -- Unauthorized non-officer relay without quorum -> must be rejected!
            local appliedUnauth, unauthErr = PM:ApplyIncomingPolicy(wire, "FakeTrollPlayer999", false)
            local okUnauthBlocked = (not appliedUnauth and unauthErr == "unauthorized")

            -- Compressed size on GLF2
            local enc, wasComp = GLF.Codec and GLF.Codec.CompressPayload and GLF.Codec.CompressPayload(wire)
            local encLen = enc and (#("POLICY|" .. enc)) or #wire

            GLF:Print(string.format(
                "|cff66CCFF[RBAC Policy Test]|r RoundTrip: %s (hash=%s) | Tamper: %s | UnauthRelay: %s | GLF2: %d B (%s)",
                okRoundTrip and "|cff38D975PASS|r" or ("|cffF56565FAIL:" .. tostring(err) .. "|r"),
                tostring(sample.hash),
                okTamperBlocked and "|cff38D975BLOCKED|r" or "|cffF56565FAIL|r",
                okUnauthBlocked and "|cff38D975BLOCKED|r" or "|cffF56565FAIL|r",
                encLen, wasComp and "~Z" or "~R"
            ))
            return
        elseif cmd == "testsunset" then
            GLF._sunsetPreviewMode = not GLF._sunsetPreviewMode
            if GLF.UI then
                if GLF._sunsetPreviewMode and (not GLF.UI.mainFrame or not GLF.UI.mainFrame:IsShown()) then
                    GLF.UI:ToggleMainWindow()
                end
                if GLF.UI.UpdateMajorUpdateLockOverlay then
                    GLF.UI:UpdateMajorUpdateLockOverlay()
                end
            end
            GLF:Print(GLF._sunsetPreviewMode
                and "|cffFFD700[Sunset Preview]|r v2.0.0 Lock Overlay |cff38D975ON|r (futtasd újra: |cff66CCFF/glf testsunset|r a kikapcsoláshoz)"
                or "|cffFFD700[Sunset Preview]|r v2.0.0 Lock Overlay |cff8892A0OFF|r")
            return
        elseif cmd == "testapi" then
            local api = _G.GuildLedgerAPI
            if not api then
                GLF:Print("|cffF56565[PublicAPI Test]|r _G.GuildLedgerAPI not loaded!")
                return
            end
            local me = GLF:GetPlayerShortName()
            local lvl, _, _, _, totalXP, tier = api:GetGuildLevel()
            local layer = api:GetCurrentLayer()
            local role = api:GetMemberRole(me)
            local canCamp = api:HasPermission(me, "CAMP_SET")
            local alts = api:GetAlts(me)
            local cbBlocked = not api:RegisterCallback("INTERNAL_SECRET_EVENT", function() end)
            GLF:Print(string.format(
                "|cff66CCFF[PublicAPI v%d]|r Addon: v%s | Role: %s | CAMP_SET: %s | Guild Lv.%d (%s, %d XP) | Layer: %d | Alts: %d | Allowlist: %s",
                api:GetAPIVersion(), tostring(api:GetVersion()), tostring(role),
                tostring(canCamp), lvl, tostring(tier), totalXP, layer, #alts,
                cbBlocked and "|cff38D975PASS|r" or "|cffF56565FAIL|r"
            ))
            return
        elseif cmd == "talentdebug" or cmd == "debugtalent" then
            GLF:Print("--- Real Engine API Dump (Traits & TreeIDs) ---")
            local _, _, classID = UnitClass("player")
            
            -- 1. Test GetTalentTreeIDsByClassID and GetCurrentTalentTreeID
            if GetTalentTreeIDsByClassID then
                local ok, res = pcall(GetTalentTreeIDsByClassID, classID)
                GLF:Print("GetTalentTreeIDsByClassID: ok=" .. tostring(ok) .. " val=" .. tostring(res) .. " (type=" .. type(res) .. ")")
                if ok and type(res) == "table" then
                    for k, v in pairs(res) do
                        GLF:Print("  TreeID[" .. tostring(k) .. "]=" .. tostring(v))
                    end
                end
            else
                GLF:Print("GetTalentTreeIDsByClassID: nil")
            end
            if GetCurrentTalentTreeID then
                local ok, res = pcall(GetCurrentTalentTreeID)
                GLF:Print("GetCurrentTalentTreeID: ok=" .. tostring(ok) .. " val=" .. tostring(res))
            end

            -- 2. Test C_ClassTalents & C_Traits (LibSpecialization Forever pattern)
            if C_ClassTalents and C_Traits then
                local activeCfgID = nil
                if C_ClassTalents.GetActiveConfigID then
                    local ok, val = pcall(C_ClassTalents.GetActiveConfigID)
                    if ok and val then activeCfgID = val end
                end
                GLF:Print("C_ClassTalents: ActiveCfg=" .. tostring(activeCfgID))

                local cfgID = activeCfgID
                local activeTree = nil
                if cfgID and C_Traits.GetConfigInfo then
                    local ok, cfgInfo = pcall(C_Traits.GetConfigInfo, cfgID)
                    if ok and cfgInfo and cfgInfo.treeIDs and #cfgInfo.treeIDs > 0 then
                        activeTree = cfgInfo.treeIDs[1]
                        GLF:Print("Active TreeID from config: " .. tostring(activeTree))
                    end
                end

                if activeTree and C_Traits.GetGroupDisplayInfoByTreeID then
                    local ok, groups = pcall(C_Traits.GetGroupDisplayInfoByTreeID, activeTree)
                    GLF:Print("Tree Groups count: " .. tostring(ok and groups and #groups or "nil"))
                    if ok and groups then
                        for i, g in ipairs(groups) do
                            local gid = g.groupID or g.id or g[1]
                            local gName = g.name or g.title or "nil"
                            local gIcon = g.icon or g.iconFileID or "nil"
                            local curInfo = C_Traits.GetGroupCurrencyInfo and C_Traits.GetGroupCurrencyInfo(cfgID, { gid })
                            local spent = curInfo and curInfo[1] and curInfo[1].currencyInfos and curInfo[1].currencyInfos[1] and curInfo[1].currencyInfos[1].spent or 0
                            GLF:Print(string.format("  Group #%d [ID=%s, Name=%s, Icon=%s]: spent=%s pts", i, tostring(gid), tostring(gName), tostring(gIcon), tostring(spent)))
                        end
                    end
                end

                if activeTree and C_Traits.GetTreeNodes then
                    local ok, nodes = pcall(C_Traits.GetTreeNodes, activeTree)
                    GLF:Print("TreeNodes total count: " .. tostring(ok and nodes and #nodes or 0))
                    if ok and nodes and #nodes > 0 and cfgID then
                        local spentCount = 0
                        local sampleNode = nil
                        for _, nID in ipairs(nodes) do
                            local nInfo = C_Traits.GetNodeInfo(cfgID, nID)
                            if nInfo then
                                local r = nInfo.activeRank or nInfo.currentRank or 0
                                if r > 0 then
                                    spentCount = spentCount + r
                                    if not sampleNode then
                                        local keys = {}
                                        for k, v in pairs(nInfo) do
                                            table.insert(keys, tostring(k) .. "=" .. tostring(type(v) == "table" and "table" or v))
                                        end
                                        sampleNode = table.concat(keys, ", ")
                                    end
                                end
                            end
                        end
                        -- Dump all nodes coordinates and names
                        GLF:Print("--- 52 TreeNodes Grid Map ---")
                        for idx, nID in ipairs(nodes) do
                            local nInfo = C_Traits.GetNodeInfo(cfgID, nID)
                            if nInfo then
                                local r = nInfo.activeRank or nInfo.currentRank or 0
                                local maxR = nInfo.maxRanks or 0
                                local eID = (nInfo.activeEntry and nInfo.activeEntry.entryID) or (nInfo.entryIDs and nInfo.entryIDs[1])
                                local eInfo = eID and C_Traits.GetEntryInfo and C_Traits.GetEntryInfo(cfgID, eID)
                                local dInfo = eInfo and eInfo.definitionID and C_Traits.GetDefinitionInfo and C_Traits.GetDefinitionInfo(eInfo.definitionID)
                                local spID = dInfo and dInfo.spellID
                                local sName = nil
                                if C_Spell and C_Spell.GetSpellInfo and spID then
                                    local sObj = C_Spell.GetSpellInfo(spID)
                                    if sObj then sName = sObj.name end
                                elseif GetSpellInfo and spID then
                                    sName = GetSpellInfo(spID)
                                end
                                sName = sName or (dInfo and dInfo.overrideName) or ("ID:" .. tostring(nID))
                                local gStr = ""
                                if nInfo.groups and type(nInfo.groups) == "table" then
                                    gStr = "groups=" .. table.concat(nInfo.groups, ",")
                                end
                                if r > 0 then
                                    GLF:Print(string.format("LEARNED [%s] X=%s Y=%s r=%d/%d %s (nID=%d)",
                                        tostring(sName), tostring(nInfo.posX), tostring(nInfo.posY), r, maxR, gStr, nID))
                                end
                            end
                        end
                    end
                end
            else
                GLF:Print("C_ClassTalents or C_Traits is nil")
            end

            -- 3. Check what frame is active (Talent frame)
            local tf = _G["PlayerTalentFrame"] or _G["ClassTalentFrame"] or _G["TalentFrame"]
            GLF:Print("TalentFrame: " .. tostring(tf and tf:GetName() or "nil"))
            return
        elseif cmd == "inspect" then
            local target = (rest and rest ~= "") and strtrim(rest) or (UnitExists("target") and UnitName("target")) or GLF:GetPlayerShortName()
            GLF:Print(string.format("|cff66CCFF[Inspect]|r Opening dossier for |cffFFD700%s|r...", target))
            if GLF.UI and GLF.UI.ShowInspectModal then
                GLF.UI:ShowInspectModal(target)
            end
            return
        elseif cmd == "testinspect" or cmd == "inspecttest" or (cmd == "test" and string.lower(strtrim(rest)) == "inspect") then
            local testClass = (rest and rest ~= "" and string.lower(strtrim(rest)) ~= "inspect") and strtrim(rest) or "ROGUE"
            if GLF.UI and GLF.UI.InspectModal and GLF.UI.InspectModal.SimulateRemoteInspect then
                GLF.UI.InspectModal:SimulateRemoteInspect(testClass)
            end
            return
        elseif cmd == "testmodel" or cmd == "modeltest" then
            local mode, arg = string.match(strtrim(rest or ""), "^(%S+)%s*(.*)$")
            mode = mode or "creature"
            arg = (arg and arg ~= "") and arg or (mode == "creature" and "4262" or "55")
            if GLF.UI and GLF.UI.InspectModal and GLF.UI.InspectModal.TestModel then
                GLF.UI.InspectModal:TestModel(mode, arg)
            end
            return
        elseif cmd == "test" or cmd == "testlfg" or cmd == "lfgtest" then
            if rest == "8" or rest == "help" or rest == "qhelp" or rest == "sos" then
                if GLF.Modules and GLF.Modules.QuestHelpManager then
                    GLF.Modules.QuestHelpManager:TestToast()
                end
            elseif GLF.Views and GLF.Views["DUNGEONS"] and GLF.Views["DUNGEONS"].RunTestPopup then
                GLF.Views["DUNGEONS"]:RunTestPopup(rest)
            else
                GLF:Print("|cffF56565Dungeon Finder view is not loaded.|r")
            end
            return
        elseif cmd == "setup" or cmd == "wizard" or cmd == "onboard" then
            GLF.UI:ShowOnboardingWizard(true)
            return
        elseif cmd == "debug" then
            if GLF.db and GLF.db.settings then
                GLF.db.settings.debugMode = not GLF.db.settings.debugMode
                GLF:Print("Developer Debug Mode: " .. (GLF.db.settings.debugMode and "|cff38D975Enabled (Logs visible in chat)|r" or "|cffF56565Disabled|r"))
            end
            return
        elseif cmd == "dev" then
            if rest == "ticket" or rest == "offticket" then
                if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.SimulateOfficerTicket then
                    GLF.Modules.DevSimulator:SimulateOfficerTicket(true)
                end
            elseif GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.ToggleControlCenter then
                GLF.Modules.DevSimulator:ToggleControlCenter()
            end
            return
        elseif cmd == "ticket" or cmd == "offticket" then
            if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.SimulateOfficerTicket then
                GLF.Modules.DevSimulator:SimulateOfficerTicket(rest ~= "unverified")
            elseif GLF.UI and GLF.UI.ShowOfficerInviteTicket then
                local myShort = GLF:GetPlayerShortName() or "Hachi Dog"
                GLF.UI:ShowOfficerInviteTicket({
                    altName = "Posta Galamb",
                    guildName = GetGuildInfo("player") or "Old Boys",
                    claimedMain = myShort,
                    whisperText = "Szia! Ez az altom (Posta Galamb), be tudnál hívni a klánba? Köszi!",
                    isVerified = (rest ~= "unverified"),
                    rank = "Guild Master",
                    publicNote = "[Main Karakter] Discord: Hachi#1234",
                    officerNote = "Raid Leader / DKP: 450",
                    knownAlts = { "Hachi (60)", "Hachi Bank (1)" },
                    timestamp = GetServerTime(),
                    forceShow = true,
                })
            end
            return
        elseif cmd == "alert" or cmd == "toast" or cmd == "broadcast" then
            if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.BroadcastGuildToastAlert then
                local tPart, mPart = string.match(rest or "", "^%s*([^|]+)|(.*)$")
                if tPart and mPart then
                    GLF.Modules.DevSimulator:BroadcastGuildToastAlert(tPart, mPart, true)
                else
                    GLF.Modules.DevSimulator:BroadcastGuildToastAlert("UPDATE GUILD LEDGER v1.7.4", rest, true)
                end
            end
            return
        elseif cmd == "spy" then
            if GLF.Modules and GLF.Modules.DevSimulator then
                GLF.Modules.DevSimulator:ToggleSpy(rest)
            end
            return
        elseif cmd == "net" or cmd == "traffic" or cmd == "network" or cmd == "stats" then
            if rest == "reset" or rest == "clear" then
                if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.ResetTrafficStats then
                    GLF.Modules.DevSimulator:ResetTrafficStats()
                    GLF:Print("|cff38D975[Traffic Monitor]|r Network traffic statistics and telemetry reset.")
                end
            elseif rest == "top" or rest == "peers" or rest == "talkers" then
                if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.PrintTopTalkers then
                    GLF.Modules.DevSimulator:PrintTopTalkers()
                end
            elseif rest == "loop" or rest == "loops" or rest == "spam" or rest == "check" then
                if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.CheckSyncLoops then
                    GLF.Modules.DevSimulator:CheckSyncLoops()
                end
            else
                if GLF.Modules and GLF.Modules.DevSimulator and GLF.Modules.DevSimulator.PrintTrafficStats then
                    GLF.Modules.DevSimulator:PrintTrafficStats()
                end
            end
            return
        elseif cmd == "help" then
            GLF:Print("|cffFFD700Guild Ledger: Forever Slash Commands:|r")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf|r - Toggle main dashboard")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf group|r (or |cff66CCFF/glf lfg|r, |cff66CCFF/glf bg|r, |cff66CCFF/glf pvp|r) - Group Finder (Dungeons & Battlegrounds)")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf sos|r (or |cff66CCFF/glf assist|r, |cff66CCFF/glf quest|r) - I Need Help (Quest & Elite Assist)")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf ach|r - Guild Achievements & Leveling")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf alts|r - Guild Main & Alt directory")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf prof|r - Professions & Recipes")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf orders|r - Guild Work Orders")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf settings|r - Preferences & Options")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test [1-7]|r - Test Group Finder Popups & Modals")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf setup|r - Re-run First-Time Onboarding Wizard")
            if GLF.IsMasterDeveloper and GLF:IsMasterDeveloper() then
                DEFAULT_CHAT_FRAME:AddMessage("  |cff00FFB0/glf dev|r - [Dev] Open Master Developer Control Center (GUI)")
                DEFAULT_CHAT_FRAME:AddMessage("  |cff38D975/glf mem [gc]|r - [Dev] Memory Profiler & Garbage Collection")
                DEFAULT_CHAT_FRAME:AddMessage("  |cff38D975/glf sim [help]|r - [Dev] Simulation Suite & Testing Tools")
                DEFAULT_CHAT_FRAME:AddMessage("  |cff38D975/glf spy|r - [Dev] Real-time Network Packet Spy")
                DEFAULT_CHAT_FRAME:AddMessage("  |cff38D975/glf net [top|loop|reset]|r - [Dev] Network Packet Traffic Monitor & Diagnostics")
            end
            return
        elseif cmd == "gps" or cmd == "route" or cmd == "nav" or cmd == "waypoint" then
            local router = GLF.Modules and GLF.Modules.MultimodalRouter
            if not router then return end
            if rest and rest ~= "" then
                router:RouteToDungeon(rest)
            else
                router:RouteToUserWaypoint()
            end
            return
        elseif cmd == "group" or cmd == "lfg" or cmd == "dungeon" or cmd == "bg" or cmd == "pvp" then
            if (cmd == "bg" or cmd == "pvp") and GLF.Views and GLF.Views["DUNGEONS"] and GLF.Views["DUNGEONS"].SetMode then
                GLF.Views["DUNGEONS"]:SetMode("PVP")
            elseif (cmd == "dungeon") and GLF.Views and GLF.Views["DUNGEONS"] and GLF.Views["DUNGEONS"].SetMode then
                GLF.Views["DUNGEONS"]:SetMode("DUNGEON")
            end
            GLF.UI:ToggleMainWindow("DUNGEONS")
        elseif cmd == "sos" or cmd == "assist" or cmd == "quest" or cmd == "qhelp" or cmd == "ineedhelp" then
            GLF.UI:ToggleMainWindow("QUEST_HELP")
        elseif cmd == "ach" or cmd == "achs" or cmd == "achieve" or cmd == "achievement" or cmd == "achievements" or cmd == "level" then
            GLF.UI:ToggleMainWindow("ACHIEVEMENTS")
        elseif cmd == "raid" or cmd == "raids" then
            GLF:Print("|cffF56565Raids & Lockouts is locked on WoW: Forever until December.|r")
        elseif cmd == "prof" or cmd == "craft" then
            GLF.UI:ToggleMainWindow("PROFESSIONS")
        elseif cmd == "orders" or cmd == "work" then
            GLF.UI:ToggleMainWindow("WORKORDERS")
        elseif cmd == "alt" or cmd == "alts" or cmd == "main" then
            GLF.UI:ToggleMainWindow("ALTS")
        elseif cmd == "settings" or cmd == "config" or cmd == "opt" or cmd == "options" then
            GLF.UI:ToggleMainWindow("SETTINGS")
        else
            GLF.UI:ToggleMainWindow("TREASURY")
        end
    end

    SLASH_GLFDEV1 = "/glfdev"
    SlashCmdList["GLFDEV"] = function(msg)
        local cmd, rest = string.match(msg or "", "^%s*(%S+)%s*(.-)%s*$")
        cmd = string.lower(cmd or "")
        if cmd == "missingloc" or cmd == "loc" or cmd == "locale" then
            SlashCmdList["GUILDLEDGERFOREVER"]("missingloc " .. (rest or ""))
        else
            DEFAULT_CHAT_FRAME:AddMessage("|cffE5B842[GLF DevSuite]|r Available commands:")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glfdev missingloc|r - Check missing huHU localization keys")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf sim|r - Run P2P simulation")
            DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf mem|r - Addon memory usage")
        end
    end

    SLASH_GLFGPS1 = "/gps"
    SLASH_GLFGPS2 = "/glfgps"
    SLASH_GLFGPS3 = "/nav"
    SlashCmdList["GLFGPS"] = function(msg)
        local router = GLF.Modules and GLF.Modules.MultimodalRouter
        if not router then return end
        local target = strtrim(msg or "")
        if target ~= "" then
            router:RouteToDungeon(target)
        else
            router:RouteToUserWaypoint()
        end
    end

    local pendingViewRefresh = {}
    local pendingHeaderRefresh = false
    local refreshTimer = nil

    local function ScheduleDomainRefresh(domainViewId, updateHeader)
        if not (GLF.UI.mainFrame and GLF.UI.mainFrame:IsShown()) then return end
        if updateHeader then pendingHeaderRefresh = true end
        if domainViewId then pendingViewRefresh[domainViewId] = true end

        if refreshTimer then return end
        -- Coalesce UI refresh triggers (max 3 times/sec) so high-frequency sync bursts never cause micro-stutters!
        refreshTimer = C_Timer.NewTimer(0.35, function()
            refreshTimer = nil
            if not (GLF.UI.mainFrame and GLF.UI.mainFrame:IsShown()) then
                pendingViewRefresh = {}
                pendingHeaderRefresh = false
                return
            end

            -- Header status updates (sync timestamp, online count, etc.) do NOT rebuild views or touch dropdowns
            if pendingHeaderRefresh then
                pendingHeaderRefresh = false
                GLF.UI:UpdateHeaderStatus()
            end

            local curActive = GLF.UI.activeViewId
            if curActive and pendingViewRefresh[curActive] then
                -- Interest of Focus: Only refresh if the active tab actually belongs to the domain that changed,
                -- and never while the user is actively interacting with an open dropdown!
                if not (Widgets.HasActiveDropdownOpen and Widgets:HasActiveDropdownOpen()) then
                    local active = GLF.Views[curActive]
                    if active and active.Refresh then
                        pcall(active.Refresh, active)
                    end
                end
            end
            pendingViewRefresh = {}
        end)
    end

    GLF:On("GLF_LEDGER_UPDATED", function() ScheduleDomainRefresh("TREASURY", true) end)
    GLF:On("GLF_CAMPAIGN_UPDATED", function() ScheduleDomainRefresh("TREASURY", true) end)
    GLF:On("GLF_LFG_UPDATED", function()
        ScheduleDomainRefresh("DUNGEONS", false)
        if GLF.UI.UpdateSidebarBadges then GLF.UI:UpdateSidebarBadges() end
    end)
    GLF:On("GLF_SCHEDULED_RUNS_UPDATED", function()
        ScheduleDomainRefresh("DUNGEONS", false)
        if GLF.UI.UpdateSidebarBadges then GLF.UI:UpdateSidebarBadges() end
    end)
    GLF:On("GLF_QUEST_HELP_UPDATED", function()
        ScheduleDomainRefresh("QUEST_HELP", false)
        if GLF.UI.UpdateSidebarBadges then GLF.UI:UpdateSidebarBadges() end
    end)
    GLF:On("GLF_RAIDS_UPDATED", function() ScheduleDomainRefresh("RAIDS", false) end)
    GLF:On("GLF_PROFESSIONS_UPDATED", function() ScheduleDomainRefresh("PROFESSIONS", false) end)
    GLF:On("GLF_WORKORDERS_UPDATED", function()
        ScheduleDomainRefresh("WORKORDERS", false)
        if GLF.UI.UpdateSidebarBadges then GLF.UI:UpdateSidebarBadges() end
    end)
    GLF:On("GLF_ALTS_UPDATED", function() ScheduleDomainRefresh("ALTS", false) end)
    GLF:On("GLF_ACHIEVEMENT_UNLOCKED", function() ScheduleDomainRefresh("ACHIEVEMENTS", true) end)
    GLF:On("GLF_RANK_BADGES_UPDATED", function() ScheduleDomainRefresh("SETTINGS", false) end)
    GLF:On("GLF_PEER_LAYER_UPDATED", function()
        if GLF.UI.UpdateSidebarLayerWidget then GLF.UI:UpdateSidebarLayerWidget() end
    end)
    GLF:On("GLF_SYNC_STATE_CHANGED", function() ScheduleDomainRefresh(nil, true) end)

    -- Instantly re-evaluate rank-based button permissions when the player is promoted / demoted
    GLF:RegisterGameEvent("PLAYER_GUILD_UPDATE", function()
        ScheduleDomainRefresh("SETTINGS", true)
        if GLF.CheckAndApplyPendingAltLink then
            GLF:CheckAndApplyPendingAltLink()
        end
    end)
    GLF:RegisterGameEvent("GUILD_RANKS_UPDATE", function() ScheduleDomainRefresh("SETTINGS", true) end)

    -- Auto-launch first-time onboarding wizard or unguilded alt toast
    if C_Timer and C_Timer.After then
        C_Timer.After(4.0, function()
            local myShort = GLF:GetPlayerShortName()
            if IsInGuild() then
                if GLF.CheckAndApplyPendingAltLink then
                    GLF:CheckAndApplyPendingAltLink()
                end
                if GLF.db and GLF.db.charSetupDone and not GLF.db.charSetupDone[myShort] then
                    if GLF.UI.ShowOnboardingWizard then
                        GLF.UI:ShowOnboardingWizard(false)
                    end
                end
            else
                if GLF.UI and GLF.UI.ShowUnguildedAltToast then
                    GLF.UI:ShowUnguildedAltToast()
                end
            end
        end)
    end
end

-- ============================================================================
-- Auto-Link Unguilded Alt to Main upon Joining Guild
-- ============================================================================
function GLF:CheckAndApplyPendingAltLink()
    if not IsInGuild() then return end
    local myShort = self:GetPlayerShortName()
    if not myShort or myShort == "" or myShort == "Unknown" then return end

    local pending = self.db and self.db.pendingAltLinks and self.db.pendingAltLinks[myShort]
    if pending then
        local currentGuildName = GetGuildInfo("player")
        if currentGuildName and (currentGuildName == pending.guildName or string.find(pending.guildKey or "", currentGuildName, 1, true)) then
            if pending.mainName and pending.mainName ~= "" and not self:IsSamePlayer(pending.mainName, myShort) then
                if self.Modules and self.Modules.AltManager and self.Modules.AltManager.SetCharacterMain then
                    self.Modules.AltManager:SetCharacterMain(myShort, pending.mainName)
                end

                -- If this Main was inferred, persist it as official accountMain for this guild
                if pending.isInferredMain and pending.guildKey then
                    self.db.accountMain = self.db.accountMain or {}
                    self.db.accountMain[pending.guildKey] = pending.mainName
                    if self.db.accountGuilds and self.db.accountGuilds[pending.guildKey] then
                        self.db.accountGuilds[pending.guildKey].mainName = pending.mainName
                    end
                end

                local msg = string.format(self.L["ALT_AUTO_LINKED"] or "Üdv a <%s> klánban! Az altod (%s) automatikusan hozzá lett csatolva %s karakterhez.",
                    currentGuildName, myShort, pending.mainName)
                self:Print("|cff38D975[Guild Ledger]|r " .. msg)
            end
            self.db.pendingAltLinks[myShort] = nil
        end
    end
end

-- ============================================================================
-- Online Guild Presence & Addon Directory Modal Popup
-- Displays all online members, search filter, and individual addon versions!
-- ============================================================================
function GLF.UI:ShowOnlineAddonUsersPopup()
    local popup = self.addonUsersPopup
    if not popup then
        popup = CreateFrame("Frame", "GuildLedgerForeverAddonUsersPopup", UIParent)
        popup:SetSize(520, 470)
        popup:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        popup:SetFrameStrata("DIALOG")
        popup:SetMovable(true)
        popup:EnableMouse(true)
        popup:RegisterForDrag("LeftButton")
        popup:SetScript("OnDragStart", popup.StartMoving)
        popup:SetScript("OnDragStop", popup.StopMovingOrSizing)
        popup:SetClampedToScreen(true)

        Theme:ApplyPanelStyle(popup, Theme.bgMain, Theme.borderGold)
        tinsert(UISpecialFrames, "GuildLedgerForeverAddonUsersPopup")

        -- Header
        local hdr = CreateFrame("Frame", nil, popup)
        hdr:SetPoint("TOPLEFT", popup, "TOPLEFT", 2, -2)
        hdr:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -2, -2)
        hdr:SetHeight(38)
        Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

        local icon = hdr:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", hdr, "LEFT", 12, 0)
        icon:SetTexture("Interface\\Icons\\INV_Misc_GroupLooking")

        local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
        title:SetText("|cffE5B842ONLINE GUILD PRESENCE & ADDON DIRECTORY|r")

        local closeBtn = Widgets:CreateButton(hdr, "X", 24, 22, function()
            popup:Hide()
        end)
        closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)

        -- Top Stats Bar
        local statsBox = CreateFrame("Frame", nil, popup)
        statsBox:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 10, -8)
        statsBox:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -10, -8)
        statsBox:SetHeight(48)
        Theme:ApplyPanelStyle(statsBox, Theme.bgCard, Theme.borderSubtle)
        popup.statsBox = statsBox

        local statsLine1 = statsBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        statsLine1:SetPoint("TOPLEFT", statsBox, "TOPLEFT", 10, -7)
        statsLine1:SetPoint("RIGHT", statsBox, "RIGHT", -10, 0)
        statsLine1:SetJustifyH("LEFT")
        popup.statsLine1 = statsLine1

        local statsLine2 = statsBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        statsLine2:SetPoint("TOPLEFT", statsLine1, "BOTTOMLEFT", 0, -3)
        statsLine2:SetPoint("RIGHT", statsBox, "RIGHT", -10, 0)
        statsLine2:SetJustifyH("LEFT")
        popup.statsLine2 = statsLine2

        -- Filter Controls Bar
        local filterBar = CreateFrame("Frame", nil, popup)
        filterBar:SetPoint("TOPLEFT", statsBox, "BOTTOMLEFT", 0, -8)
        filterBar:SetPoint("TOPRIGHT", statsBox, "BOTTOMRIGHT", 0, -8)
        filterBar:SetHeight(30)
        popup.filterBar = filterBar

        local searchBox = Widgets:CreateEditBox(filterBar, 170, 24, "Search member...")
        searchBox:SetPoint("LEFT", filterBar, "LEFT", 0, 0)
        popup.searchBox = searchBox

        popup.activeFilter = "ALL"

        local btnAll = Widgets:CreateButton(filterBar, "All Online", 80, 24, function()
            popup.activeFilter = "ALL"
            popup:UpdateFilterButtons()
            popup:RefreshList()
        end)
        btnAll:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
        popup.btnAll = btnAll

        local btnAddon = Widgets:CreateButton(filterBar, "Addon Only", 86, 24, function()
            popup.activeFilter = "ADDON"
            popup:UpdateFilterButtons()
            popup:RefreshList()
        end)
        btnAddon:SetPoint("LEFT", btnAll, "RIGHT", 4, 0)
        popup.btnAddon = btnAddon

        local btnOutdated = Widgets:CreateButton(filterBar, "Outdated", 80, 24, function()
            popup.activeFilter = "OUTDATED"
            popup:UpdateFilterButtons()
            popup:RefreshList()
        end)
        btnOutdated:SetPoint("LEFT", btnAddon, "RIGHT", 4, 0)
        popup.btnOutdated = btnOutdated

        function popup:UpdateFilterButtons()
            local cur = popup.activeFilter
            Theme:ApplyPanelStyle(btnAll, (cur == "ALL") and { 0.20, 0.26, 0.35, 0.98 } or Theme.bgCard, (cur == "ALL") and Theme.borderGold or Theme.borderSubtle)
            Theme:ApplyPanelStyle(btnAddon, (cur == "ADDON") and { 0.20, 0.26, 0.35, 0.98 } or Theme.bgCard, (cur == "ADDON") and Theme.borderGold or Theme.borderSubtle)
            Theme:ApplyPanelStyle(btnOutdated, (cur == "OUTDATED") and { 0.20, 0.26, 0.35, 0.98 } or Theme.bgCard, (cur == "OUTDATED") and Theme.borderGold or Theme.borderSubtle)
        end

        searchBox:SetScript("OnTextChanged", function()
            popup:RefreshList()
        end)

        -- Scrollable Canvas
        local scrollCanvas = Widgets:CreateScrollCanvas(popup, 500, 310)
        scrollCanvas:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -8)
        scrollCanvas:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -10, 10)
        popup.scrollCanvas = scrollCanvas

        popup.rows = {}

        function popup:RefreshList()
            local onlineMembers = GLF:GetOnlineGuildMembers(true)
            local filterText = string.lower(strtrim(searchBox:GetText() or ""))
            if filterText == "search member..." then filterText = "" end

            local currentVersion = GLF.version or "1.6.3"
            local totalOnline = #onlineMembers
            local addonCount = 0
            local versionCounts = {}

            -- Gather statistics
            for _, m in ipairs(onlineMembers) do
                local hasAddon = GLF:IsAddonUser(m.name, true) or (m.fullName and GLF:IsAddonUser(m.fullName, true))
                if hasAddon then
                    addonCount = addonCount + 1
                    local v = GLF:GetAddonUserVersion(m.name) or (m.fullName and GLF:GetAddonUserVersion(m.fullName)) or currentVersion
                    versionCounts[v] = (versionCounts[v] or 0) + 1
                end
            end

            -- Update Stat Lines
            local pct = math.floor((addonCount / math.max(1, totalOnline)) * 100)
            popup.statsLine1:SetText(string.format(
                "Total Online: |cffFFFFFF%d|r  |  With Guild Ledger: |cff38D975%d|r |cff8892A0(%d%% adoption)|r",
                totalOnline, addonCount, pct
            ))

            local verParts = {}
            for vStr, vCount in pairs(versionCounts) do
                local vColor = (vStr == currentVersion) and "|cff38D975" or "|cffFFD700"
                table.insert(verParts, string.format("%sv%s: %d|r", vColor, vStr, vCount))
            end
            table.sort(verParts)
            local verSummary = (#verParts > 0) and table.concat(verParts, "  |  ") or "|cff8892A0No peers recorded|r"
            popup.statsLine2:SetText("Addon Versions: " .. verSummary)

            -- Filter & Sort Members
            local displayList = {}
            for _, m in ipairs(onlineMembers) do
                local hasAddon = GLF:IsAddonUser(m.name, true) or (m.fullName and GLF:IsAddonUser(m.fullName, true))
                local v = hasAddon and (GLF:GetAddonUserVersion(m.name) or (m.fullName and GLF:GetAddonUserVersion(m.fullName)) or currentVersion) or nil
                local isOutdated = hasAddon and v and (GLF.CompareVersions and GLF:CompareVersions(v, currentVersion) < 0)

                local passFilter = true
                if popup.activeFilter == "ADDON" and not hasAddon then
                    passFilter = false
                elseif popup.activeFilter == "OUTDATED" and not isOutdated then
                    passFilter = false
                end

                if passFilter and filterText ~= "" then
                    local matchName = string.lower(m.name or "")
                    local matchRank = string.lower(m.rankName or "")
                    if not string.find(matchName, filterText, 1, true) and not string.find(matchRank, filterText, 1, true) then
                        passFilter = false
                    end
                end

                if passFilter then
                    table.insert(displayList, {
                        member = m,
                        hasAddon = hasAddon,
                        version = v,
                        isOutdated = isOutdated,
                    })
                end
            end

            -- Sort: Addon users first, then alphabetically
            table.sort(displayList, function(a, b)
                if a.hasAddon ~= b.hasAddon then
                    return a.hasAddon
                end
                return (a.member.name or "") < (b.member.name or "")
            end)

            for _, row in ipairs(popup.rows) do row:Hide() end
            popup.scrollCanvas:SetEmptyState(#displayList == 0, "No members match the current filter.")

            local content = popup.scrollCanvas.content
            local rowH = 26
            local currentY = 0

            for idx, item in ipairs(displayList) do
                local row = popup.rows[idx]
                if not row then
                    row = CreateFrame("Button", nil, content)
                    row:SetHeight(rowH)
                    row:SetPoint("LEFT", content, "LEFT", 2, 0)
                    row:SetPoint("RIGHT", content, "RIGHT", -2, 0)
                    Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

                    local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    nameText:SetPoint("LEFT", row, "LEFT", 10, 0)
                    nameText:SetJustifyH("LEFT")
                    row.nameText = nameText

                    local subInfo = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                    subInfo:SetPoint("LEFT", nameText, "RIGHT", 8, 0)
                    row.subInfo = subInfo

                    local verBadge = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    verBadge:SetPoint("RIGHT", row, "RIGHT", -10, 0)
                    verBadge:SetJustifyH("RIGHT")
                    row.verBadge = verBadge

                    row:SetScript("OnEnter", function(r)
                        Theme:ApplyPanelStyle(r, { 0.16, 0.22, 0.30, 0.95 }, Theme.borderGold)
                        GameTooltip:SetOwner(r, "ANCHOR_TOP")
                        GameTooltip:AddLine(r.memberName or "Member", 1, 0.85, 0)
                        GameTooltip:AddLine("Rank: |cffFFFFFF" .. (r.memberRank or "Member") .. "|r", 0.8, 0.8, 0.8)
                        GameTooltip:AddLine("Level: |cffFFFFFF" .. tostring(r.memberLevel or 1) .. "|r", 0.8, 0.8, 0.8)
                        if r.hasAddon then
                            GameTooltip:AddLine("Guild Ledger Version: |cff38D975v" .. tostring(r.addonVer or "1.4.0") .. "|r", 0.8, 0.8, 0.8)
                        else
                            GameTooltip:AddLine("Guild Ledger: |cff8892A0Not Detected / Not Installed|r", 0.8, 0.8, 0.8)
                        end
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("|cff66CCFFClick to whisper|r", 0.6, 0.9, 1)
                        GameTooltip:Show()
                    end)
                    row:SetScript("OnLeave", function(r)
                        Theme:ApplyPanelStyle(r, Theme.bgCard, Theme.borderSubtle)
                        GameTooltip:Hide()
                    end)

                    row:SetScript("OnClick", function(r)
                        if r.memberName and ChatFrame_OpenChat then
                            ChatFrame_OpenChat("/w " .. r.memberName .. " ")
                        end
                    end)

                    popup.rows[idx] = row
                end

                local m = item.member
                row.memberName = m.name
                row.memberRank = m.rankName
                row.memberLevel = m.level
                row.hasAddon = item.hasAddon
                row.addonVer = item.version

                row:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -currentY)
                local colorized = Theme:ColorizeClass(m.name or "Unknown", m.class or "WARRIOR")
                local isMe = GLF:IsSamePlayer(m.name, GLF:GetPlayerShortName())
                if isMe then colorized = colorized .. " |cff8892A0(You)|r" end
                row.nameText:SetText(colorized)

                row.subInfo:SetText(string.format("|cff8892A0Lv %d | %s|r", m.level or 1, m.rankName or "Member"))

                if item.hasAddon then
                    local vStr = item.version or "1.4.0"
                    if vStr == currentVersion then
                        row.verBadge:SetText(string.format("|cff38D975[v%s Latest]|r", vStr))
                    else
                        row.verBadge:SetText(string.format("|cffFFD700[v%s]|r", vStr))
                    end
                else
                    row.verBadge:SetText("|cff666666[No Addon]|r")
                end

                row:Show()
                currentY = currentY + rowH + 2
            end

            content:SetHeight(math.max(currentY + 10, 100))
        end

        self.addonUsersPopup = popup
    end

    popup:UpdateFilterButtons()
    popup:RefreshList()
    popup:Show()
    popup:Raise()
end
