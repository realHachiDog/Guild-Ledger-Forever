-- ============================================================================
-- Guild Ledger: Forever - UI/Views/DungeonView.lua
-- Guild-Only Dungeon Group Finder UI
-- Features:
--   1. Dropdown Dungeon Selector & Default DPS Role
--   2. Officer / GM & Owner "X" Remove Buttons on Group & Solo Listings
--   3. Interactive Party Leader Sign-Up Popup (Shows Class, Role, Lv, iLvl + Invite / Decline)
--   4. Applicant Declined Notification Popup
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local DungeonView = {
    selectedDungeonKey = "STOCK",
    selectedPvPKey = "WSG_19",
    activeMode = nil, -- nil = Show Hero Chooser Landing; "DUNGEON" = Dungeons; "PVP" = Battlegrounds & World PvP; "SCHEDULED" = Scheduled Runs
    groupCards = {},
    soloCards = {},
    pvpCards = {},
    scheduledCards = {},
    scheduledCategory = "ALL",
    selectedSchedCategory = "DUNGEON",
    selectedSchedDungeonKey = "STRAT",
    selectedSchedPvPKey = "WSG_60",
    applicantQueue = {},
}
GLF.Views["DUNGEONS"] = DungeonView

function DungeonView:SetMode(mode)
    self.activeMode = mode
    self:MarkActiveModeSeen()
    if self.frame and self.frame:IsShown() then
        self:UpdateModeVisibility()
        self:Refresh()
    end
    if self.UpdateTabBadges then
        self:UpdateTabBadges()
    end
end

-- ============================================================================
-- Class Capability Mapping (Classic WoW / Forever)
-- ============================================================================
local CLASS_CAPABLE_ROLES = {
    WARRIOR = { TANK = true, DPS = true },
    PALADIN = { TANK = true, HEALER = true, DPS = true },
    DRUID   = { TANK = true, HEALER = true, DPS = true },
    SHAMAN  = { TANK = true, HEALER = true, DPS = true },
    PRIEST  = { HEALER = true, DPS = true },
    ROGUE   = { DPS = true },
    HUNTER  = { DPS = true },
    MAGE    = { DPS = true },
    WARLOCK = { DPS = true },
}

function DungeonView:GetClassRoleCapabilities(classFile)
    local cls = string.upper(classFile or "WARRIOR")
    return CLASS_CAPABLE_ROLES[cls] or { DPS = true }
end

-- ============================================================================
-- Interactive Sign-Up Modal for Applicants
-- ============================================================================
function DungeonView:GetOrCreateSignUpModal()
    if self.signUpModal then return self.signUpModal end

    local modal = CreateFrame("Frame", "GuildLedgerLFGSignUpModal", UIParent)
    modal:SetSize(400, 230)
    modal:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    modal:SetFrameStrata("FULLSCREEN_DIALOG")
    modal:SetToplevel(true)
    modal:SetFrameLevel(750)
    modal:SetClampedToScreen(true)
    modal:SetMovable(true)
    modal:EnableMouse(true)
    modal:RegisterForDrag("LeftButton")
    modal:SetScript("OnDragStart", modal.StartMoving)
    modal:SetScript("OnDragStop", modal.StopMovingOrSizing)
    Theme:ApplyPanelStyle(modal, { 0.05, 0.07, 0.12, 0.98 }, Theme.borderGold)
    modal:Hide()

    local hdr = CreateFrame("Frame", nil, modal)
    hdr:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
    hdr:SetHeight(32)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local hdrTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    hdrTitle:SetText("|cffE5B842SIGN UP FOR DUNGEON GROUP|r")

    local closeBtn = Widgets:CreateButton(hdr, "X", 24, 22, function()
        modal:Hide()
    end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    local dungeonLine = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    dungeonLine:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 16, -14)
    dungeonLine:SetPoint("RIGHT", modal, "RIGHT", -16, 0)
    dungeonLine:SetJustifyH("LEFT")
    modal.dungeonLine = dungeonLine

    local leaderLine = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    leaderLine:SetPoint("TOPLEFT", dungeonLine, "BOTTOMLEFT", 0, -6)
    leaderLine:SetPoint("RIGHT", modal, "RIGHT", -16, 0)
    leaderLine:SetJustifyH("LEFT")
    modal.leaderLine = leaderLine

    local promptLine = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    promptLine:SetPoint("TOPLEFT", leaderLine, "BOTTOMLEFT", 0, -12)
    promptLine:SetPoint("RIGHT", modal, "RIGHT", -16, 0)
    promptLine:SetJustifyH("LEFT")
    promptLine:SetText("Choose your role for this dungeon run:")
    modal.promptLine = promptLine

    local roleButtons = {}
    local roles = {
        { id = "TANK", label = "|TInterface\\Icons\\Ability_Warrior_DefensiveStance:16:16:0:0|t  |cff66CCFFTANK|r" },
        { id = "HEALER", label = "|TInterface\\Icons\\Spell_Holy_HolyBolt:16:16:0:0|t  |cff38D975HEAL|r" },
        { id = "DPS", label = "|TInterface\\Icons\\Ability_DualWield:16:16:0:0|t  |cffFF7D0ADPS|r" },
    }

    local function SelectRole(roleId)
        modal.selectedRole = roleId
        for _, btn in pairs(roleButtons) do
            if btn.roleId == roleId then
                Theme:ApplyPanelStyle(btn, { 0.14, 0.28, 0.38, 0.98 }, Theme.borderGold)
                btn:SetAlpha(1.0)
            elseif btn.isEnabled then
                Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
                btn:SetAlpha(0.85)
            else
                Theme:ApplyPanelStyle(btn, Theme.bgInput, Theme.borderSubtle)
                btn:SetAlpha(0.35)
            end
        end
    end
    modal.SelectRole = SelectRole

    for idx, r in ipairs(roles) do
        local btn = Widgets:CreateButton(modal, r.label, 114, 34, function()
            SelectRole(r.id)
        end)
        btn.roleId = r.id
        btn.isEnabled = true
        if idx == 1 then
            btn:SetPoint("TOPLEFT", promptLine, "BOTTOMLEFT", 0, -10)
        else
            btn:SetPoint("LEFT", roleButtons[roles[idx - 1].id], "RIGHT", 13, 0)
        end
        roleButtons[r.id] = btn
    end
    modal.roleButtons = roleButtons

    local confirmBtn = Widgets:CreateButton(modal, "Confirm Sign Up", 170, 30, function()
        if modal.targetGroup and modal.selectedRole then
            if modal.targetGroup.isTest then
                GLF:Print(string.format("|cffFFD700[LFG Test]|r Simulated Sign-Up for |cff66CCFF%s|r as |cff00FFB0%s|r!", modal.targetGroup.leader, modal.selectedRole))
            elseif GLF.Modules.LFGManager then
                GLF.Modules.LFGManager:SignUpForGroup(modal.targetGroup.leader, modal.selectedRole, modal.targetGroup.dungeonKey)
            end
        end
        modal:Hide()
    end, true)
    confirmBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 16, 16)
    modal.confirmBtn = confirmBtn

    local cancelBtn = Widgets:CreateButton(modal, "Cancel", 110, 30, function()
        modal:Hide()
    end)
    cancelBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -16, 16)

    self.signUpModal = modal
    return modal
end

function DungeonView:OpenSignUpModal(groupListing)
    if not groupListing then return end
    local modal = self:GetOrCreateSignUpModal()
    modal.targetGroup = groupListing

    local dMeta = GLF:GetDungeonInfo(groupListing.dungeonKey)
    local dName = (dMeta and dMeta.name) or groupListing.dungeonKey or "Dungeon"
    local minLv = (dMeta and dMeta.minLevel) or 15
    local maxLv = (dMeta and dMeta.maxLevel) or 60

    modal.dungeonLine:SetText(string.format("|cffFFD700%s|r |cff8892A0(%d-%d)|r | |cff66CCFF%d/5 Members|r", dName, minLv, maxLv, groupListing.memberCount or 1))

    local neededBadges = {}
    if groupListing.needTank then table.insert(neededBadges, "|cff66CCFF[TANK]|r") end
    if groupListing.needHealer then table.insert(neededBadges, "|cff38D975[HEAL]|r") end
    if groupListing.needDPS then table.insert(neededBadges, "|cffFF7D0A[DPS]|r") end
    local needStr = (#neededBadges > 0) and table.concat(neededBadges, " ") or "|cff38D975[Full]|r"

    local ldrColor = Theme:ColorizeClass(groupListing.leader, groupListing.class)
    modal.leaderLine:SetText(string.format("Leader: %s (Lv%d | %s)  |  Needed: %s", ldrColor, groupListing.level or 60, GLF:FormatItemLevelBadge(groupListing.ilvl), needStr))

    -- Check local player class capabilities
    local _, myClass = UnitClass("player")
    local caps = self:GetClassRoleCapabilities(myClass)

    for roleId, btn in pairs(modal.roleButtons) do
        local canDo = caps[roleId] and true or false
        btn.isEnabled = canDo
        if canDo then
            btn:Enable()
            btn:SetAlpha(0.85)
        else
            btn:Disable()
            btn:SetAlpha(0.35)
        end
    end

    -- Check if DPS slots are full (group does not need DPS, or 3 DPS already present)
    local isDpsFull = (groupListing.needDPS == false)
    local curDpsCount = 0
    for _, m in ipairs(groupListing.members or {}) do
        if m.role == "DPS" then curDpsCount = curDpsCount + 1 end
    end
    if curDpsCount >= 3 then
        isDpsFull = true
    end

    local isHybrid = (caps.TANK or caps.HEALER) and true or false

    for roleId, btn in pairs(modal.roleButtons) do
        local canDo = caps[roleId] and true or false
        if roleId == "DPS" and isDpsFull and isHybrid then
            canDo = false -- Hybrids cannot take a 4th DPS slot when DPS is full!
        end
        btn.isEnabled = canDo
        if canDo then
            btn:Enable()
            btn:SetAlpha(0.85)
        else
            btn:Disable()
            btn:SetAlpha(0.35)
        end
    end

    -- Default selection
    local defaultRole = "DPS"
    if caps.TANK and groupListing.needTank then
        defaultRole = "TANK"
    elseif caps.HEALER and groupListing.needHealer then
        defaultRole = "HEALER"
    elseif caps.DPS and not isDpsFull then
        defaultRole = "DPS"
    elseif self.selectedMyRole and caps[self.selectedMyRole] and (self.selectedMyRole ~= "DPS" or not isDpsFull) then
        defaultRole = self.selectedMyRole
    elseif caps.TANK then
        defaultRole = "TANK"
    elseif caps.HEALER then
        defaultRole = "HEALER"
    else
        defaultRole = "DPS"
    end

    modal.SelectRole(defaultRole)
    modal:Show()
    modal:Raise()
end

-- ============================================================================
-- Interactive Party Role Editor for Party Leader & Officers
-- Allows the Leader to switch roles for any party member with 1 click
-- ============================================================================
function DungeonView:GetOrCreatePartyRoleEditor()
    if self.partyRoleEditor then return self.partyRoleEditor end

    local modal = CreateFrame("Frame", "GuildLedgerLFGPartyRoleEditor", UIParent)
    modal:SetSize(460, 310)
    modal:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    modal:SetFrameStrata("FULLSCREEN_DIALOG")
    modal:SetToplevel(true)
    modal:SetFrameLevel(770)
    modal:SetClampedToScreen(true)
    modal:SetMovable(true)
    modal:EnableMouse(true)
    modal:RegisterForDrag("LeftButton")
    modal:SetScript("OnDragStart", modal.StartMoving)
    modal:SetScript("OnDragStop", modal.StopMovingOrSizing)
    Theme:ApplyPanelStyle(modal, { 0.05, 0.07, 0.12, 0.98 }, Theme.borderGold)
    modal:Hide()

    local hdr = CreateFrame("Frame", nil, modal)
    hdr:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
    hdr:SetHeight(32)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local hdrTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    hdrTitle:SetText("|cffE5B842PARTY ROLE EDITOR|r")

    local closeBtn = Widgets:CreateButton(hdr, "X", 24, 22, function()
        modal:Hide()
    end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    local subTitle = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subTitle:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 14, -8)
    subTitle:SetPoint("RIGHT", modal, "RIGHT", -14, 0)
    subTitle:SetJustifyH("LEFT")
    subTitle:SetText("Assign or switch roles for your party. Needed roles update automatically.")
    modal.subTitle = subTitle

    local memberRows = {}
    for i = 1, 5 do
        local row = CreateFrame("Frame", nil, modal)
        row:SetHeight(38)
        row:SetPoint("LEFT", modal, "LEFT", 14, 0)
        row:SetPoint("RIGHT", modal, "RIGHT", -14, 0)
        row:SetPoint("TOPLEFT", subTitle, "BOTTOMLEFT", 0, -6 - ((i - 1) * 42))
        Theme:ApplyPanelStyle(row, Theme.bgCard, Theme.borderSubtle)

        row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.nameText:SetPoint("LEFT", row, "LEFT", 10, 0)
        row.nameText:SetWidth(150)
        row.nameText:SetJustifyH("LEFT")
        row.nameText:SetWordWrap(false)

        local dpsBtn = Widgets:CreateButton(row, "DPS", 66, 26)
        dpsBtn:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        row.dpsBtn = dpsBtn

        local healBtn = Widgets:CreateButton(row, "HEAL", 66, 26)
        healBtn:SetPoint("RIGHT", dpsBtn, "LEFT", -6, 0)
        row.healBtn = healBtn

        local tankBtn = Widgets:CreateButton(row, "TANK", 66, 26)
        tankBtn:SetPoint("RIGHT", healBtn, "LEFT", -6, 0)
        row.tankBtn = tankBtn

        memberRows[i] = row
    end
    modal.memberRows = memberRows

    local closeBottomBtn = Widgets:CreateButton(modal, "Done", 100, 26, function()
        modal:Hide()
    end, true)
    closeBottomBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -14, 10)

    self.partyRoleEditor = modal
    return modal
end

function DungeonView:OpenPartyRoleEditor(groupListing)
    local modal = self:GetOrCreatePartyRoleEditor()
    local gdb = GLF:GetGuildDB()
    local myName = GLF:GetPlayerShortName()

    local targetGroup = groupListing
    if not targetGroup then
        if gdb and gdb.lfg and gdb.lfg.groups then
            targetGroup = gdb.lfg.groups[myName]
            if not targetGroup and GLF.Modules.LFGManager and GLF.Modules.LFGManager._activeListingKey then
                targetGroup = gdb.lfg.groups[GLF.Modules.LFGManager._activeListingKey]
            end
        end
    end

    if not targetGroup or not targetGroup.members or #targetGroup.members == 0 then
        if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetCurrentPartyMembers then
            targetGroup = {
                leader = myName,
                members = GLF.Modules.LFGManager:GetCurrentPartyMembers(),
            }
        else
            local _, myClass = UnitClass("player")
            targetGroup = {
                leader = myName,
                members = { { name = myName, class = myClass or "WARRIOR", isLeader = true, role = self.selectedMyRole or "DPS" } }
            }
        end
    end
    modal.targetGroup = targetGroup

    local members = targetGroup.members or {}
    for i = 1, 5 do
        local row = modal.memberRows[i]
        local m = members[i]
        if m then
            local isLead = m.isLeader or GLF:IsSamePlayer(m.name, targetGroup.leader)
            local leadTag = isLead and " |cffFFD700(L)|r" or ""
            row.nameText:SetText(Theme:ColorizeClass(m.name, m.class) .. leadTag)

            local caps = self:GetClassRoleCapabilities(m.class)
            local curRole = m.role or "DPS"

            local function SetupRoleBtn(btn, roleId, label, canDo)
                btn:SetText(label)
                if not canDo then
                    btn:Disable()
                    btn:SetAlpha(0.25)
                    Theme:ApplyPanelStyle(btn, Theme.bgInput, Theme.borderSubtle)
                else
                    btn:Enable()
                    btn:SetAlpha(1.0)
                    if curRole == roleId then
                        Theme:ApplyPanelStyle(btn, { 0.14, 0.28, 0.38, 0.98 }, Theme.borderGold)
                        btn:SetText("|cffFFD700" .. label .. "|r")
                    else
                        Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
                    end
                    btn:SetScript("OnClick", function()
                        if targetGroup.isTest then
                            m.role = roleId
                            GLF:Print(string.format("|cffFFD700[LFG Test]|r Switched %s's role to |cffFFD700%s|r", m.name, roleId))
                        else
                            if GLF.Modules.LFGManager then
                                GLF.Modules.LFGManager:AssignMemberRole(m.name, roleId)
                            end
                            m.role = roleId
                        end
                        self:OpenPartyRoleEditor(targetGroup)
                        if not targetGroup.isTest then
                            self:Refresh()
                        end
                    end)
                end
            end

            SetupRoleBtn(row.tankBtn, "TANK", "TANK", caps.TANK)
            SetupRoleBtn(row.healBtn, "HEALER", "HEAL", caps.HEALER)
            SetupRoleBtn(row.dpsBtn, "DPS", "DPS", caps.DPS)

            row:Show()
        else
            row:Hide()
        end
    end

    modal:Show()
    modal:Raise()
end

-- ============================================================================
-- Party Leader Role Assist Prompt for Addon-less Hybrids
-- ============================================================================
function DungeonView:GetOrCreateRoleAssistPopup()
    if self.roleAssistPopup then return self.roleAssistPopup end

    local pop = CreateFrame("Frame", "GuildLedgerLFGRoleAssistPopup", UIParent)
    pop:SetSize(380, 150)
    pop:SetPoint("TOP", UIParent, "TOP", 0, -110)
    pop:SetFrameStrata("FULLSCREEN_DIALOG")
    pop:SetToplevel(true)
    pop:SetFrameLevel(760)
    pop:SetClampedToScreen(true)
    pop:SetMovable(true)
    pop:EnableMouse(true)
    pop:RegisterForDrag("LeftButton")
    pop:SetScript("OnDragStart", pop.StartMoving)
    pop:SetScript("OnDragStop", pop.StopMovingOrSizing)
    Theme:ApplyPanelStyle(pop, { 0.06, 0.08, 0.13, 0.98 }, Theme.borderGold)
    pop:Hide()

    local hdr = CreateFrame("Frame", nil, pop)
    hdr:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -1)
    hdr:SetHeight(30)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local hdrTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    hdrTitle:SetText("|cffE5B842PARTY ROLE ASSIGNMENT|r")

    local closeBtn = Widgets:CreateButton(hdr, "X", 22, 20, function()
        pop:Hide()
    end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    local memberLine = pop:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    memberLine:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 14, -10)
    memberLine:SetPoint("RIGHT", pop, "RIGHT", -14, 0)
    memberLine:SetJustifyH("LEFT")
    pop.memberLine = memberLine

    local promptLine = pop:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    promptLine:SetPoint("TOPLEFT", memberLine, "BOTTOMLEFT", 0, -4)
    promptLine:SetPoint("RIGHT", pop, "RIGHT", -14, 0)
    promptLine:SetJustifyH("LEFT")
    promptLine:SetText("New party member has no role assigned. Select role:")
    pop.promptLine = promptLine

    local btnContainer = CreateFrame("Frame", nil, pop)
    btnContainer:SetPoint("TOPLEFT", promptLine, "BOTTOMLEFT", 0, -10)
    btnContainer:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -14, 12)
    pop.btnContainer = btnContainer

    pop.buttons = {}
    local roleDefs = {
        { id = "TANK", label = "|TInterface\\Icons\\Ability_Warrior_DefensiveStance:14:14:0:0|t |cff66CCFFTank|r" },
        { id = "HEALER", label = "|TInterface\\Icons\\Spell_Holy_HolyBolt:14:14:0:0|t |cff38D975Healer|r" },
        { id = "DPS", label = "|TInterface\\Icons\\Ability_DualWield:14:14:0:0|t |cffFF7D0ADPS|r" },
    }
    for _, r in ipairs(roleDefs) do
        local btn = Widgets:CreateButton(btnContainer, r.label, 90, 28, function()
            if pop.targetMember then
                if pop.isTest then
                    GLF:Print(string.format("|cffFFD700[LFG Test]|r Assigned role |cffFFD700%s|r to %s", r.id, pop.targetMember))
                elseif GLF.Modules.LFGManager then
                    GLF.Modules.LFGManager:AssignMemberRole(pop.targetMember, r.id)
                end
            end
            pop:Hide()
        end)
        btn.roleId = r.id
        pop.buttons[r.id] = btn
    end

    local skipBtn = Widgets:CreateButton(btnContainer, "Skip", 60, 28, function()
        pop:Hide()
    end)
    pop.skipBtn = skipBtn

    self.roleAssistPopup = pop
    return pop
end

function DungeonView:OpenRoleAssistPopup(info)
    if not info or not info.name then return end
    local pop = self:GetOrCreateRoleAssistPopup()
    pop.targetMember = info.name
    pop.isTest = info.isTest

    local cColor = Theme:ColorizeClass(info.name, info.class)
    pop.memberLine:SetText(string.format("Member: %s |cff8892A0(%s)|r", cColor, info.class or "Hybrid"))

    local caps = self:GetClassRoleCapabilities(info.class)
    local activeRoles = {}
    if caps.TANK then table.insert(activeRoles, "TANK") end
    if caps.HEALER then table.insert(activeRoles, "HEALER") end
    if caps.DPS then table.insert(activeRoles, "DPS") end

    for _, btn in pairs(pop.buttons) do
        btn:Hide()
        btn:ClearAllPoints()
    end

    local prev = nil
    for _, rId in ipairs(activeRoles) do
        local btn = pop.buttons[rId]
        if btn then
            btn:Show()
            if not prev then
                btn:SetPoint("LEFT", pop.btnContainer, "LEFT", 0, 0)
            else
                btn:SetPoint("LEFT", prev, "RIGHT", 8, 0)
            end
            prev = btn
        end
    end

    pop.skipBtn:ClearAllPoints()
    if prev then
        pop.skipBtn:SetPoint("LEFT", prev, "RIGHT", 12, 0)
    else
        pop.skipBtn:SetPoint("LEFT", pop.btnContainer, "LEFT", 0, 0)
    end
    pop.skipBtn:Show()

    pop:Show()
    pop:Raise()
end

