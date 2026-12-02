-- ============================================================================
-- Guild Ledger: Forever - UI/Views/ProfessionView.lua
-- Searchable Guild Profession Directory, Online-Only Filter &
-- Interactive TradeSkill-Style Recipe Inspector Popup (Shows Reagents, Bag/Bank Counts & Direct Work Order Button)
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local ProfessionView = {
    searchQuery = "",
    profFilter = "ALL",
    onlineOnly = false,
    hideGathering = true,
    hideSecondary = true,
    collapsedCategories = {},
    playerCardPool = {},
    resultRows = {},
    inspectorItemPool = {},
    recipeListButtons = {},
    reagentCards = {},
    inspectedEntry = nil,
    selectedRecipeName = nil,
}
GLF.Views["PROFESSIONS"] = ProfessionView

local PROF_FILTERS = {
    { key = "ALL", labelKey = "PROF_FILTER_ALL", defaultLabel = "All", icon = "Interface\\Icons\\INV_Misc_Book_09", width = 56 },
    { key = "Alchemy", labelKey = "PROF_FILTER_ALCHEMY", defaultLabel = "Alchemy", icon = "Interface\\Icons\\Trade_Alchemy", width = 66 },
    { key = "Blacksmithing", labelKey = "PROF_FILTER_SMITH", defaultLabel = "Smith", icon = "Interface\\Icons\\Trade_BlackSmithing", width = 64 },
    { key = "Enchanting", labelKey = "PROF_FILTER_ENCHANT", defaultLabel = "Enchant", icon = "Interface\\Icons\\Trade_Engraving", width = 64 },
    { key = "Engineering", labelKey = "PROF_FILTER_ENGINEER", defaultLabel = "Engineer", icon = "Interface\\Icons\\Trade_Engineering", width = 66 },
    { key = "Leatherworking", labelKey = "PROF_FILTER_LEATHER", defaultLabel = "Leather", icon = "Interface\\Icons\\Trade_LeatherWorking", width = 62 },
    { key = "Tailoring", labelKey = "PROF_FILTER_TAILOR", defaultLabel = "Tailor", icon = "Interface\\Icons\\Trade_Tailoring", width = 60 },
}

-- ============================================================================
-- TradeSkill-Style Profession Book Popup Window (Inspects Any Member's Recipes)
-- ============================================================================
local function ShowRecipeTooltip(owner, itemID, spellID, recipeName, profession)
    if not owner then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()

    local isEnchant = (profession and string.find(string.lower(profession), "enchant", 1, true))
        or (recipeName and string.find(string.lower(recipeName), "enchant", 1, true))
    local validItem = (itemID and tonumber(itemID) and tonumber(itemID) > 0)
    local sID = (spellID and tonumber(spellID) and tonumber(spellID) > 0 and tonumber(spellID))

    local encInfo = (recipeName and GLF.ClassicEnchantSpells and GLF.ClassicEnchantSpells[recipeName])
    if not sID and encInfo then
        sID = encInfo.spellID or encInfo.abilityID
    end

    if not sID and recipeName and GetSpellInfo then
        local _, _, _, _, _, _, fetched = GetSpellInfo(recipeName)
        if fetched and fetched > 0 then sID = fetched end
    end

    local shown = false

    -- 1. If valid itemID [> 0] and not enchant: use GameTooltip:SetItemByID(itemID)
    if validItem and not isEnchant then
        if GameTooltip.SetItemByID then
            pcall(GameTooltip.SetItemByID, GameTooltip, tonumber(itemID))
            shown = (GameTooltip:NumLines() > 0)
        end
        if not shown and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(itemID))
            shown = (GameTooltip:NumLines() > 0)
        end
    end

    -- 2. If no valid itemID [or enchant type]: fallback to GameTooltip:SetSpellByID(spellID)
    if not shown and sID and sID > 0 then
        if GameTooltip.SetSpellByID then
            pcall(GameTooltip.SetSpellByID, GameTooltip, sID)
            shown = (GameTooltip:NumLines() > 0)
        end
        -- If GameTooltip:NumLines() == 0: pcall(GameTooltip.SetHyperlink, GameTooltip, "enchant:" .. spellID) or "spell:" .. spellID
        if not shown and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, "enchant:" .. tostring(sID))
            shown = (GameTooltip:NumLines() > 0)
        end
        if not shown and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. tostring(sID))
            shown = (GameTooltip:NumLines() > 0)
        end
        local aID = encInfo and encInfo.abilityID
        if not shown and aID and aID > 0 and aID ~= sID then
            if GameTooltip.SetSpellByID then
                pcall(GameTooltip.SetSpellByID, GameTooltip, aID)
                shown = (GameTooltip:NumLines() > 0)
            end
            if not shown and GameTooltip.SetHyperlink then
                pcall(GameTooltip.SetHyperlink, GameTooltip, "enchant:" .. tostring(aID))
                shown = (GameTooltip:NumLines() > 0)
            end
            if not shown and GameTooltip.SetHyperlink then
                pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. tostring(aID))
                shown = (GameTooltip:NumLines() > 0)
            end
        end
    end

    -- 3. If still not shown and validItem: fallback to item
    if not shown and validItem then
        if GameTooltip.SetItemByID then
            pcall(GameTooltip.SetItemByID, GameTooltip, tonumber(itemID))
            shown = (GameTooltip:NumLines() > 0)
        end
        if not shown and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. tostring(itemID))
            shown = (GameTooltip:NumLines() > 0)
        end
    end

    -- 4. Text fallback
    if not shown and recipeName then
        GameTooltip:AddLine("|cffFFD700" .. tostring(recipeName) .. "|r", 1, 1, 1)
        if profession then
            GameTooltip:AddLine(tostring(profession), 0.7, 0.7, 0.8)
        end
        shown = true
    end

    if shown then
        GameTooltip:Show()
    else
        GameTooltip:Hide()
    end
