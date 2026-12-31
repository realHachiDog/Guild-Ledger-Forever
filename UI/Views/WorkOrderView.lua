-- ============================================================================
-- Guild Ledger: Forever - UI/Views/WorkOrderView.lua
-- Guild Crafting Classifieds / Work Orders Board
-- Includes Individual "X" Cancel Button for Order Owner with Confirmation Dialog!
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local WorkOrderView = {
    orderCards = {},
}
GLF.Views["WORKORDERS"] = WorkOrderView

function WorkOrderView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)

    -- ========================================================================
    -- Top Work Order Composer Card
    -- ========================================================================
    local form = CreateFrame("Frame", nil, f)
    form:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    form:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
    form:SetHeight(112)
    Theme:ApplyPanelStyle(form, Theme.bgCard, Theme.borderGold)

    local hdr = form:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hdr:SetPoint("TOPLEFT", form, "TOPLEFT", 12, -10)
    hdr:SetText("|cffE5B842" .. (L["WO_HEADER"] or "GUILD CRAFTING WORK ORDERS") .. "|r |cff8892A0" .. (L["WO_SUBTITLE"] or "(Post a Request for Any Guild Crafter)") .. "|r")
    self.hdr = hdr

    local itemBox = Widgets:CreateEditBox(form, 170, 26, L["WO_ITEM_PH"] or "Item / Enchant name")
    itemBox:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -8)
    self.itemBox = itemBox

    local profBox = Widgets:CreateEditBox(form, 115, 26, L["WO_PROF_PH"] or "Profession (optional)")
    profBox:SetPoint("LEFT", itemBox, "RIGHT", 6, 0)
    self.profBox = profBox

    local matsPill = Widgets:CreateTogglePill(form, L["WO_HAVE_MATS"] or "Have Mats", 108, 26, true)
    matsPill:SetPoint("LEFT", profBox, "RIGHT", 6, 0)
    self.matsPill = matsPill

    local tipBox = Widgets:CreateEditBox(form, 68, 26, L["WO_TIP_LBL"] or "Tip (g)")
    tipBox:SetPoint("LEFT", matsPill, "RIGHT", 6, 0)
    self.tipBox = tipBox

    local targetCrafterBox = Widgets:CreateEditBox(form, 105, 26, L["WO_CRAFTER_NAME_PH"] or "Crafter Name")
    targetCrafterBox:SetPoint("LEFT", tipBox, "RIGHT", 6, 0)
    targetCrafterBox:Hide()
    self.targetCrafterBox = targetCrafterBox

    local directPill = Widgets:CreateTogglePill(form, L["WO_DIRECT_LBL"] or "Direct Order", 88, 26, false, function(checked)
        if checked then
            targetCrafterBox:Show()
        else
            targetCrafterBox:Hide()
            targetCrafterBox:SetText("")
        end
    end)
    directPill:SetPoint("LEFT", tipBox, "RIGHT", 6, 0)
    self.directPill = directPill

    targetCrafterBox:ClearAllPoints()
    targetCrafterBox:SetPoint("LEFT", directPill, "RIGHT", 6, 0)

    local noteBox = Widgets:CreateEditBox(form, 510, 26, L["WO_NOTE_PH"] or "Details (e.g. Mats ready / Whisper me when online / Need before raid)...")
    noteBox:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 12, 10)
    self.noteBox = noteBox

    local postBtn = Widgets:CreateButton(form, L["WO_POST_BTN"] or "+ Post Order", 160, 26, function()
        local isDirect = self.directPill:GetChecked()
        local targetCrafter = strtrim(self.targetCrafterBox:GetText() or "")
        if isDirect and targetCrafter == "" then
            GLF:Print("|cffF56565Please enter the crafter's name for a direct order!|r")
            return
        end

        local order = GLF.Modules.WorkOrders:CreateOrder(
            self.itemBox:GetText(),
            self.profBox:GetText(),
            self.matsPill:GetChecked(),
            tonumber(self.tipBox:GetText()) or 0,
            self.noteBox:GetText(),
            isDirect,
            targetCrafter
        )
        if order then
            self.itemBox:SetText("")
            self.tipBox:SetText("")
            self.noteBox:SetText("")
            self.targetCrafterBox:SetText("")
            self.directPill:SetChecked(false)
            self.targetCrafterBox:Hide()
            self:Refresh()
        end
    end, true)
    postBtn:SetPoint("LEFT", noteBox, "RIGHT", 10, 0)
    self.postBtn = postBtn

    -- ========================================================================
    -- Active Guild Work Orders Feed with Filter Tabs
    -- ========================================================================
    local listHdr = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    listHdr:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -14)
    listHdr:SetText("|cff66CCFF" .. (L["WO_ACTIVE_HDR"] or "ACTIVE WORK ORDERS") .. "|r")
    self.listHdr = listHdr

    -- Tab 1: All Orders
    local tabAll = Widgets:CreateButton(f, L["WO_TAB_FEED"] or "Guild Feed", 135, 22, function()
        self.selectedTab = "ALL"
        self:RefreshTabs()
        self:Refresh()
    end, true)
    tabAll:SetPoint("LEFT", listHdr, "RIGHT", 14, 0)
    self.tabAll = tabAll

    -- Tab 2: My Orders
    local tabMy = Widgets:CreateButton(f, L["WO_TAB_MY"] or "My Orders", 125, 22, function()
        self.selectedTab = "MY"
        self:RefreshTabs()
        self:Refresh()
    end, false)
    tabMy:SetPoint("LEFT", tabAll, "RIGHT", 16, 0)
    self.tabMy = tabMy

    local function CreateTabBadge(parentBtn)
        local badge = CreateFrame("Frame", nil, parentBtn)
        badge:SetSize(18, 18)
        badge:SetPoint("TOPRIGHT", parentBtn, "TOPRIGHT", 4, 4)
        badge:SetFrameLevel(parentBtn:GetFrameLevel() + 15)
        local bg = badge:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(badge)
        bg:SetTexture("Interface\\AddOns\\GuildLedgerForever\\Media\\badge_circle_red.tga")
        badge.bg = bg
        local numText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        numText:SetPoint("CENTER", badge, "CENTER", 0, 0)
        numText:SetTextColor(1, 1, 1, 1)
        badge.numText = numText
        badge:Hide()
        parentBtn.badge = badge
        return badge
    end

    self.tabAll.badge = CreateTabBadge(tabAll)
    self.tabMy.badge = CreateTabBadge(tabMy)

    self.selectedTab = "ALL"

    local syncBtn = Widgets:CreateButton(f, L["WO_SYNC_BTN"] or "Sync Orders", 96, 20, function()
        if GLF.Modules.WorkOrders then
            if GLF.Modules.WorkOrders.PurgeDeletedOrdersToGuild then
                GLF.Modules.WorkOrders:PurgeDeletedOrdersToGuild()
            end
            if GLF.Modules.WorkOrders.BroadcastAllWorkOrders then
                GLF.Modules.WorkOrders:BroadcastAllWorkOrders("GUILD")
            end
            if GLF.Modules.WorkOrders.RequestWorkOrders then
                GLF.Modules.WorkOrders:RequestWorkOrders(nil, true)
            end
            GLF:Print("Synchronizing Work Orders with online guild members...")
        end
        self:Refresh()
    end)
    syncBtn:SetPoint("RIGHT", f, "RIGHT", -16, 0)
    syncBtn:SetPoint("BOTTOM", listHdr, "BOTTOM", 0, -2)
    self.syncBtn = syncBtn

    local canvas = Widgets:CreateScrollCanvas(f, 704, 404)
    canvas:SetPoint("TOPLEFT", listHdr, "BOTTOMLEFT", 0, -8)
    canvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.canvas = canvas

    f:SetScript("OnShow", function()
        if GLF.Modules.WorkOrders and GLF.Modules.WorkOrders.RequestWorkOrders then
            GLF.Modules.WorkOrders:RequestWorkOrders()
        end
    end)

    return f
