-- ============================================================================
-- Guild Ledger: Forever - Modules/Professions/WorkOrders.lua
-- Guild Crafting Request Board (Post Work Orders, Claim, Complete, Cancel)
-- ============================================================================

local _, GLF = ...

local WorkOrders = {}
GLF:RegisterModule("WorkOrders", WorkOrders)

local lastOrderReqTime = 0

-- Creates a new Crafting Work Order / Classified Ad for the Guild (supports Public & Direct Orders)
function WorkOrders:CreateOrder(itemName, profession, matsProvided, tipGold, note, isDirect, targetCrafter)
    if not itemName or itemName == "" then
        GLF:Print("Please enter the item or enchant name you need crafted.")
        return nil
    end

    local gdb = GLF:GetGuildDB()
    local requester = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local now = GetServerTime()

    local orderId = "wo_" .. GLF:HashString(requester .. itemName .. tostring(now))
    local order = {
        id = orderId,
        itemName = itemName,
        profession = (profession and profession ~= "") and profession or "General",
        requester = requester,
        requesterClass = myClass or "WARRIOR",
        matsProvided = matsProvided and true or false,
        tipCopper = math.max(0, (tonumber(tipGold) or 0) * 10000),
        note = note or "",
        status = (isDirect and "DIRECT_PENDING") or "OPEN", -- "OPEN" | "DIRECT_PENDING" | "CLAIMED" | "COMPLETED" | "REMOVED"
        claimedBy = (isDirect and targetCrafter) or "",
        isDirect = isDirect and true or false,
        targetCrafter = targetCrafter or "",
        createdAt = now,
        updatedAt = now,
    }

    gdb.professions.workOrders[orderId] = order
    GLF.Database:TouchSyncState("ORDERS", requester)

    if isDirect and targetCrafter and targetCrafter ~= "" then
        self:BroadcastWorkOrder(order, "WHISPER", targetCrafter)
        GLF:Print(string.format("Sent Private Direct Work Order to |cffFFD700%s|r for |cffE5B842%s|r!", targetCrafter, order.itemName))
    else
        self:BroadcastWorkOrder(order)
        GLF:Print(string.format("Posted Guild Work Order: |cffE5B842%s|r (%s)", order.itemName, order.matsProvided and "Mats Provided" or "Need Mats"))
    end

    GLF:Emit("GLF_WORKORDERS_UPDATED")
    return order
end

-- Crafter claims an open Work Order
function WorkOrders:ClaimOrder(orderId)
    local gdb = GLF:GetGuildDB()
    local order = gdb.professions.workOrders[orderId]
    if not order or (order.status ~= "OPEN" and order.status ~= "DIRECT_PENDING") then return false end

    local crafter = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(order.requester, crafter) then
        GLF:Print("You cannot claim your own Work Order.")
        return false
    end
    order.status = "CLAIMED"
    order.claimedBy = crafter
    order.updatedAt = GetServerTime()

    GLF.Database:TouchSyncState("ORDERS", crafter)
    if order.isDirect then
        if order.requester ~= crafter and (not GLF.IsPlayerOnline or GLF:IsPlayerOnline(order.requester)) then
            self:BroadcastWorkOrder(order, "WHISPER", order.requester)
        end
    else
        self:BroadcastWorkOrder(order)
        if order.requester ~= crafter and (not GLF.IsPlayerOnline or GLF:IsPlayerOnline(order.requester)) then
            self:BroadcastWorkOrder(order, "WHISPER", order.requester)
        end
    end
    GLF:Emit("GLF_WORKORDERS_UPDATED")
    GLF:Print(string.format("You accepted |cff66CCFF%s|r's work order for |cffE5B842%s|r!", order.requester, order.itemName))
    return true
end

-- Marks an order as Completed or removes it (Requester, Claimer, or Officer)
function WorkOrders:CompleteOrRemoveOrder(orderId, removeCompletely)
    local gdb = GLF:GetGuildDB()
    local order = gdb.professions.workOrders[orderId]
    if not order then return false end

    local myName = GLF:GetPlayerShortName()
    if order.requester ~= myName and order.claimedBy ~= myName and not GLF:IsPlayerOfficerOrGM() then
        GLF:Print("Only the requester, assigned crafter, or an Officer can close this Work Order.")
        return false
    end

    local now = GetServerTime()
    if removeCompletely then
        order.status = "REMOVED"
        order.updatedAt = now
        order.by = myName
        self:BroadcastWorkOrder(order)
    else
        order.status = "COMPLETED"
        order.updatedAt = now
        self:BroadcastWorkOrder(order)
    end

    GLF.Database:TouchSyncState("ORDERS", myName)
    GLF:Emit("GLF_WORKORDERS_UPDATED")
    return true