-- ============================================================================
-- Custom Polestar-Style Interactive Sign-Up Popup for Party Leader
-- Uses FULLSCREEN_DIALOG strata & avoids Manners's center-top secure button area
-- ============================================================================
function DungeonView:GetOrCreateApplicantPopup()
    if self.applicantPopup then return self.applicantPopup end

    local pop = CreateFrame("Frame", "GuildLedgerLFGApplicantPopup", UIParent)
    pop:SetSize(380, 170)
    pop:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 45, -115)
    pop:SetFrameStrata("FULLSCREEN_DIALOG")
    pop:SetToplevel(true)
    pop:SetFrameLevel(700)
    pop:SetClampedToScreen(true)
    pop:SetMovable(true)
    pop:EnableMouse(true)
    pop:RegisterForDrag("LeftButton")
    pop:SetScript("OnDragStart", pop.StartMoving)
    pop:SetScript("OnDragStop", function(selfFrame)
        selfFrame:StopMovingOrSizing()
        selfFrame.userDragged = true
    end)
    Theme:ApplyPanelStyle(pop, { 0.06, 0.08, 0.12, 0.99 }, Theme.borderGold)
    pop:Hide()

    local hdr = CreateFrame("Frame", nil, pop)
    hdr:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -1)
    hdr:SetHeight(32)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local hdrTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    hdrTitle:SetText("|cffE5B842NEW DUNGEON GROUP SIGN-UP!|r")
    pop.hdrTitle = hdrTitle

    local closeBtn = Widgets:CreateButton(hdr, "X", 24, 22, function()
        table.remove(self.applicantQueue, 1)
        self:ShowNextApplicantPopup()
    end)
    closeBtn:SetFrameStrata("FULLSCREEN_DIALOG")
    closeBtn:SetFrameLevel(712)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    local playerLine = pop:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    playerLine:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 14, -14)
    playerLine:SetPoint("RIGHT", pop, "RIGHT", -14, 0)
    playerLine:SetJustifyH("LEFT")
    pop.playerLine = playerLine

    local statsLine = pop:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    statsLine:SetPoint("TOPLEFT", playerLine, "BOTTOMLEFT", 0, -8)
    statsLine:SetPoint("RIGHT", pop, "RIGHT", -14, 0)
    statsLine:SetJustifyH("LEFT")
    pop.statsLine = statsLine

    local dungeonLine = pop:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dungeonLine:SetPoint("TOPLEFT", statsLine, "BOTTOMLEFT", 0, -6)
    dungeonLine:SetPoint("RIGHT", pop, "RIGHT", -14, 0)
    dungeonLine:SetJustifyH("LEFT")
    pop.dungeonLine = dungeonLine

    local lastPopupClickTime = 0

    local inviteBtn = Widgets:CreateButton(pop, "Invite to Party", 160, 28, function()
        if (GetTime() - lastPopupClickTime) < 0.25 then return end
        lastPopupClickTime = GetTime()
        local current = table.remove(self.applicantQueue, 1)
        if current then
            if current.isTest then
                GLF:Print("|cffFFD700[LFG Test]|r Simulated Invite for |cff66CCFF" .. current.name .. "|r accepted!")
            else
                GLF.Compat.InviteUnit(current.name)
                GLF:Print("Invited |cff66CCFF" .. current.name .. "|r to your party.")
            end
        end
        self:ShowNextApplicantPopup()
    end, true)
    inviteBtn:SetFrameStrata("FULLSCREEN_DIALOG")
    inviteBtn:SetFrameLevel(712)
    inviteBtn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    inviteBtn:SetPoint("BOTTOMLEFT", pop, "BOTTOMLEFT", 14, 14)

    local declineBtn = Widgets:CreateButton(pop, "Decline", 160, 28, function()
        if (GetTime() - lastPopupClickTime) < 0.25 then return end
        lastPopupClickTime = GetTime()
        local current = table.remove(self.applicantQueue, 1)
        if current then
            if current.isTest then
                GLF:Print("|cffFFD700[LFG Test]|r Simulated Decline for |cff66CCFF" .. current.name .. "|r.")
            elseif GLF.Modules.LFGManager then
                GLF.Modules.LFGManager:DeclineGroupApplicant(current.name, current.dungeonKey)
                GLF:Print("Declined |cff8892A0" .. current.name .. "|r's application.")
            end
        end
        self:ShowNextApplicantPopup()
    end)
    declineBtn:SetFrameStrata("FULLSCREEN_DIALOG")
    declineBtn:SetFrameLevel(712)
    declineBtn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    declineBtn:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -14, 14)

    self.applicantPopup = pop
    return pop
end