end

function WorkOrderView:PrefillOrder(itemName, professionName, haveMats, isDirect, targetCrafter, note)
    if self.itemBox then self.itemBox:SetText(itemName or "") end
    if self.profBox then self.profBox:SetText(professionName or "") end
    if self.matsPill and haveMats ~= nil then
        self.matsPill:SetChecked(haveMats)
    end
    if self.noteBox and note ~= nil then
        self.noteBox:SetText(note)
    end
    if isDirect and targetCrafter and targetCrafter ~= "" then
        if self.directPill then self.directPill:SetChecked(true) end
        if self.targetCrafterBox then
            self.targetCrafterBox:Show()
            self.targetCrafterBox:SetText(targetCrafter)
        end
    else
        if self.directPill then self.directPill:SetChecked(false) end
        if self.targetCrafterBox then
            self.targetCrafterBox:Hide()
            self.targetCrafterBox:SetText("")
        end
    end
end

function WorkOrderView:RefreshTabs()
    if self.selectedTab == "ALL" then
        Theme:ApplyPanelStyle(self.tabAll, Theme.bgCardHover, Theme.borderGold)
        Theme:ApplyPanelStyle(self.tabMy, Theme.bgInput, Theme.borderSubtle)
    else
        Theme:ApplyPanelStyle(self.tabAll, Theme.bgInput, Theme.borderSubtle)
        Theme:ApplyPanelStyle(self.tabMy, Theme.bgCardHover, Theme.borderGold)
    end
