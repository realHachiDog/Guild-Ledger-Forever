-- ============================================================================
-- Guild Ledger: Forever - UI/Views/OfficerInviteTicket.lua
-- Officer Invite Ticket & Real-Time Main Verification Popup
-- Handles: Local verification, combat queuing, 1-click guild invite & sync dismissal
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

GLF.pendingInviteTickets = GLF.pendingInviteTickets or {}

-- ============================================================================
-- Local Verification Helper (Officer Side)
-- Validates claimedMain against local guild roster and AltTracker database
-- ============================================================================
function GLF:VerifyInviteRequester(altName, claimedMain)
    if not altName or altName == "" then return false, nil end

    local cleanAlt = self:ShortName(altName)
    local cleanMain = claimedMain and self:ShortName(claimedMain) or ""

    if cleanMain == "" or cleanMain == "Unknown" then
        return false, {
            altName = cleanAlt,
            claimedMain = "",
            isVerified = false,
        }
    end

    local rMap = (self.GetAllGuildRosterMap and self:GetAllGuildRosterMap()) or {}
    local mainRosterInfo = rMap[cleanMain]

    -- Case-insensitive / ambiguous check in roster map
    if not mainRosterInfo then
        for rName, rData in pairs(rMap) do
            if self:IsSamePlayer(rName, cleanMain) then
                mainRosterInfo = rData
                cleanMain = rData.name or cleanMain
                break
            end
        end
    end

    if not mainRosterInfo then
        -- Claimed main is NOT in current guild roster -> Unverified
        return false, {
            altName = cleanAlt,
            claimedMain = cleanMain,
            isVerified = false,
        }
    end

    -- Verified Main found in Guild Roster!
    local rankName = mainRosterInfo.rankName
    if (not rankName or rankName == "") and GuildControlGetRankName and mainRosterInfo.rankIndex then
        rankName = GuildControlGetRankName(mainRosterInfo.rankIndex + 1)
    end
    rankName = rankName or "Member"

    local publicNote = mainRosterInfo.note or mainRosterInfo.publicNote or ""
    local officerNote = mainRosterInfo.officerNote or ""

    -- Gather known alts for this main from guild alt database
    local knownAlts = {}
    local gdb = self.GetGuildDB and self:GetGuildDB()
    local altMap = (gdb and gdb.alts and gdb.alts.altToMain) or (self.db and self.db.alts) or {}
    for aName, mName in pairs(altMap) do
        if mName and self:IsSamePlayer(mName, cleanMain) and not self:IsSamePlayer(aName, cleanMain) then
            local aShort = self:ShortName(aName)
            local aRoster = rMap[aShort]
            local aDisplay = aShort
            if aRoster and aRoster.level then
                aDisplay = string.format("%s (%d)", aShort, aRoster.level)
            end
            table.insert(knownAlts, aDisplay)
        end
    end
    table.sort(knownAlts)

    return true, {
        altName = cleanAlt,
        claimedMain = cleanMain,
        isVerified = true,
        rank = rankName,
        publicNote = publicNote,
        officerNote = officerNote,
        knownAlts = knownAlts,
    }
end