end

function WorkOrders:BroadcastWorkOrder(order, channel, target)
    if not GLF.SyncEngine then return end
    local isRemoved = (order.status == "REMOVED")
    local payload = GLF.SyncEngine:EncodeMap({
        id = order.id,
        itemName = order.itemName or "Item",
        profession = order.profession or "General",
        requester = order.requester,
        requesterClass = order.requesterClass or "WARRIOR",
        matsProvided = order.matsProvided and true or false,
        tipCopper = order.tipCopper or 0,
        note = order.note or "",
        status = order.status or "OPEN",
        claimedBy = order.claimedBy or "",
        isDirect = order.isDirect and true or false,
        targetCrafter = order.targetCrafter or "",
        by = order.by or order.removedBy or order.requester or "",
        remove = isRemoved and true or nil, -- Backwards compatibility for 1.6.2 clients
        createdAt = order.createdAt or GetServerTime(),
        updatedAt = order.updatedAt or GetServerTime(),
    })
    GLF.SyncEngine:QueueMessage("WORDER", payload, channel, target)
end

function WorkOrders:BroadcastAllWorkOrders(channel, targetPlayer)
    if not GLF.SyncEngine then return end
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.workOrders then return end

    local now = GetServerTime()
    local cutoff = now - (7 * 86400) -- Prune orders older than 7 days

    for orderId, order in pairs(gdb.professions.workOrders) do
        if orderId ~= "wo_demo_1" and orderId ~= "wo_demo_2" then
            local updatedAt = order.updatedAt or order.createdAt or now
            if updatedAt >= cutoff then
                if order.status == "OPEN" or order.status == "CLAIMED" or (now - updatedAt) < 86400 then
                    self:BroadcastWorkOrder(order, channel or "WHISPER", targetPlayer)
                end
            else
                gdb.professions.workOrders[orderId] = nil
            end
        end
    end
end

-- Active Tombstone Broadcast: Blasts removal notifications for all deleted orders to cleanse older/desynced peers
function WorkOrders:PurgeDeletedOrdersToGuild()
    if not IsInGuild() or not GLF.SyncEngine then return end
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.workOrders then return end
    for _, order in pairs(gdb.professions.workOrders) do
        if order.status == "REMOVED" then
            self:BroadcastWorkOrder(order, "GUILD")
        end
    end
end

function WorkOrders:RequestWorkOrders(targetPlayer, force)
    if not IsInGuild() or not GLF.SyncEngine then return end
    local now = GetTime()
    if not force and (now - lastOrderReqTime) < 30 then
        return
    end
    lastOrderReqTime = now

    if targetPlayer and targetPlayer ~= "" and not GLF:IsSamePlayer(targetPlayer, GLF:GetPlayerShortName()) then
        GLF.SyncEngine:QueueMessage("WORDER_REQ", "", "WHISPER", targetPlayer)
    else
        local peers = (GLF.GetOnlineGuildMembers and GLF:GetOnlineGuildMembers()) or {}
        local chosen = nil
        local myName = GLF:GetPlayerShortName()
        for _, p in ipairs(peers) do
            local pName = type(p) == "table" and (p.name or p.fullName) or p
            if pName and not GLF:IsSamePlayer(pName, myName) then
                if GLF.IsNameOfficerOrGM and GLF:IsNameOfficerOrGM(pName) then
                    chosen = pName
                    break
                elseif not chosen then
                    chosen = pName
                end
            end
        end

        if chosen then
            GLF.SyncEngine:QueueMessage("WORDER_REQ", "", "WHISPER", chosen)
        else
            GLF.SyncEngine:QueueMessage("WORDER_REQ", "", "GUILD")
        end
    end
end

function WorkOrders:OnSyncWorkOrderRequest(data, channel, sender)
    if not sender or sender == "" or GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) then return end
    if channel == "WHISPER" or (GLF.SyncEngine and GLF.SyncEngine:IsDesignatedResponder(sender)) then
        self:BroadcastAllWorkOrders("WHISPER", sender)
    end