end

function WorkOrderView:UpdateLocaleTexts()
    local L = GLF.L
    if self.hdr then self.hdr:SetText("|cffE5B842" .. (L["WO_HEADER"] or "GUILD CRAFTING WORK ORDERS") .. "|r |cff8892A0" .. (L["WO_SUBTITLE"] or "(Post a Request for Any Guild Crafter)") .. "|r") end
    if self.matsPill and self.matsPill.text then self.matsPill.text:SetText(L["WO_HAVE_MATS"] or "Have Mats") end
    if self.directPill and self.directPill.text then self.directPill.text:SetText(L["WO_DIRECT_LBL"] or "Direct Order") end
    if self.postBtn and self.postBtn.label then self.postBtn.label:SetText(L["WO_POST_BTN"] or "+ Post Order") end
    if self.listHdr then self.listHdr:SetText("|cff66CCFF" .. (L["WO_ACTIVE_HDR"] or "ACTIVE WORK ORDERS") .. "|r") end
    if self.tabAll and self.tabAll.label then self.tabAll.label:SetText(L["WO_TAB_FEED"] or "Guild Feed") end
    if self.tabMy and self.tabMy.label then self.tabMy.label:SetText(L["WO_TAB_MY"] or "My Orders") end
    if self.syncBtn and self.syncBtn.label then self.syncBtn.label:SetText(L["WO_SYNC_BTN"] or "Sync Orders") end
end

