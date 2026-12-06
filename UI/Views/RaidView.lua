-- ============================================================================
-- Guild Ledger: Forever - UI/Views/RaidView.lua
-- Raid Schedule & Sign-Ups + Dual-Mode Member Matrix:
--   1. [Lockouts & Keys]: Barrow Deeps (10), Hyjal Summit (20), Onyxia (40) & Key
--   2. [Raid Ready & Mats]: Durability %, Potions, Elixirs/Flasks, Food, Bandages & Buffs
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

local RaidView = {
    selectedRaidKey = "BARROW_DEEPS",
    selectedRole = "MELEE",
    matrixMode = "LOCKOUTS", -- "LOCKOUTS" or "READINESS"
    eventCards = {},
    matrixRows = {},
}
GLF.Views["RAIDS"] = RaidView

function RaidView:BuildRaidDropdownItems()
    local items = {}
    for _, r in ipairs(GLF.Data.Raids or {}) do
        table.insert(items, {
            value = r.key,
            text = string.format("|cffFFD700%s|r |cff8892A0(%d-Man, %d Bosses)|r", r.name, r.size, r.bossCount),
        })
    end
    return items
end

function RaidView:UpdateResponsiveSizes()
    if not self.frame or not self.evCanvas or not self.matCanvas then return end
    local totalW = self.frame:GetWidth()
    if not totalW or totalW < 300 then return end

    local usableW = totalW - 28 - 12 -- left/right margins (14+14) and gap (12)
    local leftW = math.floor(usableW * 0.45)
    local rightW = usableW - leftW

    self.evCanvas:SetWidth(leftW)
    self.matCanvas:SetWidth(rightW)
end