end

function WorkOrders:OnSyncWorkOrder(data, sender)
    if not data or not data.id then return end
    local gdb = GLF:GetGuildDB()
    local now = GetServerTime()

    if data.remove or data.status == "REMOVED" then
        local existingOrder = gdb.professions.workOrders[data.id]
        if existingOrder and existingOrder.status == "REMOVED" then
            -- Already removed locally, ignore duplicate sync silently
            return
        end

        local upd = tonumber(data.updatedAt) or now
        -- Check authorization: allow deletion if either the declared author (data.by) or the packet sender
        -- is the requester, the assigned crafter, or an officer/GM.
        if data.remove and existingOrder and existingOrder.status ~= "REMOVED" then
            local remover = data.by or sender
            local isAuth = GLF:IsSamePlayer(existingOrder.requester, remover)
                or GLF:IsSamePlayer(existingOrder.requester, sender)
                or GLF:IsSamePlayer(existingOrder.claimedBy or "", remover)
                or GLF:IsSamePlayer(existingOrder.claimedBy or "", sender)
                or GLF:IsNameOfficerOrGM(remover)
                or GLF:IsNameOfficerOrGM(sender)
            if not isAuth then
                return
            end
        end

        if existingOrder then
            existingOrder.status = "REMOVED"
            existingOrder.updatedAt = upd
        else
            gdb.professions.workOrders[data.id] = {
                id = data.id,
                status = "REMOVED",
                updatedAt = upd,
            }
        end
        GLF.Database:TouchSyncState("ORDERS", sender)
        GLF:Emit("GLF_WORKORDERS_UPDATED")
        return
    end

    local existing = gdb.professions.workOrders[data.id]

    -- Anti-Entropy Shield: If an order was deleted locally (tombstone exists), NEVER let an outdated peer resurrect it!
    -- Instead, heal the outdated sender immediately by whispering the deletion tombstone back to them.
    if existing and existing.status == "REMOVED" then
        if sender and sender ~= "" and not GLF:IsSamePlayer(sender, GLF:GetPlayerShortName()) then
            self:BroadcastWorkOrder(existing, "WHISPER", sender)
        end
        return
    end

    if not existing or (tonumber(data.updatedAt) or 0) >= (existing.updatedAt or 0) then
        local wasOpen = existing and existing.status == "OPEN"
        local myName = GLF:GetPlayerShortName()
        local isDirectOrder = (data.isDirect == true or data.isDirect == "true" or data.isDirect == 1)
        local targetCrafter = data.targetCrafter or ""

        gdb.professions.workOrders[data.id] = {
            id = data.id,
            itemName = data.itemName or "Unknown Item",
            profession = data.profession or "General",
            requester = data.requester or sender,
            requesterClass = data.requesterClass or "WARRIOR",
            matsProvided = data.matsProvided and true or false,
            tipCopper = tonumber(data.tipCopper) or 0,
            note = data.note or "",
            status = data.status or "OPEN",
            claimedBy = data.claimedBy or "",
            isDirect = isDirectOrder,
            targetCrafter = targetCrafter,
            createdAt = tonumber(data.createdAt) or now,
            updatedAt = tonumber(data.updatedAt) or now,
        }

        if isDirectOrder and GLF:IsSamePlayer(targetCrafter, myName) and (not existing) then
            if GLF.UI and GLF.UI.ShowNotificationToast then
                GLF.UI:ShowNotificationToast("Direct Work Order", string.format("%s sent you a direct order for %s!", data.requester or sender, data.itemName or "Item"), "Interface\\Icons\\inv_misc_summerfest_brazierblue")
            end
            if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959) end
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff00E5FF[Work Orders]|r |cffFFD700%s|r sent you a direct order for |cffE5B842%s|r! Check your Work Orders tab.", data.requester or sender, data.itemName or "Item"))
        end

        if wasOpen and data.status == "CLAIMED" and data.requester == myName then
            GLF:Print(string.format("|cff66CCFF%s|r claimed your Work Order for |cffE5B842%s|r!", data.claimedBy or sender, data.itemName or "item"))
        end

        GLF.Database:TouchSyncState("ORDERS", sender)
        GLF:Emit("GLF_WORKORDERS_UPDATED")
    end