-- ============================================================================
-- Officer Invite Ticket UI Window
-- ============================================================================
local function CreateOfficerInviteTicketFrame()
    local f = CreateFrame("Frame", "GLFOfficerInviteTicketFrame", UIParent)
    f:SetSize(410, 318)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 100)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(110)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    Theme:ApplyPanelStyle(f, Theme.bgMain, Theme.borderGold)
    tinsert(UISpecialFrames, "GLFOfficerInviteTicketFrame")

    -- Header Bar
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    hdr:SetHeight(36)
    Theme:ApplyPanelStyle(hdr, { 0.08, 0.09, 0.12, 0.98 }, Theme.borderSubtle)
    f.hdr = hdr

    local crown = hdr:CreateTexture(nil, "ARTWORK")
    crown:SetSize(22, 22)
    crown:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    crown:SetTexture("Interface\\Icons\\INV_Crown_02")

    local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(title, 12)
    title:SetPoint("LEFT", crown, "RIGHT", 8, 0)
    title:SetTextColor(Theme.gold[1], Theme.gold[2], Theme.gold[3], 1.0)
    f.titleText = title

    local closeBtn = CreateFrame("Button", nil, hdr)
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    closeTxt:SetPoint("CENTER")
    closeTxt:SetText("|cffA0AEC0x|r")
    closeBtn:SetScript("OnEnter", function() closeTxt:SetText("|cffFFFFFFx|r") end)
    closeBtn:SetScript("OnLeave", function() closeTxt:SetText("|cffA0AEC0x|r") end)
    closeBtn:SetScript("OnClick", function()
        if f.currentAltName then
            GLF.UI:DismissOfficerInviteTicket(f.currentAltName)
        else
            f:Hide()
        end
    end)

    -- Status Badge (Verified Main / Unverified)
    local badge = CreateFrame("Frame", nil, f)
    badge:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 12, -8)
    badge:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    badge:SetHeight(24)
    Theme:ApplyPanelStyle(badge, { 0.10, 0.14, 0.12, 0.95 }, Theme.borderSubtle)
    f.badge = badge

    local badgeTxt = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badgeTxt:SetPoint("LEFT", badge, "LEFT", 8, 0)
    badgeTxt:SetPoint("RIGHT", badge, "RIGHT", -8, 0)
    badgeTxt:SetJustifyH("LEFT")
    f.badgeTxt = badgeTxt

    -- Applicant Info & Whisper Quote Panel
    local quoteBox = CreateFrame("Frame", nil, f)
    quoteBox:SetPoint("TOPLEFT", badge, "BOTTOMLEFT", 0, -6)
    quoteBox:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    quoteBox:SetHeight(52)
    Theme:ApplyPanelStyle(quoteBox, Theme.bgCard, Theme.borderSubtle)
    f.quoteBox = quoteBox

    local applicantTxt = quoteBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    applicantTxt:SetPoint("TOPLEFT", quoteBox, "TOPLEFT", 8, -6)
    applicantTxt:SetPoint("RIGHT", quoteBox, "RIGHT", -8, 0)
    applicantTxt:SetJustifyH("LEFT")
    f.applicantTxt = applicantTxt

    local quoteMsg = quoteBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    quoteMsg:SetPoint("TOPLEFT", applicantTxt, "BOTTOMLEFT", 0, -4)
    quoteMsg:SetPoint("BOTTOMRIGHT", quoteBox, "BOTTOMRIGHT", -8, 4)
    quoteMsg:SetJustifyH("LEFT")
    quoteMsg:SetJustifyV("TOP")
    quoteMsg:SetWordWrap(true)
    f.quoteMsg = quoteMsg

    -- Main Profile Details Container
    local profileBox = CreateFrame("Frame", nil, f)
    profileBox:SetPoint("TOPLEFT", quoteBox, "BOTTOMLEFT", 0, -6)
    profileBox:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    profileBox:SetHeight(82)
    Theme:ApplyPanelStyle(profileBox, { 0.08, 0.10, 0.14, 0.85 }, Theme.borderSubtle)
    f.profileBox = profileBox

    local rankNoteTxt = profileBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rankNoteTxt:SetPoint("TOPLEFT", profileBox, "TOPLEFT", 8, -6)
    rankNoteTxt:SetPoint("RIGHT", profileBox, "RIGHT", -8, 0)
    rankNoteTxt:SetJustifyH("LEFT")
    f.rankNoteTxt = rankNoteTxt

    local notesTxt = profileBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    notesTxt:SetPoint("TOPLEFT", rankNoteTxt, "BOTTOMLEFT", 0, -3)
    notesTxt:SetPoint("RIGHT", profileBox, "RIGHT", -8, 0)
    notesTxt:SetJustifyH("LEFT")
    f.notesTxt = notesTxt

    local altsTxt = profileBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    altsTxt:SetPoint("TOPLEFT", notesTxt, "BOTTOMLEFT", 0, -3)
    altsTxt:SetPoint("BOTTOMRIGHT", profileBox, "BOTTOMRIGHT", -8, 4)
    altsTxt:SetJustifyH("LEFT")
    altsTxt:SetJustifyV("TOP")
    altsTxt:SetWordWrap(true)
    f.altsTxt = altsTxt

    -- Copy-friendly Invite Command Container (Avoids Blizzard protected action taint)
    local cmdBox = CreateFrame("Frame", nil, f)
    cmdBox:SetPoint("TOPLEFT", profileBox, "BOTTOMLEFT", 0, -6)
    cmdBox:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    cmdBox:SetHeight(48)
    Theme:ApplyPanelStyle(cmdBox, Theme.bgCard, Theme.borderSubtle)
    f.cmdBox = cmdBox

    local cmdLabel = cmdBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(cmdLabel, 10)
    cmdLabel:SetPoint("TOPLEFT", cmdBox, "TOPLEFT", 8, -5)
    cmdLabel:SetPoint("RIGHT", cmdBox, "RIGHT", -8, 0)
    cmdLabel:SetJustifyH("LEFT")
    f.cmdLabel = cmdLabel

    local cmdEditBox = CreateFrame("EditBox", nil, cmdBox)
    cmdEditBox:SetPoint("TOPLEFT", cmdLabel, "BOTTOMLEFT", 0, -3)
    cmdEditBox:SetPoint("RIGHT", cmdBox, "RIGHT", -8, 0)
    cmdEditBox:SetHeight(22)
    cmdEditBox:SetAutoFocus(false)
    cmdEditBox:SetFontObject("ChatFontNormal")
    if Theme and Theme.ApplyFont then
        Theme:ApplyFont(cmdEditBox, 12)
    end
    cmdEditBox:SetTextInsets(6, 6, 0, 0)
    Theme:ApplyPanelStyle(cmdEditBox, Theme.bgInput, Theme.borderCyan)
    cmdEditBox:SetScript("OnTextChanged", function(self, isUserInput)
        if self._lockedText and self:GetText() ~= self._lockedText then
            self:SetText(self._lockedText)
            self:HighlightText()
        end
    end)
    cmdEditBox:SetScript("OnEditFocusGained", function(self)
        Theme:ApplyPanelStyle(self, Theme.bgInput, Theme.borderCyan)
        self:HighlightText()
    end)
    cmdEditBox:SetScript("OnEditFocusLost", function(self)
        Theme:ApplyPanelStyle(self, Theme.bgInput, Theme.borderSubtle)
        self:HighlightText(0, 0)
    end)
    cmdEditBox:SetScript("OnMouseUp", function(self)
        self:HighlightText()
    end)
    cmdEditBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    cmdEditBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    f.cmdEditBox = cmdEditBox

    -- Action Buttons at bottom (anchored relative to cmdBox so they never overlap)
    -- btnClaimed: Marks ticket as invited/claimed, broadcasts INV_CLAIMED to guild, dismisses ticket
    local btnClaimed = Widgets:CreateButton(f, "Meghívva", 125, 26, function()
        local target = f.currentAltName
        if not target or target == "" then return end

        -- Broadcast INV_CLAIMED to guild channel so other officers close ticket
        GLF.Compat.SendAddonMessage("GLF16", "INV_CLAIMED:" .. target, "GUILD")

        -- Dismiss local ticket
        GLF.UI:DismissOfficerInviteTicket(target)

        local L = GLF.L
        local msgFmt = L["OFFICER_TICKET_CLAIMED_SUCCESS"] or "|cff38D975[Guild Ledger]|r <%s> meghívása késznek jelölve."
        GLF:Print(string.format(msgFmt, target))
    end, true)
    btnClaimed:SetPoint("TOPLEFT", cmdBox, "BOTTOMLEFT", 0, -10)
    f.btnClaimed = btnClaimed
    f.btnInvite = btnClaimed -- Backwards compatibility alias

    local btnWhisper = Widgets:CreateButton(f, "Suttogás", 90, 26, function()
        local target = f.currentAltName
        if target and target ~= "" then
            ChatFrame_OpenChat(string.format("/w %s ", target))
        end
    end)
    btnWhisper:SetPoint("LEFT", btnClaimed, "RIGHT", 8, 0)
    f.btnWhisper = btnWhisper

    local btnDismiss = Widgets:CreateButton(f, "Elvetés", 80, 26, function()
        if f.currentAltName then
            GLF.UI:DismissOfficerInviteTicket(f.currentAltName)
        else
            f:Hide()
        end
    end)
    btnDismiss:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    btnDismiss:SetPoint("TOP", btnClaimed, "TOP", 0, 0)
    f.btnDismiss = btnDismiss

    return f