end

function ProfessionView:GetOrCreateInspectorPopup()
    if self.inspectorFrame then return self.inspectorFrame end

    local pop = CreateFrame("Frame", "GuildLedgerProfessionInspectorFrame", UIParent)
    pop:SetSize(720, 480)
    pop:SetPoint("CENTER", UIParent, "CENTER", 40, 10)
    pop:SetFrameStrata("DIALOG")
    pop:SetFrameLevel(90)
    pop:SetMovable(true)
    pop:EnableMouse(true)
    pop:RegisterForDrag("LeftButton")
    pop:SetScript("OnDragStart", pop.StartMoving)
    pop:SetScript("OnDragStop", pop.StopMovingOrSizing)
    Theme:ApplyPanelStyle(pop, { 0.06, 0.07, 0.10, 0.98 }, Theme.borderGold)
    tinsert(UISpecialFrames, "GuildLedgerProfessionInspectorFrame")
    pop:Hide()

    -- Popup Header Bar
    local hdr = CreateFrame("Frame", nil, pop)
    hdr:SetPoint("TOPLEFT", pop, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", pop, "TOPRIGHT", -1, -1)
    hdr:SetHeight(38)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", hdr, "LEFT", 14, 0)
    pop.titleText = title

    local closeBtn = Widgets:CreateButton(hdr, "X", 26, 24, function()
        pop:Hide()
    end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -8, 0)

    local syncRecipesBtn = Widgets:CreateButton(hdr, L["PROF_FETCH_RECIPES"] or "Fetch Recipes", 110, 22, function()
        if self.inspectedEntry and GLF.Modules.RecipeScanner then
            GLF.Modules.RecipeScanner.lastRecipeReqTimes = nil
            GLF.Modules.RecipeScanner:RequestMemberProfessionRecipes(self.inspectedEntry.player, self.inspectedEntry.profession)
            GLF:Print(string.format("Requesting %s's %s recipe book from guild network...", self.inspectedEntry.player, self.inspectedEntry.profession))
        end
    end)
    syncRecipesBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    pop.syncRecipesBtn = syncRecipesBtn

    -- Filter inside Inspector with Expand/Collapse buttons
    local subSearch = Widgets:CreateEditBox(pop, 156, 24, L["PROF_FILTER_RECIPES_PH"] or "Filter recipes...")
    subSearch:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 12, -8)
    pop.subSearch = subSearch

    local expandAllBtn = Widgets:CreateButton(pop, L["PROF_EXPAND_BTN"] or "Expand", 48, 22, function()
        self.collapsedCategories = {}
        self:RefreshInspectorRecipeList()
    end)
    expandAllBtn:SetPoint("LEFT", subSearch, "RIGHT", 4, 0)
    pop.expandAllBtn = expandAllBtn

    local collapseAllBtn = Widgets:CreateButton(pop, L["PROF_COLLAPSE_BTN"] or "Collapse", 56, 22, function()
        self.collapsedCategories = {}
        if self.inspectedEntry then
            local all = self.inspectedEntry.allRecipes or self.inspectedEntry.matchedRecipes or {}
            for _, rName in ipairs(all) do
                local cat = (GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeCategory(rName, self.inspectedEntry.profession)) or "General"
                self.collapsedCategories[cat] = true
            end
        end
        self:RefreshInspectorRecipeList()
    end)
    collapseAllBtn:SetPoint("LEFT", expandAllBtn, "RIGHT", 4, 0)
    pop.collapseAllBtn = collapseAllBtn

    -- Left Pane: Scrollable Recipe List with Collapsible Categories (256px wide)
    local listCanvas = Widgets:CreateScrollCanvas(pop, 256, 392)
    listCanvas:SetPoint("TOPLEFT", subSearch, "BOTTOMLEFT", 0, -6)
    listCanvas:SetPoint("BOTTOMLEFT", pop, "BOTTOMLEFT", 12, 12)
    pop.listCanvas = listCanvas

    -- Right Pane: Crafted Output Item + Required Reagents + Bag/Bank Inventory Check
    -- Explicitly anchored to x=280 to prevent any overlap with listCanvas!
    local detailPane = CreateFrame("Frame", nil, pop)
    detailPane:SetPoint("TOPLEFT", pop, "TOPLEFT", 280, -46)
    detailPane:SetPoint("BOTTOMRIGHT", pop, "BOTTOMRIGHT", -12, 12)
    Theme:ApplyPanelStyle(detailPane, Theme.bgCard, Theme.borderSubtle)
    pop.detailPane = detailPane

    -- Output Item Icon & Title
    local outBtn = CreateFrame("Button", nil, detailPane)
    outBtn:SetSize(44, 44)
    outBtn:SetPoint("TOPLEFT", detailPane, "TOPLEFT", 14, -14)
    Theme:ApplyPanelStyle(outBtn, Theme.bgInput, Theme.borderGold)
    local outTex = outBtn:CreateTexture(nil, "ARTWORK")
    outTex:SetPoint("TOPLEFT", 2, -2)
    outTex:SetPoint("BOTTOMRIGHT", -2, 2)
    outTex:SetTexture(134400)
    outBtn.tex = outTex
    pop.outBtn = outBtn

    outBtn:SetScript("OnEnter", function(selfBtn)
        ShowRecipeTooltip(selfBtn, selfBtn.itemID, selfBtn.recipeID, self.selectedRecipeName, self.inspectedEntry and self.inspectedEntry.profession)
    end)
    outBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local outName = detailPane:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    outName:SetPoint("TOPLEFT", outBtn, "TOPRIGHT", 12, -2)
    outName:SetPoint("RIGHT", detailPane, "RIGHT", -12, 0)
    outName:SetJustifyH("LEFT")
    pop.outName = outName

    local outSub = detailPane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    outSub:SetPoint("TOPLEFT", outName, "BOTTOMLEFT", 0, -4)
    outSub:SetTextColor(unpack(Theme.textSecondary))
    pop.outSub = outSub

    -- Reagents Section Header
    local rgHeader = detailPane:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rgHeader:SetPoint("TOPLEFT", outBtn, "BOTTOMLEFT", 0, -16)
    rgHeader:SetText("|cffE5B842" .. (L["PROF_REAGENTS_HEADER"] or "REQUIRED REAGENTS & YOUR INVENTORY (BAGS / BANK):") .. "|r")
    pop.rgHeader = rgHeader

    local rgHint = detailPane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rgHint:SetPoint("TOPLEFT", rgHeader, "BOTTOMLEFT", 0, -10)
    rgHint:SetWidth(340)
    rgHint:SetJustifyH("LEFT")
    pop.rgHint = rgHint

    -- Bottom Action Bar inside Detail Pane (Direct Order, Public Order, or Whisper Crafter)
    local directOrderBtn = Widgets:CreateButton(detailPane, L["PROF_DIRECT_ORDER"] or "+ Direct Order to Crafter", 185, 28, function()
        if not self.selectedRecipeName or not self.inspectedEntry then return end
        local det = GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(self.selectedRecipeName, self.inspectedEntry.profession)
        pop:Hide()
        GLF.UI:SelectView("WORKORDERS")
        local woView = GLF.Views["WORKORDERS"]
        if woView and woView.PrefillOrder then
            woView:PrefillOrder(self.selectedRecipeName, self.inspectedEntry.profession, det and det.haveAllMats, true, self.inspectedEntry.player)
        end
    end, true)
    directOrderBtn:SetPoint("BOTTOMLEFT", detailPane, "BOTTOMLEFT", 12, 14)
    pop.directOrderBtn = directOrderBtn

    local publicOrderBtn = Widgets:CreateButton(detailPane, L["PROF_PUBLIC_ORDER"] or "Public Order", 95, 28, function()
        if not self.selectedRecipeName or not self.inspectedEntry then return end
        local det = GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(self.selectedRecipeName, self.inspectedEntry.profession)
        pop:Hide()
        GLF.UI:SelectView("WORKORDERS")
        local woView = GLF.Views["WORKORDERS"]
        if woView and woView.PrefillOrder then
            woView:PrefillOrder(self.selectedRecipeName, self.inspectedEntry.profession, det and det.haveAllMats, false, nil)
        end
    end)
    publicOrderBtn:SetPoint("LEFT", directOrderBtn, "RIGHT", 6, 0)
    pop.publicOrderBtn = publicOrderBtn

    local whisperCrafterBtn = Widgets:CreateButton(detailPane, L["COMMON_WHISPER"] or "Whisper", 75, 28, function()
        if not self.inspectedEntry then return end
        local rText = self.selectedRecipeName or ("your " .. self.inspectedEntry.profession)
        ChatFrame_OpenChat("/w " .. self.inspectedEntry.player .. " Hey! Could you craft [" .. rText .. "] for me? ")
    end)
    whisperCrafterBtn:SetPoint("LEFT", publicOrderBtn, "RIGHT", 6, 0)
    pop.whisperCrafterBtn = whisperCrafterBtn

    subSearch.onTextChanged = function()
        self:RefreshInspectorRecipeList()
    end

    self.inspectorFrame = pop
    return pop