end

function WorkOrders:GetOpenOrderCount()
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.workOrders then return 0 end
    local count = 0
    local myName = GLF:GetPlayerShortName()
    for _, order in pairs(gdb.professions.workOrders) do
        if order.status == "OPEN" and not order.isDirect then
            count = count + 1
        elseif order.status == "DIRECT_PENDING" and GLF:IsSamePlayer(order.targetCrafter, myName) then
            count = count + 1
        end
    end
    return count
end

function WorkOrders:GetActiveOrders(statusFilter)
    local gdb = GLF:GetGuildDB()
    local list = {}
    if not gdb or not gdb.professions or not gdb.professions.workOrders then return list end
    for _, order in pairs(gdb.professions.workOrders) do
        if order.status ~= "REMOVED" then
            if not statusFilter or statusFilter == "ALL" or order.status == statusFilter then
                if order.status ~= "COMPLETED" or statusFilter == "ALL" then
                    table.insert(list, order)
                end
            end
        end
    end

    table.sort(list, function(a, b)
        if a.status ~= b.status then
            if a.status == "DIRECT_PENDING" then return true end
            if b.status == "DIRECT_PENDING" then return false end
            return a.status == "OPEN"
        end
        return (a.createdAt or 0) > (b.createdAt or 0)
    end)
    return list
end

function WorkOrders:Init()
    local gdb = GLF:GetGuildDB()
    if IsInGuild() and gdb.professions and gdb.professions.workOrders then
        if gdb.professions.workOrders["wo_demo_1"] then gdb.professions.workOrders["wo_demo_1"] = nil end
        if gdb.professions.workOrders["wo_demo_2"] then gdb.professions.workOrders["wo_demo_2"] = nil end
    end
    if GLF.Database and GLF.Database.TouchSyncState then
        GLF.Database:TouchSyncState("ORDERS")
    end

    C_Timer.After(1.7, function()
        local gdb = GLF:GetGuildDB()
        if not IsInGuild() and next(gdb.professions.workOrders) == nil then
            local now = GetServerTime()
            gdb.professions.workOrders["wo_demo_1"] = {
                id = "wo_demo_1",
                itemName = "Enchant Weapon - Crusader",
                profession = "Enchanting",
                requester = "Thorgar",
                requesterClass = "WARRIOR",
                matsProvided = true,
                tipCopper = 25 * 10000,
                note = "Have 4 Large Brilliant Shards & 2 Righteous Orbs ready at Ironforge Bridge!",
                status = "OPEN",
                claimedBy = "",
                createdAt = now - 900,
                updatedAt = now - 900,
            }
            gdb.professions.workOrders["wo_demo_2"] = {
                id = "wo_demo_2",
                itemName = "2x Flask of Supreme Power",
                profession = "Alchemy",
                requester = "Lyra",
                requesterClass = "MAGE",
                matsProvided = false,
                tipCopper = 140 * 10000,
                note = "Buying 2 flasks for Wednesday Hyjal Summit raid (paying full mats + tip)",
                status = "CLAIMED",
                claimedBy = "Kaelen",
                createdAt = now - 2400,
                updatedAt = now - 1200,
            }
        end
    end)

    -- Auto-request sync 4 seconds after login when guild channels/roster are connected
    C_Timer.After(4.0, function()
        if IsInGuild() then
            self:RequestWorkOrders(nil, true)
        end
    end)

    -- Hook Trade window for Work Orders 2.0 Attached Trade Assistant
    GLF:RegisterGameEvent("TRADE_SHOW", function()
        local partner = (TradeFrameRecipientNameText and TradeFrameRecipientNameText:GetText())
            or UnitName("NPC")
            or UnitName("target")
        if partner and partner ~= "" and partner ~= "Unknown" then
            WorkOrders:ShowTradeAssistant(partner)
        end
    end)
    GLF:RegisterGameEvent("TRADE_CLOSED", function()
        if WorkOrders.tradeAssistantFrame then
            WorkOrders.tradeAssistantFrame:Hide()
        end
    end)
end