function RaidView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    self.frame = f

    -- ========================================================================
    -- Top Officer Raid Scheduler & Role Selector Bar
    -- ========================================================================
    local topBar = CreateFrame("Frame", nil, f)
    topBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    topBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
    topBar:SetHeight(98)
    Theme:ApplyPanelStyle(topBar, Theme.bgCard, Theme.borderGold)
    self.topBar = topBar

    local hdr = topBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", topBar, "TOPLEFT", 12, -10)
    hdr:SetText("|cffE5B842WOW: FOREVER RAID PLANNER, LOCKOUTS & READINESS|r |cff8892A0(Weekly 7-Day Reset)|r")

    -- Row 1: My Sign-Up Role Selector + Right-Anchored Scan & Raid Check Buttons
    local roleLabel = topBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    roleLabel:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -10)
    roleLabel:SetText("My Role:")

    local roles = { "TANK", "HEALER", "MELEE", "RANGED" }
    self.roleButtons = {}
    for idx, rName in ipairs(roles) do
        local b = Widgets:CreateButton(topBar, rName, 62, 22, function()
            self.selectedRole = rName
            self:UpdateRoleButtons()
        end)
        b:SetPoint("LEFT", roleLabel, "RIGHT", 6 + ((idx - 1) * 66), 0)
        self.roleButtons[rName] = b
    end

    local scanBtn = Widgets:CreateButton(topBar, "Scan My Status", 116, 22, function()
        if RequestRaidInfo then pcall(RequestRaidInfo) end
        GLF.Modules.LockoutScanner:ScanPlayerLockouts(true)
        GLF:Print("Scanned your Raid Lockouts, Durability %, Consumables, Buffs, and Onyxia Key.")
    end)
    scanBtn:SetPoint("TOPRIGHT", topBar, "TOPRIGHT", -12, -32)

    local checkRaidBtn = Widgets:CreateButton(topBar, "Check Guild Ready", 126, 22, function()
        if RequestRaidInfo then pcall(RequestRaidInfo) end
        GLF.Modules.LockoutScanner:RequestGuildReadinessCheck()
        self.matrixMode = "READINESS"
        self:UpdateMatrixModeButtons()
        self:Refresh()
        GLF:Print("Requested live Raid Readiness, Durability & Consumable scan from online guild members!")
    end, true)
    checkRaidBtn:SetPoint("RIGHT", scanBtn, "LEFT", -6, 0)

    -- Row 2: Officer Raid Announcement Row (Post Button anchored to BOTTOMRIGHT so it never overflows!)
    local raidItems = self:BuildRaidDropdownItems()
    local raidDropdown = Widgets:CreateDropdown(topBar, 175, 24, raidItems, self.selectedRaidKey, function(val)
        self.selectedRaidKey = val
    end)
    raidDropdown:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", 12, 10)
    self.raidDropdown = raidDropdown

    local timeBox = Widgets:CreateEditBox(topBar, 125, 24, "Date (e.g. Wed 20:00)")
    timeBox:SetPoint("LEFT", raidDropdown, "RIGHT", 6, 0)
    self.timeBox = timeBox

    local postRaidBtn = Widgets:CreateButton(topBar, "+ Post Raid (Officer)", 130, 24, function()
        local rKey = self.raidDropdown:GetValue() or self.selectedRaidKey
        GLF.Modules.RaidCalendar:CreateRaidEvent(rKey, self.titleBox:GetText(), self.timeBox:GetText(), "Sign up with your role!")
        self.titleBox:SetText("")
    end, true)
    postRaidBtn:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", -12, 10)
    self.postRaidBtn = postRaidBtn
    self.checkRaidBtn = checkRaidBtn

    local titleBox = Widgets:CreateEditBox(topBar, 180, 24, "Raid Title / Note...")
    titleBox:SetPoint("LEFT", timeBox, "RIGHT", 6, 0)
    titleBox:SetPoint("RIGHT", postRaidBtn, "LEFT", -6, 0)
    self.titleBox = titleBox

    -- ========================================================================
    -- Left Column: Scheduled Guild Raids & Sign-Ups
    -- ========================================================================
    local schedHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    schedHdr:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 0, -12)
    schedHdr:SetText("|cffE5B842UPCOMING GUILD RAIDS|r")

    local evCanvas = Widgets:CreateScrollCanvas(f, 320, 418)
    evCanvas:SetPoint("TOPLEFT", schedHdr, "BOTTOMLEFT", 0, -6)
    evCanvas:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
    self.evCanvas = evCanvas

    -- ========================================================================
    -- Right Column: Dual-Mode Matrix (Lockouts & Keys vs. Raid Ready & Mats)
    -- ========================================================================
    local matCanvas = Widgets:CreateScrollCanvas(f, 370, 418)
    matCanvas:SetPoint("TOPLEFT", evCanvas, "TOPRIGHT", 12, 0)
    matCanvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.matCanvas = matCanvas

    local matHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    matHdr:SetPoint("BOTTOMLEFT", matCanvas, "TOPLEFT", 0, 6)
    matHdr:SetText("|cff66CCFFMEMBER MATRIX:|r")
    self.matHdr = matHdr

    local modeReadyBtn = Widgets:CreateButton(f, "Raid Ready & Mats", 124, 20, function()
        self.matrixMode = "READINESS"
        self:UpdateMatrixModeButtons()
        self:Refresh()
    end)
    modeReadyBtn:SetPoint("BOTTOMRIGHT", matCanvas, "TOPRIGHT", 0, 4)
    self.modeReadyBtn = modeReadyBtn

    local modeLockBtn = Widgets:CreateButton(f, "Lockouts & Keys", 112, 20, function()
        self.matrixMode = "LOCKOUTS"
        self:UpdateMatrixModeButtons()
        self:Refresh()
    end)
    modeLockBtn:SetPoint("RIGHT", modeReadyBtn, "LEFT", -6, 0)
    self.modeLockBtn = modeLockBtn

    f:SetScript("OnSizeChanged", function(frame)
        if not frame:IsShown() or (GLF.UI and GLF.UI._isResizing) then return end
        self:UpdateResponsiveSizes()
        self:Refresh()
    end)

    self:UpdateRoleButtons()
    self:UpdateMatrixModeButtons()
    return f
end

function RaidView:UpdateRoleButtons()
    for rName, btn in pairs(self.roleButtons) do
        if rName == self.selectedRole then
            Theme:ApplyPanelStyle(btn, { 0.16, 0.28, 0.38, 0.98 }, Theme.borderCyan)
        else
            Theme:ApplyPanelStyle(btn, Theme.bgInput, Theme.borderSubtle)
        end
    end
end