function DungeonView:ShowNextApplicantPopup()
    local pop = self:GetOrCreateApplicantPopup()
    local current = self.applicantQueue[1]
    if not current then
        pop:Hide()
        return
    end

    if not pop.userDragged then
        pop:ClearAllPoints()
        if _G.GuildLedgerForeverMainFrame and _G.GuildLedgerForeverMainFrame:IsShown() then
            pop:SetPoint("BOTTOMRIGHT", _G.GuildLedgerForeverMainFrame, "TOPRIGHT", 0, 8)
        else
            pop:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 45, -115)
        end
    end

    local dMeta = GLF:GetDungeonInfo(current.dungeonKey)
    local dName = (dMeta and dMeta.name) or (current.dungeonKey ~= "" and current.dungeonKey) or "Your Dungeon Group"
    local qCountStr = (#self.applicantQueue > 1) and string.format(" |cff8892A0(1 of %d)|r", #self.applicantQueue) or ""

    local appMain = GLF.GetMainForCharacter and GLF:GetMainForCharacter(current.name)
    local appMainTag = appMain and string.format(" |cff66CCFF(Main: %s)|r", appMain) or ""

    pop.hdrTitle:SetText("|cffE5B842NEW DUNGEON SIGN-UP!|r" .. qCountStr)
    pop.playerLine:SetText(string.format("%s%s |cff8892A0(%s)|r", Theme:ColorizeClass(current.name, current.class), appMainTag, current.class or "Adventurer"))
    pop.statsLine:SetText(string.format("Role: %s  |  Level |cffFFFFFF%d|r  |  %s", Theme:FormatRoleBadge(current.role), current.level or 60, GLF:FormatItemLevelBadge(current.ilvl)))
    pop.dungeonLine:SetText("Applying for: |cffFFD700" .. dName .. "|r")

    pop:Show()
    pop:Raise()
end

function DungeonView:EnqueueApplicantPopup(appRecord)
    if not appRecord or not appRecord.name then return end
    -- Replace if same player is already in popup queue
    for i, existing in ipairs(self.applicantQueue) do
        if existing.name == appRecord.name then
            self.applicantQueue[i] = appRecord
            self:ShowNextApplicantPopup()
            return
        end
    end
    table.insert(self.applicantQueue, appRecord)
    self:ShowNextApplicantPopup()
end

-- ============================================================================
-- LFG Push Notification Toast Card
-- Draggable, persistent position in settings, auto-fade (8s), "X" close button,
-- and "View Group" action button to open the Dungeon Finder.
-- ============================================================================
function DungeonView:GetOrCreateLFGToast()
    if self.lfgToast then return self.lfgToast end

    local toast = CreateFrame("Frame", "GuildLedgerLFGPushToast", UIParent)
    toast:SetSize(350, 84)
    toast:SetFrameStrata("FULLSCREEN_DIALOG")
    toast:SetToplevel(true)
    toast:SetFrameLevel(650)
    toast:SetClampedToScreen(true)
    toast:SetMovable(true)
    toast:EnableMouse(true)
    toast:RegisterForDrag("LeftButton")

    toast:SetScript("OnDragStart", toast.StartMoving)
    toast:SetScript("OnDragStop", function(selfFrame)
        selfFrame:StopMovingOrSizing()
        local point, _, relPoint, xOfs, yOfs = selfFrame:GetPoint(1)
        if GLF.db and GLF.db.settings then
            GLF.db.settings.lfgToastPosition = {
                point = point or "TOP",
                relPoint = relPoint or "TOP",
                x = xOfs or 0,
                y = yOfs or -140,
            }
        end
    end)

    Theme:ApplyPanelStyle(toast, { 0.05, 0.07, 0.11, 0.96 }, Theme.borderGold)
    toast:Hide()

    -- Header row
    local hdrIcon = toast:CreateTexture(nil, "OVERLAY")
    hdrIcon:SetSize(16, 16)
    hdrIcon:SetPoint("TOPLEFT", toast, "TOPLEFT", 10, -8)
    hdrIcon:SetTexture("Interface\\Icons\\INV_Misc_GroupNeedMore")

    local hdrTitle = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("LEFT", hdrIcon, "RIGHT", 6, 0)
    hdrTitle:SetText("|cffE5B842NEW DUNGEON GROUP!|r")

    -- Small "X" close button in top right
    local closeBtn = Widgets:CreateButton(toast, "X", 20, 18, function()
        toast:Hide()
        toast:SetScript("OnUpdate", nil)
    end)
    closeBtn:SetPoint("TOPRIGHT", toast, "TOPRIGHT", -8, -7)

    -- Line 1: Dungeon Name & Level range
    local dungeonLine = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    dungeonLine:SetPoint("TOPLEFT", toast, "TOPLEFT", 10, -28)
    dungeonLine:SetPoint("RIGHT", toast, "RIGHT", -96, 0)
    dungeonLine:SetJustifyH("LEFT")
    dungeonLine:SetWordWrap(false)
    toast.dungeonLine = dungeonLine

    -- Line 2: Leader & Needs
    local leaderLine = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    leaderLine:SetPoint("TOPLEFT", dungeonLine, "BOTTOMLEFT", 0, -4)
    leaderLine:SetPoint("RIGHT", toast, "RIGHT", -96, 0)
    leaderLine:SetJustifyH("LEFT")
    leaderLine:SetWordWrap(false)
    toast.leaderLine = leaderLine

    -- Line 3: Note
    local noteLine = toast:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noteLine:SetPoint("TOPLEFT", leaderLine, "BOTTOMLEFT", 0, -3)
    noteLine:SetPoint("RIGHT", toast, "RIGHT", -96, 0)
    noteLine:SetJustifyH("LEFT")
    noteLine:SetWordWrap(false)
    toast.noteLine = noteLine

    -- "View" Action Button
    local viewBtn = Widgets:CreateButton(toast, "View Group", 86, 22, function()
        toast:Hide()
        toast:SetScript("OnUpdate", nil)
        if GLF.UI and GLF.UI.OpenView then
            GLF.UI:OpenView("DUNGEONS")
        elseif GLF.UI and GLF.UI.ToggleMainWindow then
            GLF.UI:ToggleMainWindow("DUNGEONS")
        end
    end, true)
    viewBtn:SetPoint("BOTTOMRIGHT", toast, "BOTTOMRIGHT", -8, 8)
    toast.viewBtn = viewBtn

    -- Hover pause behavior
    toast:SetScript("OnEnter", function(selfFrame)
        selfFrame.isHovered = true
        selfFrame:SetAlpha(1.0)
    end)
    toast:SetScript("OnLeave", function(selfFrame)
        selfFrame.isHovered = false
    end)

    self.lfgToast = toast
    return toast
end

function DungeonView:ShowLFGToast(listing, isTest)
    if not listing then return end
    if not isTest and GLF.db and GLF.db.settings and GLF.db.settings.lfgToastEnabled == false then
        return
    end

    -- Automatically suppress LFG / Group toasts while player is inside an instance (Dungeon, Raid, BG)
    if not isTest and GLF.IsPlayerInInstance and GLF:IsPlayerInInstance() then
        GLF:Debug("LFG: Toast suppressed because player is currently inside an instance.")
        return
    end

    local toast = self:GetOrCreateLFGToast()

    -- Restore persistent position
    toast:ClearAllPoints()
    local pos = GLF.db and GLF.db.settings and GLF.db.settings.lfgToastPosition
    if pos and pos.point and pos.x and pos.y then
        toast:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)
    else
        toast:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end

    local isPvP = (listing.pvpKey ~= nil) or (listing.category == "BG" or listing.category == "WPVP")
    local dName, minLv, maxLv, needStr

    if isPvP then
        local pMeta = GLF:GetPvPActivityInfo(listing.pvpKey)
        dName = (pMeta and pMeta.label) or listing.pvpKey or "Battleground Premade"
        minLv = pMeta and pMeta.minLevel or 10
        maxLv = pMeta and pMeta.maxLevel or 60
        needStr = string.format("%d/%d Members", listing.memberCount or 1, listing.maxSize or (pMeta and pMeta.maxSize) or 10)
    else
        local dMeta = GLF:GetDungeonInfo(listing.dungeonKey)
        dName = (dMeta and dMeta.name) or listing.dungeonKey or "Dungeon Group"
        minLv = dMeta and dMeta.minLevel or 15
        maxLv = dMeta and dMeta.maxLevel or 60

        local roles = {}
        if listing.needTank then table.insert(roles, "|cff66CCFFTank|r") end
        if listing.needHealer then table.insert(roles, "|cff38D975Heal|r") end
        if listing.needDPS then table.insert(roles, "|cffF56565DPS|r") end
        needStr = (#roles > 0) and table.concat(roles, "/") or "Any"
    end

    toast.dungeonLine:SetText(string.format("|cffFFD700%s|r |cff8892A0(%d-%d)|r", dName, minLv, maxLv))
    local ldrColor = Theme:ColorizeClass(listing.leader or "Leader", listing.class or "WARRIOR")
    toast.leaderLine:SetText(string.format("By: %s  |  Need: [%s]", ldrColor, needStr))

    local noteText = listing.note and listing.note ~= "" and string.format("\"%s\"", listing.note) or "Guild group forming now!"
    toast.noteLine:SetText(noteText)

    -- Auto-fade countdown (8 seconds)
    toast.remainingTime = 8.0
    toast.isHovered = false
    toast:SetAlpha(1.0)
    toast:Show()
    toast:Raise()

    toast:SetScript("OnUpdate", function(selfFrame, elapsed)
        if selfFrame.isHovered then return end
        selfFrame.remainingTime = (selfFrame.remainingTime or 8.0) - elapsed
        if selfFrame.remainingTime <= 1.0 and selfFrame.remainingTime > 0 then
            selfFrame:SetAlpha(math.max(0, selfFrame.remainingTime))
        elseif selfFrame.remainingTime <= 0 then
            selfFrame:Hide()
            selfFrame:SetScript("OnUpdate", nil)
        end
    end)

    if GLF.PlayLFGSound then
        GLF:PlayLFGSound()
    elseif PlaySound and GLF.db and GLF.db.settings and GLF.db.settings.soundAlerts then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
    end
end

-- ============================================================================
-- Main Dungeon Finder View
-- ============================================================================
function DungeonView:GetDefaultDungeonKeyForLevel()
    local myLevel = UnitLevel("player") or 25
    for _, d in ipairs(GLF.Data.Dungeons or {}) do
        if myLevel >= d.minLevel and myLevel <= d.maxLevel then
            return d.key
        end
    end
    return "RFC"
end

function DungeonView:BuildDungeonDropdownItems()
    local items = {}
    for _, d in ipairs(GLF.Data.Dungeons or {}) do
        local tag = d.isForeverNew and "|cff66CCFF[NEW]|r " or ""
        table.insert(items, {
            value = d.key,
            text = string.format("%s|cffFFD700%s|r |cff8892A0(%d-%d)|r", tag, d.name, d.minLevel, d.maxLevel),
        })
    end
    return items
end

function DungeonView:BuildPvPDropdownItems()
    local items = {}
    for _, act in ipairs(GLF.Data.PvPActivities or {}) do
        local tag = (act.category == "WPVP") and "|cffFF7D0A[WPvP]|r " or "|cffF56565[BG]|r "
        table.insert(items, {
            value = act.key,
            text = string.format("%s|cffFFD700%s|r |cff8892A0(Max: %d)|r", tag, act.label, act.maxSize),
        })
    end
    return items
end

function DungeonView:LayoutComposerButtons()
    if not self.delistBtn or not self.composer then return end
    self.delistBtn:ClearAllPoints()
    self.delistBtn:SetPoint("BOTTOMRIGHT", self.composer, "BOTTOMRIGHT", -12, 10)

    local prev = self.delistBtn
    if self.listSoloBtn and self.listSoloBtn:IsShown() then
        self.listSoloBtn:ClearAllPoints()
        self.listSoloBtn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
        prev = self.listSoloBtn
    end

    if self.listGroupBtn and self.listGroupBtn:IsShown() then
        self.listGroupBtn:ClearAllPoints()
        self.listGroupBtn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
        prev = self.listGroupBtn
    end

    if self.editPartyBtn and self.editPartyBtn:IsShown() then
        self.editPartyBtn:ClearAllPoints()
        self.editPartyBtn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
        prev = self.editPartyBtn
    end

    if self.announceBtn and self.announceBtn:IsShown() then
        self.announceBtn:ClearAllPoints()
        self.announceBtn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
        prev = self.announceBtn
    end
end

function DungeonView:UpdateModeVisibility()
    if not self.frame then return end

    -- Update Tab Button Highlights if initialized
    if self.tabDungeonBtn and self.tabPvPBtn and self.tabSchedBtn then
        local isDg = (self.activeMode == "DUNGEON")
        local isPvP = (self.activeMode == "PVP")
        local isSched = (self.activeMode == "SCHEDULED")

        Theme:ApplyPanelStyle(self.tabDungeonBtn, isDg and { 0.12, 0.22, 0.32, 0.98 } or Theme.bgCard, isDg and Theme.borderCyan or Theme.borderSubtle)
        Theme:ApplyPanelStyle(self.tabPvPBtn, isPvP and { 0.25, 0.10, 0.12, 0.98 } or Theme.bgCard, isPvP and { 1.0, 0.28, 0.28, 1.0 } or Theme.borderSubtle)
        Theme:ApplyPanelStyle(self.tabSchedBtn, isSched and { 0.22, 0.18, 0.08, 0.98 } or Theme.bgCard, isSched and Theme.borderGold or Theme.borderSubtle)
    end

    if not self.activeMode then
        -- Show Hero Landing, hide Dungeon, PvP & Scheduled views
        if self.heroLanding then self.heroLanding:Show() end
        if self.composer then self.composer:Hide() end
        if self.grpHeader then self.grpHeader:Hide() end
        if self.grpCanvas then self.grpCanvas:Hide() end
        if self.soloCanvas then self.soloCanvas:Hide() end
        if self.soloHeader then self.soloHeader:Hide() end
        if self.pvpHeader then self.pvpHeader:Hide() end
        if self.pvpCanvas then self.pvpCanvas:Hide() end
        if self.schedHeader then self.schedHeader:Hide() end
        if self.schedCanvas then self.schedCanvas:Hide() end
        if self.switchModeBtn then self.switchModeBtn:Hide() end
    elseif self.activeMode == "DUNGEON" then
        if self.heroLanding then self.heroLanding:Hide() end
        if self.composer then self.composer:Show() end
        if self.compTitle then
            local dgTitle = L["LFG_DG_TITLE_HDR"] or "GUILD DUNGEON FINDER"
            local dgSub = L["LFG_DG_SUB_HDR"] or "Form groups or find guildmates for runs!"
            self.compTitle:SetText(string.format("|cff66CCFF%s|r |cff8892A0- %s|r", dgTitle, dgSub))
        end
        if self.switchModeBtn then self.switchModeBtn:Hide() end

        -- Configure composer for Dungeon mode
        if self.schedToolbar then self.schedToolbar:Hide() end
        if self.dungeonDropdown then
            self.selectedDungeonKey = self.selectedDungeonKey or self:GetDefaultDungeonKeyForLevel()
            self.dungeonDropdown:SetItems(self:BuildDungeonDropdownItems())
            self.dungeonDropdown:SetValue(self.selectedDungeonKey, false)
            self.dungeonDropdown:Show()
        end
        if self.noteBox then self.noteBox:Show() end
        if self.myRoleLbl then self.myRoleLbl:Show() end
        if self.myTankPill then self.myTankPill:Show() end
        if self.myHealPill then self.myHealPill:Show() end
        if self.myDpsPill then self.myDpsPill:Show() end
        if self.needRoleLbl then self.needRoleLbl:Show() end
        if self.needTankPill then self.needTankPill:Show() end
        if self.needHealPill then self.needHealPill:Show() end
        if self.needDpsPill then self.needDpsPill:Show() end
        if self.listSoloBtn then self.listSoloBtn:Show() end
        if self.listGroupBtn then
            self.listGroupBtn:SetText(L["LFG_LIST_GROUP"] or "+ List Group")
            self.listGroupBtn:Show()
        end
        if self.delistBtn then self.delistBtn:Show() end
        if self.editPartyBtn then self.editPartyBtn:Show() end
        if self.announceBtn then self.announceBtn:Show() end
        if self.hintLbl then self.hintLbl:Show() end
        self:LayoutComposerButtons()

        -- Show Dungeon columns, hide PvP and Scheduled canvas
        if self.grpHeader then self.grpHeader:Show() end
        if self.grpCanvas then self.grpCanvas:Show() end
        if self.soloCanvas then self.soloCanvas:Show() end
        if self.soloHeader then self.soloHeader:Show() end
        if self.pvpHeader then self.pvpHeader:Hide() end
        if self.pvpCanvas then self.pvpCanvas:Hide() end
        if self.schedHeader then self.schedHeader:Hide() end
        if self.schedCanvas then self.schedCanvas:Hide() end
    elseif self.activeMode == "PVP" then
        if self.heroLanding then self.heroLanding:Hide() end
        if self.composer then self.composer:Show() end
        if self.compTitle then
            local pvpTitle = L["LFG_PVP_TITLE_HDR"] or "GUILD PVP & BATTLEGROUND FINDER"
            local pvpSub = L["LFG_PVP_SUB_HDR"] or "Form premades & organize World PvP!"
            self.compTitle:SetText(string.format("|cffF56565%s|r |cff8892A0- %s|r", pvpTitle, pvpSub))
        end
        if self.switchModeBtn then self.switchModeBtn:Hide() end

        -- Configure composer for PvP mode
        if self.schedToolbar then self.schedToolbar:Hide() end
        if self.dungeonDropdown then
            self.selectedPvPKey = self.selectedPvPKey or GLF:GetRecommendedPvPActivity()
            self.dungeonDropdown:SetItems(self:BuildPvPDropdownItems())
            self.dungeonDropdown:SetValue(self.selectedPvPKey, false)
            self.dungeonDropdown:Show()
        end
        if self.noteBox then self.noteBox:Show() end
        if self.myRoleLbl then self.myRoleLbl:Show() end
        if self.myTankPill then self.myTankPill:Show() end
        if self.myHealPill then self.myHealPill:Show() end
        if self.myDpsPill then self.myDpsPill:Show() end

        -- Hide PvE role needs in PvP mode (we use team capacity)
        if self.needRoleLbl then self.needRoleLbl:Hide() end
        if self.needTankPill then self.needTankPill:Hide() end
        if self.needHealPill then self.needHealPill:Hide() end
        if self.needDpsPill then self.needDpsPill:Hide() end
        if self.listSoloBtn then self.listSoloBtn:Hide() end
        if self.listGroupBtn then
            self.listGroupBtn:SetText(L["LFG_LIST_PVP_GROUP"] or "+ List PvP Group")
            self.listGroupBtn:Show()
        end
        if self.delistBtn then self.delistBtn:Show() end
        if self.editPartyBtn then self.editPartyBtn:Show() end
        if self.announceBtn then self.announceBtn:Show() end
        if self.hintLbl then self.hintLbl:Show() end
        self:LayoutComposerButtons()

        -- Hide Dungeon columns, show Full-Width PvP Canvas
        if self.grpHeader then self.grpHeader:Hide() end
        if self.grpCanvas then self.grpCanvas:Hide() end
        if self.soloCanvas then self.soloCanvas:Hide() end
        if self.soloHeader then self.soloHeader:Hide() end
        if self.pvpHeader then self.pvpHeader:Show() end
        if self.pvpCanvas then self.pvpCanvas:Show() end
        if self.schedHeader then self.schedHeader:Hide() end
        if self.schedCanvas then self.schedCanvas:Hide() end
    elseif self.activeMode == "SCHEDULED" then
        if self.heroLanding then self.heroLanding:Hide() end
        if self.composer then self.composer:Show() end
        if self.compTitle then
            local schedTitle = L["LFG_SCHED_TITLE_HDR"] or "SCHEDULED DUNGEON & PVP RUNS"
            local schedSub = L["LFG_SCHED_SUB_HDR"] or "Plan ahead, sign up & sync with WoW Calendar!"
            self.compTitle:SetText(string.format("|cffE5B842%s|r |cff8892A0- %s|r", schedTitle, schedSub))
        end
        if self.switchModeBtn then self.switchModeBtn:Hide() end

        -- Hide live LFG controls in composer
        if self.dungeonDropdown then self.dungeonDropdown:Hide() end
        if self.noteBox then self.noteBox:Hide() end
        if self.myRoleLbl then self.myRoleLbl:Hide() end
        if self.myTankPill then self.myTankPill:Hide() end
        if self.myHealPill then self.myHealPill:Hide() end
        if self.myDpsPill then self.myDpsPill:Hide() end
        if self.needRoleLbl then self.needRoleLbl:Hide() end
        if self.needTankPill then self.needTankPill:Hide() end
        if self.needHealPill then self.needHealPill:Hide() end
        if self.needDpsPill then self.needDpsPill:Hide() end
        if self.listSoloBtn then self.listSoloBtn:Hide() end
        if self.listGroupBtn then self.listGroupBtn:Hide() end
        if self.delistBtn then self.delistBtn:Hide() end
        if self.editPartyBtn then self.editPartyBtn:Hide() end
        if self.announceBtn then self.announceBtn:Hide() end
        if self.hintLbl then self.hintLbl:Hide() end

        -- Show Scheduled toolbar
        if self.schedToolbar then self.schedToolbar:Show() end

        -- Hide live canvases, show Scheduled Canvas
        if self.grpHeader then self.grpHeader:Hide() end
        if self.grpCanvas then self.grpCanvas:Hide() end
        if self.soloCanvas then self.soloCanvas:Hide() end
        if self.soloHeader then self.soloHeader:Hide() end
        if self.pvpHeader then self.pvpHeader:Hide() end
        if self.pvpCanvas then self.pvpCanvas:Hide() end

        if self.schedHeader then self.schedHeader:Show() end
        if self.schedCanvas then self.schedCanvas:Show() end
    end

    if self.UpdateTabBadges then
        self:UpdateTabBadges()
    end
end

function DungeonView:UpdateResponsiveSizes()
    if not self.frame or not self.grpCanvas or not self.soloCanvas then return end
    local totalW = self.frame:GetWidth()
    if not totalW or totalW < 300 then return end

    local usableW = totalW - 28 - 14
    local leftW = math.floor(usableW * 0.58)
    local rightW = usableW - leftW

    self.grpCanvas:SetWidth(leftW)
    self.soloCanvas:SetWidth(rightW)

    if self.dungeonDropdown and self.composer then
        local compW = self.composer:GetWidth() or (totalW - 28)
        local ddW = math.max(190, math.min(320, compW - 360))
        self.dungeonDropdown:SetWidth(ddW)
        if self.noteBox then
            self.noteBox:SetWidth(ddW)
        end
    end
end

-- ============================================================================
-- Notification Badges for Mode Switcher & Hero Cards
-- ============================================================================
function DungeonView:CreateBadge(parentBtn, point, xOff, yOff)
    if not parentBtn then return nil end
    local badge = CreateFrame("Frame", nil, parentBtn)
    badge:SetSize(18, 18)
    badge:SetPoint(point or "TOPRIGHT", parentBtn, point or "TOPRIGHT", xOff or 0, yOff or 0)
    badge:SetFrameLevel(parentBtn:GetFrameLevel() + 10)

    local bg = badge:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(badge)
    bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_circle_red.tga")
    badge.bg = bg

    local numText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    numText:SetPoint("CENTER", badge, "CENTER", 0, 0)
    numText:SetTextColor(1, 1, 1, 1)
    if Theme and Theme.ApplyFont then
        Theme:ApplyFont(numText)
    end
    badge.numText = numText

    badge:Hide()
    parentBtn.badge = badge
    return badge
end

function DungeonView:GetUnseenCounts()
    if not GLF.db then return 0, 0, 0, 0 end
    GLF.db.lfgSeen = GLF.db.lfgSeen or { dg = {}, pvp = {}, sched = {} }
    local seenDg = GLF.db.lfgSeen.dg or {}
    local seenPvP = GLF.db.lfgSeen.pvp or {}
    local seenSched = GLF.db.lfgSeen.sched or {}

    local myName = GLF:GetPlayerShortName()
    local dgUnseen = 0
    local pvpUnseen = 0
    local schedUnseen = 0

    -- 1. Active Dungeons (Only non-full parties: memberCount < 5 and need roles, exclude own group)
    if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetActiveListings then
        local dgGroups = GLF.Modules.LFGManager:GetActiveListings()
        if dgGroups then
            for _, g in ipairs(dgGroups) do
                local count = tonumber(g.memberCount) or (g.members and #g.members) or 1
                local isFull = (count >= 5)
                if g.needTank == false and g.needHealer == false and g.needDPS == false then
                    isFull = true
                end
                if g.members and #g.members >= 5 then
                    isFull = true
                end
                local isMyGroup = myName and GLF:IsSamePlayer(g.leader, myName)
                if not isFull and not isMyGroup then
                    local id = tostring(g.leader or "") .. ":" .. tostring(g.dungeonKey or "") .. ":" .. tostring(g.updatedAt or g.createdAt or 0)
                    if not seenDg[id] then
                        dgUnseen = dgUnseen + 1
                    end
                end
            end
        end
    end

    -- 2. Active PvP (Only non-full groups, exclude own group)
    if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetActivePvPListings then
        local pvpGroups = GLF.Modules.LFGManager:GetActivePvPListings()
        if pvpGroups then
            for _, g in ipairs(pvpGroups) do
                local count = tonumber(g.memberCount) or (g.members and #g.members) or 1
                local maxSize = tonumber(g.maxSize) or 10
                local isFull = (count >= maxSize)
                if g.needTank == false and g.needHealer == false and g.needDPS == false then
                    isFull = true
                end
                if g.members and #g.members >= maxSize then
                    isFull = true
                end
                local isMyGroup = myName and GLF:IsSamePlayer(g.leader, myName)
                if not isFull and not isMyGroup then
                    local id = tostring(g.leader or "") .. ":" .. tostring(g.pvpKey or "") .. ":" .. tostring(g.updatedAt or g.createdAt or 0)
                    if not seenPvP[id] then
                        pvpUnseen = pvpUnseen + 1
                    end
                end
            end
        end
    end

    -- 3. Scheduled Runs (Only upcoming runs where startTime > now)
    if GLF.Modules.ScheduledRunsManager and GLF.Modules.ScheduledRunsManager.GetActiveRuns then
        local schedList = GLF.Modules.ScheduledRunsManager:GetActiveRuns()
        local now = GetServerTime()
        if not now or now <= 0 then now = time() end
        if schedList then
            for _, run in ipairs(schedList) do
                local sTime = tonumber(run.startTime) or 0
                if not run.deleted and sTime > now then
                    local id = tostring(run.id or "") .. ":" .. tostring(sTime) .. ":" .. tostring(run.updatedAt or 0)
                    if not seenSched[id] then
                        schedUnseen = schedUnseen + 1
                    end
                end
            end
        end
    end

    local total = dgUnseen + pvpUnseen + schedUnseen
    return dgUnseen, pvpUnseen, schedUnseen, total
end

function DungeonView:MarkActiveModeSeen()
    if not GLF.db then return end
    GLF.db.lfgSeen = GLF.db.lfgSeen or { dg = {}, pvp = {}, sched = {} }

    if self.activeMode == "DUNGEON" then
        if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetActiveListings then
            local dgGroups = GLF.Modules.LFGManager:GetActiveListings()
            if dgGroups then
                for _, g in ipairs(dgGroups) do
                    local id = tostring(g.leader or "") .. ":" .. tostring(g.dungeonKey or "") .. ":" .. tostring(g.updatedAt or g.createdAt or 0)
                    GLF.db.lfgSeen.dg[id] = true
                end
            end
        end
    elseif self.activeMode == "PVP" then
        if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetActivePvPListings then
            local pvpGroups = GLF.Modules.LFGManager:GetActivePvPListings()
            if pvpGroups then
                for _, g in ipairs(pvpGroups) do
                    local id = tostring(g.leader or "") .. ":" .. tostring(g.pvpKey or "") .. ":" .. tostring(g.updatedAt or g.createdAt or 0)
                    GLF.db.lfgSeen.pvp[id] = true
                end
            end
        end
    elseif self.activeMode == "SCHEDULED" then
        if GLF.Modules.ScheduledRunsManager and GLF.Modules.ScheduledRunsManager.GetActiveRuns then
            local schedList = GLF.Modules.ScheduledRunsManager:GetActiveRuns()
            if schedList then
                for _, run in ipairs(schedList) do
                    local sTime = tonumber(run.startTime) or 0
                    local id = tostring(run.id or "") .. ":" .. tostring(sTime) .. ":" .. tostring(run.updatedAt or 0)
                    GLF.db.lfgSeen.sched[id] = true
                end
            end
        end
    end
end

function DungeonView:UpdateTabBadges()
    local dgCount, pvpCount, schedCount = self:GetUnseenCounts()

    local function Apply(targetBtn, count)
        if not targetBtn or not targetBtn.badge then return end
        if count and count > 0 then
            targetBtn.badge.numText:SetText(tostring(count))
            if Theme and Theme.ApplyFont then
                Theme:ApplyFont(targetBtn.badge.numText)
            end
            if count > 9 then
                targetBtn.badge:SetSize(24, 18)
                if targetBtn.badge.bg then
                    targetBtn.badge.bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_pill_red.tga")
                end
            else
                targetBtn.badge:SetSize(18, 18)
                if targetBtn.badge.bg then
                    targetBtn.badge.bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_circle_red.tga")
                end
            end
            targetBtn.badge:Show()
        else
            targetBtn.badge:Hide()
        end
    end

    -- Tab buttons
    Apply(self.tabDungeonBtn, dgCount)
    Apply(self.tabPvPBtn, pvpCount)
    Apply(self.tabSchedBtn, schedCount)

    -- Hero cards
    Apply(self.dgCard, dgCount)
    Apply(self.pvpCard, pvpCount)
    Apply(self.schedCard, schedCount)

    -- Also keep left sidebar in sync
    if GLF.UI and GLF.UI.UpdateSidebarBadges then
        GLF.UI:UpdateSidebarBadges()
    end
end

function DungeonView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    self.frame = f

    self.selectedDungeonKey = self:GetDefaultDungeonKeyForLevel()
    self.selectedPvPKey = GLF:GetRecommendedPvPActivity()

    -- ========================================================================
    -- 1. Full-Window Hero Mode Chooser Landing Frame (First Time / Unselected)
    -- ========================================================================
    local heroLanding = CreateFrame("Frame", nil, f)
    heroLanding:SetAllPoints(f)
    self.heroLanding = heroLanding

    local heroHdr = heroLanding:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Theme:ApplyFont(heroHdr)
    heroHdr:SetPoint("TOP", heroLanding, "TOP", 0, -20)
    heroHdr:SetText("|cffE5B842" .. (L["LFG_CHOOSE_ADVENTURE"] or "CHOOSE YOUR ADVENTURE") .. "|r")

    local heroSub = heroLanding:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Theme:ApplyFont(heroSub)
    heroSub:SetPoint("TOP", heroHdr, "BOTTOM", 0, -6)
    heroSub:SetText(L["LFG_CHOOSE_ADVENTURE_SUB"] or "Select an activity mode below to form guild parties or join queue listings.")

    -- Container for the three Hero Cards
    local cardsBox = CreateFrame("Frame", nil, heroLanding)
    cardsBox:SetPoint("TOP", heroSub, "BOTTOM", 0, -18)
    cardsBox:SetPoint("BOTTOM", heroLanding, "BOTTOM", 0, 24)
    cardsBox:SetWidth(690)

    -- Card 1: DUNGEONS & RAIDS (Left Hero Card)
    local dgCard = CreateFrame("Button", nil, cardsBox)
    dgCard:SetSize(220, 440)
    dgCard:SetPoint("LEFT", cardsBox, "LEFT", 0, 0)

    -- Artwork Texture
    local dgArt = dgCard:CreateTexture(nil, "BACKGROUND")
    dgArt:SetAllPoints(dgCard)
    dgArt:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Card_Dungeon")
    dgArt:SetTexCoord(0.04, 0.96, 0.04, 0.96)
    dgCard.art = dgArt

    -- Explicit 4-side borders for clean hover color switching (avoids child frame mouse capture)
    local dgBorderTop = dgCard:CreateTexture(nil, "OVERLAY")
    dgBorderTop:SetPoint("TOPLEFT", dgCard, "TOPLEFT", 0, 0)
    dgBorderTop:SetPoint("TOPRIGHT", dgCard, "TOPRIGHT", 0, 0)
    dgBorderTop:SetHeight(2)

    local dgBorderBottom = dgCard:CreateTexture(nil, "OVERLAY")
    dgBorderBottom:SetPoint("BOTTOMLEFT", dgCard, "BOTTOMLEFT", 0, 0)
    dgBorderBottom:SetPoint("BOTTOMRIGHT", dgCard, "BOTTOMRIGHT", 0, 0)
    dgBorderBottom:SetHeight(2)

    local dgBorderLeft = dgCard:CreateTexture(nil, "OVERLAY")
    dgBorderLeft:SetPoint("TOPLEFT", dgCard, "TOPLEFT", 0, 0)
    dgBorderLeft:SetPoint("BOTTOMLEFT", dgCard, "BOTTOMLEFT", 0, 0)
    dgBorderLeft:SetWidth(2)

    local dgBorderRight = dgCard:CreateTexture(nil, "OVERLAY")
    dgBorderRight:SetPoint("TOPRIGHT", dgCard, "TOPRIGHT", 0, 0)
    dgBorderRight:SetPoint("BOTTOMRIGHT", dgCard, "BOTTOMRIGHT", 0, 0)
    dgBorderRight:SetWidth(2)

    local dgBorders = { dgBorderTop, dgBorderBottom, dgBorderLeft, dgBorderRight }
    local function SetDgBorderColor(color)
        for _, b in ipairs(dgBorders) do
            b:SetColorTexture(unpack(color))
        end
    end
    SetDgBorderColor(Theme.borderSubtle)

    -- Dark Vignette Gradient Overlays (Tops & Bottom for crystal clear readability)
    local dgGradBot = dgCard:CreateTexture(nil, "BORDER")
    dgGradBot:SetPoint("BOTTOMLEFT", dgCard, "BOTTOMLEFT", 0, 0)
    dgGradBot:SetPoint("BOTTOMRIGHT", dgCard, "BOTTOMRIGHT", 0, 0)
    dgGradBot:SetHeight(120)
    dgGradBot:SetColorTexture(0.02, 0.03, 0.06, 0.70)

    local dgGradTop = dgCard:CreateTexture(nil, "BORDER")
    dgGradTop:SetPoint("TOPLEFT", dgCard, "TOPLEFT", 0, 0)
    dgGradTop:SetPoint("TOPRIGHT", dgCard, "TOPRIGHT", 0, 0)
    dgGradTop:SetHeight(65)
    dgGradTop:SetColorTexture(0.02, 0.03, 0.06, 0.65)

    local dgTitle = dgCard:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Theme:ApplyFont(dgTitle)
    dgTitle:SetPoint("TOP", dgCard, "TOP", 0, -18)
    dgTitle:SetWidth(210)
    dgTitle:SetJustifyH("CENTER")
    dgTitle:SetText("|cff66CCFF" .. (L["LFG_DG_HERO_TITLE"] or "DUNGEONS & RAIDS") .. "|r")

    local dgSub = dgCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(dgSub)
    dgSub:SetPoint("TOP", dgTitle, "BOTTOM", 0, -4)
    dgSub:SetWidth(210)
    dgSub:SetJustifyH("CENTER")
    dgSub:SetText(L["LFG_DG_HERO_SUB"] or "5-Man Guild Leveling & End-Game")

    local dgDesc = dgCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(dgDesc)
    dgDesc:SetPoint("BOTTOM", dgCard, "BOTTOM", 0, 60)
    dgDesc:SetWidth(196)
    dgDesc:SetJustifyH("CENTER")
    dgDesc:SetText(L["LFG_DG_HERO_DESC"] or "Form 5-man parties for Classic & Forever dungeons. Queue solo as Tank, Healer, or DPS to let guildmates recruit you!")

    local dgBtn = Widgets:CreateButton(dgCard, L["LFG_DG_HERO_BTN"] or "Enter Dungeons  >", 160, 30, function()
        self:SetMode("DUNGEON")
    end, true)
    dgBtn:SetPoint("BOTTOM", dgCard, "BOTTOM", 0, 18)

    local function OnDgEnter()
        SetDgBorderColor(Theme.accentCyan)
        dgArt:SetVertexColor(1.15, 1.15, 1.15)
    end
    local function OnDgLeave()
        SetDgBorderColor(Theme.borderSubtle)
        dgArt:SetVertexColor(1.0, 1.0, 1.0)
    end

    dgCard:SetScript("OnEnter", OnDgEnter)
    dgCard:SetScript("OnLeave", OnDgLeave)
    dgBtn:HookScript("OnEnter", OnDgEnter)
    dgBtn:HookScript("OnLeave", OnDgLeave)
    dgCard:SetScript("OnClick", function()
        self:SetMode("DUNGEON")
    end)
    self.dgCard = dgCard
    self:CreateBadge(dgCard, "TOPRIGHT", -10, -10)

    -- Card 2: BATTLEGROUNDS & WORLD PVP (Center Hero Card)
    local pvpCard = CreateFrame("Button", nil, cardsBox)
    pvpCard:SetSize(220, 440)
    pvpCard:SetPoint("CENTER", cardsBox, "CENTER", 0, 0)

    -- Artwork Texture
    local pvpArt = pvpCard:CreateTexture(nil, "BACKGROUND")
    pvpArt:SetAllPoints(pvpCard)
    pvpArt:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Card_Battleground")
    pvpArt:SetTexCoord(0.04, 0.96, 0.04, 0.96)
    pvpCard.art = pvpArt

    -- Explicit 4-side borders
    local pvpBorderTop = pvpCard:CreateTexture(nil, "OVERLAY")
    pvpBorderTop:SetPoint("TOPLEFT", pvpCard, "TOPLEFT", 0, 0)
    pvpBorderTop:SetPoint("TOPRIGHT", pvpCard, "TOPRIGHT", 0, 0)
    pvpBorderTop:SetHeight(2)

    local pvpBorderBottom = pvpCard:CreateTexture(nil, "OVERLAY")
    pvpBorderBottom:SetPoint("BOTTOMLEFT", pvpCard, "BOTTOMLEFT", 0, 0)
    pvpBorderBottom:SetPoint("BOTTOMRIGHT", pvpCard, "BOTTOMRIGHT", 0, 0)
    pvpBorderBottom:SetHeight(2)

    local pvpBorderLeft = pvpCard:CreateTexture(nil, "OVERLAY")
    pvpBorderLeft:SetPoint("TOPLEFT", pvpCard, "TOPLEFT", 0, 0)
    pvpBorderLeft:SetPoint("BOTTOMLEFT", pvpCard, "BOTTOMLEFT", 0, 0)
    pvpBorderLeft:SetWidth(2)

    local pvpBorderRight = pvpCard:CreateTexture(nil, "OVERLAY")
    pvpBorderRight:SetPoint("TOPRIGHT", pvpCard, "TOPRIGHT", 0, 0)
    pvpBorderRight:SetPoint("BOTTOMRIGHT", pvpCard, "BOTTOMRIGHT", 0, 0)
    pvpBorderRight:SetWidth(2)

    local pvpBorders = { pvpBorderTop, pvpBorderBottom, pvpBorderLeft, pvpBorderRight }
    local function SetPvpBorderColor(color)
        for _, b in ipairs(pvpBorders) do
            b:SetColorTexture(unpack(color))
        end
    end
    SetPvpBorderColor(Theme.borderSubtle)

    -- Dark Vignette Gradient Overlays
    local pvpGradBot = pvpCard:CreateTexture(nil, "BORDER")
    pvpGradBot:SetPoint("BOTTOMLEFT", pvpCard, "BOTTOMLEFT", 0, 0)
    pvpGradBot:SetPoint("BOTTOMRIGHT", pvpCard, "BOTTOMRIGHT", 0, 0)
    pvpGradBot:SetHeight(120)
    pvpGradBot:SetColorTexture(0.05, 0.02, 0.03, 0.70)

    local pvpGradTop = pvpCard:CreateTexture(nil, "BORDER")
    pvpGradTop:SetPoint("TOPLEFT", pvpCard, "TOPLEFT", 0, 0)
    pvpGradTop:SetPoint("TOPRIGHT", pvpCard, "TOPRIGHT", 0, 0)
    pvpGradTop:SetHeight(65)
    pvpGradTop:SetColorTexture(0.05, 0.02, 0.03, 0.65)

    local pvpTitle = pvpCard:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Theme:ApplyFont(pvpTitle)
    pvpTitle:SetPoint("TOP", pvpCard, "TOP", 0, -18)
    pvpTitle:SetWidth(210)
    pvpTitle:SetJustifyH("CENTER")
    pvpTitle:SetText("|cffF56565" .. (L["LFG_PVP_HERO_TITLE"] or "BATTLEGROUNDS & PVP") .. "|r")

    local pvpSub = pvpCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(pvpSub)
    pvpSub:SetPoint("TOP", pvpTitle, "BOTTOM", 0, -4)
    pvpSub:SetWidth(210)
    pvpSub:SetJustifyH("CENTER")
    pvpSub:SetText(L["LFG_PVP_HERO_SUB"] or "Warsong, Arathi & World PvP")

    local pvpDesc = pvpCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(pvpDesc)
    pvpDesc:SetPoint("BOTTOM", pvpCard, "BOTTOM", 0, 60)
    pvpDesc:SetWidth(196)
    pvpDesc:SetJustifyH("CENTER")
    pvpDesc:SetText(L["LFG_PVP_HERO_DESC"] or "Assemble guild battleground premades (10v10 WSG, 15v15 AB) or rally guild defense for World PvP hot spots!")

    local pvpBtn = Widgets:CreateButton(pvpCard, L["LFG_PVP_HERO_BTN"] or "Enter Battlegrounds  >", 160, 30, function()
        self:SetMode("PVP")
    end, true)
    pvpBtn:SetPoint("BOTTOM", pvpCard, "BOTTOM", 0, 18)

    local function OnPvpEnter()
        SetPvpBorderColor({ 1.0, 0.28, 0.28, 1.0 })
        pvpArt:SetVertexColor(1.15, 1.15, 1.15)
    end
    local function OnPvpLeave()
        SetPvpBorderColor(Theme.borderSubtle)
        pvpArt:SetVertexColor(1.0, 1.0, 1.0)
    end

    pvpCard:SetScript("OnEnter", OnPvpEnter)
    pvpCard:SetScript("OnLeave", OnPvpLeave)
    pvpBtn:HookScript("OnEnter", OnPvpEnter)
    pvpBtn:HookScript("OnLeave", OnPvpLeave)
    pvpCard:SetScript("OnClick", function()
        self:SetMode("PVP")
    end)
    self.pvpCard = pvpCard
    self:CreateBadge(pvpCard, "TOPRIGHT", -10, -10)

    -- Card 3: SCHEDULED RUNS & EVENTS (Right Hero Card)
    local schedCard = CreateFrame("Button", nil, cardsBox)
    schedCard:SetSize(220, 440)
    schedCard:SetPoint("RIGHT", cardsBox, "RIGHT", 0, 0)

    -- Artwork Texture
    local schedArt = schedCard:CreateTexture(nil, "BACKGROUND")
    schedArt:SetAllPoints(schedCard)
    schedArt:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\Card_Scheduled")
    schedArt:SetTexCoord(0.04, 0.96, 0.04, 0.96)
    schedCard.art = schedArt

    -- Explicit 4-side borders
    local schedBorderTop = schedCard:CreateTexture(nil, "OVERLAY")
    schedBorderTop:SetPoint("TOPLEFT", schedCard, "TOPLEFT", 0, 0)
    schedBorderTop:SetPoint("TOPRIGHT", schedCard, "TOPRIGHT", 0, 0)
    schedBorderTop:SetHeight(2)

    local schedBorderBottom = schedCard:CreateTexture(nil, "OVERLAY")
    schedBorderBottom:SetPoint("BOTTOMLEFT", schedCard, "BOTTOMLEFT", 0, 0)
    schedBorderBottom:SetPoint("BOTTOMRIGHT", schedCard, "BOTTOMRIGHT", 0, 0)
    schedBorderBottom:SetHeight(2)

    local schedBorderLeft = schedCard:CreateTexture(nil, "OVERLAY")
    schedBorderLeft:SetPoint("TOPLEFT", schedCard, "TOPLEFT", 0, 0)
    schedBorderLeft:SetPoint("BOTTOMLEFT", schedCard, "BOTTOMLEFT", 0, 0)
    schedBorderLeft:SetWidth(2)

    local schedBorderRight = schedCard:CreateTexture(nil, "OVERLAY")
    schedBorderRight:SetPoint("TOPRIGHT", schedCard, "TOPRIGHT", 0, 0)
    schedBorderRight:SetPoint("BOTTOMRIGHT", schedCard, "BOTTOMRIGHT", 0, 0)
    schedBorderRight:SetWidth(2)

    local schedBorders = { schedBorderTop, schedBorderBottom, schedBorderLeft, schedBorderRight }
    local function SetSchedBorderColor(color)
        for _, b in ipairs(schedBorders) do
            b:SetColorTexture(unpack(color))
        end
    end
    SetSchedBorderColor(Theme.borderSubtle)

    -- Dark Vignette Gradient Overlays (Warm amber / tavern vignette)
    local schedGradBot = schedCard:CreateTexture(nil, "BORDER")
    schedGradBot:SetPoint("BOTTOMLEFT", schedCard, "BOTTOMLEFT", 0, 0)
    schedGradBot:SetPoint("BOTTOMRIGHT", schedCard, "BOTTOMRIGHT", 0, 0)
    schedGradBot:SetHeight(120)
    schedGradBot:SetColorTexture(0.06, 0.04, 0.02, 0.70)

    local schedGradTop = schedCard:CreateTexture(nil, "BORDER")
    schedGradTop:SetPoint("TOPLEFT", schedCard, "TOPLEFT", 0, 0)
    schedGradTop:SetPoint("TOPRIGHT", schedCard, "TOPRIGHT", 0, 0)
    schedGradTop:SetHeight(65)
    schedGradTop:SetColorTexture(0.06, 0.04, 0.02, 0.65)

    local schedTitle = schedCard:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    Theme:ApplyFont(schedTitle)
    schedTitle:SetPoint("TOP", schedCard, "TOP", 0, -18)
    schedTitle:SetWidth(210)
    schedTitle:SetJustifyH("CENTER")
    schedTitle:SetText("|cffFFD700" .. (L["LFG_SCHED_HERO_TITLE"] or "SCHEDULED RUNS") .. "|r")

    local schedSub = schedCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(schedSub)
    schedSub:SetPoint("TOP", schedTitle, "BOTTOM", 0, -4)
    schedSub:SetWidth(210)
    schedSub:SetJustifyH("CENTER")
    schedSub:SetText(L["LFG_SCHED_HERO_SUB"] or "Guild Calendar & Advance Signups")

    local schedDesc = schedCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(schedDesc)
    schedDesc:SetPoint("BOTTOM", schedCard, "BOTTOM", 0, 60)
    schedDesc:SetWidth(196)
    schedDesc:SetJustifyH("CENTER")
    schedDesc:SetText(L["LFG_SCHED_HERO_DESC"] or "Plan ahead with role-based signups, roster inspect, and 1-click sync to the native WoW Guild Calendar!")

    local schedBtn = Widgets:CreateButton(schedCard, L["LFG_SCHED_HERO_BTN"] or "Open Scheduled  >", 160, 30, function()
        self:SetMode("SCHEDULED")
    end, true)
    schedBtn:SetPoint("BOTTOM", schedCard, "BOTTOM", 0, 18)

    local function OnSchedEnter()
        SetSchedBorderColor(Theme.borderGoldBright or Theme.accentGold or { 1.0, 0.84, 0.0, 1.0 })
        schedArt:SetVertexColor(1.15, 1.15, 1.15)
    end
    local function OnSchedLeave()
        SetSchedBorderColor(Theme.borderSubtle)
        schedArt:SetVertexColor(1.0, 1.0, 1.0)
    end

    schedCard:SetScript("OnEnter", OnSchedEnter)
    schedCard:SetScript("OnLeave", OnSchedLeave)
    schedBtn:HookScript("OnEnter", OnSchedEnter)
    schedBtn:HookScript("OnLeave", OnSchedLeave)
    schedCard:SetScript("OnClick", function()
        self:SetMode("SCHEDULED")
    end)
    self.schedCard = schedCard
    self:CreateBadge(schedCard, "TOPRIGHT", -10, -10)

    -- ========================================================================
    -- 2. Active Mode View Components (Composer & Canvas)
    -- ========================================================================
    local composer = CreateFrame("Frame", nil, f)
    composer:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    composer:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
    composer:SetHeight(136)
    Theme:ApplyPanelStyle(composer, Theme.bgCard, Theme.borderCyan)
    self.composer = composer

    local compTitle = composer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    compTitle:SetPoint("TOPLEFT", composer, "TOPLEFT", 12, -8)
    local dgTitle = L["LFG_DG_TITLE_HDR"] or "GUILD DUNGEON FINDER"
    local dgSub = L["LFG_DG_SUB_HDR"] or "Form groups or find guildmates for runs!"
    compTitle:SetText(string.format("|cff66CCFF%s|r |cff8892A0- %s|r", dgTitle, dgSub))
    self.compTitle = compTitle

    -- Header Mode Tabs Switcher Bar
    local tabSchedBtn = Widgets:CreateButton(composer, "|TInterface\\Icons\\INV_Misc_PocketWatch_01:14:14:0:0|t  " .. (L["BTN_SCHEDULED"] or "Scheduled Runs"), 135, 22, function()
        self:SetMode("SCHEDULED")
    end)
    tabSchedBtn:SetPoint("TOPRIGHT", composer, "TOPRIGHT", -12, -6)
    self.tabSchedBtn = tabSchedBtn
    self:CreateBadge(tabSchedBtn, "TOPRIGHT", 5, 5)

    local tabPvPBtn = Widgets:CreateButton(composer, "|TInterface\\Icons\\achievement_arena_2v2_1:14:14:0:0|t  " .. (L["BTN_PVP"] or "PvP & BG"), 95, 22, function()
        self:SetMode("PVP")
    end)
    tabPvPBtn:SetPoint("RIGHT", tabSchedBtn, "LEFT", -6, 0)
    self.tabPvPBtn = tabPvPBtn
    self:CreateBadge(tabPvPBtn, "TOPRIGHT", 5, 5)

    local tabDungeonBtn = Widgets:CreateButton(composer, "|TInterface\\Icons\\INV_Misc_Key_14:14:14:0:0|t  " .. (L["BTN_DUNGEONS"] or "Dungeons"), 95, 22, function()
        self:SetMode("DUNGEON")
    end)
    tabDungeonBtn:SetPoint("RIGHT", tabPvPBtn, "LEFT", -6, 0)
    self.tabDungeonBtn = tabDungeonBtn
    self:CreateBadge(tabDungeonBtn, "TOPRIGHT", 5, 5)

    local backToHeroBtn = Widgets:CreateButton(composer, "< " .. (L["BTN_MODES"] or "Modes"), 68, 22, function()
        self:SetMode(nil)
    end)
    backToHeroBtn:SetPoint("RIGHT", tabDungeonBtn, "LEFT", -8, 0)
    self.backToHeroBtn = backToHeroBtn

    -- Scheduled Runs Toolbar (Visible when in SCHEDULED mode)
    local schedToolbar = CreateFrame("Frame", nil, composer)
    schedToolbar:SetPoint("TOPLEFT", compTitle, "BOTTOMLEFT", 0, -8)
    schedToolbar:SetPoint("BOTTOMRIGHT", composer, "BOTTOMRIGHT", -12, 10)
    schedToolbar:Hide()
    self.schedToolbar = schedToolbar

    local filterLabel = schedToolbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    filterLabel:SetPoint("LEFT", schedToolbar, "LEFT", 0, 14)
    filterLabel:SetText("|cff66CCFF" .. (L["LFG_FILTER_LBL"] or "Filter:") .. "|r")

    local filterAllBtn = Widgets:CreateButton(schedToolbar, L["LFG_FILTER_ALL"] or "All Runs", 86, 22)
    filterAllBtn:SetPoint("LEFT", filterLabel, "RIGHT", 8, 0)

    local filterDgBtn = Widgets:CreateButton(schedToolbar, "|TInterface\\Icons\\INV_Misc_Key_14:14:14:0:0|t  " .. (L["LFG_FILTER_5MAN"] or "5-Man Dungeons"), 140, 22)
    filterDgBtn:SetPoint("LEFT", filterAllBtn, "RIGHT", 6, 0)

    local filterPvpBtn = Widgets:CreateButton(schedToolbar, "|TInterface\\Icons\\achievement_arena_2v2_1:14:14:0:0|t  " .. (L["LFG_FILTER_PVP"] or "PvP & Premades"), 135, 22)
    filterPvpBtn:SetPoint("LEFT", filterDgBtn, "RIGHT", 6, 0)

    local schedNewBtn = Widgets:CreateButton(schedToolbar, L["LFG_SCHEDULE_RUN_BTN"] or "+ Schedule Run", 140, 24, function()
        self:OpenScheduleRunModal()
    end, true)
    schedNewBtn:SetPoint("RIGHT", schedToolbar, "RIGHT", 0, 14)

    local schedSubDesc = schedToolbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    schedSubDesc:SetPoint("LEFT", schedToolbar, "LEFT", 0, -14)
    schedSubDesc:SetText("|cff8892A0" .. (L["LFG_SCHED_SUB_DESC"] or "Plan upcoming runs, sign up with roles, check gear with Armory Inspect, and export to WoW Calendar.") .. "|r")

    local function SetSchedFilter(cat)
        self.scheduledCategory = cat
        Theme:ApplyPanelStyle(filterAllBtn, (cat == "ALL") and { 0.12, 0.22, 0.32, 0.98 } or Theme.bgCard, (cat == "ALL") and Theme.borderCyan or Theme.borderSubtle)
        Theme:ApplyPanelStyle(filterDgBtn, (cat == "DUNGEON") and { 0.12, 0.22, 0.32, 0.98 } or Theme.bgCard, (cat == "DUNGEON") and Theme.borderCyan or Theme.borderSubtle)
        Theme:ApplyPanelStyle(filterPvpBtn, (cat == "PVP") and { 0.25, 0.10, 0.12, 0.98 } or Theme.bgCard, (cat == "PVP") and { 1.0, 0.28, 0.28, 1.0 } or Theme.borderSubtle)
        self:Refresh()
    end

    filterAllBtn:SetScript("OnClick", function() SetSchedFilter("ALL") end)
    filterDgBtn:SetScript("OnClick", function() SetSchedFilter("DUNGEON") end)
    filterPvpBtn:SetScript("OnClick", function() SetSchedFilter("PVP") end)
    SetSchedFilter("ALL")

    -- Row 1 Left Side: Activity Dropdown Menu (Dungeon or PvP)
    local ddItems = self:BuildDungeonDropdownItems()
    local dungeonDropdown = Widgets:CreateDropdown(composer, 260, 26, ddItems, self.selectedDungeonKey, function(val)
        if self.activeMode == "PVP" then
            self.selectedPvPKey = val
        else
            self.selectedDungeonKey = val
        end
    end)
    dungeonDropdown:SetPoint("TOPLEFT", compTitle, "BOTTOMLEFT", 0, -6)
    self.dungeonDropdown = dungeonDropdown

    -- Row 1 Right Side: "My Role (Solo / Lead)" Radio Pills
    local myDpsPill = Widgets:CreateTogglePill(composer, "DPS", 62, 24, true)
    myDpsPill:SetPoint("TOPRIGHT", composer, "TOPRIGHT", -12, -32)
    self.myDpsPill = myDpsPill

    local myHealPill = Widgets:CreateTogglePill(composer, "HEAL", 62, 24, false)
    myHealPill:SetPoint("RIGHT", myDpsPill, "LEFT", -5, 0)
    self.myHealPill = myHealPill

    local myTankPill = Widgets:CreateTogglePill(composer, "TANK", 62, 24, false)
    myTankPill:SetPoint("RIGHT", myHealPill, "LEFT", -5, 0)
    self.myTankPill = myTankPill

    local myRoleLbl = composer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    myRoleLbl:SetPoint("RIGHT", myTankPill, "LEFT", -8, 0)
    myRoleLbl:SetText("|cff66CCFF" .. (L["LFG_MY_ROLE"] or "My Role:") .. "|r")
    self.myRoleLbl = myRoleLbl

    local function SelectMyRole(role)
        self.selectedMyRole = role
        self.myTankPill:SetChecked(role == "TANK")
        self.myHealPill:SetChecked(role == "HEALER")
        self.myDpsPill:SetChecked(role == "DPS")
    end
    self.SelectMyRole = SelectMyRole

    myTankPill:SetScript("OnClick", function() SelectMyRole("TANK") end)
    myHealPill:SetScript("OnClick", function() SelectMyRole("HEALER") end)
    myDpsPill:SetScript("OnClick", function() SelectMyRole("DPS") end)

    -- Configure based on local player's class
    local _, pClass = UnitClass("player")
    local pCaps = self:GetClassRoleCapabilities(pClass)
    if not pCaps.TANK then
        myTankPill:Disable()
        myTankPill:SetAlpha(0.35)
    end
    if not pCaps.HEALER then
        myHealPill:Disable()
        myHealPill:SetAlpha(0.35)
    end
    if pCaps.TANK and not pCaps.HEALER and not pCaps.DPS then
        SelectMyRole("TANK")
    elseif pCaps.HEALER and not pCaps.TANK and not pCaps.DPS then
        SelectMyRole("HEALER")
    else
        SelectMyRole("DPS")
    end

    -- Row 2 Left Side: Note EditBox
    local noteBox = Widgets:CreateEditBox(composer, 260, 24, L["LFG_NOTE_PLACEHOLDER"] or "Note (e.g. Quests, Fast run, TS/Discord)...")
    noteBox:SetPoint("TOPLEFT", dungeonDropdown, "BOTTOMLEFT", 0, -6)
    self.noteBox = noteBox

    -- Row 2 Right Side: "Looking For (Group Needs)" Toggle Pills (Dungeon Mode only)
    local needDpsPill = Widgets:CreateTogglePill(composer, "DPS", 62, 24, true)
    needDpsPill:SetPoint("TOPRIGHT", composer, "TOPRIGHT", -12, -62)
    self.needDpsPill = needDpsPill

    local needHealPill = Widgets:CreateTogglePill(composer, "HEAL", 62, 24, true)
    needHealPill:SetPoint("RIGHT", needDpsPill, "LEFT", -5, 0)
    self.needHealPill = needHealPill

    local needTankPill = Widgets:CreateTogglePill(composer, "TANK", 62, 24, true)
    needTankPill:SetPoint("RIGHT", needHealPill, "LEFT", -5, 0)
    self.needTankPill = needTankPill

    local needRoleLbl = composer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    needRoleLbl:SetPoint("RIGHT", needTankPill, "LEFT", -8, 0)
    needRoleLbl:SetText("|cffE5B842" .. (L["LFG_NEED_ROLES"] or "Need Roles:") .. "|r")
    self.needRoleLbl = needRoleLbl

    -- Row 3 Left Side: Tip String
    local hintLbl = composer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hintLbl:SetPoint("BOTTOMLEFT", composer, "BOTTOMLEFT", 12, 12)
    hintLbl:SetText("|cff718096" .. (L["LFG_HINT_COMPOSER"] or "Tip: Queue solo or form a guild group!") .. "|r")
    self.hintLbl = hintLbl

    -- Row 3 Right Side: Action Buttons
    local delistBtn = Widgets:CreateButton(composer, L["LFG_DELIST"] or "Delist", 75, 26, function()
        if self.activeMode == "PVP" then
            GLF.Modules.LFGManager:RemoveMyPvPGroupListing()
        else
            GLF.Modules.LFGManager:RemoveMyGroupListing()
            GLF.Modules.LFGManager:RemoveMySoloQueue()
        end
        if GLF.UI and GLF.UI.NavigationHUD then
            GLF.UI.NavigationHUD:HideHUD()
        end
        if _G.Polestar and _G.Polestar.Nav and _G.Polestar.Nav.ClearTarget then
            pcall(_G.Polestar.Nav.ClearTarget)
        end
    end)
    self.delistBtn = delistBtn

    local listSoloBtn = Widgets:CreateButton(composer, L["LFG_QUEUE_SOLO"] or "+ Queue Solo", 130, 26, function()
        local myRole = self.selectedMyRole or "DPS"
        local dKey = self.dungeonDropdown:GetValue() or self.selectedDungeonKey
        GLF.Modules.LFGManager:PublishSoloQueue(
            dKey,
            myRole == "TANK",
            myRole == "HEALER",
            myRole == "DPS",
            self.noteBox:GetText()
        )
        if dKey and GLF.Modules and GLF.Modules.MultimodalRouter then
            GLF.Modules.MultimodalRouter:RouteToDungeon(dKey)
        end
    end)
    self.listSoloBtn = listSoloBtn

    local listGroupBtn = Widgets:CreateButton(composer, L["LFG_LIST_GROUP"] or "+ List Group", 135, 26, function()
        if self.activeMode == "PVP" then
            GLF.Modules.LFGManager:PublishPvPGroupListing(
                self.dungeonDropdown:GetValue() or self.selectedPvPKey,
                self.noteBox:GetText(),
                self.selectedMyRole or "DPS"
            )
        else
            local needT = self.needTankPill:GetChecked()
            local needH = self.needHealPill:GetChecked()
            local needD = self.needDpsPill:GetChecked()
            if not needT and not needH and not needD then
                needT, needH, needD = true, true, true
                self.needTankPill:SetChecked(true)
                self.needHealPill:SetChecked(true)
                self.needDpsPill:SetChecked(true)
            end
            local dKey = self.dungeonDropdown:GetValue() or self.selectedDungeonKey
            GLF.Modules.LFGManager:PublishGroupListing(
                dKey,
                needT, needH, needD,
                self.noteBox:GetText(),
                self.selectedMyRole or "DPS"
            )
            if dKey and GLF.Modules and GLF.Modules.MultimodalRouter then
                GLF.Modules.MultimodalRouter:RouteToDungeon(dKey)
            end
        end
    end, true)
    self.listGroupBtn = listGroupBtn

    local editPartyBtn = Widgets:CreateButton(composer, L["LFG_ROLES_BTN"] or "Roles", 70, 26, function()
        self:OpenPartyRoleEditor()
    end)
    self.editPartyBtn = editPartyBtn

    local announceBtn = Widgets:CreateButton(composer, L["LFG_REPOST_BTN"] or "Repost", 80, 26, function()
        if GLF.Modules.LFGManager then
            GLF.Modules.LFGManager:ReannounceGroupListing()
        end
    end)
    self.announceBtn = announceBtn

    self:LayoutComposerButtons()
    announceBtn:SetScript("OnEnter", function(selfBtn)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        GameTooltip:AddLine("|cffE5B842Repost to Guild Chat|r")
        GameTooltip:AddLine("Broadcasts an announcement to Guild Chat and bumps your group in LFG.", 0.8, 0.8, 0.8)
        local rem = GLF.Modules.LFGManager and GLF.Modules.LFGManager:GetAnnounceCooldownRemaining() or 0
        if rem > 0 then
            GameTooltip:AddLine(string.format("Cooldown remaining: |cffFFD700%ds|r", rem), 1, 0.8, 0.2)
        else
            GameTooltip:AddLine("|cff38D975Ready to repost!|r")
        end
        GameTooltip:Show()
    end)
    announceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    announceBtn.elapsed = 0
    announceBtn:SetScript("OnUpdate", function(selfBtn, dt)
        selfBtn.elapsed = (selfBtn.elapsed or 0) + dt
        if selfBtn.elapsed < 0.5 then return end
        selfBtn.elapsed = 0
        local rem = GLF.Modules.LFGManager and GLF.Modules.LFGManager:GetAnnounceCooldownRemaining() or 0
        if rem > 0 then
            selfBtn:SetText(string.format("Wait (%ds)", rem))
            selfBtn:Disable()
            Theme:ApplyPanelStyle(selfBtn, Theme.bgInput, Theme.borderSubtle)
        else
            selfBtn:SetText("Repost")
            selfBtn:Enable()
            Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, Theme.borderGold)
        end
    end)
    self.announceBtn = announceBtn

    hintLbl:SetPoint("RIGHT", announceBtn, "LEFT", -10, 0)
    hintLbl:SetJustifyH("LEFT")
    hintLbl:SetWordWrap(false)

    -- Left Column: Active Guild Dungeon Groups
    local grpHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    grpHeader:SetPoint("TOPLEFT", composer, "BOTTOMLEFT", 0, -14)
    grpHeader:SetText("|cffE5B842" .. (L["LFG_ACTIVE_DG_GROUPS"] or "ACTIVE GUILD DUNGEON GROUPS") .. "|r")
    self.grpHeader = grpHeader

    local grpCanvas = Widgets:CreateScrollCanvas(f, 470, 402)
    grpCanvas:SetPoint("TOPLEFT", grpHeader, "BOTTOMLEFT", 0, -8)
    grpCanvas:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
    self.grpCanvas = grpCanvas

    -- Right Column: Guild Members in Solo Queue
    local soloCanvas = Widgets:CreateScrollCanvas(f, 220, 402)
    soloCanvas:SetPoint("TOPLEFT", grpCanvas, "TOPRIGHT", 14, 0)
    soloCanvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.soloCanvas = soloCanvas

    local soloHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    soloHeader:SetPoint("BOTTOMLEFT", soloCanvas, "TOPLEFT", 0, 8)
    soloHeader:SetText("|cff66CCFF" .. (L["LFG_SOLO_QUEUE_HDR"] or "SOLO QUEUE (LOOKING FOR GROUP)") .. "|r")
    self.soloHeader = soloHeader

    -- PvP Full-Width Canvas & Header (Visible in PvP Mode)
    local pvpHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pvpHeader:SetPoint("TOPLEFT", composer, "BOTTOMLEFT", 0, -14)
    pvpHeader:SetText("|cffF56565" .. (L["LFG_ACTIVE_PVP_GROUPS"] or "ACTIVE BATTLEGROUND & WORLD PVP GROUPS") .. "|r")
    self.pvpHeader = pvpHeader

    local pvpCanvas = Widgets:CreateScrollCanvas(f, 700, 402)
    pvpCanvas:SetPoint("TOPLEFT", pvpHeader, "BOTTOMLEFT", 0, -8)
    pvpCanvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.pvpCanvas = pvpCanvas

    -- Scheduled Runs Full-Width Canvas & Header (Visible in SCHEDULED Mode)
    local schedHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    schedHeader:SetPoint("TOPLEFT", composer, "BOTTOMLEFT", 0, -14)
    schedHeader:SetText("|cffE5B842" .. (L["LFG_UPCOMING_RUNS"] or "UPCOMING SCHEDULED RUNS & GUILD EVENTS") .. "|r")
    schedHeader:Hide()
    self.schedHeader = schedHeader

    local schedCanvas = Widgets:CreateScrollCanvas(f, 700, 402)
    schedCanvas:SetPoint("TOPLEFT", schedHeader, "BOTTOMLEFT", 0, -8)
    schedCanvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    schedCanvas:Hide()
    self.schedCanvas = schedCanvas

    self:UpdateModeVisibility()

    f:SetScript("OnSizeChanged", function(frame)
        if not frame:IsShown() or (GLF.UI and GLF.UI._isResizing) then return end
        self:UpdateResponsiveSizes()
        self:Refresh()
    end)

    return f
end

function DungeonView:UpdateLocaleTexts()
    local L = GLF.L
    if self.tabDungeonBtn and self.tabDungeonBtn.label then
        self.tabDungeonBtn.label:SetText("|TInterface\\Icons\\INV_Misc_Key_14:14:14:0:0|t  " .. (L["BTN_DUNGEONS"] or "Dungeons"))
    end
    if self.tabPvPBtn and self.tabPvPBtn.label then
        self.tabPvPBtn.label:SetText("|TInterface\\Icons\\achievement_arena_2v2_1:14:14:0:0|t  " .. (L["BTN_PVP"] or "PvP & BG"))
    end
    if self.tabSchedBtn and self.tabSchedBtn.label then
        self.tabSchedBtn.label:SetText("|TInterface\\Icons\\inv_misc_pocketwatch_01:14:14:0:0|t  " .. (L["BTN_SCHEDULED"] or "Scheduled"))
    end
    if self.backToHeroBtn and self.backToHeroBtn.label then
        self.backToHeroBtn.label:SetText("< " .. (L["BTN_MODES"] or "Modes"))
    end
    if self.grpHeader then
        self.grpHeader:SetText("|cffE5B842" .. (L["LFG_ACTIVE_DG_GROUPS"] or "ACTIVE GUILD DUNGEON GROUPS") .. "|r")
    end
    if self.soloHeader then
        self.soloHeader:SetText("|cff66CCFF" .. (L["LFG_SOLO_QUEUE_HDR"] or "SOLO QUEUE (LOOKING FOR GROUP)") .. "|r")
    end
    if self.pvpHeader then
        self.pvpHeader:SetText("|cffF56565" .. (L["LFG_ACTIVE_PVP_GROUPS"] or "ACTIVE BATTLEGROUND & WORLD PVP GROUPS") .. "|r")
    end
    if self.schedHeader then
        self.schedHeader:SetText("|cffE5B842" .. (L["LFG_UPCOMING_RUNS"] or "UPCOMING SCHEDULED RUNS & GUILD EVENTS") .. "|r")
    end
    if self.compTitle then
        self.compTitle:SetText("|cffE5B842" .. (L["LFG_COMPOSER_TITLE"] or "GUILD GROUP FINDER") .. "|r")
    end
    if self.myRoleLbl then
        self.myRoleLbl:SetText(L["LFG_MY_ROLE"] or "My Role:")
    end
    if self.needRoleLbl then
        self.needRoleLbl:SetText(L["LFG_NEED_ROLES"] or "Need Roles:")
    end
    if self.listGroupBtn and self.listGroupBtn.label then
        self.listGroupBtn.label:SetText(L["LFG_LIST_GROUP_BTN"] or "+ List Group")
    end
    if self.listSoloBtn and self.listSoloBtn.label then
        self.listSoloBtn.label:SetText(L["LFG_LIST_SOLO_BTN"] or "+ List Solo")
    end
end

function DungeonView:Refresh()
    if not self.frame then return end
    self:UpdateLocaleTexts()
    if self.frame:IsVisible() and self.activeMode then
        self:MarkActiveModeSeen()
    end
    self:UpdateResponsiveSizes()
    if self.UpdateTabBadges then
        self:UpdateTabBadges()
    end

    if self.activeMode == "SCHEDULED" then
        self:RenderScheduledRuns()
        return
    end

    if not self.grpCanvas then return end

    if IsInGroup() and GLF.Modules.LFGManager and GLF.Modules.LFGManager.OnGroupRosterUpdate then
        GLF.Modules.LFGManager:OnGroupRosterUpdate()
    end

    local groups, solo = {}, {}
    if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetActiveListings then
        groups, solo = GLF.Modules.LFGManager:GetActiveListings()
    end
    local myName = GLF:GetPlayerShortName()
    local canModerate = GLF:IsPlayerOfficerOrGM()

    -- Render Active Groups
    local gContent = self.grpCanvas.content
    for _, c in ipairs(self.groupCards) do c:Hide() end

    self.grpCanvas:SetEmptyState(#groups == 0, L["LFG_EMPTY_DG_GROUPS"] or L["LFG_EMPTY_DUNGEONS"] or "No active guild dungeon groups right now.\nSelect a dungeon from the dropdown above and click '+ List Group (LFG)' to start one!")

    local currentY = 2
    for i, g in ipairs(groups) do
        local card = self.groupCards[i]
        if not card then
            card = CreateFrame("Frame", nil, gContent)
            card:SetHeight(76)
            card:SetPoint("LEFT", gContent, "LEFT", 2, 0)
            card:SetPoint("RIGHT", gContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            -- Left vertical accent stripe (Cyan for Dungeons)
            local accent = card:CreateTexture(nil, "OVERLAY")
            accent:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
            accent:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
            accent:SetWidth(3)
            accent:SetColorTexture(0.2, 0.7, 0.9, 0.9)
            card.accent = accent

            -- Officer / Leader Remove Button ("X")
            card.removeBtn = Widgets:CreateButton(card, "|cffF56565X|r", 20, 20)
            card.removeBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
            card.removeBtn:SetScript("OnEnter", function(selfBtn)
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffF56565Remove Group Listing|r")
                GameTooltip:AddLine("Officers, GM, and the Group Leader can remove this listing.", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            card.removeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- Repost Button
            card.announceBtn = Widgets:CreateButton(card, "Repost", 64, 20)
            card.announceBtn:SetScript("OnEnter", function(selfBtn)
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffE5B842Repost to Guild Chat|r")
                GameTooltip:AddLine("Broadcasts an announcement to Guild Chat and bumps your group in LFG.", 0.8, 0.8, 0.8)
                local rem = GLF.Modules.LFGManager and GLF.Modules.LFGManager:GetAnnounceCooldownRemaining(selfBtn.leaderName) or 0
                if rem > 0 then
                    GameTooltip:AddLine(string.format("Cooldown remaining: |cffFFD700%ds|r", rem), 1, 0.8, 0.2)
                else
                    GameTooltip:AddLine("|cff38D975Ready to repost!|r")
                end
                GameTooltip:Show()
            end)
            card.announceBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- Party Roles Button
            card.rolesBtn = Widgets:CreateButton(card, "Roles", 54, 20)
            card.rolesBtn:SetScript("OnEnter", function(selfBtn)
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffE5B842Party Role Editor|r")
                GameTooltip:AddLine("Assign or switch roles for party members (Tank, Healer, DPS).", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            card.rolesBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- GPS Navigation Button (Routes to Dungeon / Raid entrance)
            card.gpsBtn = Widgets:CreateButton(card, "|cff66CCFFGPS|r", 42, 20)
            card.gpsBtn:SetScript("OnEnter", function(selfBtn)
                local L = GLF.L or {}
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine(L["NAV_LFG_GPS_TITLE"] or "|cff38D975Travel GPS — Navigation|r")
                GameTooltip:AddLine(L["NAV_LFG_GPS_DESC"] or "Calculates the fastest route to the dungeon entrance (walk/mount, flight, boat/zeppelin).", 0.8, 0.8, 0.8, true)
                GameTooltip:Show()
            end)
            card.gpsBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            -- Sign Up Button
            card.signBtn = Widgets:CreateButton(card, "Sign Up", 72, 20, nil, true)

            -- Whisper Party Leader Button (Compact icon button with official WoW chat bubble texture & whisper magenta color)
            local whisperBtn = CreateFrame("Button", nil, card)
            whisperBtn:SetSize(22, 20)
            Theme:ApplyPanelStyle(whisperBtn, Theme.bgCard, { 0.85, 0.45, 0.85, 0.6 })

            local wIcon = whisperBtn:CreateTexture(nil, "ARTWORK")
            wIcon:SetSize(14, 14)
            wIcon:SetPoint("CENTER", whisperBtn, "CENTER", 0, 0)
            wIcon:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\icon_whisper.tga")
            local info = ChatTypeInfo and ChatTypeInfo["WHISPER"]
            local wr = info and info.r or 1.0
            local wg = info and info.g or 0.5
            local wb = info and info.b or 1.0
            wIcon:SetVertexColor(wr, wg, wb)
            whisperBtn.icon = wIcon
            whisperBtn.wr = wr
            whisperBtn.wg = wg
            whisperBtn.wb = wb

            whisperBtn:SetScript("OnEnter", function(selfBtn)
                Theme:ApplyPanelStyle(selfBtn, Theme.bgCardHover, { selfBtn.wr, selfBtn.wg, selfBtn.wb, 1.0 })
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffFF80FFWhisper the Party Leader|r")
                if selfBtn.targetLeader and selfBtn.targetLeader ~= "" then
                    GameTooltip:AddLine(string.format("Click to send a private whisper to |cffFFFFFF%s|r.", selfBtn.targetLeader), 0.85, 0.85, 0.85, true)
                else
                    GameTooltip:AddLine("Click to send a private whisper to the party leader.", 0.85, 0.85, 0.85, true)
                end
                GameTooltip:Show()
            end)
            whisperBtn:SetScript("OnLeave", function(selfBtn)
                Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, { selfBtn.wr, selfBtn.wg, selfBtn.wb, 0.6 })
                GameTooltip:Hide()
            end)
            whisperBtn:SetScript("OnClick", function(selfBtn)
                if selfBtn.targetLeader and selfBtn.targetLeader ~= "" then
                    ChatFrame_OpenChat("/w " .. selfBtn.targetLeader .. " ")
                end
            end)
            card.whisperBtn = whisperBtn

            -- Accordion Expander Button
            local expandBtn = Widgets:CreateButton(card, "[+]", 22, 18)
            expandBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 6, -6)
            card.expandBtn = expandBtn

            card.dName = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            if Theme and Theme.ApplyFont then Theme:ApplyFont(card.dName) end
            card.dName:SetPoint("TOPLEFT", expandBtn, "TOPRIGHT", 6, 0)
            card.dName:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.dName:SetJustifyH("LEFT")
            card.dName:SetWordWrap(false)

            -- Subtle Horizontal Separator above Bottom Action Bar
            local actionSep = card:CreateTexture(nil, "ARTWORK")
            actionSep:SetHeight(1)
            actionSep:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 30)
            actionSep:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 30)
            actionSep:SetColorTexture(0.22, 0.28, 0.38, 0.35)
            card.actionSep = actionSep

            card.leaderInfo = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if Theme and Theme.ApplyFont then Theme:ApplyFont(card.leaderInfo) end
            card.leaderInfo:SetPoint("TOPLEFT", card.dName, "BOTTOMLEFT", 0, -6)
            card.leaderInfo:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.leaderInfo:SetJustifyH("LEFT")
            card.leaderInfo:SetWordWrap(false)

            -- Displays party members with class colors & leader indicator
            card.membersLine = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            if Theme and Theme.ApplyFont then Theme:ApplyFont(card.membersLine) end
            card.membersLine:SetPoint("TOPLEFT", card.leaderInfo, "BOTTOMLEFT", 0, -6)
            card.membersLine:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.membersLine:SetJustifyH("LEFT")
            card.membersLine:SetWordWrap(true)

            card.noteText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            if Theme and Theme.ApplyFont then Theme:ApplyFont(card.noteText) end
            card.noteText:SetPoint("TOPLEFT", card.membersLine, "BOTTOMLEFT", 0, -6)
            card.noteText:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            card.noteText:SetJustifyH("LEFT")
            card.noteText:SetWordWrap(true)

            -- Subtle Horizontal Separator between Header and Roster
            local rosterSep = card:CreateTexture(nil, "ARTWORK")
            rosterSep:SetHeight(1)
            rosterSep:SetPoint("LEFT", card, "LEFT", 8, 0)
            rosterSep:SetPoint("RIGHT", card, "RIGHT", -8, 0)
            rosterSep:SetColorTexture(0.22, 0.28, 0.38, 0.4)
            rosterSep:Hide()
            card.rosterSep = rosterSep

            -- Group Finder 2.0: Full-Width Modern Roster Container (Seamless, no sunken pit)
            local drawer = CreateFrame("Frame", nil, card)
            drawer:SetPoint("LEFT", card, "LEFT", 8, 0)
            drawer:SetPoint("RIGHT", card, "RIGHT", -8, 0)
            drawer:SetHeight(116)
            card.rosterDrawer = drawer

            drawer.slots = {}
            for sIdx = 1, 5 do
                local sRow = CreateFrame("Frame", nil, drawer)
                sRow:SetHeight(22)
                sRow:SetPoint("TOPLEFT", drawer, "TOPLEFT", 0, -((sIdx - 1) * 23))
                sRow:SetPoint("TOPRIGHT", drawer, "TOPRIGHT", 0, -((sIdx - 1) * 23))

                local rBg = sRow:CreateTexture(nil, "BACKGROUND")
                rBg:SetAllPoints()
                if sIdx % 2 == 1 then
                    rBg:SetColorTexture(0.10, 0.13, 0.18, 0.45)
                    sRow.defBg = { 0.10, 0.13, 0.18, 0.45 }
                else
                    rBg:SetColorTexture(0.06, 0.08, 0.12, 0.30)
                    sRow.defBg = { 0.06, 0.08, 0.12, 0.30 }
                end
                sRow.bg = rBg

                sRow:EnableMouse(true)
                sRow:SetScript("OnEnter", function(selfRow)
                    selfRow.bg:SetColorTexture(0.18, 0.24, 0.34, 0.6)
                end)
                sRow:SetScript("OnLeave", function(selfRow)
                    selfRow.bg:SetColorTexture(selfRow.defBg[1], selfRow.defBg[2], selfRow.defBg[3], selfRow.defBg[4])
                end)

                local rBadge = sRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                rBadge:SetPoint("LEFT", sRow, "LEFT", 4, 0)
                rBadge:SetWidth(42)
                rBadge:SetJustifyH("LEFT")
                sRow.rBadge = rBadge

                local pName = sRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                if Theme and Theme.ApplyFont then Theme:ApplyFont(pName) end
                pName:SetPoint("LEFT", rBadge, "RIGHT", 4, 0)
                pName:SetWidth(156)
                pName:SetJustifyH("LEFT")
                pName:SetWordWrap(false)
                sRow.pName = pName

                local travelBadge = CreateFrame("Button", nil, sRow)
                travelBadge._glfFrame = true
                travelBadge:SetHeight(18)
                travelBadge:SetPoint("LEFT", pName, "RIGHT", 6, 0)
                travelBadge:SetPoint("RIGHT", sRow, "RIGHT", -66, 0)
                travelBadge:EnableMouse(true)

                local travelText = travelBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                if Theme and Theme.ApplyFont then Theme:ApplyFont(travelText) end
                travelText:SetAllPoints()
                travelText:SetJustifyH("RIGHT")
                travelText:SetWordWrap(false)
                travelBadge.text = travelText

                local travelHl = travelBadge:CreateTexture(nil, "HIGHLIGHT")
                travelHl:SetAllPoints()
                travelHl:SetColorTexture(0.4, 0.8, 1.0, 0.12)

                travelBadge:SetScript("OnEnter", function(selfB)
                    if selfB.tooltipData then
                        local locL = GLF.L or {}
                        GameTooltip:SetOwner(selfB, "ANCHOR_TOP")
                        GameTooltip:ClearLines()
                        GameTooltip:AddLine(selfB.tooltipData.title or "Utazási Státusz", 1, 1, 1)
                        for _, line in ipairs(selfB.tooltipData.lines or {}) do
                            GameTooltip:AddLine(line, 0.85, 0.85, 0.9, true)
                        end
                        if selfB.memberName and GLF.LocationBridge and GLF.LocationBridge.GetMemberLocation then
                            local loc = GLF.LocationBridge:GetMemberLocation(selfB.memberName)
                            if loc and loc.mapID and loc.x and loc.y then
                                GameTooltip:AddLine(" ")
                                GameTooltip:AddLine("|cff38D975" .. (locL["TRAVEL_SHOW_ON_MAP_TIP"] or "Click to show player on World Map!") .. "|r")
                            end
                        end
                        GameTooltip:Show()
                    end
                end)
                travelBadge:SetScript("OnLeave", function() GameTooltip:Hide() end)
                travelBadge:SetScript("OnClick", function(selfB)
                    if not selfB.memberName or not GLF.LocationBridge then return end
                    local loc = GLF.LocationBridge.GetMemberLocation and GLF.LocationBridge:GetMemberLocation(selfB.memberName)
                    if loc and loc.mapID and loc.x and loc.y and GLF.LocationBridge.ShowOnMap then
                        GLF.LocationBridge:ShowOnMap(loc.mapID, loc.x, loc.y)
                        if selfB.dungeonKey and GLF.UI and GLF.UI.RoutePainter and GLF.UI.RoutePainter.ShowFocusedMemberRoute then
                            GLF.UI.RoutePainter:ShowFocusedMemberRoute(selfB.memberName, selfB.memberClass, selfB.dungeonKey)
                        end
                    end
                end)
                sRow.travelBadge = travelBadge

                local inspBtn = Widgets:CreateButton(sRow, "Inspect", 58, 18)
                inspBtn:SetPoint("RIGHT", sRow, "RIGHT", -2, 0)
                sRow.inspBtn = inspBtn

                local joinBtn = Widgets:CreateButton(sRow, "Join", 58, 18, nil, true)
                joinBtn:SetPoint("RIGHT", sRow, "RIGHT", -2, 0)
                sRow.joinBtn = joinBtn

                drawer.slots[sIdx] = sRow
            end

            self.groupCards[i] = card
        end

        -- Dynamic Card Height calculation
        local hasNote = g.note and g.note ~= "" and g.note ~= "Guild group forming now!"
        local noteLen = hasNote and string.len(g.note) or 0
        local isExpanded = (self.expandedGroups and self.expandedGroups[g.leader])
        local cardH = 76

        if isExpanded then
            card.expandBtn:SetText("|cffE5B842[-]|r")
            card.membersLine:Hide()

            if hasNote then
                card.noteText:ClearAllPoints()
                card.noteText:SetPoint("TOPLEFT", card.leaderInfo, "BOTTOMLEFT", 0, -6)
                card.noteText:SetPoint("RIGHT", card, "RIGHT", -10, 0)
                card.noteText:SetText("|cff718096Note:|r " .. g.note)
                card.noteText:Show()

                card.rosterSep:ClearAllPoints()
                card.rosterSep:SetPoint("TOPLEFT", card.noteText, "BOTTOMLEFT", 0, -6)
                card.rosterSep:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, 0)
                cardH = 56 + (noteLen > 65 and 32 or 16) + 126 + 32
            else
                card.noteText:Hide()

                card.rosterSep:ClearAllPoints()
                card.rosterSep:SetPoint("TOPLEFT", card.leaderInfo, "BOTTOMLEFT", 0, -6)
                card.rosterSep:SetPoint("TOPRIGHT", card, "TOPRIGHT", -8, 0)
                cardH = 54 + 124 + 32
            end

            card.rosterSep:Show()
            card.rosterDrawer:ClearAllPoints()
            card.rosterDrawer:SetPoint("TOPLEFT", card.rosterSep, "BOTTOMLEFT", 0, -4)
            card.rosterDrawer:SetPoint("TOPRIGHT", card.rosterSep, "BOTTOMRIGHT", 0, -4)
            card.rosterDrawer:Show()

            local slotDefs = {
                { role = "TANK", label = "|cff66CCFF[TANK]|r" },
                { role = "HEALER", label = "|cff38D975[HEAL]|r" },
                { role = "DPS", label = "|cffFF7D0A[DPS 1]|r" },
                { role = "DPS", label = "|cffFF7D0A[DPS 2]|r" },
                { role = "DPS", label = "|cffFF7D0A[DPS 3]|r" },
            }

            local assigned = {}
            local unassigned = {}

            for _, m in ipairs(g.members or {}) do
                local placed = false
                local r = m.role
                if r == "HEAL" then r = "HEALER" end
                for sIdx, sDef in ipairs(slotDefs) do
                    if not assigned[sIdx] and sDef.role == r then
                        assigned[sIdx] = m
                        placed = true
                        break
                    end
                end
                if not placed then
                    table.insert(unassigned, m)
                end
            end

            for _, m in ipairs(unassigned) do
                local caps = self:GetClassRoleCapabilities(m.class)
                local placed = false
                -- 1. Szerep nélküli tagok először szabad DPS slotba kerüljenek (3..5)
                for sIdx = 3, 5 do
                    if not assigned[sIdx] and caps["DPS"] then
                        assigned[sIdx] = m
                        placed = true
                        break
                    end
                end
                -- 2. Ha a DPS slotok teltek, csak kaszt-kompatibilis slotba kerülhet
                if not placed then
                    for sIdx, sDef in ipairs(slotDefs) do
                        if not assigned[sIdx] and caps[sDef.role] then
                            assigned[sIdx] = m
                            placed = true
                            break
                        end
                    end
                end
            end

            for sIdx, sRow in ipairs(card.rosterDrawer.slots) do
                local sDef = slotDefs[sIdx]
                local m = assigned[sIdx]
                sRow.rBadge:SetText(sDef.label)
                if m then
                    local isLead = m.isLeader or GLF:IsSamePlayer(m.name, g.leader)
                    local leadTag = isLead and " |TInterface\\GroupFrame\\UI-Group-LeaderIcon:13:13:0:0|t" or ""

                    -- Resolve actual character level dynamically (fallback to leader or roster, never 60)
                    local mLevel = m.level
                    if not mLevel or mLevel <= 0 then
                        if GLF:IsSamePlayer(m.name, GLF:GetPlayerShortName()) then
                            mLevel = UnitLevel("player")
                        elseif isLead and g.level and g.level > 0 then
                            mLevel = g.level
                        else
                            local rMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap() or {}
                            local r = rMap[m.name]
                            mLevel = (r and r.level) or (g.level or 1)
                        end
                    end

                    -- Resolve actual character iLvl dynamically
                    local mIlvl = m.ilvl
                    if not mIlvl or mIlvl <= 0 then
                        if GLF:IsSamePlayer(m.name, GLF:GetPlayerShortName()) then
                            mIlvl = GLF:GetPlayerEquippedItemLevel()
                        elseif isLead and g.ilvl and g.ilvl > 0 then
                            mIlvl = g.ilvl
                        else
                            local cached = GLF.db and GLF.db.factionrealm and GLF.db.factionrealm.inspectedGear and GLF.db.factionrealm.inspectedGear[m.name]
                            if cached and cached.slots then
                                local tot, cnt = 0, 0
                                for _, link in pairs(cached.slots) do
                                    local il = select(4, GetItemInfo(link))
                                    if il and il > 0 then tot = tot + il; cnt = cnt + 1 end
                                end
                                if cnt > 0 then mIlvl = math.floor(tot / cnt) end
                            end
                        end
                    end

                    local ilvlStr = (mIlvl and mIlvl > 0) and (" " .. GLF:FormatItemLevelBadge(mIlvl)) or ""
                    local fullName = (GLF.CanonicalMemberName and GLF:CanonicalMemberName(m.name, m.class, mLevel)) or m.name
                    sRow.pName:SetText(string.format("%s%s |cff8892A0Lv.%d|r%s", Theme:ColorizeClass(fullName, m.class), leadTag, mLevel or 1, ilvlStr))
                    sRow.inspBtn:Show()
                    sRow.joinBtn:Hide()

                    -- Query member travel & transit state relative to this dungeon
                    local tState = nil
                    if GLF.LocationBridge and GLF.LocationBridge.GetMemberTravelState then
                        tState = GLF.LocationBridge:GetMemberTravelState(m.name, g.dungeonKey)
                    end

                    if sRow.travelBadge then
                        if tState and tState.badgeText and tState.badgeText ~= "" then
                            sRow.travelBadge.memberName = m.name
                            sRow.travelBadge.memberClass = m.class
                            sRow.travelBadge.dungeonKey = g.dungeonKey
                            sRow.travelBadge.text:SetText(tState.badgeText)
                            sRow.travelBadge.tooltipData = {
                                title = tState.tooltipTitle,
                                lines = tState.tooltipLines,
                            }
                            sRow.travelBadge:Show()
                        else
                            sRow.travelBadge.memberName = nil
                            sRow.travelBadge.memberClass = nil
                            sRow.travelBadge.dungeonKey = nil
                            sRow.travelBadge:Hide()
                        end
                    end

                    local mName = m.name
                    sRow.inspBtn:SetScript("OnClick", function()
                        if GLF.UI and GLF.UI.ShowInspectModal then
                            GLF.UI:ShowInspectModal(mName)
                        end
                    end)
                else
                    sRow.pName:SetText(string.format("|cff667788<Open Slot - %s Needed>|r", sDef.role == "HEALER" and "Healer" or sDef.role))
                    sRow.inspBtn:Hide()
                    if sRow.travelBadge then
                        sRow.travelBadge:Hide()
                    end

                    local isFull = (g.memberCount or 1) >= 5
                    local isInThisGroup = false
                    for _, mem in ipairs(g.members or {}) do
                        if GLF:IsSamePlayer(mem.name, GLF:GetPlayerShortName()) then
                            isInThisGroup = true
                            break
                        end
                    end

                    if not isInThisGroup and not isFull then
                        sRow.joinBtn:Show()
                        local targetedRole = sDef.role
                        sRow.joinBtn:SetScript("OnClick", function()
                            DungeonView:OpenSignUpModal(g)
                            if DungeonView.signUpModal and DungeonView.signUpModal.roleButtons then
                                for rId, btn in pairs(DungeonView.signUpModal.roleButtons) do
                                    if rId == targetedRole and btn.isEnabled then
                                        btn:Click()
                                    end
                                end
                            end
                        end)
                    else
                        sRow.joinBtn:Hide()
                    end
                end
            end
        else
            card.expandBtn:SetText("|cff66CCFF[+]|r")
            card.rosterSep:Hide()
            card.rosterDrawer:Hide()
            card.membersLine:Hide()
            card.noteText:Hide()
            cardH = 74
        end

        local leadKey = g.leader
        card.expandBtn:SetScript("OnClick", function()
            self.expandedGroups = self.expandedGroups or {}
            self.expandedGroups[leadKey] = not self.expandedGroups[leadKey]
            self:Refresh()
        end)

        -- Allow clicking the card surface itself to expand / collapse the drawer
        card:EnableMouse(true)
        card:SetScript("OnMouseUp", function(selfCard, button)
            if button == "LeftButton" then
                self.expandedGroups = self.expandedGroups or {}
                self.expandedGroups[leadKey] = not self.expandedGroups[leadKey]
                self:Refresh()
            end
        end)

        card:SetHeight(cardH)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", gContent, "TOPLEFT", 2, -currentY)
        card:SetPoint("RIGHT", gContent, "RIGHT", -2, 0)
        currentY = currentY + cardH + 6

        local dMeta = GLF:GetDungeonInfo(g.dungeonKey)
        local dTitle = dMeta and string.format("%s (%d-%d)", dMeta.name, dMeta.minLevel, dMeta.maxLevel) or g.dungeonKey

        local neededBadges = {}
        if g.needTank then table.insert(neededBadges, "|cff66CCFF[TANK]|r") end
        if g.needHealer then table.insert(neededBadges, "|cff38D975[HEAL]|r") end
        if g.needDPS then table.insert(neededBadges, "|cffFF7D0A[DPS]|r") end
        local needStr = (#neededBadges > 0) and table.concat(neededBadges, " ") or "|cff38D975[Full]|r"

        local leaderMain = GLF.GetMainForCharacter and GLF:GetMainForCharacter(g.leader)
        local leaderMainTag = leaderMain and string.format(" |cff8892A0(Main: %s)|r", leaderMain) or ""

        local isFull = (g.memberCount or 1) >= 5
        local fullTag = L["STATUS_FULL"] or "Full"
        local countTag = isFull and ("|cff38D975[" .. fullTag .. " 5/5]|r") or string.format("|cff66CCFF(%d/5 Members)|r", g.memberCount or 1)
        local leaderFull = (GLF.CanonicalMemberName and GLF:CanonicalMemberName(g.leader)) or g.leader
        card.dName:SetText(string.format("|cffFFD700%s|r | %s", dTitle, countTag))
        local ldrFmt = L["LFG_LEADER_INFO_FMT"] or "Leader: %s%s (Lv%d | %s) | Need: %s"
        card.leaderInfo:SetText(string.format(ldrFmt, Theme:ColorizeClass(leaderFull, g.class), leaderMainTag, g.level or 60, GLF:FormatItemLevelBadge(g.ilvl), needStr))

        -- Format party members list with class colors and assigned role badges
        local mParts = {}
        for _, m in ipairs(g.members or {}) do
            local isLead = m.isLeader or GLF:IsSamePlayer(m.name, g.leader)
            local leadTag = isLead and " |TInterface\\GroupFrame\\UI-Group-LeaderIcon:13:13:0:0|t" or ""
            local roleTag = ""
            if m.role == "TANK" then
                roleTag = " |cff66CCFF[T]|r"
            elseif m.role == "HEALER" or m.role == "HEAL" then
                roleTag = " |cff38D975[H]|r"
            elseif m.role == "DPS" then
                roleTag = " |cffFF7D0A[D]|r"
            end
            local mFull = (GLF.CanonicalMemberName and GLF:CanonicalMemberName(m.name, m.class, m.level)) or m.name
            table.insert(mParts, Theme:ColorizeClass(mFull, m.class) .. roleTag .. leadTag)
        end
        if #mParts == 0 then
            table.insert(mParts, Theme:ColorizeClass(leaderFull, g.class) .. " |TInterface\\GroupFrame\\UI-Group-LeaderIcon:13:13:0:0|t")
        end
        local partyFmt = L["LFG_MEMBERS_LINE_FMT"] or "Party: %s"
        card.membersLine:SetText(string.format("|cff8892A0" .. partyFmt .. "|r", table.concat(mParts, ", ")))

        -- Interactive Hover Tooltip detailing full party roster
        card:SetScript("OnEnter", function(selfCard)
            GameTooltip:SetOwner(selfCard, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format("|cffFFD700%s|r", dTitle))
            GameTooltip:AddLine(string.format("Status: |cffFFFFFF%d/5 Members|r", g.memberCount or #mParts or 1), 0.85, 0.85, 0.85)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cffE5B842Current Party Members:|r")
            for _, m in ipairs(g.members or {}) do
                local isLead = m.isLeader or GLF:IsSamePlayer(m.name, g.leader)
                local leadText = isLead and " |cffFFD700[Party Leader]|r" or ""
                local rBadge = m.role and Theme:FormatRoleBadge(m.role) or ""
                if rBadge ~= "" then rBadge = " " .. rBadge end
                local mFull = (GLF.CanonicalMemberName and GLF:CanonicalMemberName(m.name, m.class, m.level)) or m.name
                GameTooltip:AddLine(string.format(" | %s (%s)%s%s", Theme:ColorizeClass(mFull, m.class), m.class or "Adventurer", rBadge, leadText), 1, 1, 1)
            end
            if g.note and g.note ~= "" then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cff8892A0Leader's Note:|r " .. g.note, 0.9, 0.9, 0.9, true)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click card to toggle 5-player party roster drawer.", 0.4, 0.8, 1, true)
            GameTooltip:Show()
        end)
        card:SetScript("OnLeave", function() GameTooltip:Hide() end)

        if isFull then
            card.signBtn:SetText(L["STATUS_FULL"] or "Full")
            card.signBtn:Disable()
            Theme:ApplyPanelStyle(card.signBtn, Theme.bgInput, Theme.borderSubtle)
        else
            card.signBtn:SetText(L["LFG_SIGN_UP"] or "Sign Up")
            card.signBtn:Enable()
            Theme:ApplyPanelStyle(card.signBtn, Theme.bgCard, Theme.borderGold)
            card.signBtn:SetScript("OnClick", function()
                self:OpenSignUpModal(g)
            end)
        end

        local isLeader = GLF:IsSamePlayer(g.leader, myName)
        local isInThisGroup = false
        for _, m in ipairs(g.members or {}) do
            if GLF:IsSamePlayer(m.name, myName) then
                isInThisGroup = true
                break
            end
        end

        local canModerateGroup = canModerate or isLeader
        local canRepostGroup = isLeader or isInThisGroup
        local canEditRolesGroup = isLeader

        -- Target Leader for Whisper
        card.whisperBtn.targetLeader = g.leader

        -- Dedicated Bottom Action Bar (clean, zero overlap with title or leader text in both expanded & collapsed states)
        card.dName:ClearAllPoints()
        card.dName:SetPoint("TOPLEFT", card.expandBtn, "TOPRIGHT", 6, -1)
        card.dName:SetPoint("RIGHT", card, "RIGHT", -10, 0)

        local hasBottomActions = false
        if isInThisGroup or isLeader then
            card.signBtn:Hide()
            card.whisperBtn:Hide()

            local rightAnchor = nil
            local function PlaceBottomBtn(btn)
                btn:Show()
                btn:ClearAllPoints()
                if rightAnchor then
                    btn:SetPoint("RIGHT", rightAnchor, "LEFT", -4, 0)
                else
                    btn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
                end
                rightAnchor = btn
                hasBottomActions = true
            end

            if canModerateGroup then
                PlaceBottomBtn(card.removeBtn)
            else
                card.removeBtn:Hide()
            end

            if canRepostGroup then
                PlaceBottomBtn(card.announceBtn)
                card.announceBtn.leaderName = g.leader
                card.announceBtn:SetScript("OnClick", function()
                    if GLF.Modules.LFGManager then
                        GLF.Modules.LFGManager:ReannounceGroupListing(g.leader)
                    end
                end)
                card.announceBtn.elapsed = 0
                card.announceBtn:SetScript("OnUpdate", function(selfBtn, dt)
                    selfBtn.elapsed = (selfBtn.elapsed or 0) + dt
                    if selfBtn.elapsed < 0.5 then return end
                    selfBtn.elapsed = 0
                    local rem = GLF.Modules.LFGManager and GLF.Modules.LFGManager:GetAnnounceCooldownRemaining(selfBtn.leaderName) or 0
                    if rem > 0 then
                        selfBtn:SetText(string.format("(%ds)", rem))
                        selfBtn:Disable()
                        Theme:ApplyPanelStyle(selfBtn, Theme.bgInput, Theme.borderSubtle)
                    else
                        selfBtn:SetText("Repost")
                        selfBtn:Enable()
                        Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, Theme.borderGold)
                    end
                end)
            else
                card.announceBtn:Hide()
            end

            if canEditRolesGroup then
                PlaceBottomBtn(card.rolesBtn)
                card.rolesBtn:SetScript("OnClick", function()
                    self:OpenPartyRoleEditor(g)
                end)
            else
                card.rolesBtn:Hide()
            end

            if self.activeMode ~= "PVP" and g.dungeonKey and g.dungeonKey ~= "" then
                PlaceBottomBtn(card.gpsBtn)
                card.gpsBtn:SetScript("OnClick", function()
                    if GLF.Modules and GLF.Modules.MultimodalRouter then
                        GLF.Modules.MultimodalRouter:RouteToDungeon(g.dungeonKey)
                    end
                end)
            else
                card.gpsBtn:Hide()
            end
        else
            card.announceBtn:Hide()
            card.rolesBtn:Hide()

            local rightAnchor = nil
            local function PlaceBottomBtn(btn)
                btn:Show()
                btn:ClearAllPoints()
                if rightAnchor then
                    btn:SetPoint("RIGHT", rightAnchor, "LEFT", -4, 0)
                else
                    btn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 6)
                end
                rightAnchor = btn
                hasBottomActions = true
            end

            if canModerateGroup then
                PlaceBottomBtn(card.removeBtn)
            else
                card.removeBtn:Hide()
            end

            PlaceBottomBtn(card.signBtn)
            PlaceBottomBtn(card.whisperBtn)

            if self.activeMode ~= "PVP" and g.dungeonKey and g.dungeonKey ~= "" then
                PlaceBottomBtn(card.gpsBtn)
                card.gpsBtn:SetScript("OnClick", function()
                    if GLF.Modules and GLF.Modules.MultimodalRouter then
                        GLF.Modules.MultimodalRouter:RouteToDungeon(g.dungeonKey)
                    end
                end)
            else
                card.gpsBtn:Hide()
            end
        end

        if card.actionSep then
            if hasBottomActions then card.actionSep:Show() else card.actionSep:Hide() end
        end

        -- Officer / GM / Leader Remove [X] button
        if canModerateGroup then
            card.removeBtn:SetScript("OnClick", function()
                Widgets:ShowConfirmDialog(
                    "|cffF56565REMOVE GROUP LISTING|r",
                    string.format("Remove the Dungeon Finder group listing of |cffFFD700%s|r?", g.leader),
                    "Yes, Remove",
                    function()
                        if GLF.Modules.LFGManager then
                            GLF.Modules.LFGManager:RemoveGroupListing(g.leader)
                        end
                    end
                )
            end)
        end

        card:Show()
    end
    gContent:SetHeight(math.max(390, currentY + 10))

    -- Render Solo Queue
    local sContent = self.soloCanvas.content
    for _, c in ipairs(self.soloCards) do c:Hide() end

    self.soloCanvas:SetEmptyState(#solo == 0, L["LFG_EMPTY_SOLO"] or "No solo members queued.\nSelect your role (default: DPS) and click '+ Queue Solo' to let guildmates know you're ready!")

    for i, s in ipairs(solo) do
        local card = self.soloCards[i]
        if not card then
            card = CreateFrame("Frame", nil, sContent)
            card:SetHeight(62)
            card:SetPoint("LEFT", sContent, "LEFT", 2, 0)
            card:SetPoint("RIGHT", sContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            -- Officer / Player Remove Button ("X")
            card.removeBtn = Widgets:CreateButton(card, "|cffF56565X|r", 22, 22)
            card.removeBtn:SetPoint("RIGHT", card, "RIGHT", -6, 0)
            card.removeBtn:SetScript("OnEnter", function(selfBtn)
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffF56565Remove Solo Queue Entry|r")
                GameTooltip:AddLine("Officers, GM, and the queued player can remove this entry.", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            card.removeBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            card.invBtn = Widgets:CreateButton(card, "Invite", 50, 22)
            card.invBtn:SetPoint("RIGHT", card.removeBtn, "LEFT", -4, 0)

            card.inspectBtn = Widgets:CreateButton(card, "Inspect", 50, 22)
            card.inspectBtn:SetPoint("RIGHT", card.invBtn, "LEFT", -4, 0)

            card.pName = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.pName:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -7)
            card.pName:SetPoint("RIGHT", card.inspectBtn, "LEFT", -6, 0)
            card.pName:SetJustifyH("LEFT")
            card.pName:SetWordWrap(false)

            card.dText = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            card.dText:SetPoint("TOPLEFT", card.pName, "BOTTOMLEFT", 0, -4)
            card.dText:SetPoint("RIGHT", card.inspectBtn, "LEFT", -6, 0)
            card.dText:SetJustifyH("LEFT")
            card.dText:SetWordWrap(false)

            card.note = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            card.note:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 6)
            card.note:SetPoint("RIGHT", card.inspectBtn, "LEFT", -6, 0)
            card.note:SetJustifyH("LEFT")
            card.note:SetWordWrap(false)

            self.soloCards[i] = card
        end

        card:SetPoint("TOPLEFT", sContent, "TOPLEFT", 2, -((i - 1) * 66))
        local dMeta = GLF:GetDungeonInfo(s.dungeonKey)
        local roles = {}
        if s.isTank then table.insert(roles, "|cff66CCFFT|r") end
        if s.isHealer then table.insert(roles, "|cff38D975H|r") end
        if s.isDPS then table.insert(roles, "|cffF56565D|r") end
        if #roles == 0 then table.insert(roles, "|cffF56565D|r") end

        local soloMain = GLF.GetMainForCharacter and GLF:GetMainForCharacter(s.player)
        local soloMainTag = soloMain and string.format(" |cff8892A0(Main: %s)|r", soloMain) or ""

        card.pName:SetText(string.format("%s%s (Lv%d|%s) [%s]", Theme:ColorizeClass(s.player, s.class), soloMainTag, s.level or 60, GLF:FormatItemLevelBadge(s.ilvl), table.concat(roles, "/")))
        local tState = nil
        if GLF.LocationBridge and GLF.LocationBridge.GetMemberTravelState then
            tState = GLF.LocationBridge:GetMemberTravelState(s.player, s.dungeonKey)
        end
        local travelSuffix = (tState and tState.badgeText and tState.badgeText ~= "") and ("  " .. tState.badgeText) or ""
        card.dText:SetText("|cffFFD700" .. (dMeta and dMeta.name or s.dungeonKey) .. "|r" .. travelSuffix)
        card.note:SetText(s.note or "")
        card.invBtn:SetScript("OnClick", function()
            GLF.Compat.InviteUnit(s.player)
        end)
        card.inspectBtn:SetScript("OnClick", function()
            if GLF.UI and GLF.UI.ShowInspectModal then
                GLF.UI:ShowInspectModal(s.player)
            end
        end)

        if canModerate or GLF:IsSamePlayer(s.player, myName) then
            card.removeBtn:Show()
            card.invBtn:ClearAllPoints()
            card.invBtn:SetPoint("RIGHT", card.removeBtn, "LEFT", -4, 0)
            card.removeBtn:SetScript("OnClick", function()
                Widgets:ShowConfirmDialog(
                    "|cffF56565REMOVE SOLO QUEUE ENTRY|r",
                    string.format("Remove the Solo Queue listing of |cffFFD700%s|r?", s.player),
                    "Yes, Remove",
                    function()
                        if GLF.Modules.LFGManager then
                            GLF.Modules.LFGManager:RemoveSoloQueueEntry(s.player)
                        end
                    end
                )
            end)
        else
            card.removeBtn:Hide()
            card.invBtn:ClearAllPoints()
            card.invBtn:SetPoint("RIGHT", card, "RIGHT", -6, 0)
        end

        card:Show()
    end
    sContent:SetHeight(math.max(390, #solo * 66 + 10))

    -- ========================================================================
    -- Render Active PvP & Battleground Groups (Full Width Canvas)
    -- ========================================================================
    local pvpList = {}
    if GLF.Modules.LFGManager and GLF.Modules.LFGManager.GetActivePvPListings then
        pvpList = GLF.Modules.LFGManager:GetActivePvPListings()
    end

    local pContent = self.pvpCanvas.content
    for _, c in ipairs(self.pvpCards) do c:Hide() end

    self.pvpCanvas:SetEmptyState(#pvpList == 0, L["LFG_EMPTY_PVP"] or "No active Battleground or World PvP groups right now.\nSelect a Battleground or Hotspot from the dropdown above and click '+ List PvP Group' to start one!")

    local currentPvPY = 2
    for i, g in ipairs(pvpList) do
        local card = self.pvpCards[i]
        if not card then
            card = CreateFrame("Frame", nil, pContent)
            card:SetHeight(76)
            card:SetPoint("LEFT", pContent, "LEFT", 2, 0)
            card:SetPoint("RIGHT", pContent, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, { 0.08, 0.05, 0.07, 0.95 }, Theme.borderGold)

            -- Officer / Leader Remove Button ("X")
            card.removeBtn = Widgets:CreateButton(card, "|cffF56565X|r", 20, 20)
            card.removeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6)

            -- Whisper Party Leader Button (Compact icon button with official WoW chat bubble texture & whisper magenta color)
            local whisperBtn = CreateFrame("Button", nil, card)
            whisperBtn:SetSize(26, 24)
            Theme:ApplyPanelStyle(whisperBtn, Theme.bgCard, { 0.85, 0.45, 0.85, 0.6 })

            local wIcon = whisperBtn:CreateTexture(nil, "ARTWORK")
            wIcon:SetSize(16, 16)
            wIcon:SetPoint("CENTER", whisperBtn, "CENTER", 0, 0)
            wIcon:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\icon_whisper.tga")
            local info = ChatTypeInfo and ChatTypeInfo["WHISPER"]
            local wr = info and info.r or 1.0
            local wg = info and info.g or 0.5
            local wb = info and info.b or 1.0
            wIcon:SetVertexColor(wr, wg, wb)
            whisperBtn.icon = wIcon
            whisperBtn.wr = wr
            whisperBtn.wg = wg
            whisperBtn.wb = wb

            whisperBtn:SetScript("OnEnter", function(selfBtn)
                Theme:ApplyPanelStyle(selfBtn, Theme.bgCardHover, { selfBtn.wr, selfBtn.wg, selfBtn.wb, 1.0 })
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffFF80FFWhisper the Party Leader|r")
                if selfBtn.targetLeader and selfBtn.targetLeader ~= "" then
                    GameTooltip:AddLine(string.format("Click to send a private whisper to |cffFFFFFF%s|r.", selfBtn.targetLeader), 0.85, 0.85, 0.85, true)
                else
                    GameTooltip:AddLine("Click to send a private whisper to the party leader.", 0.85, 0.85, 0.85, true)
                end
                GameTooltip:Show()
            end)
            whisperBtn:SetScript("OnLeave", function(selfBtn)
                Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, { selfBtn.wr, selfBtn.wg, selfBtn.wb, 0.6 })
                GameTooltip:Hide()
            end)
            whisperBtn:SetScript("OnClick", function(selfBtn)
                if selfBtn.targetLeader and selfBtn.targetLeader ~= "" then
                    ChatFrame_OpenChat("/w " .. selfBtn.targetLeader .. " Inv for PvP ")
                end
            end)
            card.whisperBtn = whisperBtn

            card.signBtn = Widgets:CreateButton(card, "Join Group", 84, 24, nil, true)

            card.dName = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            card.dName:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -7)
            card.dName:SetPoint("RIGHT", card, "RIGHT", -122, 0)
            card.dName:SetJustifyH("LEFT")
            card.dName:SetWordWrap(false)

            card.leaderInfo = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.leaderInfo:SetPoint("TOPLEFT", card.dName, "BOTTOMLEFT", 0, -3)
            card.leaderInfo:SetPoint("RIGHT", card, "RIGHT", -122, 0)
            card.leaderInfo:SetJustifyH("LEFT")
            card.leaderInfo:SetWordWrap(false)

            card.membersLine = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.membersLine:SetPoint("TOPLEFT", card.leaderInfo, "BOTTOMLEFT", 0, -3)
            card.membersLine:SetPoint("RIGHT", card, "RIGHT", -122, 0)
            card.membersLine:SetJustifyH("LEFT")
            card.membersLine:SetWordWrap(false)

            card.noteText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            card.noteText:SetPoint("TOPLEFT", card.membersLine, "BOTTOMLEFT", 0, -3)
            card.noteText:SetPoint("RIGHT", card, "RIGHT", -122, 0)
            card.noteText:SetJustifyH("LEFT")
            card.noteText:SetWordWrap(true)

            self.pvpCards[i] = card
        end

        -- Dynamic Card Height calculation
        local hasNote = g.note and g.note ~= "" and g.note ~= "Guild PvP battle team forming!"
        local noteLen = hasNote and string.len(g.note) or 0
        local cardH = 76
        if hasNote then
            if noteLen > 65 then
                cardH = 108
            else
                cardH = 92
            end
            card.noteText:SetText("|cff718096Strategy/Voice:|r " .. g.note)
            card.noteText:Show()
        else
            card.noteText:Hide()
        end

        card:SetHeight(cardH)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", pContent, "TOPLEFT", 2, -currentPvPY)
        card:SetPoint("RIGHT", pContent, "RIGHT", -2, 0)
        currentPvPY = currentPvPY + cardH + 6

        local pMeta = GLF:GetPvPActivityInfo(g.pvpKey)
        local pTitle = (pMeta and pMeta.label) or g.pvpKey or "Battleground"
        local maxS = g.maxSize or (pMeta and pMeta.maxSize) or 10
        local curCnt = g.memberCount or 1
        local isFull = curCnt >= maxS

        local countTag = isFull and string.format("|cff38D975[Full %d/%d]|r", curCnt, maxS) or string.format("|cffF56565(%d/%d Players)|r", curCnt, maxS)
        card.dName:SetText(string.format("|cffFFD700%s|r | %s", pTitle, countTag))

        local leaderMain = GLF.GetMainForCharacter and GLF:GetMainForCharacter(g.leader)
        local leaderMainTag = leaderMain and string.format(" |cff8892A0(Main: %s)|r", leaderMain) or ""
        card.leaderInfo:SetText(string.format("Raid Leader: %s%s (Lv%d | %s) | Zone: |cff66CCFF%s|r",
            Theme:ColorizeClass(g.leader, g.class), leaderMainTag, g.level or 60, GLF:FormatItemLevelBadge(g.ilvl), (pMeta and pMeta.zone) or "Battlefield"))

        local mParts = {}
        for _, m in ipairs(g.members or {}) do
            local isLead = m.isLeader or GLF:IsSamePlayer(m.name, g.leader)
            local leadTag = isLead and " |cffFFD700(L)|r" or ""
            table.insert(mParts, Theme:ColorizeClass(m.name, m.class) .. leadTag)
        end
        if #mParts == 0 then
            table.insert(mParts, Theme:ColorizeClass(g.leader, g.class) .. " |cffFFD700(L)|r")
        end
        card.membersLine:SetText("|cff8892A0Roster:|r " .. table.concat(mParts, ", "))

        local isLeader = GLF:IsSamePlayer(g.leader, myName)
        local isInThisGroup = false
        for _, m in ipairs(g.members or {}) do
            if GLF:IsSamePlayer(m.name, myName) then
                isInThisGroup = true
                break
            end
        end

        local canModerateGroup = canModerate or isLeader
        card.whisperBtn.targetLeader = g.leader

        if canModerateGroup then
            card.removeBtn:Show()
            card.removeBtn:ClearAllPoints()
            card.removeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -6, -6)
            card.removeBtn:SetScript("OnClick", function()
                Widgets:ShowConfirmDialog(
                    "|cffF56565REMOVE PVP LISTING|r",
                    string.format("Remove the PvP listing of |cffFFD700%s|r?", g.leader),
                    "Yes, Remove",
                    function()
                        if GLF.Modules.LFGManager then
                            GLF.Modules.LFGManager:RemovePvPGroupListing(g.leader)
                        end
                    end
                )
            end)
        else
            card.removeBtn:Hide()
        end

        if isInThisGroup or isLeader then
            card.signBtn:Hide()
            card.whisperBtn:Hide()
        else
            card.signBtn:Show()
            card.signBtn:ClearAllPoints()
            card.signBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -8, 8)

            card.whisperBtn:Show()
            card.whisperBtn:ClearAllPoints()
            card.whisperBtn:SetPoint("RIGHT", card.signBtn, "LEFT", -4, 0)

            if isFull then
                card.signBtn:SetText("Full")
                card.signBtn:Disable()
                Theme:ApplyPanelStyle(card.signBtn, Theme.bgInput, Theme.borderSubtle)
            else
                card.signBtn:SetText("Join Group")
                card.signBtn:Enable()
                Theme:ApplyPanelStyle(card.signBtn, Theme.bgCard, Theme.borderGold)
                card.signBtn:SetScript("OnClick", function()
                    if g.leader and ChatFrame_OpenChat then
                        ChatFrame_OpenChat("/w " .. g.leader .. " Inv for PvP ")
                    end
                end)
            end
        end

        card:Show()
    end
    pContent:SetHeight(math.max(390, currentPvPY + 10))
end

-- ============================================================================
-- Scheduled Runs Creation Modal
-- ============================================================================
function DungeonView:GetOrCreateScheduleRunModal()
    if self.schedModal then return self.schedModal end

    local modal = CreateFrame("Frame", "GuildLedgerScheduleRunModal", UIParent)
    modal:SetSize(520, 410)
    modal:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    modal:SetFrameStrata("FULLSCREEN_DIALOG")
    modal:SetToplevel(true)
    modal:SetFrameLevel(760)
    modal:SetClampedToScreen(true)
    modal:SetMovable(true)
    modal:EnableMouse(true)
    modal:RegisterForDrag("LeftButton")
    modal:SetScript("OnDragStart", modal.StartMoving)
    modal:SetScript("OnDragStop", modal.StopMovingOrSizing)
    Theme:ApplyPanelStyle(modal, { 0.05, 0.07, 0.12, 0.98 }, Theme.borderGold)
    modal:Hide()

    local hdr = CreateFrame("Frame", nil, modal)
    hdr:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
    hdr:SetHeight(32)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local hdrTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdrTitle:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    hdrTitle:SetText("|cffE5B842" .. (L["SCHED_MODAL_TITLE"] or "SCHEDULE A GUILD RUN OR EVENT") .. "|r")
    modal.hdrTitle = hdrTitle

    local closeBtn = Widgets:CreateButton(hdr, "X", 24, 22, function()
        modal:Hide()
    end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -6, 0)

    -- Row 1: Category Selector (5-Man Dungeon vs PvP Premade)
    local catLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    catLabel:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 16, -14)
    catLabel:SetWidth(110)
    catLabel:SetJustifyH("LEFT")
    catLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_EVENT_TYPE"] or "Event Type:") .. "|r")
    modal.catLabel = catLabel

    local catDungeonBtn = Widgets:CreateButton(modal, "|TInterface\\Icons\\INV_Misc_Key_14:14:14:0:0|t  " .. (L["SCHED_MODAL_5MAN"] or "5-Man Dungeon"), 155, 24)
    catDungeonBtn:SetPoint("TOPLEFT", modal, "TOPLEFT", 135, -42)
    modal.catDungeonBtn = catDungeonBtn

    local catPvPBtn = Widgets:CreateButton(modal, "|TInterface\\Icons\\achievement_arena_2v2_1:14:14:0:0|t  " .. (L["SCHED_MODAL_PVP"] or "PvP & Premade"), 155, 24)
    catPvPBtn:SetPoint("LEFT", catDungeonBtn, "RIGHT", 8, 0)
    modal.catPvPBtn = catPvPBtn

    modal.selectedCategory = "DUNGEON"

    -- Row 2: Activity Selection Dropdown
    local actLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    actLabel:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -78)
    actLabel:SetWidth(110)
    actLabel:SetJustifyH("LEFT")
    actLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_ACTIVITY"] or "Activity:") .. "|r")
    modal.actLabel = actLabel

    local actDropdown = Widgets:CreateDropdown(modal, 355, 26, {}, "", function(val)
        modal.selectedActivityKey = val
    end)
    actDropdown:SetPoint("TOPLEFT", modal, "TOPLEFT", 135, -74)
    modal.actDropdown = actDropdown

    -- Capacity Text Description
    local capacityDesc = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    capacityDesc:SetPoint("TOPLEFT", modal, "TOPLEFT", 135, -106)
    capacityDesc:SetJustifyH("LEFT")
    modal.capacityDesc = capacityDesc

    local function RefreshCategory(cat)
        modal.selectedCategory = cat
        if cat == "DUNGEON" then
            Theme:ApplyPanelStyle(catDungeonBtn, { 0.12, 0.22, 0.32, 0.98 }, Theme.borderCyan)
            Theme:ApplyPanelStyle(catPvPBtn, Theme.bgCard, Theme.borderSubtle)
            local dItems = DungeonView:BuildDungeonDropdownItems()
            actDropdown:SetItems(dItems)
            local defKey = DungeonView.selectedSchedDungeonKey or "STRAT"
            actDropdown:SetValue(defKey, false)
            modal.selectedActivityKey = defKey
            capacityDesc:SetText(L["SCHED_MODAL_CAP_5MAN"] or "|cff8892A0Capacity: |cff38D9755 Players|r (1 Tank / 1 Heal / 3 DPS)|r")
        else
            Theme:ApplyPanelStyle(catDungeonBtn, Theme.bgCard, Theme.borderSubtle)
            Theme:ApplyPanelStyle(catPvPBtn, { 0.25, 0.10, 0.12, 0.98 }, { 1.0, 0.28, 0.28, 1.0 })
            local pItems = DungeonView:BuildPvPDropdownItems()
            actDropdown:SetItems(pItems)
            local defKey = DungeonView.selectedSchedPvPKey or "WSG_60"
            actDropdown:SetValue(defKey, false)
            modal.selectedActivityKey = defKey
            capacityDesc:SetText(L["SCHED_MODAL_CAP_PVP"] or "|cff8892A0Capacity: |cffF5656510 - 15 Players|r (Premade Team)|r")
        end
    end

    catDungeonBtn:SetScript("OnClick", function() RefreshCategory("DUNGEON") end)
    catPvPBtn:SetScript("OnClick", function() RefreshCategory("PVP") end)

    -- Row 3: Date & Time Picker
    local dateLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dateLabel:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -135)
    dateLabel:SetWidth(110)
    dateLabel:SetJustifyH("LEFT")
    dateLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_DATE"] or "Date / Day:") .. "|r")
    modal.dateLabel = dateLabel

    local dayItems = {}
    local nNow = GetServerTime()
    if not nNow or nNow <= 0 then nNow = time() end
    for offset = 0, 7 do
        local ts = nNow + (offset * 86400)
        local prefix = (offset == 0) and (L["DAY_TODAY"] or "Today") or ((offset == 1) and (L["DAY_TOMORROW"] or "Tomorrow") or nil)
        local dStr = prefix and string.format("%s (%s)", prefix, date("%a, %b %d", ts)) or date("%a, %b %d", ts)
        table.insert(dayItems, { value = offset, text = dStr })
    end
    modal.selectedDayOffset = 0
    local dayDropdown = Widgets:CreateDropdown(modal, 145, 24, dayItems, 0, function(val)
        modal.selectedDayOffset = tonumber(val) or 0
    end)
    dayDropdown:SetPoint("TOPLEFT", modal, "TOPLEFT", 135, -131)
    modal.dayDropdown = dayDropdown

    local timeLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    timeLabel:SetPoint("TOPLEFT", modal, "TOPLEFT", 288, -135)
    timeLabel:SetWidth(55)
    timeLabel:SetJustifyH("LEFT")
    timeLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_TIME"] or "Time:") .. "|r")
    modal.timeLabel = timeLabel

    local hourItems = {}
    for h = 0, 23 do
        table.insert(hourItems, { value = h, text = string.format("%02d:00", h) })
    end
    modal.selectedHour = 20
    local hourDropdown = Widgets:CreateDropdown(modal, 68, 24, hourItems, 20, function(val)
        modal.selectedHour = tonumber(val) or 20
    end)
    hourDropdown:SetPoint("TOPLEFT", modal, "TOPLEFT", 348, -131)
    modal.hourDropdown = hourDropdown

    local minItems = {
        { value = 0, text = ":00" },
        { value = 15, text = ":15" },
        { value = 30, text = ":30" },
        { value = 45, text = ":45" },
    }
    modal.selectedMinute = 0
    local minDropdown = Widgets:CreateDropdown(modal, 64, 24, minItems, 0, function(val)
        modal.selectedMinute = tonumber(val) or 0
    end)
    minDropdown:SetPoint("TOPLEFT", modal, "TOPLEFT", 422, -131)
    modal.minDropdown = minDropdown

    -- Row 4: Note / Description
    local noteLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    noteLabel:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -172)
    noteLabel:SetWidth(110)
    noteLabel:SetJustifyH("LEFT")
    noteLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_NOTE"] or "Note:") .. "|r")
    modal.noteLabel = noteLabel

    local noteBox = Widgets:CreateEditBox(modal, 355, 24, L["SCHED_MODAL_NOTE_PH"] or "e.g. Quest run, need tank, Discord required...")
    noteBox:SetPoint("TOPLEFT", modal, "TOPLEFT", 135, -168)
    modal.noteBox = noteBox

    -- Row 5: Native WoW Calendar Checkbox
    local calCheck = CreateFrame("CheckButton", nil, modal, "UICheckButtonTemplate")
    calCheck:SetSize(22, 22)
    calCheck:SetPoint("TOPLEFT", modal, "TOPLEFT", 135, -204)
    calCheck:SetChecked(true)
    modal.calCheck = calCheck

    local calCheckLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    calCheckLabel:SetPoint("LEFT", calCheck, "RIGHT", 6, 0)
    calCheckLabel:SetText("|cffFFD700" .. (L["SCHED_MODAL_CAL_CHECK"] or "Export to native WoW Guild Calendar (C_Calendar)") .. "|r")
    modal.calCheckLabel = calCheckLabel

    local canCal = GLF.Modules.ScheduledRunsManager and GLF.Modules.ScheduledRunsManager.CanExportToWoWCalendar and GLF.Modules.ScheduledRunsManager:CanExportToWoWCalendar()
    if not canCal then
        calCheck:SetChecked(false)
        calCheck:Disable()
        calCheckLabel:SetText("|cff666666Export to WoW Calendar (Unavailable on this client)|r")
    end

    -- Row 6: Action Buttons
    local scheduleBtn = Widgets:CreateButton(modal, L["SCHED_MODAL_SUBMIT"] or "Schedule Run", 160, 26, function()
        local cat = modal.selectedCategory or "DUNGEON"
        local actKey = modal.selectedActivityKey or "RUN"
        local actName = "Guild Run"
        local maxSize = 5

        if cat == "DUNGEON" then
            local dMeta = GLF:GetDungeonInfo(actKey)
            actName = (dMeta and dMeta.name) or actKey
            maxSize = 5
        else
            local pMeta = GLF:GetPvPActivityInfo(actKey)
            actName = (pMeta and pMeta.label) or actKey
            maxSize = (pMeta and pMeta.maxSize) or 10
        end

        local tNow = GetServerTime()
        if not tNow or tNow <= 0 then tNow = time() end
        local tTarget = tNow + ((modal.selectedDayOffset or 0) * 86400)
        local dTable = date("*t", tTarget)
        dTable.hour = modal.selectedHour or 20
        dTable.min = modal.selectedMinute or 0
        dTable.sec = 0

        local finalStart = time(dTable)
        if not finalStart or finalStart <= tNow then
            if Widgets.ShowAlertDialog then
                Widgets:ShowAlertDialog("|cffF56565INVALID START TIME|r", "The scheduled start time must be in the future. Please choose a future date and time.", "OK")
            end
            return
        end

        local noteText = noteBox:GetText()
        if noteText == "e.g. Quest run, need tank, Discord required..." then
            noteText = ""
        end

        local ok, resultOrErr = GLF.Modules.ScheduledRunsManager:CreateRun(cat, actKey, actName, finalStart, maxSize, noteText)
        if not ok then
            if Widgets.ShowAlertDialog then
                Widgets:ShowAlertDialog("|cffF56565CANNOT SCHEDULE RUN|r", tostring(resultOrErr), "OK")
            end
            return
        end

        if calCheck:GetChecked() and resultOrErr and resultOrErr.id then
            GLF.Modules.ScheduledRunsManager:ExportToNativeCalendar(resultOrErr.id)
        end

        modal:Hide()
        DungeonView:Refresh()
    end, true)
    scheduleBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 80, 20)
    modal.scheduleBtn = scheduleBtn

    local cancelBtn = Widgets:CreateButton(modal, L["BTN_CANCEL"] or "Cancel", 140, 26, function()
        modal:Hide()
    end)
    cancelBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -80, 20)
    modal.cancelBtn = cancelBtn

    RefreshCategory("DUNGEON")
    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(modal)
    end
    self.schedModal = modal
    return modal