end

-- ============================================================================
-- Ticket Display & Combat Queue Manager
-- ============================================================================
function GLF.UI:ShowOfficerInviteTicket(ticketData)
    if not ticketData or not ticketData.altName then return end

    if not ticketData.forceShow then
        -- Check Settings: Officer tickets enabled?
        if GLF.db and GLF.db.settings and GLF.db.settings.enableInviteTicketToast == false then
            return
        end

        -- Verify current character is an officer with invite permissions
        local canInvite = GLF.CanPlayerInviteToGuild and GLF:CanPlayerInviteToGuild()
        if not canInvite then return end
    end

    -- Combat Protection: Enqueue in combat, popup on combat end
    if InCombatLockdown and InCombatLockdown() then
        GLF.pendingInviteTickets[ticketData.altName] = ticketData
        return
    end

    local f = GLF.UI.officerInviteTicketFrame
    if not f then
        f = CreateOfficerInviteTicketFrame()
        GLF.UI.officerInviteTicketFrame = f
    end

    local L = GLF.L
    f.currentAltName = ticketData.altName

    -- Texts & Labels
    f.titleText:SetText(L["OFFICER_TICKET_TITLE"] or "Klán Meghívási Kérelem")
    f.cmdLabel:SetText(L["OFFICER_TICKET_COPY_CMD_LABEL"] or "|cffFFD700Meghívó parancs|r |cffA0AEC0(Másolás: |cffffffffCtrl+C|r |cffA0AEC0-> Chat: |cffffffffEnter, Ctrl+V, Enter|r)|r")
    f.btnClaimed:SetText(L["OFFICER_TICKET_CLAIMED_BTN"] or "Meghívva")
    f.btnWhisper:SetText(L["OFFICER_TICKET_WHISPER_BTN"] or "Suttogás")
    f.btnDismiss:SetText(L["OFFICER_TICKET_DISMISS_BTN"] or "Elvetés")

    -- Pre-fill read-only invite command for safe 1-click Ctrl+C copying (never steals WASD movement focus!)
    local inviteCmd = "/ginvite " .. ticketData.altName
    f.cmdEditBox._lockedText = inviteCmd
    f.cmdEditBox:SetText(inviteCmd)
    f.cmdEditBox:ClearFocus()

    f.applicantTxt:SetText(string.format(L["OFFICER_TICKET_REQUESTER"] or "Kérelmezö: |cff66CCFF%s|r", ticketData.altName))
    local wMsg = ticketData.whisperText or ""
    if wMsg == "" then wMsg = "(Nincs üzenet)" end
    f.quoteMsg:SetText("|cffCBD5E1\"" .. wMsg .. "\"|r")

    if ticketData.isVerified and ticketData.claimedMain and ticketData.claimedMain ~= "" then
        -- Verified Main Badge
        Theme:ApplyPanelStyle(f.badge, { 0.08, 0.20, 0.12, 0.95 }, { 0.22, 0.85, 0.46, 0.80 })
        f.badgeTxt:SetText(string.format(L["OFFICER_TICKET_VERIFIED"] or "[x Hitelesített Main: %s]", "|cff38D975" .. ticketData.claimedMain .. "|r"))

        -- Rank & Notes
        local rankStr = string.format(L["OFFICER_TICKET_RANK"] or "Rang: |cffFFD700%s|r", ticketData.rank or "Member")
        f.rankNoteTxt:SetText(rankStr)

        local pubNote = ticketData.publicNote or ""
        local offNote = ticketData.officerNote or ""
        local notesDisplay = ""
        if pubNote ~= "" then
            notesDisplay = string.format(L["OFFICER_TICKET_PUBLIC_NOTE"] or "Publikus jegyzet: |cffA0AEC0%s|r", pubNote)
        end
        if offNote ~= "" then
            local offStr = string.format(L["OFFICER_TICKET_OFFICER_NOTE"] or "Tisztviselöi jegyzet: |cffE5B842%s|r", offNote)
            notesDisplay = (notesDisplay ~= "") and (notesDisplay .. "  |  " .. offStr) or offStr
        end
        if notesDisplay == "" then
            notesDisplay = "|cff8892A0Nincs rögzített klánjegyzet|r"
        end
        f.notesTxt:SetText(notesDisplay)

        -- Known Alts
        local alts = ticketData.knownAlts
        if alts and #alts > 0 then
            local altStr = table.concat(alts, ", ")
            f.altsTxt:SetText(string.format(L["OFFICER_TICKET_ALTS"] or "Ismert altok (%d): |cff66CCFF%s|r", #alts, altStr))
        else
            f.altsTxt:SetText(L["OFFICER_TICKET_NO_ALTS"] or "Ismert altok: |cff8892A0Nincs rögzítve|r")
        end
        f.profileBox:SetHeight(76)
        f.profileBox:Show()
        f:SetHeight(340)
    else
        -- Unverified Badge
        Theme:ApplyPanelStyle(f.badge, { 0.22, 0.16, 0.06, 0.95 }, Theme.borderGold)
        f.badgeTxt:SetText("|cffFFD700" .. (L["OFFICER_TICKET_UNVERIFIED"] or "[! Nem azonosított / Nincs Main]") .. "|r")

        f.rankNoteTxt:SetText("|cffE53E3E" .. "Figyelem: A megadott név nem szerepel a klán névsorában." .. "|r")
        f.notesTxt:SetText("|cff8892A0" .. "Kérlek, egyeztesd a kérelmezövel a jogosultságot suttogásban!" .. "|r")
        f.altsTxt:SetText("")
        f.profileBox:SetHeight(48)
        f.profileBox:Show()
        f:SetHeight(310)
    end

    f:Show()
    f:Raise()

    if PlaySound then
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 856)
    end
end

-- Dismiss ticket locally or on sync INV_CLAIMED
function GLF.UI:DismissOfficerInviteTicket(altName)
    if not altName or altName == "" then return end
    local clean = GLF:ShortName(altName)

    -- Remove from pending combat queue
    if GLF.pendingInviteTickets then
        GLF.pendingInviteTickets[clean] = nil
        for k in pairs(GLF.pendingInviteTickets) do
            if GLF:IsSamePlayer(k, clean) then
                GLF.pendingInviteTickets[k] = nil
            end
        end
    end

    local f = GLF.UI.officerInviteTicketFrame
    if f and f:IsShown() and f.currentAltName and GLF:IsSamePlayer(f.currentAltName, clean) then
        f:Hide()
        f.currentAltName = nil

        -- If more pending tickets in queue, present the next one
        GLF.UI:ProcessPendingInviteTickets()
    end
end

-- Process pending queue (e.g. after combat ends)
function GLF.UI:ProcessPendingInviteTickets()
    if InCombatLockdown and InCombatLockdown() then return end
    if not GLF.pendingInviteTickets then return end

    local nextAlt, nextTicket = next(GLF.pendingInviteTickets)
    if nextAlt and nextTicket then
        GLF.pendingInviteTickets[nextAlt] = nil
        GLF.UI:ShowOfficerInviteTicket(nextTicket)
    end
end

-- Combat end listener to drain pending tickets safely
local combatWatcher = CreateFrame("Frame")
combatWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
combatWatcher:SetScript("OnEvent", function()
    GLF.UI:ProcessPendingInviteTickets()
end)