function WorkOrderView:Refresh()
    if not self.canvas then return end
    self:UpdateLocaleTexts()
    self:RefreshTabs()

    local allOrders = GLF.Modules.WorkOrders:GetActiveOrders()
    local myName = GLF:GetPlayerShortName()
    local isOfficer = GLF:IsPlayerOfficerOrGM()

    -- Calculate tab badges
    local openPublicCount = 0
    local myActionCount = 0
    for _, ord in ipairs(allOrders) do
        local isPublic = not ord.isDirect
        local isMine = GLF:IsSamePlayer(ord.requester, myName) or GLF:IsSamePlayer(ord.claimedBy or "", myName) or GLF:IsSamePlayer(ord.targetCrafter or "", myName)

        if isPublic and (ord.status == "OPEN" or ord.status == "PENDING") then
            openPublicCount = openPublicCount + 1
        end

        if isMine and (ord.status == "OPEN" or ord.status == "CLAIMED" or ord.status == "DIRECT_PENDING" or ord.status == "PENDING" or ord.status == "IN_PROGRESS") then
            myActionCount = myActionCount + 1
        end
    end

    if GLF.UI and GLF.UI.ApplyBadgeValue then
        GLF.UI:ApplyBadgeValue(self.tabAll.badge, openPublicCount)
        GLF.UI:ApplyBadgeValue(self.tabMy.badge, myActionCount)
    end

    -- Filter orders by tab
    local orders = {}
    for _, ord in ipairs(allOrders) do
        local isMine = GLF:IsSamePlayer(ord.requester, myName) or GLF:IsSamePlayer(ord.claimedBy or "", myName) or GLF:IsSamePlayer(ord.targetCrafter or "", myName)
        if self.selectedTab == "MY" then
            -- My Orders tab: show ALL orders that involve the local player (both direct and public claimed/created by me)
            if isMine then
                table.insert(orders, ord)
            end
        else
            -- Guild Feed tab: strictly show PUBLIC orders! (No direct/private orders here)
            if not ord.isDirect then
                table.insert(orders, ord)
            end
        end
    end

    local content = self.canvas.content
    for _, c in ipairs(self.orderCards) do c:Hide() end

    self.canvas:SetEmptyState(#orders == 0, (self.selectedTab == "MY") and (L["WO_EMPTY_STATE_MY"] or "You have no active or claimed work orders.\nPost a request above or claim an open order from the Guild Feed!") or (L["WO_EMPTY_STATE"] or "No active guild work orders.\nNeed an item, potion, bag, or enchant crafted? Fill out the form above or click '+ Create Work Order' inside the Profession Inspector!"))

    for i, ord in ipairs(orders) do
        local card = self.orderCards[i]
        if not card then
            card = CreateFrame("Button", nil, content)
            card:SetHeight(102)
            card:SetPoint("LEFT", content, "LEFT", 2, 0)
            card:SetPoint("RIGHT", content, "RIGHT", -2, 0)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            -- Left vertical accent stripe
            local accent = card:CreateTexture(nil, "OVERLAY")
            accent:SetWidth(4)
            accent:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -1)
            accent:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
            accent:SetTexture("Interface\\Buttons\\WHITE8x8")
            card.accent = accent

            -- 42x42 Item / Profession Icon Box
            local iconBox = CreateFrame("Frame", nil, card)
            iconBox:SetSize(42, 42)
            iconBox:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -10)
            Theme:ApplyPanelStyle(iconBox, Theme.bgInput, Theme.borderCyan)
            card.iconBox = iconBox

            local iconTex = iconBox:CreateTexture(nil, "ARTWORK")
            iconTex:SetPoint("TOPLEFT", iconBox, "TOPLEFT", 2, -2)
            iconTex:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -2, 2)
            iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            card.iconTex = iconTex

            card.itemText = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            card.itemText:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 10, 0)

            card.badgesText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.badgesText:SetPoint("TOPLEFT", card.itemText, "BOTTOMLEFT", 0, -3)

            card.metaText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            card.metaText:SetPoint("TOPLEFT", card.badgesText, "BOTTOMLEFT", 0, -3)

            -- Quick Action Buttons for Requester
            card.whisperBtn = Widgets:CreateButton(card, L["BTN_WHISPER"] or "Whisper", 56, 18)
            card.whisperBtn:SetPoint("LEFT", card.metaText, "RIGHT", 8, 0)

            card.inviteBtn = Widgets:CreateButton(card, L["BTN_INVITE"] or "Invite", 48, 18)
            card.inviteBtn:SetPoint("LEFT", card.whisperBtn, "RIGHT", 4, 0)

            -- Reagent Checklist Line
            card.reagentText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            card.reagentText:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 10)
            card.reagentText:SetPoint("RIGHT", card, "RIGHT", -210, 0)
            card.reagentText:SetJustifyH("LEFT")
            card.reagentText:SetWordWrap(false)

            card.noteText = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            card.noteText:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 10)
            card.noteText:SetPoint("RIGHT", card, "RIGHT", -210, 0)
            card.noteText:SetJustifyH("LEFT")

            -- Action Buttons on Right Side
            card.openRecipeBtn = Widgets:CreateButton(card, L["PROF_RECIPES_BTN"] or "Recipe", 66, 22)
            card.claimBtn = Widgets:CreateButton(card, L["WO_CLAIM_BTN"] or "Claim Order", 86, 22, nil, true)
            card.doneBtn = Widgets:CreateButton(card, L["WO_COMPLETE_BTN"] or "Complete", 66, 22)
            card.cancelBtn = Widgets:CreateButton(card, "|cffF56565X|r", 22, 22)

            card.cancelBtn:SetScript("OnEnter", function(selfBtn)
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffF56565Cancel Work Order|r")
                GameTooltip:AddLine("Click to delete this request (asks for confirmation).", 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end)
            card.cancelBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

            self.orderCards[i] = card
        end

        card:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -((i - 1) * 108))

        -- Visual Accent: Purple for Direct Orders, Cyan for Public Guild Orders
        if ord.isDirect then
            card.accent:SetVertexColor(0.70, 0.40, 1.00, 1.00)
            Theme:ApplyPanelStyle(card.iconBox, Theme.bgInput, { 0.70, 0.40, 1.00, 0.80 })
        else
            card.accent:SetVertexColor(0.00, 0.85, 1.00, 1.00)
            Theme:ApplyPanelStyle(card.iconBox, Theme.bgInput, Theme.borderCyan)
        end

        -- Resolve Item / Profession Icon
        local itemIcon = nil
        local getItemFunc = (GLF.Compat and GLF.Compat.GetItemInfo) or GetItemInfo
        local _, itemLink, itemQuality, _, _, _, _, _, _, resolvedTex = (getItemFunc and getItemFunc(ord.itemName))
        if resolvedTex then
            itemIcon = resolvedTex
        elseif GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner.GetProfessionIcon then
            itemIcon = GLF.Modules.RecipeScanner:GetProfessionIcon(ord.profession)
        end
        card.iconTex:SetTexture(itemIcon or "Interface\\Icons\\inv_misc_questionmark")

        local matsBadge = ord.matsProvided and ("|cff38D975" .. (L["WO_MATS_PROVIDED"] or "[Mats Provided]") .. "|r") or ("|cffF6AD55" .. (L["WO_NEEDS_MATS"] or "[Needs Mats]") .. "|r")
        local tipStr = (ord.tipCopper and ord.tipCopper > 0) and ("Tip: " .. GLF:FormatMoney(ord.tipCopper)) or (L["WO_TIP_NEGOTIABLE"] or "Tip: Negotiable")
        local directTag = ord.isDirect and "|cffB794F4[DIRECT]|r " or ""

        local statusStr = "|cff38D975[OPEN]|r"
        if ord.status == "DIRECT_PENDING" then
            statusStr = string.format("|cffB794F4[PENDING: %s]|r", ord.targetCrafter or "Crafter")
        elseif ord.status == "CLAIMED" then
            statusStr = string.format("|cff66CCFF[CLAIMED: %s]|r", ord.claimedBy or "Crafter")
        end

        local localizedProf = (GLF.GetLocalizedProfession and GLF:GetLocalizedProfession(ord.profession)) or ord.profession or "Craft"
        card.itemText:SetText(string.format("%s|cffFFD700%s|r  |cff8892A0[%s]|r", directTag, ord.itemName, localizedProf))
        card.badgesText:SetText(string.format("%s  |  |cffFFD700%s|r  |  %s", matsBadge, tipStr, statusStr))
        card.metaText:SetText(string.format(L["WO_REQUESTED_BY_FMT"] or "Requested by %s | %s", Theme:ColorizeClass(ord.requester, ord.requesterClass), GLF:FormatRelativeTime(ord.createdAt)))

        -- Card Background Hover (subtle border highlight only, no invasive tooltip covering the screen)
        local reqItemName = ord.itemName
        card:SetScript("OnEnter", function(selfCard)
            Theme:ApplyPanelStyle(selfCard, Theme.bgCardHover, Theme.borderGold)
        end)
        card:SetScript("OnLeave", function(selfCard)
            Theme:ApplyPanelStyle(selfCard, Theme.bgCard, Theme.borderSubtle)
        end)
        card:SetScript("OnClick", function()
            local _, link = (getItemFunc and getItemFunc(reqItemName))
            if link and IsShiftKeyDown() and ChatEdit_InsertLink then
                ChatEdit_InsertLink(link)
            end
        end)

        -- Dedicated Item Icon Hover Tooltip & Shift-Click linking
        card.iconBox:EnableMouse(true)
        card.iconBox:SetScript("OnEnter", function(selfBox)
            Theme:ApplyPanelStyle(selfBox, Theme.bgInput, Theme.borderGold)
            GameTooltip:SetOwner(selfBox, "ANCHOR_RIGHT")
            local _, link = (getItemFunc and getItemFunc(reqItemName))
            if link then
                GameTooltip:SetHyperlink(link)
            else
                GameTooltip:AddLine(reqItemName, 1, 0.82, 0)
                GameTooltip:AddLine(string.format("Profession: |cff66CCFF%s|r", ord.profession or "General"), 0.8, 0.8, 0.8)
            end
            GameTooltip:Show()
        end)
        card.iconBox:SetScript("OnLeave", function(selfBox)
            if ord.isDirect then
                Theme:ApplyPanelStyle(selfBox, Theme.bgInput, { 0.70, 0.40, 1.00, 0.80 })
            else
                Theme:ApplyPanelStyle(selfBox, Theme.bgInput, Theme.borderCyan)
            end
            GameTooltip:Hide()
        end)
        card.iconBox:SetScript("OnMouseDown", function()
            local _, link = (getItemFunc and getItemFunc(reqItemName))
            if link and IsShiftKeyDown() and ChatEdit_InsertLink then
                ChatEdit_InsertLink(link)
            end
        end)

        -- Quick Action Buttons
        local reqName = ord.requester
        card.whisperBtn:SetText(L["BTN_WHISPER"] or "Whisper")
        card.whisperBtn:SetScript("OnClick", function()
            ChatFrame_OpenChat("/w " .. reqName .. " ")
        end)
        card.inviteBtn:SetText(L["BTN_INVITE"] or "Invite")
        card.inviteBtn:SetScript("OnClick", function()
            GLF.Compat.InviteUnit(reqName)
        end)

        -- Reagent Checklist & Bag Scanner Status
        local det = GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(ord.itemName, ord.profession)
        local iconReady = "|TInterface\\RaidFrame\\ReadyCheck-Ready:11:11:0:0|t"
        local iconNotReady = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:11:11:0:0|t"
        if det and det.reagents and #det.reagents > 0 then
            local matBadges = {}
            for _, rg in ipairs(det.reagents) do
                local hasEnough = (rg.inBags or 0) >= (rg.required or 1)
                local col = hasEnough and "|cff38D975" or "|cffFF6B6B"
                local check = hasEnough and iconReady or iconNotReady
                table.insert(matBadges, string.format("%s%s %d/%d %s|r", col, check, rg.inBags or 0, rg.required or 1, rg.name or "Mat"))
            end
            card.reagentText:SetText("|cffE5B842" .. (L["WO_MATERIALS_LBL"] or "Materials:") .. "|r " .. table.concat(matBadges, "  |cff556677||r  "))
            card.reagentText:Show()
            card.noteText:Hide()
        else
            card.reagentText:Hide()
            card.noteText:SetText(ord.note ~= "" and ("|cff8892A0" .. (L["HELP_NOTE_LOC"] or "Note:") .. "|r " .. ord.note) or "Whisper requester when ready to craft.")
            card.noteText:Show()
        end

        local isRequester = GLF:IsSamePlayer(ord.requester, myName)
        local isClaimer = (ord.claimedBy and ord.claimedBy ~= "") and GLF:IsSamePlayer(ord.claimedBy, myName)

        -- Dynamic Right-to-Left Layout for Action Buttons
        local rightOffset = -8

        -- 1. "X" Cancel Button (only for owner or Officer)
        if isRequester or isOfficer then
            card.cancelBtn:ClearAllPoints()
            card.cancelBtn:SetPoint("RIGHT", card, "RIGHT", rightOffset, 0)
            card.cancelBtn:Show()
            card.cancelBtn:SetScript("OnClick", function()
                Widgets:ShowConfirmDialog(
                    "|cffF56565CANCEL WORK ORDER|r",
                    string.format("Are you sure you want to cancel and delete your Work Order for |cffFFD700%s|r?", ord.itemName or "Work Order"),
                    "Yes, Cancel",
                    function()
                        if GLF.Modules.WorkOrders then
                            GLF.Modules.WorkOrders:CompleteOrRemoveOrder(ord.id, true)
                            GLF:Print("Cancelled and removed your Work Order.")
                            WorkOrderView:Refresh()
                        end
                    end
                )
            end)
            rightOffset = rightOffset - 26
        else
            card.cancelBtn:Hide()
        end

        -- 2. Complete Button (only if order is claimed or user is owner/officer)
        local canComplete = isRequester or isClaimer or isOfficer
        card.doneBtn:ClearAllPoints()
        card.doneBtn:SetPoint("RIGHT", card, "RIGHT", rightOffset, 0)
        card.doneBtn:SetText(L["WO_COMPLETE_BTN"] or "Complete")
        card.doneBtn:SetEnabledState(canComplete, canComplete and nil or "Only the requester, the assigned crafter, or an Officer can complete this order.")
        card.doneBtn:SetScript("OnClick", function()
            GLF.Modules.WorkOrders:CompleteOrRemoveOrder(ord.id, true)
            self:Refresh()
        end)
        card.doneBtn:Show()
        rightOffset = rightOffset - 72

        -- 3. Claim Button (if OPEN or DIRECT to me)
        if ord.status == "OPEN" or (ord.status == "DIRECT_PENDING" and GLF:IsSamePlayer(ord.targetCrafter, myName)) then
            card.claimBtn:ClearAllPoints()
            card.claimBtn:SetPoint("RIGHT", card, "RIGHT", rightOffset, 0)
            card.claimBtn:Show()
            card.claimBtn:SetText((ord.status == "DIRECT_PENDING") and (L["BTN_CONFIRM"] or "Accept") or (L["WO_CLAIM_BTN"] or "Claim"))
            card.claimBtn:SetEnabledState(not isRequester, isRequester and "You cannot claim your own Work Order." or nil)
            card.claimBtn:SetScript("OnClick", function()
                GLF.Modules.WorkOrders:ClaimOrder(ord.id)
                self:Refresh()
            end)
            rightOffset = rightOffset - 92
        else
            card.claimBtn:Hide()
        end

        -- 4. Open Recipe Button: ONLY show if local player actually possesses this profession!
        local hasThisProfession = GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:PlayerHasProfession(ord.profession)
        if hasThisProfession then
            card.openRecipeBtn:ClearAllPoints()
            card.openRecipeBtn:SetPoint("RIGHT", card, "RIGHT", rightOffset, 0)
            card.openRecipeBtn:SetText(L["PROF_RECIPES_BTN"] or "Recipe")
            card.openRecipeBtn:Show()
            card.openRecipeBtn:SetScript("OnClick", function()
                GLF.Modules.WorkOrders:OpenRecipe(ord.itemName, ord.profession)
            end)
            rightOffset = rightOffset - 72
        else
            card.openRecipeBtn:Hide()
        end

        card:Show()
    end

    content:SetHeight(math.max(396, #orders * 108 + 10))
end

GLF:On("GLF_WORKORDERS_UPDATED", function()
    if WorkOrderView.frame and WorkOrderView.frame:IsShown() then
        WorkOrderView:Refresh()
    end
end)