end

function DungeonView:OpenScheduleRunModal()
    local modal = self:GetOrCreateScheduleRunModal()
    local L = GLF.L or {}
    if modal.hdrTitle then modal.hdrTitle:SetText("|cffE5B842" .. (L["SCHED_MODAL_TITLE"] or "SCHEDULE A GUILD RUN OR EVENT") .. "|r") end
    if modal.catLabel then modal.catLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_EVENT_TYPE"] or "Event Type:") .. "|r") end
    if modal.catDungeonBtn and modal.catDungeonBtn.label then modal.catDungeonBtn.label:SetText("|TInterface\\Icons\\INV_Misc_Key_14:14:14:0:0|t  " .. (L["SCHED_MODAL_5MAN"] or "5-Man Dungeon")) end
    if modal.catPvPBtn and modal.catPvPBtn.label then modal.catPvPBtn.label:SetText("|TInterface\\Icons\\achievement_arena_2v2_1:14:14:0:0|t  " .. (L["SCHED_MODAL_PVP"] or "PvP & Premade")) end
    if modal.actLabel then modal.actLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_ACTIVITY"] or "Activity:") .. "|r") end
    if modal.dateLabel then modal.dateLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_DATE"] or "Date / Day:") .. "|r") end
    if modal.timeLabel then modal.timeLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_TIME"] or "Time:") .. "|r") end
    if modal.noteLabel then modal.noteLabel:SetText("|cff66CCFF" .. (L["SCHED_MODAL_NOTE"] or "Note:") .. "|r") end
    if modal.scheduleBtn and modal.scheduleBtn.label then modal.scheduleBtn.label:SetText(L["SCHED_MODAL_SUBMIT"] or "Schedule Run") end
    if modal.cancelBtn and modal.cancelBtn.label then modal.cancelBtn.label:SetText(L["BTN_CANCEL"] or "Cancel") end

    -- Refresh days with localized prefix
    if modal.dayDropdown then
        local dayItems = {}
        local nNow = GetServerTime()
        if not nNow or nNow <= 0 then nNow = time() end
        for offset = 0, 7 do
            local ts = nNow + (offset * 86400)
            local prefix = (offset == 0) and (L["DAY_TODAY"] or "Today") or ((offset == 1) and (L["DAY_TOMORROW"] or "Tomorrow") or nil)
            local dStr = prefix and string.format("%s (%s)", prefix, date("%a, %b %d", ts)) or date("%a, %b %d", ts)
            table.insert(dayItems, { value = offset, text = dStr })
        end
        modal.dayDropdown:SetItems(dayItems)
        modal.dayDropdown:SetValue(modal.selectedDayOffset or 0, false)
    end

    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(modal)
    end
    modal:Show()
    modal:Raise()