function RaidView:UpdateMatrixModeButtons()
    if not self.modeLockBtn or not self.modeReadyBtn then return end
    if self.matrixMode == "READINESS" then
        Theme:ApplyPanelStyle(self.modeReadyBtn, Theme.bgCardHover, Theme.borderGold)
        self.modeReadyBtn.label:SetTextColor(unpack(Theme.accentGold))
        Theme:ApplyPanelStyle(self.modeLockBtn, Theme.bgInput, Theme.borderSubtle)
        self.modeLockBtn.label:SetTextColor(unpack(Theme.textSecondary))
    else
        Theme:ApplyPanelStyle(self.modeLockBtn, Theme.bgCardHover, Theme.borderGold)
        self.modeLockBtn.label:SetTextColor(unpack(Theme.accentGold))
        Theme:ApplyPanelStyle(self.modeReadyBtn, Theme.bgInput, Theme.borderSubtle)
        self.modeReadyBtn.label:SetTextColor(unpack(Theme.textSecondary))
    end
end

local function FormatLockoutCell(instData, defaultTotal)
    if not instData or (instData.progress or 0) == 0 then
        return "|cff38D975Fresh|r"
    end
    local prog = instData.progress or 0
    local tot = instData.total or defaultTotal
    if prog >= tot then
        return string.format("|cffF56565%d/%d|r", prog, tot)
    else
        return string.format("|cffF6AD55%d/%d(#%d)|r", prog, tot, (instData.id or 0) % 1000)
    end
end

local function FormatDurabilityBadge(durPct)
    durPct = tonumber(durPct) or 100
    if durPct >= 80 then
        return string.format("|cff38D975Dur: %d%%|r", durPct)
    elseif durPct >= 50 then
        return string.format("|cffF6AD55Dur: %d%%|r", durPct)
    else
        return string.format("|cffF56565Dur: %d%%|r", durPct)
    end
end

local function FormatCountVal(val)
    val = tonumber(val) or 0
    if val > 0 then
        return "|cff38D975" .. val .. "|r"
    else
        return "|cff6666660|r"
    end
end