end

function ProfessionView:OpenInspector(entry)
    local pop = self:GetOrCreateInspectorPopup()
    self.inspectedEntry = entry
    self.collapsedCategories = {}
    local statusTag = entry.online and "|cff38D975[Online]|r" or "|cff8892A0[Offline]|r"
    pop.titleText:SetText(string.format("%s's |cffFFD700%s (%d/%d)|r %s", Theme:ColorizeClass(entry.player, entry.class), entry.profession, entry.rank, entry.maxRank, statusTag))

    pop.subSearch:SetText("")
    local list = entry.allRecipes or entry.matchedRecipes or {}
    self.selectedRecipeName = list[1] or nil

    -- Automatically request the member's recipe book from the target player & guild peers on open!
    if GLF.Modules.RecipeScanner then
        GLF.Modules.RecipeScanner:RequestMemberProfessionRecipes(entry.player, entry.profession)
    end

    pop:Show()
    pop:Raise()
    self:RefreshInspectorRecipeList()
end

function ProfessionView:RefreshInspectorRecipeList()
    local pop = self.inspectorFrame
    if not pop or not pop:IsShown() or not self.inspectedEntry then return end

    local q = string.lower(string.gsub(pop.subSearch:GetText() or "", "^%s*(.-)%s*$", "%1"))
    local all = self.inspectedEntry.allRecipes or self.inspectedEntry.matchedRecipes or {}
    local filtered = {}
    for _, rName in ipairs(all) do
        if q == "" or string.find(string.lower(rName), q, 1, true) then
            table.insert(filtered, rName)
        end
    end

    self.inspectorItemPool = self.inspectorItemPool or {}
    for _, item in ipairs(self.inspectorItemPool) do
        item:Hide()
    end
    if self.recipeListButtons then
        for _, b in ipairs(self.recipeListButtons) do b:Hide() end
    end

    pop.listCanvas:SetEmptyState(#filtered == 0, "Requesting recipes from guild network...\n\nIf " .. self.inspectedEntry.player .. " is online (or another guildmate has their " .. self.inspectedEntry.profession .. " cached), recipes will appear automatically!")

    if #filtered == 0 then
        self:RefreshInspectorDetailPane()
        return
    end

    -- Group filtered recipes by category (matching WoW trade skill sub-classes)
    local profName = self.inspectedEntry.profession or ""
    local groups = {}
    local catList = {}
    for _, rName in ipairs(filtered) do
        local cat = (GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeCategory(rName, profName)) or "General"
        if not groups[cat] then
            groups[cat] = {}
            table.insert(catList, cat)
        end
        table.insert(groups[cat], rName)
    end

    -- Sort categories according to RecipeScanner.CATEGORY_ORDER or alphabetically
    local orderMap = {}
    local pKey = string.lower(profName)
    if GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner.CATEGORY_ORDER then
        for k, v in pairs(GLF.Modules.RecipeScanner.CATEGORY_ORDER) do
            if string.find(pKey, k, 1, true) then
                for idx, cName in ipairs(v) do
                    orderMap[string.lower(cName)] = idx
                end
                break
            end
        end
    end

    table.sort(catList, function(a, b)
        local rankA = orderMap[string.lower(a)] or 99
        local rankB = orderMap[string.lower(b)] or 99
        if rankA ~= rankB then
            return rankA < rankB
        end
        return a < b
    end)

    -- If currently selected recipe is no longer in filtered list, select first available recipe
    local selFound = false
    for _, rName in ipairs(filtered) do
        if rName == self.selectedRecipeName then
            selFound = true
            break
        end
    end
    if not selFound and #filtered > 0 then
        self.selectedRecipeName = filtered[1]
    end

    local content = pop.listCanvas.content
    local itemIdx = 0
    local yOffset = 2

    local function GetPooledItem()
        itemIdx = itemIdx + 1
        local item = self.inspectorItemPool[itemIdx]
        if not item then
            item = CreateFrame("Button", nil, content)

            local lbl = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            lbl:SetPoint("LEFT", item, "LEFT", 8, 0)
            lbl:SetPoint("RIGHT", item, "RIGHT", -6, 0)
            lbl:SetJustifyH("LEFT")
            lbl:SetWordWrap(false)
            item.label = lbl

            self.inspectorItemPool[itemIdx] = item
        end
        item:Show()
        return item
    end

    for _, cat in ipairs(catList) do
        local recList = groups[cat]
        local isCollapsed = (q == "") and (self.collapsedCategories[cat] == true)

        -- Category Header Button (Collapsible)
        local catBtn = GetPooledItem()
        catBtn:SetSize(236, 24)
        catBtn:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -yOffset)
        Theme:ApplyPanelStyle(catBtn, { 0.12, 0.15, 0.22, 0.96 }, { 0.24, 0.32, 0.44, 0.9 })

        local arrow = isCollapsed and "|cffFFD700[+]|r " or "|cffFFD700[-]|r "
        catBtn.label:SetText(string.format("%s|cffF0F4F8%s|r |cff8892A0(%d)|r", arrow, cat, #recList))

        catBtn:SetScript("OnClick", function()
            self.collapsedCategories[cat] = not isCollapsed
            self:RefreshInspectorRecipeList()
        end)

        yOffset = yOffset + 26

        -- Recipe Rows under this Category
        if not isCollapsed then
            table.sort(recList)
            for _, rName in ipairs(recList) do
                local rBtn = GetPooledItem()
                rBtn:SetSize(224, 22)
                rBtn:SetPoint("TOPLEFT", content, "TOPLEFT", 14, -yOffset)
                rBtn.label:SetText(rName)

                if rName == self.selectedRecipeName then
                    Theme:ApplyPanelStyle(rBtn, Theme.bgCardHover, Theme.borderGold)
                    rBtn.label:SetTextColor(unpack(Theme.accentGold))
                else
                    Theme:ApplyPanelStyle(rBtn, Theme.bgCard, Theme.borderSubtle)
                    rBtn.label:SetTextColor(unpack(Theme.textPrimary))
                end

                rBtn:SetScript("OnClick", function()
                    self.selectedRecipeName = rName
                    self:RefreshInspectorRecipeList()
                end)

                rBtn:SetScript("OnEnter", function(b)
                    if rName ~= self.selectedRecipeName then
                        Theme:ApplyPanelStyle(b, Theme.bgCardHover, Theme.borderCyan)
                    end
                    local rDet = GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(rName, profName)
                    ShowRecipeTooltip(b, rDet and rDet.outputItemID, rDet and rDet.recipeID, rName, profName)
                end)
                rBtn:SetScript("OnLeave", function(b)
                    if rName ~= self.selectedRecipeName then
                        Theme:ApplyPanelStyle(b, Theme.bgCard, Theme.borderSubtle)
                    end
                    GameTooltip:Hide()
                end)

                yOffset = yOffset + 24
            end
        end
    end

    content:SetHeight(math.max(370, yOffset + 10))
    self:RefreshInspectorDetailPane()
end

function ProfessionView:RefreshInspectorDetailPane()
    local pop = self.inspectorFrame
    if not pop or not self.inspectedEntry then return end

    for _, rc in ipairs(self.reagentCards) do rc:Hide() end

    if not self.selectedRecipeName then
        pop.outName:SetText("|cff8892A0Select a recipe on the left|r")
        pop.outSub:SetText(self.inspectedEntry.profession)
        pop.outBtn.tex:SetTexture(134400)
        pop.outBtn.itemID = nil
        pop.outBtn.recipeID = nil
        pop.rgHint:SetText("Once the crafter opens their profession window, every learned recipe and its required reagents will appear here.")
        pop.rgHint:Show()
        return
    end

    local det = GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(self.selectedRecipeName, self.inspectedEntry.profession)
    pop.outName:SetText("|cffFFD700" .. det.name .. "|r")
    local qtyStr = (det.maxMade > 1) and string.format("Creates %d-%d", det.minMade, det.maxMade) or "Creates 1x Item / Enchant"
    pop.outSub:SetText(string.format("%s | %s", det.profession, qtyStr))
    pop.outBtn.tex:SetTexture(det.icon or 134400)
    pop.outBtn.itemID = det.outputItemID
    pop.outBtn.recipeID = det.recipeID

    if #det.reagents == 0 then
        if GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner.RequestRecipeReagents then
            GLF.Modules.RecipeScanner:RequestRecipeReagents(self.selectedRecipeName, self.inspectedEntry and self.inspectedEntry.player)
        end
        pop.rgHint:SetText("|cff00C0FFQuerying Guild Hive-Mind & Addons for Reagents...|r\n\nReagents will populate automatically as soon as another member or local addon provides the recipe breakdown.\n\nYou can already click '+ Create Work Order for This Recipe' below!")
        pop.rgHint:Show()
        return
    end

    pop.rgHint:Hide()

    for idx, rg in ipairs(det.reagents) do
        local card = self.reagentCards[idx]
        if not card then
            card = CreateFrame("Button", nil, pop.detailPane)
            card:SetHeight(38)
            card:SetPoint("LEFT", pop.detailPane, "LEFT", 14, 0)
            card:SetPoint("RIGHT", pop.detailPane, "RIGHT", -14, 0)
            Theme:ApplyPanelStyle(card, Theme.bgInput, Theme.borderSubtle)

            local ic = card:CreateTexture(nil, "ARTWORK")
            ic:SetSize(28, 28)
            ic:SetPoint("LEFT", card, "LEFT", 6, 0)
            card.ic = ic

            local nameTxt = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            nameTxt:SetPoint("TOPLEFT", ic, "TOPRIGHT", 8, -2)
            nameTxt:SetPoint("RIGHT", card, "RIGHT", -8, 0)
            nameTxt:SetJustifyH("LEFT")
            card.nameTxt = nameTxt

            local invTxt = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            invTxt:SetPoint("BOTTOMLEFT", ic, "BOTTOMRIGHT", 8, 2)
            card.invTxt = invTxt

            card:SetScript("OnEnter", function(selfCard)
                if selfCard.itemID and selfCard.itemID > 0 then
                    GameTooltip:SetOwner(selfCard, "ANCHOR_RIGHT")
                    GameTooltip:SetItemByID(selfCard.itemID)
                    GameTooltip:Show()
                end
            end)
            card:SetScript("OnLeave", function() GameTooltip:Hide() end)

            self.reagentCards[idx] = card
        end

        card:SetPoint("TOPLEFT", pop.rgHeader, "BOTTOMLEFT", 0, -8 - ((idx - 1) * 42))
        card:SetPoint("RIGHT", pop.detailPane, "RIGHT", -14, 0)
        card.ic:SetTexture(rg.icon or 134400)
        card.itemID = rg.itemID

        local reqColor = rg.hasEnough and "|cff38D975" or "|cffF56565"
        card.nameTxt:SetText(string.format("%s |cffFFD700x%d|r", rg.name, rg.required))
        local haveFmt = L["PROF_HAVE_FMT"] or "Have: %d/%d (Bags: %d | Bank: %d)"
        card.invTxt:SetText(string.format(reqColor .. haveFmt .. "|r", rg.totalOwned, rg.required, rg.inBags, rg.inBank))

        if rg.hasEnough then
            Theme:ApplyPanelStyle(card, { 0.07, 0.14, 0.10, 0.95 }, Theme.borderSubtle)
        else
            Theme:ApplyPanelStyle(card, Theme.bgInput, Theme.borderSubtle)
        end
        card:Show()
    end
end

-- ============================================================================
-- Main Profession Directory View
-- ============================================================================
function ProfessionView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)

    -- Top Search & Profession Filter Bar
    local filterBar = CreateFrame("Frame", nil, f)
    filterBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    filterBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
    filterBar:SetHeight(86)
    Theme:ApplyPanelStyle(filterBar, Theme.bgCard, Theme.borderCyan)

    local title = filterBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", filterBar, "TOPLEFT", 12, -10)
    title:SetPoint("RIGHT", filterBar, "TOPRIGHT", -380, -10)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText("|cffE5B842" .. (L["PROF_HEADER"] or "GUILD PROFESSION & RECIPE DIRECTORY") .. "|r")
    self.filterTitle = title

    -- Online-Only Filter Toggle in Top-Right of Filter Bar
    local onlineToggle = Widgets:CreateTogglePill(filterBar, L["PROF_ONLINE_ONLY"] or "Online Only", 78, 22, self.onlineOnly, function(checked)
        self.onlineOnly = checked
        self:Refresh()
    end)
    onlineToggle:SetPoint("TOPRIGHT", filterBar, "TOPRIGHT", -10, -8)
    self.onlineToggle = onlineToggle

    -- Hide Secondary Professions (Cooking, First Aid) Toggle - ON by default!
    local secondaryToggle = Widgets:CreateTogglePill(filterBar, L["PROF_HIDE_SECONDARY"] or "Hide Sec.", 90, 22, self.hideSecondary, function(checked)
        self.hideSecondary = checked
        self:Refresh()
    end)
    secondaryToggle:SetPoint("RIGHT", onlineToggle, "LEFT", -6, 0)
    self.secondaryToggle = secondaryToggle

    -- Hide Gathering Professions (Herbalism, Skinning, Mining, Fishing) Toggle - ON by default!
    local gatherToggle = Widgets:CreateTogglePill(filterBar, L["PROF_HIDE_GATHERING"] or "Hide Gather", 86, 22, self.hideGathering, function(checked)
        self.hideGathering = checked
        self:Refresh()
    end)
    gatherToggle:SetPoint("RIGHT", secondaryToggle, "LEFT", -6, 0)
    self.gatherToggle = gatherToggle

    local scanMineBtn = Widgets:CreateButton(filterBar, L["PROF_SYNC_BTN"] or "Sync Recipes", 98, 22, function()
        if GLF.Modules.RecipeScanner then
            GLF.Modules.RecipeScanner:ScanCharacterProfessionRanks()
            GLF.Modules.RecipeScanner:ScanOpenTradeSkill()
            GLF.Modules.RecipeScanner:BroadcastAllMyProfessions()
            GLF:Print("Synced your profession ranks & cached recipes to the guild! (Open a profession window to scan newly learned recipes.)")
        end
    end)
    scanMineBtn:SetPoint("RIGHT", gatherToggle, "LEFT", -6, 0)
    self.scanMineBtn = scanMineBtn

    local searchBox = Widgets:CreateEditBox(filterBar, 125, 24, L["PROF_SEARCH_PH"] or "Search recipe, crafter...")
    searchBox:SetPoint("TOPLEFT", filterBar, "TOPLEFT", 12, -42)
    self.searchBox = searchBox

    -- Profession Filter Buttons with Icons (Compactly sized to never poke out of the window)
    self.profBtns = {}
    local xOffset = 5
    for _, item in ipairs(PROF_FILTERS) do
        local pName = item.key
        local iconStr = string.format("|T%s:14:14:0:0|t ", item.icon)
        local btnLabel = (item.labelKey and L[item.labelKey]) or item.defaultLabel or item.label or item.key
        local btnText = iconStr .. btnLabel
        local btn = Widgets:CreateButton(filterBar, btnText, item.width, 24, function()
            self.profFilter = pName
            self:Refresh()
        end)
        btn:SetPoint("LEFT", searchBox, "RIGHT", xOffset, 0)
        xOffset = xOffset + item.width + 3

        btn:SetScript("OnEnter", function(b)
            Theme:ApplyPanelStyle(b, Theme.bgCardHover, Theme.borderCyan)
            GameTooltip:SetOwner(b, "ANCHOR_TOP")
            GameTooltip:AddLine(pName == "ALL" and "Show All Professions" or ("Filter: " .. pName), 1, 1, 1)
            GameTooltip:AddLine("Click to view guild recipes for this trade skill.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function(b)
            if self.profFilter == pName then
                Theme:ApplyPanelStyle(b, { 0.16, 0.28, 0.38, 0.98 }, Theme.borderCyan)
            else
                Theme:ApplyPanelStyle(b, Theme.bgInput, Theme.borderSubtle)
            end
            GameTooltip:Hide()
        end)

        self.profBtns[pName] = btn
    end

    -- Crafter & Recipe Results Scroll List (Dynamically fills resized window)
    local canvas = Widgets:CreateScrollCanvas(f, 704, 444)
    canvas:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -10)
    canvas:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.canvas = canvas

    searchBox.onTextChanged = function(txt)
        self.searchQuery = txt
        self:Refresh()
    end

    return f
end

function ProfessionView:UpdateLocaleTexts()
    local L = GLF.L
    if self.filterTitle then self.filterTitle:SetText("|cffE5B842" .. (L["PROF_HEADER"] or "GUILD PROFESSION & RECIPE DIRECTORY") .. "|r") end
    if self.onlineToggle and self.onlineToggle.text then self.onlineToggle.text:SetText(L["PROF_ONLINE_ONLY"] or "Online Only") end
    if self.secondaryToggle and self.secondaryToggle.text then self.secondaryToggle.text:SetText(L["PROF_HIDE_SECONDARY"] or "Hide Sec.") end
    if self.gatherToggle and self.gatherToggle.text then self.gatherToggle.text:SetText(L["PROF_HIDE_GATHERING"] or "Hide Gather") end
    if self.scanMineBtn and self.scanMineBtn.label then self.scanMineBtn.label:SetText(L["PROF_SYNC_BTN"] or "Sync Recipes") end
    if self.profBtns then
        for _, item in ipairs(PROF_FILTERS) do
            local btn = self.profBtns[item.key]
            if btn and btn.label then
                local iconStr = string.format("|T%s:14:14:0:0|t ", item.icon)
                local btnLabel = (item.labelKey and L[item.labelKey]) or item.defaultLabel or item.label or item.key
                btn.label:SetText(iconStr .. btnLabel)
            end
        end
    end
    if self.inspectorFrame then
        local pop = self.inspectorFrame
        if pop.syncRecipesBtn and pop.syncRecipesBtn.label then pop.syncRecipesBtn.label:SetText(L["PROF_FETCH_RECIPES"] or "Fetch Recipes") end
        if pop.expandAllBtn and pop.expandAllBtn.label then pop.expandAllBtn.label:SetText(L["PROF_EXPAND_BTN"] or "Expand") end
        if pop.collapseAllBtn and pop.collapseAllBtn.label then pop.collapseAllBtn.label:SetText(L["PROF_COLLAPSE_BTN"] or "Collapse") end
        if pop.directOrderBtn and pop.directOrderBtn.label then pop.directOrderBtn.label:SetText(L["PROF_DIRECT_ORDER"] or "+ Direct Order") end
        if pop.publicOrderBtn and pop.publicOrderBtn.label then pop.publicOrderBtn.label:SetText(L["PROF_PUBLIC_ORDER"] or "Public Order") end
        if pop.whisperCrafterBtn and pop.whisperCrafterBtn.label then pop.whisperCrafterBtn.label:SetText(L["COMMON_WHISPER"] or "Whisper") end
    end
end

function ProfessionView:Refresh()
    if not self.canvas then return end
    self:UpdateLocaleTexts()

    for pName, btn in pairs(self.profBtns) do
        if pName == self.profFilter then
            Theme:ApplyPanelStyle(btn, { 0.16, 0.28, 0.38, 0.98 }, Theme.borderCyan)
        else
            Theme:ApplyPanelStyle(btn, Theme.bgInput, Theme.borderSubtle)
        end
    end

    local results = GLF.Modules.RecipeScanner:SearchGuildProfessions(self.searchQuery, self.profFilter, self.onlineOnly, self.hideGathering, self.hideSecondary)
    
    -- Automatically pull missing recipes in background for any online crafters shown
    if GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner.RequestMissingOnlineGuildProfessions then
        GLF.Modules.RecipeScanner:RequestMissingOnlineGuildProfessions()
    end

    local content = self.canvas.content
    -- Hide legacy result rows if present
    if self.resultRows then
        for _, r in ipairs(self.resultRows) do r:Hide() end
    end

    -- Hide all pooled player cards
    self.playerCardPool = self.playerCardPool or {}
    for _, card in ipairs(self.playerCardPool) do card:Hide() end

    self.canvas:SetEmptyState(#results == 0, "No matching guild professions or online crafters found.\nOpen your Profession window once in-game to automatically scan & share your recipes with the guild!")

    local yOffset = 2

    for i, entry in ipairs(results) do
        local card = self.playerCardPool[i]
        if not card then
            card = CreateFrame("Frame", nil, content)
            Theme:ApplyPanelStyle(card, Theme.bgCard, Theme.borderSubtle)

            local nameText = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
            nameText:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -8)
            card.nameText = nameText

            local statusText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            statusText:SetPoint("LEFT", nameText, "RIGHT", 8, 0)
            card.statusText = statusText

            local whisperBtn = Widgets:CreateButton(card, L["COMMON_WHISPER"] or "Whisper", 68, 22)
            whisperBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -6)
            card.whisperBtn = whisperBtn

            card.profRows = {}
            self.playerCardPool[i] = card
        end

        card.nameText:SetText(Theme:ColorizeClass(entry.player, entry.class))
        local statusStr = entry.online and "|cff38D975[Online]|r" or "|cff8892A0[Offline]|r"
        card.statusText:SetText(statusStr)
        card.whisperBtn:SetText(L["COMMON_WHISPER"] or "Whisper")
        card.whisperBtn:SetScript("OnClick", function()
            ChatFrame_OpenChat("/w " .. entry.player .. " ")
        end)

        for _, row in ipairs(card.profRows) do
            row:Hide()
        end

        for pIdx, pItem in ipairs(entry.professions) do
            local row = card.profRows[pIdx]
            if not row then
                row = CreateFrame("Frame", nil, card)
                row:SetHeight(32)
                Theme:ApplyPanelStyle(row, { 0.10, 0.12, 0.17, 0.95 }, { 0.20, 0.26, 0.36, 0.8 })

                local icon = row:CreateTexture(nil, "ARTWORK")
                icon:SetSize(20, 20)
                icon:SetPoint("LEFT", row, "LEFT", 8, 0)
                row.icon = icon

                local title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
                row.title = title

                local countText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                countText:SetPoint("LEFT", title, "RIGHT", 10, 0)
                row.countText = countText

                local orderBtn = Widgets:CreateButton(row, L["PROF_ORDER_BTN"] or "+ Order", 74, 22)
                orderBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                row.orderBtn = orderBtn

                local inspectBtn = Widgets:CreateButton(row, L["PROF_RECIPES_BTN"] or "Recipes", 90, 22, nil, true)
                inspectBtn:SetPoint("RIGHT", orderBtn, "LEFT", -6, 0)
                row.inspectBtn = inspectBtn

                card.profRows[pIdx] = row
            end

            row:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -32 - ((pIdx - 1) * 36))
            row:SetPoint("RIGHT", card, "RIGHT", -10, 0)

            row.icon:SetTexture(pItem.icon or "Interface\\Icons\\INV_Misc_Book_09")
            row.orderBtn:SetText(L["PROF_ORDER_BTN"] or "+ Order")
            row.inspectBtn:SetText(L["PROF_RECIPES_BTN"] or "Recipes")

            local rankColor = (pItem.rank >= pItem.maxRank and pItem.rank > 0) and "|cff38D975" or "|cffFFD700"
            local maxTag = (pItem.rank >= pItem.maxRank and pItem.rank > 0) and " |cff38D975[Max]|r" or ""
            local localizedProf = (GLF.GetLocalizedProfession and GLF:GetLocalizedProfession(pItem.profession)) or pItem.profession
            row.title:SetText(string.format("%s %s(%d/%d)%s|r", localizedProf, rankColor, pItem.rank, pItem.maxRank, maxTag))

            local countStr
            if self.searchQuery and self.searchQuery ~= "" and #pItem.matchedRecipes > 0 and #pItem.matchedRecipes < pItem.recipeCount then
                countStr = string.format("|cff66CCFF" .. (L["PROF_MATCHES_FMT"] or "%d Matches (%d Total)") .. "|r", #pItem.matchedRecipes, pItem.recipeCount)
            else
                countStr = string.format("|cff66CCFF" .. (L["PROF_RECIPES_COUNT_FMT"] or "%d Recipes") .. "|r", pItem.recipeCount)
            end
            row.countText:SetText(countStr)

            row.inspectBtn:SetScript("OnClick", function()
                self:OpenInspector(pItem)
            end)

            row.orderBtn:SetScript("OnClick", function()
                GLF.UI:SelectView("WORKORDERS")
                local woView = GLF.Views["WORKORDERS"]
                if woView and woView.PrefillOrder then
                    woView:PrefillOrder(pItem.matchedRecipes[1] or "", pItem.profession, true, true, entry.player)
                end
            end)

            row:Show()
        end

        local cardHeight = 36 + (#entry.professions * 36) + 6
        card:SetHeight(cardHeight)
        card:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -yOffset)
        card:SetPoint("RIGHT", content, "RIGHT", -2, 0)
        card:Show()

        yOffset = yOffset + cardHeight + 8
    end

    content:SetHeight(math.max(430, yOffset + 10))

    if self.inspectorFrame and self.inspectorFrame:IsShown() and self.inspectedEntry then
        local allEntries = GLF.Modules.RecipeScanner:SearchGuildProfessions("", "ALL", false, false, false)
        for _, pEntry in ipairs(allEntries) do
            if pEntry.player == self.inspectedEntry.player then
                for _, profItem in ipairs(pEntry.professions) do
                    if profItem.profession == self.inspectedEntry.profession then
                        self.inspectedEntry = profItem
                        if not self.selectedRecipeName and profItem.allRecipes and #profItem.allRecipes > 0 then
                            self.selectedRecipeName = profItem.allRecipes[1]
                        end
                        break
                    end
                end
                break
            end
        end
        self:RefreshInspectorRecipeList()
    end
end

GLF:On("GLF_RECIPE_REAGENTS_UPDATED", function(recipeName)
    if ProfessionView.inspectorFrame and ProfessionView.inspectorFrame:IsShown() then
        if not recipeName or recipeName == ProfessionView.selectedRecipeName then
            ProfessionView:RefreshInspectorDetailPane()
        end
    end
end)

-- Automatically re-render recipe details and reagents the exact millisecond Blizzard's engine caches item data from the server
local pendingItemInfoRefresh = false
GLF:RegisterGameEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
    if ProfessionView.inspectorFrame and ProfessionView.inspectorFrame:IsShown() then
        if pendingItemInfoRefresh then return end
        pendingItemInfoRefresh = true
        C_Timer.After(0.05, function()
            pendingItemInfoRefresh = false
            if ProfessionView.inspectorFrame and ProfessionView.inspectorFrame:IsShown() then
                ProfessionView:RefreshInspectorDetailPane()
            end
        end)
    end
end)