end

-- ============================================================================
-- Render Scheduled Runs & Interactive Event Cards
-- ============================================================================
function DungeonView:RenderScheduledRuns()
    if not self.schedCanvas then return end
    local content = self.schedCanvas.content

    local runs = {}
    if GLF.Modules.ScheduledRunsManager and GLF.Modules.ScheduledRunsManager.GetActiveRuns then
        runs = GLF.Modules.ScheduledRunsManager:GetActiveRuns(self.scheduledCategory or "ALL")
    end

    for _, c in ipairs(self.scheduledCards) do
        c:Hide()
    end

    self.schedCanvas:SetEmptyState(#runs == 0, L["LFG_EMPTY_SCHED"] or "No scheduled runs yet.\nClick '+ Schedule Run' above to plan a 5-man dungeon or PvP event with the guild!")

    local currentY = 2
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    local myShort = GLF:GetPlayerShortName()
    local isOfficer = GLF:IsPlayerOfficerOrGM()

    local _, myClass = UnitClass("player")
    local myDefaultRole = GLF.Modules.ScheduledRunsManager and GLF.Modules.ScheduledRunsManager:GetDefaultRoleForClass(myClass) or "DPS"

    for i, run in ipairs(runs) do
        local card = self.scheduledCards[i]
        if not card then
            card = CreateFrame("Frame", nil, content)
            card:SetPoint("LEFT", content, "LEFT", 2, 0)
            card:SetPoint("RIGHT", content, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, { 0.06, 0.08, 0.12, 0.95 }, Theme.borderSubtle)

            card.icon = card:CreateTexture(nil, "ARTWORK")
            card.icon:SetSize(32, 32)
            card.icon:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)

            card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            card.title:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, 0)

            card.categoryBadge = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.categoryBadge:SetPoint("LEFT", card.title, "RIGHT", 8, 0)

            card.dateBadge = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            card.dateBadge:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -3)

            card.organizer = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.organizer:SetPoint("LEFT", card.dateBadge, "RIGHT", 12, 0)

            card.note = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.note:SetPoint("TOPLEFT", card.dateBadge, "BOTTOMLEFT", 0, -3)

            card.summary = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.summary:SetPoint("TOPLEFT", card.note, "BOTTOMLEFT", 0, -3)

            -- Header Action Buttons (Top Right)
            card.delBtn = Widgets:CreateButton(card, L["LFG_CANCEL_RUN"] or "Cancel", 58, 20)
            card.delBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -8)

            card.calBtn = Widgets:CreateButton(card, L["LFG_EXPORT_CALENDAR"] or "+ Calendar", 78, 20)
            card.calBtn:SetPoint("RIGHT", card.delBtn, "LEFT", -6, 0)

            card.invBtn = Widgets:CreateButton(card, L["LFG_INVITE_GROUP"] or "Invite Group", 88, 20, nil, true)
            card.invBtn:SetPoint("RIGHT", card.calBtn, "LEFT", -6, 0)

            -- Signups badges frame
            card.signupsContainer = CreateFrame("Frame", nil, card)
            card.signupsContainer:SetPoint("TOPLEFT", card.summary, "BOTTOMLEFT", 0, -6)
            card.signupsContainer:SetPoint("RIGHT", card, "RIGHT", -12, 0)
            card.signupsContainer:SetHeight(28)
            card.signupBadges = {}

            -- Interactive Sign-Up Bar (Bottom)
            card.signupBar = CreateFrame("Frame", nil, card)
            card.signupBar:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 6)
            card.signupBar:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -12, 6)
            card.signupBar:SetHeight(28)

            card.signupStatusTxt = card.signupBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            card.signupStatusTxt:SetPoint("LEFT", card.signupBar, "LEFT", 0, 0)

            card.withdrawBtn = Widgets:CreateButton(card.signupBar, L["LFG_WITHDRAW"] or "Withdraw", 76, 22)
            card.withdrawBtn:SetPoint("LEFT", card.signupStatusTxt, "RIGHT", 10, 0)

            card.btnTank = Widgets:CreateButton(card.signupBar, L["ROLE_TANK"] or "Tank", 50, 22)
            card.btnTank:SetPoint("RIGHT", card.signupBar, "RIGHT", -250, 0)

            card.btnHeal = Widgets:CreateButton(card.signupBar, L["ROLE_HEAL_SHORT"] or "Heal", 50, 22)
            card.btnHeal:SetPoint("LEFT", card.btnTank, "RIGHT", 4, 0)

            card.btnDps = Widgets:CreateButton(card.signupBar, L["ROLE_DPS"] or "DPS", 50, 22)
            card.btnDps:SetPoint("LEFT", card.btnHeal, "RIGHT", 4, 0)

            card.btnConfirm = Widgets:CreateButton(card.signupBar, L["LFG_SIGN_UP"] or "Sign Up", 72, 22, nil, true)
            card.btnConfirm:SetPoint("LEFT", card.btnDps, "RIGHT", 6, 0)

            card.btnStandby = Widgets:CreateButton(card.signupBar, L["STATUS_STANDBY"] or "Standby", 66, 22)
            card.btnStandby:SetPoint("LEFT", card.btnConfirm, "RIGHT", 4, 0)

            self.scheduledCards[i] = card
        end

        local isMyRun = GLF:IsSamePlayer(run.creator, myShort)
        local canManage = isMyRun or isOfficer

        Theme:ApplyPanelStyle(card, { 0.06, 0.08, 0.12, 0.95 }, isMyRun and Theme.borderGold or Theme.borderSubtle)

        -- Icon & Title
        if run.category == "PVP" then
            card.icon:SetTexture("Interface\\Icons\\INV_BannerPVP_02")
            card.title:SetText(string.format("|cffF56565%s|r", run.dungeon or "PvP Premade"))
            card.categoryBadge:SetText(string.format("|cffF56565[PvP Premade - %d Players]|r", run.maxSize or 10))
        else
            card.icon:SetTexture("Interface\\Icons\\INV_Misc_Key_14")
            card.title:SetText(string.format("|cff66CCFF%s|r", run.dungeon or "5-Man Dungeon"))
            card.categoryBadge:SetText("|cff66CCFF[5-Man Dungeon]|r")
        end

        -- Date & Countdown
        local diff = (run.startTime or 0) - now
        local relTimeStr = ""
        if diff < 0 then
            relTimeStr = "|cff8892A0(Started)|r"
        elseif diff < 3600 then
            relTimeStr = string.format("|cff38D975(Starts in %d mins)|r", math.max(1, math.floor(diff / 60)))
        elseif diff < 86400 then
            relTimeStr = string.format("|cffFFD700(Starts in %d hours)|r", math.floor(diff / 3600))
        else
            relTimeStr = string.format("|cff8892A0(In %d days)|r", math.floor(diff / 86400))
        end
        local dStr = date("%a, %b %d | %H:%M", run.startTime or now)
        card.dateBadge:SetText(string.format("|cffFFD700%s|r  %s", tostring(dStr or ""), tostring(relTimeStr or "")))

        card.organizer:SetText(string.format("|cff8892A0" .. (L["SCHED_CARD_ORGANIZER"] or "Organizer:") .. "|r |cffE5B842%s|r", tostring(run.creator or "Guildmate")))

        -- Note
        if run.note and run.note ~= "" then
            card.note:SetText(string.format("|cff8892A0" .. (L["SCHED_MODAL_NOTE"] or "Note:") .. "|r %s", tostring(run.note)))
            card.note:Show()
            card.summary:ClearAllPoints()
            card.summary:SetPoint("TOPLEFT", card.note, "BOTTOMLEFT", 0, -3)
        else
            card.note:Hide()
            card.summary:ClearAllPoints()
            card.summary:SetPoint("TOPLEFT", card.dateBadge, "BOTTOMLEFT", 0, -3)
        end

        -- Role Summary Counters
        local sum = GLF.Modules.ScheduledRunsManager:GetRunRoleSummary(run)
        local standbyStr = (sum.standby and sum.standby > 0) and string.format("  |  |cff66CCFF%d Standby|r", sum.standby) or ""
        local tentativeStr = (sum.tentative and sum.tentative > 0) and string.format("  |  |cff8892A0%d Tentative|r", sum.tentative) or ""
        local confirmedLabel = (L["STATUS_CONFIRMED"] or "Confirmed")

        if run.category == "PVP" then
            card.summary:SetText(string.format(
                "|cff38D975%d Heal|r  |  |cffFF7D0A%d DPS|r  |  |cff66CCFF%d Tank/FC|r  |cff8892A0(%d/%d %s)|r%s%s",
                tonumber(sum.heal) or 0, tonumber(sum.dps) or 0, tonumber(sum.tank) or 0,
                tonumber(sum.confirmed) or 0, tonumber(run.maxSize) or 10,
                confirmedLabel, standbyStr, tentativeStr
            ))
        else
            card.summary:SetText(string.format(
                "|cff66CCFF%d/1 Tank|r  |  |cff38D975%d/1 Heal|r  |  |cffFF7D0A%d/3 DPS|r  |cff8892A0(%d/%d %s)|r%s%s",
                tonumber(sum.tank) or 0, tonumber(sum.heal) or 0, tonumber(sum.dps) or 0,
                tonumber(sum.confirmed) or 0, tonumber(run.maxSize) or 5,
                confirmedLabel, standbyStr, tentativeStr
            ))
        end

        -- Header Action Buttons
        card.delBtn:SetShown(canManage)
        card.delBtn:SetScript("OnClick", function()
            Widgets:ShowConfirmDialog(
                "|cffF56565CANCEL SCHEDULED RUN|r",
                string.format("Cancel the scheduled run for |cffFFD700%s|r?\nAll signed up members will be notified.", run.dungeon),
                "Yes, Cancel Run",
                function()
                    GLF.Modules.ScheduledRunsManager:DeleteRun(run.id)
                end
            )
        end)

        card.calBtn:SetShown(canManage and GLF.Modules.ScheduledRunsManager:CanExportToWoWCalendar())
        card.calBtn:SetScript("OnClick", function()
            GLF.Modules.ScheduledRunsManager:ExportToNativeCalendar(run.id)
        end)

        card.invBtn:SetShown(canManage)
        card.invBtn:SetScript("OnClick", function()
            GLF.Modules.ScheduledRunsManager:InviteConfirmedMembers(run.id)
        end)

        -- Render Signup Badges (Member list)
        local signupList = {}
        for sName, sData in pairs(run.signups or {}) do
            table.insert(signupList, {
                name = sName,
                role = sData.role or "DPS",
                status = sData.status or "CONFIRMED",
                class = sData.class or "WARRIOR",
                updatedAt = sData.updatedAt or 0,
            })
        end
        table.sort(signupList, function(a, b)
            if a.status ~= b.status then
                local ord = { CONFIRMED = 1, STANDBY = 2, TENTATIVE = 3 }
                return (ord[a.status] or 4) < (ord[b.status] or 4)
            end
            local rOrd = { TANK = 1, HEAL = 2, DPS = 3 }
            return (rOrd[a.role] or 4) < (rOrd[b.role] or 4)
        end)

        for _, b in ipairs(card.signupBadges) do b:Hide() end

        local badgeW = 160
        local badgeH = 22
        local cols = 4
        local rowsNeeded = math.max(1, math.ceil(#signupList / cols))
        card.signupsContainer:SetHeight(rowsNeeded * (badgeH + 4))

        for bIdx, s in ipairs(signupList) do
            local badge = card.signupBadges[bIdx]
            if not badge then
                badge = CreateFrame("Frame", nil, card.signupsContainer)
                badge:SetSize(badgeW, badgeH)
                Theme:ApplyPanelStyle(badge, Theme.bgCard, Theme.borderSubtle)

                badge.roleTag = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                badge.roleTag:SetPoint("LEFT", badge, "LEFT", 4, 0)

                badge.nameTxt = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                badge.nameTxt:SetPoint("LEFT", badge.roleTag, "RIGHT", 4, 0)
                badge.nameTxt:SetWidth(68)
                badge.nameTxt:SetJustifyH("LEFT")
                badge.nameTxt:SetWordWrap(false)

                badge.inspectBtn = Widgets:CreateButton(badge, "Inspect", 44, 18)
                badge.inspectBtn:SetPoint("RIGHT", badge, "RIGHT", -2, 0)

                badge.promoteBtn = Widgets:CreateButton(badge, "+", 18, 18)
                badge.promoteBtn:SetPoint("RIGHT", badge.inspectBtn, "LEFT", -2, 0)

                card.signupBadges[bIdx] = badge
            end

            local cCol = (bIdx - 1) % cols
            local cRow = math.floor((bIdx - 1) / cols)
            badge:ClearAllPoints()
            badge:SetPoint("TOPLEFT", card.signupsContainer, "TOPLEFT", cCol * (badgeW + 6), -cRow * (badgeH + 4))

            -- Role icon/tag
            local roleColor = (s.role == "TANK") and "|cff66CCFF[T]|r" or ((s.role == "HEAL") and "|cff38D975[H]|r" or "|cffFF7D0A[D]|r")
            badge.roleTag:SetText(roleColor)

            local statusColor = (s.status == "CONFIRMED") and "" or ((s.status == "STANDBY") and " |cff66CCFF(S)|r" or " |cff8892A0(?)|r")
            badge.nameTxt:SetText(Theme:ColorizeClass(s.name, s.class) .. statusColor)

            local targetName = s.name
            badge.inspectBtn:SetScript("OnClick", function()
                if GLF.UI and GLF.UI.ShowInspectModal then
                    GLF.UI:ShowInspectModal(targetName)
                end
            end)

            if canManage and (s.status == "STANDBY" or s.status == "TENTATIVE") then
                badge.promoteBtn:Show()
                badge.promoteBtn:SetScript("OnClick", function()
                    GLF.Modules.ScheduledRunsManager:PromoteToConfirmed(run.id, targetName)
                end)
            else
                badge.promoteBtn:Hide()
            end

            badge:Show()
        end

        -- Local Player Sign-Up Bar
        local mySignup = run.signups and (run.signups[myShort] or run.signups[GLF:ShortName(myShort)])
        local selectedRole = myDefaultRole

        local function RefreshRoleButtons()
            Theme:ApplyPanelStyle(card.btnTank, (selectedRole == "TANK") and { 0.12, 0.22, 0.32, 0.98 } or Theme.bgCard, (selectedRole == "TANK") and Theme.borderCyan or Theme.borderSubtle)
            Theme:ApplyPanelStyle(card.btnHeal, (selectedRole == "HEAL") and { 0.12, 0.22, 0.32, 0.98 } or Theme.bgCard, (selectedRole == "HEAL") and Theme.borderCyan or Theme.borderSubtle)
            Theme:ApplyPanelStyle(card.btnDps, (selectedRole == "DPS") and { 0.12, 0.22, 0.32, 0.98 } or Theme.bgCard, (selectedRole == "DPS") and Theme.borderCyan or Theme.borderSubtle)
        end

        card.btnTank:SetScript("OnClick", function()
            selectedRole = "TANK"
            RefreshRoleButtons()
            if mySignup then
                GLF.Modules.ScheduledRunsManager:SignUp(run.id, "TANK", mySignup.status)
            end
        end)
        card.btnHeal:SetScript("OnClick", function()
            selectedRole = "HEAL"
            RefreshRoleButtons()
            if mySignup then
                GLF.Modules.ScheduledRunsManager:SignUp(run.id, "HEAL", mySignup.status)
            end
        end)
        card.btnDps:SetScript("OnClick", function()
            selectedRole = "DPS"
            RefreshRoleButtons()
            if mySignup then
                GLF.Modules.ScheduledRunsManager:SignUp(run.id, "DPS", mySignup.status)
            end
        end)

        if mySignup then
            selectedRole = mySignup.role or myDefaultRole
            RefreshRoleButtons()

            local statusStr = (mySignup.status == "CONFIRMED") and "|cff38D975CONFIRMED|r" or ((mySignup.status == "STANDBY") and "|cff66CCFFSTANDBY|r" or "|cff8892A0TENTATIVE|r")
            card.signupStatusTxt:SetText(string.format("Your Status: |cffFFD700%s|r (%s)", mySignup.role, statusStr))
            card.withdrawBtn:Show()
            card.withdrawBtn:SetScript("OnClick", function()
                Widgets:ShowConfirmDialog(
                    "|cffF56565WITHDRAW SIGN-UP|r",
                    string.format("Withdraw your sign-up for |cffFFD700%s|r?", run.dungeon),
                    "Yes, Withdraw",
                    function()
                        GLF.Modules.ScheduledRunsManager:Withdraw(run.id)
                    end
                )
            end)

            card.btnConfirm:Hide()
            card.btnStandby:Hide()
        else
            RefreshRoleButtons()
            card.signupStatusTxt:SetText("|cff66CCFFChoose Role & Sign Up:|r")
            card.withdrawBtn:Hide()

            card.btnConfirm:Show()
            card.btnConfirm:SetScript("OnClick", function()
                GLF.Modules.ScheduledRunsManager:SignUp(run.id, selectedRole, "CONFIRMED")
            end)

            card.btnStandby:Show()
            card.btnStandby:SetScript("OnClick", function()
                GLF.Modules.ScheduledRunsManager:SignUp(run.id, selectedRole, "STANDBY")
            end)
        end

        local cardH = 100 + rowsNeeded * (badgeH + 4) + 36
        card:SetHeight(cardH)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -currentY)
        card:SetPoint("RIGHT", content, "RIGHT", -2, 0)
        card:Show()

        currentY = currentY + cardH + 8
    end

    content:SetHeight(math.max(390, currentY + 10))
    if self.UpdateTabBadges then
        self:UpdateTabBadges()
    end
end

-- ============================================================================
-- In-Game Visual Test Dispatcher for All LFG Popups & Modals
-- ============================================================================
function DungeonView:RunTestPopup(cmd)
    local sub = string.lower(strtrim(cmd or ""))
    if sub == "1" or sub == "signup" or sub == "sign" then
        local sampleGroup = {
            leader = "Uther",
            class = "PALADIN",
            level = 26,
            ilvl = 32,
            dungeonKey = "SFK",
            memberCount = 3,
            needTank = true,
            needHealer = true,
            needDPS = false,
            note = "Testing Sign-Up Modal preview",
            isTest = true,
        }
        self:OpenSignUpModal(sampleGroup)
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF1. Sign-Up Modal|r (Interactive Role Selector)")

    elseif sub == "2" or sub == "applicant" or sub == "app" then
        local sampleApplicant = {
            name = "Uther",
            class = "PALADIN",
            level = 25,
            ilvl = 28,
            role = "TANK",
            dungeonKey = "SFK",
            note = "Holy/Prot Paladin ready for SFK run!",
            source = "SIGNUP",
            isTest = true,
        }
        self:EnqueueApplicantPopup(sampleApplicant)
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF2. Leader Applicant Popup|r (Invite/Decline)")

    elseif sub == "3" or sub == "declined" or sub == "decline" then
        GLF:Emit("GLF_LFG_APPLICANT_DECLINED", {
            leader = "Kaelthas",
            dungeonKey = "SFK",
        })
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF3. Applicant Declined Alert Dialog|r")

    elseif sub == "4" or sub == "assist" or sub == "hybrid" then
        self:OpenRoleAssistPopup({
            name = "Malfurion",
            class = "DRUID",
            isTest = true,
        })
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF4. Hybrid Role Assist Prompt|r")

    elseif sub == "5" or sub == "editor" or sub == "roles" or sub == "party" then
        local sampleGroup5 = {
            leader = "Thrall",
            dungeonKey = "SFK",
            memberCount = 5,
            isTest = true,
            members = {
                { name = "Thrall", class = "SHAMAN", isLeader = true, role = "HEALER" },
                { name = "Garrosh", class = "WARRIOR", isLeader = false, role = "TANK" },
                { name = "Sylvanas", class = "HUNTER", isLeader = false, role = "DPS" },
                { name = "Jaina", class = "MAGE", isLeader = false, role = "DPS" },
                { name = "Valeera", class = "ROGUE", isLeader = false, role = "DPS" },
            }
        }
        self:OpenPartyRoleEditor(sampleGroup5)
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF5. 5-Member Party Role Editor|r")

    elseif sub == "6" or sub == "toast" then
        local sampleToast = {
            leader = "Bolvar",
            class = "PALADIN",
            level = 28,
            dungeonKey = "SFK",
            needTank = false,
            needHealer = true,
            needDPS = true,
            note = "Quick SFK boss run, need 1 heal + 1 dps!",
        }
        self:ShowLFGToast(sampleToast, true)
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF6. LFG Broadcast Toast Card|r")

    elseif sub == "7" or sub == "cancel" or sub == "delist" or sub == "confirm" then
        Widgets:ShowConfirmDialog(
            "|cffF56565DELIST DUNGEON GROUP|r",
            "Are you sure you want to remove your listing for |cffFFD700Shadowfang Keep|r?",
            "Yes, Delist",
            function()
                GLF:Print("|cffFFD700[LFG Test]|r Simulated Delist confirmed!")
            end
        )
        GLF:Print("|cffFFD700[LFG Test]|r Showing |cff66CCFF7. Delist Confirmation Dialog|r")

    else
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700=== Guild Ledger: LFG Popup Tester ===|r")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 1|r (or |cff00FFB0/glf test signup|r) - Sign-Up Modal (Role Picker)")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 2|r (or |cff00FFB0/glf test applicant|r) - Leader Applicant Popup (Invite/Decline)")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 3|r (or |cff00FFB0/glf test declined|r) - Applicant Declined Alert")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 4|r (or |cff00FFB0/glf test assist|r) - Hybrid Role Assist Popup")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 5|r (or |cff00FFB0/glf test editor|r) - 5-Member Party Role Editor")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 6|r (or |cff00FFB0/glf test toast|r) - LFG Notification Toast")
        DEFAULT_CHAT_FRAME:AddMessage("  |cff66CCFF/glf test 7|r (or |cff00FFB0/glf test cancel|r) - Delist / Remove Confirmation Dialog")
    end