-- ============================================================================
-- Work Orders 2.0: Open Recipe Helper
-- ============================================================================
function WorkOrders:OpenRecipe(recipeName, profession)
    if not recipeName or recipeName == "" then return end

    local prof = profession
    if not prof or prof == "" or prof == "General" then
        local det = GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(recipeName)
        prof = det and det.profession or "Tailoring"
    end

    -- Open trade skill window for profession
    if CastSpellByName then
        pcall(CastSpellByName, prof)
    end

    -- Modern 16001 C_TradeSkillUI support
    if C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
        local cache = (GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:InitRecipeCache()) or {}
        local entry = cache[recipeName]
        if entry and entry.recipeID then
            pcall(C_TradeSkillUI.OpenTradeSkill, entry.recipeID)
            if C_TradeSkillUI.SelectRecipe then
                pcall(C_TradeSkillUI.SelectRecipe, entry.recipeID)
            end
            return
        end
        if C_TradeSkillUI.SetRecipeItemNameFilter then
            pcall(C_TradeSkillUI.SetRecipeItemNameFilter, recipeName)
        end
    end

    -- Classic / 3.3.5 / 16001 TradeSkillFrame scrolling & selection
    if C_Timer and C_Timer.After then
        C_Timer.After(0.35, function()
            if not GetNumTradeSkills then return end

            -- Expand headers if collapsed
            if ExpandTradeSkillSubClass then
                for s = GetNumTradeSkills(), 1, -1 do
                    local _, skillType, _, isExpanded = GetTradeSkillInfo(s)
                    if skillType == "header" and not isExpanded then
                        ExpandTradeSkillSubClass(s)
                    end
                end
            end

            local reqLower = string.lower(strtrim(recipeName))
            local num = GetNumTradeSkills()
            local exactIdx = nil
            local partialIdx = nil

            for i = 1, num do
                local skillName, skillType = GetTradeSkillInfo(i)
                if skillName and skillType ~= "header" then
                    local sLow = string.lower(strtrim(skillName))
                    if sLow == reqLower then
                        exactIdx = i
                        break
                    elseif not partialIdx and (sLow:find(reqLower, 1, true) or reqLower:find(sLow, 1, true)) then
                        partialIdx = i
                    end
                end
            end

            local chosenIdx = exactIdx or partialIdx
            if chosenIdx then
                if SelectTradeSkill then
                    SelectTradeSkill(chosenIdx)
                end
                -- Scroll TradeSkillListScrollFrame so the recipe is centered / in view
                if TradeSkillListScrollFrame and FauxScrollFrame_SetOffset and TradeSkillFrame_Update then
                    local offset = math.max(0, chosenIdx - 3)
                    FauxScrollFrame_SetOffset(TradeSkillListScrollFrame, offset)
                    TradeSkillFrame_Update()
                end
                -- Apply filter text to edit box if available
                if TradeSkillFrameEditBox and TradeSkillFrameEditBox.SetText then
                    TradeSkillFrameEditBox:SetText(recipeName)
                end
            end
        end)
    end
end

-- ============================================================================
-- Work Orders 2.0: Floating Trade Assistant Mini-Panel (Attached to TradeFrame)
-- ============================================================================
function WorkOrders:FindActiveOrderWithPartner(partnerName)
    if not partnerName or partnerName == "" then return nil end
    local gdb = GLF:GetGuildDB()
    if not gdb or not gdb.professions or not gdb.professions.workOrders then return nil end
    local myName = GLF:GetPlayerShortName()

    for _, ord in pairs(gdb.professions.workOrders) do
        if ord.status == "OPEN" or ord.status == "CLAIMED" or ord.status == "DIRECT_PENDING" then
            if (GLF:IsSamePlayer(ord.requester, myName) and (GLF:IsSamePlayer(ord.claimedBy, partnerName) or GLF:IsSamePlayer(ord.targetCrafter, partnerName)))
               or (GLF:IsSamePlayer(ord.requester, partnerName) and (GLF:IsSamePlayer(ord.claimedBy, myName) or GLF:IsSamePlayer(ord.targetCrafter, myName))) then
                return ord
            end
        end
    end
    return nil
end