function RaidView:Refresh()
    if not self.evCanvas then return end
    self:UpdateResponsiveSizes()

    -- Rank-based permissions for Officer/GM-only controls
    local isOfficer = GLF:IsPlayerOfficerOrGM()
    if self.postRaidBtn then
        self.postRaidBtn:SetEnabledState(isOfficer, isOfficer and nil or GLF.OFFICER_ONLY_REASON)
    end
    if self.checkRaidBtn then
        self.checkRaidBtn:SetEnabledState(isOfficer, isOfficer and nil or "Only Officers and the Guild Master can request a guild-wide Raid Readiness check.")
    end

    -- 1. Render Scheduled Raid Events (Fluid Card Widths)
    local events = GLF.Modules.RaidCalendar:GetRaidEvents()
    local eContent = self.evCanvas.content
    for _, c in ipairs(self.eventCards) do c:Hide() end

    self.evCanvas:SetEmptyState(#events == 0, "No raids scheduled yet.\nOfficers & GM can select a raid from the dropdown above and click '+ Post Raid (Officer)'!")

    for i, ev in ipairs(events) do
        local card = self.eventCards[i]
        if not card then
            card = CreateFrame("Frame", nil, eContent)
            card:SetHeight(108)
            card:SetPoint("LEFT", eContent, "LEFT", 2, 0)
            card:SetPoint("RIGHT", eContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
            card.title:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.title:SetJustifyH("LEFT")
            card.title:SetWordWrap(false)

            card.meta = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.meta:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
            card.meta:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.meta:SetJustifyH("LEFT")
            card.meta:SetWordWrap(false)

            card.rosterSummary = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            card.rosterSummary:SetPoint("TOPLEFT", card.meta, "BOTTOMLEFT", 0, -6)
            card.rosterSummary:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.rosterSummary:SetJustifyH("LEFT")

            card.joinBtn = Widgets:CreateButton(card, "Sign Up", 84, 22, nil, true)
            card.joinBtn:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 8)

            card.benchBtn = Widgets:CreateButton(card, "Tentative", 74, 22)
            card.benchBtn:SetPoint("LEFT", card.joinBtn, "RIGHT", 6, 0)

            card.declineBtn = Widgets:CreateButton(card, "Pass", 54, 22)
            card.declineBtn:SetPoint("LEFT", card.benchBtn, "RIGHT", 6, 0)

            -- Officer / GM only: delete raid event
            card.deleteBtn = Widgets:CreateButton(card, "|cffF56565X|r", 22, 22)
            card.deleteBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6)

            card.title:ClearAllPoints()
            card.title:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -8)
            card.title:SetPoint("RIGHT", card.deleteBtn, "LEFT", -6, 0)

            self.eventCards[i] = card
        end

        if isOfficer then
            card.deleteBtn:Show()
            card.deleteBtn:SetScript("OnClick", function()
                Widgets:ShowConfirmDialog(
                    "|cffF56565DELETE GUILD RAID|r",
                    string.format("Delete the scheduled raid |cffFFD700%s|r for the whole guild?", ev.title or ev.instanceName or "Raid"),
                    "Yes, Delete",
                    function()
                        GLF.Modules.RaidCalendar:DeleteRaidEvent(ev.id)
                    end
                )
            end)
        else
            card.deleteBtn:Hide()
        end

        card:SetPoint("TOPLEFT", eContent, "TOPLEFT", 2, -((i - 1) * 114))
        card.title:SetText("|cffFFD700" .. (ev.title or ev.instanceName) .. "|r")
        card.meta:SetText(string.format("|cff66CCFF%s|r | %d-Man | By %s", ev.dateTimeStr or "TBA", ev.size or 20, ev.createdBy or "Officer"))

        local tanks, heals, dps, total, ilvlSum, ilvlCount = 0, 0, 0, 0, 0, 0
        for _, s in pairs(ev.signups or {}) do
            if s.status ~= "DECLINED" then
                total = total + 1
                if s.role == "TANK" then tanks = tanks + 1
                elseif s.role == "HEALER" then heals = heals + 1
                else dps = dps + 1 end
                if (s.ilvl or 0) > 0 then
                    ilvlSum = ilvlSum + s.ilvl
                    ilvlCount = ilvlCount + 1
                end
            end
        end
        local avgRaidIlvl = (ilvlCount > 0) and math.floor((ilvlSum / ilvlCount) + 0.5) or 0
        local avgIlvlStr = (avgRaidIlvl > 0) and (" | Avg " .. GLF:FormatItemLevelBadge(avgRaidIlvl)) or ""
        card.rosterSummary:SetText(string.format("Signed Up: |cffFFFFFF%d/%d|r (|cff66CCFF%dT|r / |cff38D975%dH|r / |cffF56565%dD|r)%s\n%s", total, ev.size or 20, tanks, heals, dps, avgIlvlStr, ev.note or ""))

        card.joinBtn:SetScript("OnClick", function()
            GLF.Modules.RaidCalendar:SignUpForRaid(ev.id, self.selectedRole, "CONFIRMED", "")
        end)
        card.benchBtn:SetScript("OnClick", function()
            GLF.Modules.RaidCalendar:SignUpForRaid(ev.id, self.selectedRole, "TENTATIVE", "Tentative")
        end)
        card.declineBtn:SetScript("OnClick", function()
            GLF.Modules.RaidCalendar:SignUpForRaid(ev.id, self.selectedRole, "DECLINED", "")
        end)
        card:Show()
    end
    eContent:SetHeight(math.max(400, #events * 114 + 10))

    -- 2. Render Two-Line Member Matrix (Either Lockouts & Keys OR Raid Ready & Mats)
    local matrix = GLF.Modules.LockoutScanner:GetEligibilityMatrix()
    local mContent = self.matCanvas.content
    for _, r in ipairs(self.matrixRows) do r:Hide() end

    self.matCanvas:SetEmptyState(#matrix == 0, "No raid records yet.\nClick 'Scan My Status' or 'Check Guild Ready' above!")

    for i, m in ipairs(matrix) do
        local row = self.matrixRows[i]
        if not row then
            row = CreateFrame("Frame", nil, mContent)
            row:SetHeight(42)
            row:SetPoint("LEFT", mContent, "LEFT", 2, 0)
            row:SetPoint("RIGHT", mContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

            -- Top Left: Online status + Player Name (+ Main tag) + Level + iLvl
            row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.nameText:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -6)
            row.nameText:SetPoint("RIGHT", row, "RIGHT", -95, 0)
            row.nameText:SetJustifyH("LEFT")
            row.nameText:SetWordWrap(false)

            -- Top Right: Onyxia Key Badge OR Durability % Badge
            row.keyText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            row.keyText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -6)

            -- Bottom Row: Lockouts OR Consumables & Buffs
            row.statusText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            row.statusText:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 6)
            row.statusText:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -8, 6)
            row.statusText:SetJustifyH("LEFT")
            row.statusText:SetWordWrap(false)

            self.matrixRows[i] = row
        end

        row:SetPoint("TOPLEFT", mContent, "TOPLEFT", 2, -((i - 1) * 45))
        local dot = m.online and "|cff38D975[On]|r " or "|cff666666[Off]|r "
        local ilvlTag = (m.ilvl and m.ilvl > 0) and (" | " .. GLF:FormatItemLevelBadge(m.ilvl)) or ""
        local mainChar = GLF.GetMainForCharacter and GLF:GetMainForCharacter(m.player)
        local mainTag = mainChar and string.format(" |cff66CCFF(%s)|r", mainChar) or ""

        row.nameText:SetText(dot .. Theme:ColorizeClass(m.player, m.class) .. mainTag .. " |cff8892A0(Lv" .. (m.level or 60) .. ")|r" .. ilvlTag)

        if self.matrixMode == "READINESS" then
            row.keyText:SetText(FormatDurabilityBadge(m.durabilityPct))

            local bm = tonumber(m.buffMask) or 0
            local hasFood = (bit.band(bm, 1) ~= 0)
            local hasElx = (bit.band(bm, 2) ~= 0)
            local buffStr = (hasFood and "|cff38D975[Fed]|r" or "|cff666666[NoFood]|r")
                .. (hasElx and " |cff66CCFF[Elx]|r" or "")

            row.statusText:SetText(string.format(
                "|cff8892A0HPot:|r %s | |cff8892A0MPot:|r %s | |cff8892A0Elx/Flask:|r %s | |cff8892A0Food:|r %s | |cff8892A0Bandage:|r %s  %s",
                FormatCountVal(m.healPots),
                FormatCountVal(m.manaPots),
                FormatCountVal(m.elixirs),
                FormatCountVal(m.foodCount),
                FormatCountVal(m.bandages),
                buffStr
            ))
        else
            row.keyText:SetText(m.onyxiaAttuned and "|cff38D975[Ony Key]|r" or "|cffF56565[No Key]|r")

            local bdStr  = FormatLockoutCell(m.instances["BARROW_DEEPS"], 8)
            local hsStr  = FormatLockoutCell(m.instances["HYJAL_SUMMIT"], 13)
            local onyStr = FormatLockoutCell(m.instances["ONYXIAS_LAIR"], 1)

            row.statusText:SetText(string.format("|cff8892A0Barrow(10):|r %s  |  |cff8892A0Hyjal(20):|r %s  |  |cff8892A0Onyxia(40):|r %s", bdStr, hsStr, onyStr))
        end

        -- Rich Tooltip with full Readiness & Lockout details on hover
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(selfRow)
            GameTooltip:SetOwner(selfRow, "ANCHOR_LEFT")
            GameTooltip:AddLine(Theme:ColorizeClass(m.player, m.class) .. (mainChar and (" |cff66CCFF(Main: " .. mainChar .. ")|r") or ""))
            GameTooltip:AddDoubleLine("Level / Equipped iLvl:", string.format("Lv.%d  |  %s", m.level or 60, GLF:FormatItemLevelBadge(m.ilvl)), 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Gear Durability:", string.format("%d%%", m.durabilityPct or 100), 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Onyxia Attunement:", m.onyxiaAttuned and "|cff38D975Drakefire Amulet Ready|r" or "|cffF56565Not Attuned|r", 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffE5B842Bag Raid Consumables:|r")
            GameTooltip:AddDoubleLine("Healing Potions / Healthstones:", tostring(m.healPots or 0), 0.85, 0.85, 0.85, 1, 1, 1)
            GameTooltip:AddDoubleLine("Mana Potions / Runes:", tostring(m.manaPots or 0), 0.85, 0.85, 0.85, 1, 1, 1)
            GameTooltip:AddDoubleLine("Elixirs / Flasks / Prot Pots:", tostring(m.elixirs or 0), 0.85, 0.85, 0.85, 1, 1, 1)
            GameTooltip:AddDoubleLine("Food / Weapon Oils / Stones:", tostring(m.foodCount or 0), 0.85, 0.85, 0.85, 1, 1, 1)
            GameTooltip:AddDoubleLine("Bandages:", tostring(m.bandages or 0), 0.85, 0.85, 0.85, 1, 1, 1)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        row:Show()
    end
    mContent:SetHeight(math.max(400, #matrix * 45 + 10))
end