end

-- Register global listeners for Applicant Sign-Up & Decline Popups (works even when Main Window is closed!)
GLF:On("GLF_LFG_APPLICANT_RECEIVED", function(appRecord)
    DungeonView:EnqueueApplicantPopup(appRecord)
end)

GLF:On("GLF_LFG_APPLICANT_DECLINED", function(info)
    if not info then return end
    local dMeta = GLF:GetDungeonInfo(info.dungeonKey)
    local dName = (dMeta and dMeta.name) or (info.dungeonKey ~= "" and info.dungeonKey) or "Dungeon Group"
    Widgets:ShowAlertDialog(
        "|cffF56565DUNGEON SIGN-UP DECLINED|r",
        string.format("|cff66CCFF%s|r declined your application for |cffFFD700%s|r.", info.leader or "Party Leader", dName),
        "OK"
    )
end)

GLF:On("GLF_LFG_PROMPT_MEMBER_ROLE", function(info)
    DungeonView:OpenRoleAssistPopup(info)
end)

GLF:On("GLF_LFG_NEW_LISTING_TOAST", function(listing)
    DungeonView:ShowLFGToast(listing)
end)

GLF:On("GLF_LFG_UPDATED", function()
    if DungeonView.frame and DungeonView.frame:IsShown() then
        DungeonView:Refresh()
    end
end)

GLF:On("GLF_SCHEDULED_RUNS_UPDATED", function()
    if DungeonView.frame and DungeonView.frame:IsShown() then
        DungeonView:Refresh()
    end
end)

GLF:On("GLF_MEMBER_LOCATION_UPDATED", function()
    if DungeonView.frame and DungeonView.frame:IsShown() and DungeonView.activeMode == "DUNGEON" then
        DungeonView:Refresh()
    end
end)

GLF:On("GLF_MEMBER_TRAVEL_STATE_UPDATED", function()
    if DungeonView.frame and DungeonView.frame:IsShown() and DungeonView.activeMode == "DUNGEON" then
        DungeonView:Refresh()
    end
end)