function WorkOrders:GetOrCreateTradeAssistant()
    if self.tradeAssistantFrame then return self.tradeAssistantFrame end

    -- Safe, untainted frame parented to UIParent (never child of protected TradeFrame)
    local f = CreateFrame("Frame", "GuildLedgerTradeAssistantFrame", UIParent)
    f:SetSize(260, 240)
    f:SetFrameStrata("HIGH")
    if TradeFrame then
        f:SetPoint("TOPLEFT", TradeFrame, "TOPRIGHT", 4, 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    GLF.UI.Theme:ApplyPanelStyle(f, { 0.06, 0.08, 0.12, 0.96 }, GLF.UI.Theme.borderGold)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(title, 12) end
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -10)
    title:SetText("|cffE5B842Work Order Assistant|r")

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(sub, 11) end
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    sub:SetJustifyH("LEFT")
    f.sub = sub

    local matsCanvas = GLF.UI.Widgets:CreateScrollCanvas(f, 238, 120)
    matsCanvas:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", -2, -6)
    f.matsCanvas = matsCanvas

    local tipText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if GLF.UI.Theme and GLF.UI.Theme.ApplyFont then GLF.UI.Theme:ApplyFont(tipText, 11) end
    tipText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 38)
    f.tipText = tipText

    local putMatsBtn = GLF.UI.Widgets:CreateButton(f, "Output Order Reagents", 240, 26, function()
        if f.currentOrder then
            WorkOrders:AnnounceOrderMaterials(f.currentOrder)
        end
    end, true)
    putMatsBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 8)
    f.putMatsBtn = putMatsBtn

    if TradeFrame and TradeFrame.HookScript then
        TradeFrame:HookScript("OnHide", function() f:Hide() end)
    end

    if GLF.UI.Theme and GLF.UI.Theme.ApplyFontToHierarchy then
        GLF.UI.Theme:ApplyFontToHierarchy(f)
    end

    self.tradeAssistantFrame = f
    return f
end

function WorkOrders:ShowTradeAssistant(partnerName)
    local order = self:FindActiveOrderWithPartner(partnerName)
    if not order then
        if self.tradeAssistantFrame then self.tradeAssistantFrame:Hide() end
        return
    end

    local f = self:GetOrCreateTradeAssistant()
    if not f then return end
    f.currentOrder = order

    f.sub:SetText(string.format("Order: |cffFFD700%s|r (%s)", order.itemName, order.profession or "General"))
    f.tipText:SetText(string.format("Tip: %s", (order.tipCopper and order.tipCopper > 0) and GLF:FormatMoney(order.tipCopper) or "|cff8892A0None|r"))

    -- Render materials checklist inside mini-canvas
    local content = f.matsCanvas.content
    f.matLines = f.matLines or {}
    for _, l in ipairs(f.matLines) do l:Hide() end

    local det = GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(order.itemName, order.profession)
    local reagents = det and det.reagents or {}

    for idx, rg in ipairs(reagents) do
        local line = f.matLines[idx]
        if not line then
            line = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            line:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -((idx - 1) * 18 + 4))
            line:SetPoint("RIGHT", content, "RIGHT", -6, 0)
            line:SetJustifyH("LEFT")
            f.matLines[idx] = line
        end
        local hasAll = (rg.inBags or 0) >= (rg.required or 1)
        local status = hasAll and "|cff38D975[OK]|r" or "|cffFF6B6B[X]|r"
        line:SetText(string.format("%s %d/%d %s", status, rg.inBags or 0, rg.required or 1, rg.name or "Reagent"))
        line:Show()
    end

    content:SetHeight(math.max(100, #reagents * 18 + 10))
    f:Show()
end

function WorkOrders:AnnounceOrderMaterials(order)
    if not order then return end
    local det = GLF.Modules.RecipeScanner and GLF.Modules.RecipeScanner:GetRecipeInspectionDetails(order.itemName, order.profession)
    local reagents = det and det.reagents or {}

    local parts = {}
    for _, rg in ipairs(reagents) do
        table.insert(parts, string.format("%dx %s (%d in bags)", rg.required or 1, rg.name or "Unknown", rg.inBags or 0))
    end

    local matsSummary = (#parts > 0) and table.concat(parts, ", ") or "No specific reagents listed."
    local tipSummary = (order.tipCopper and order.tipCopper > 0) and GLF:FormatMoney(order.tipCopper) or "Negotiable / None"

    GLF:Print(string.format("|cff38D975[Work Order Reagents]|r |cffFFD700%s|r: %s | Tip: %s", order.itemName, matsSummary, tipSummary))
    if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_QUEST_LOG_COMPLETE or 624) end
end
