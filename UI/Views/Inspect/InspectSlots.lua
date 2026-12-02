-- ============================================================================
-- Guild Ledger: Forever - UI/Views/Inspect/InspectSlots.lua
-- 19-Slot Paperdoll Equipment Grid, Silhouettes, Tooltips & Enchant Tracking
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

local InspectModal = GLF.UI.InspectModal or {}
GLF.UI.InspectModal = InspectModal

-- Exact Blizzard FileDataIDs for equipment slot backgrounds (guaranteed no missing green boxes)
local SLOT_FALLBACK_FILE_IDS = {
    HeadSlot          = 136517, -- Interface\PaperDoll\UI-PaperDoll-Slot-Head
    NeckSlot          = 136519, -- Interface\PaperDoll\UI-PaperDoll-Slot-Neck
    ShoulderSlot      = 136526, -- Interface\PaperDoll\UI-PaperDoll-Slot-Shoulder
    BackSlot          = 136513, -- Interface\PaperDoll\UI-PaperDoll-Slot-Chest
    ChestSlot         = 136513, -- Interface\PaperDoll\UI-PaperDoll-Slot-Chest
    ShirtSlot         = 136524, -- Interface\PaperDoll\UI-PaperDoll-Slot-Shirt
    TabardSlot        = 136527, -- Interface\PaperDoll\UI-PaperDoll-Slot-Tabard
    WristSlot         = 136531, -- Interface\PaperDoll\UI-PaperDoll-Slot-Wrists
    HandsSlot         = 136516, -- Interface\PaperDoll\UI-PaperDoll-Slot-Hands
    WaistSlot         = 136530, -- Interface\PaperDoll\UI-PaperDoll-Slot-Waist
    LegsSlot          = 136518, -- Interface\PaperDoll\UI-PaperDoll-Slot-Legs
    FeetSlot          = 136514, -- Interface\PaperDoll\UI-PaperDoll-Slot-Feet
    Finger0Slot       = 136515, -- Interface\PaperDoll\UI-PaperDoll-Slot-Finger
    Finger1Slot       = 136515, -- Interface\PaperDoll\UI-PaperDoll-Slot-Finger
    Trinket0Slot      = 136529, -- Interface\PaperDoll\UI-PaperDoll-Slot-Trinket
    Trinket1Slot      = 136529, -- Interface\PaperDoll\UI-PaperDoll-Slot-Trinket
    MainHandSlot      = 136520, -- Interface\PaperDoll\UI-PaperDoll-Slot-MainHand
    SecondaryHandSlot = 136525, -- Interface\PaperDoll\UI-PaperDoll-Slot-SecondaryHand
    RangedSlot        = 136521, -- Interface\PaperDoll\UI-PaperDoll-Slot-Ranged
}

-- Native WoW Base Creature Display IDs for Playable Races & Genders (2 = Male, 3 = Female)
local RACE_GENDER_DISPLAY_IDS = {
    ["HUMAN_2"]    = 49,    ["HUMAN_3"]    = 50,
    ["ORC_2"]      = 51,    ["ORC_3"]      = 52,
    ["DWARF_2"]    = 53,    ["DWARF_3"]    = 54,
    ["NIGHTELF_2"] = 55,    ["NIGHTELF_3"] = 56,
    ["SCOURGE_2"]  = 57,    ["SCOURGE_3"]  = 58,
    ["UNDEAD_2"]   = 57,    ["UNDEAD_3"]   = 58,
    ["TAUREN_2"]   = 59,    ["TAUREN_3"]   = 60,
    ["GNOME_2"]    = 1563,  ["GNOME_3"]    = 1564,
    ["TROLL_2"]    = 1478,  ["TROLL_3"]    = 1479,
    ["BLOODELF_2"] = 15476, ["BLOODELF_3"] = 15475,
    ["DRAENEI_2"]  = 16125, ["DRAENEI_3"]  = 16126,
    ["GOBLIN_2"]   = 26868, ["GOBLIN_3"]   = 26869,
    ["WORGEN_2"]   = 26870, ["WORGEN_3"]   = 26871,
}

local RACE_NAME_MAP = {
    ["HUMAN"] = "HUMAN", ["ORC"] = "ORC", ["DWARF"] = "DWARF", ["NIGHTELF"] = "NIGHTELF",
    ["SCOURGE"] = "UNDEAD", ["UNDEAD"] = "UNDEAD", ["TAUREN"] = "TAUREN", ["GNOME"] = "GNOME",
    ["TROLL"] = "TROLL", ["BLOODELF"] = "BLOODELF", ["DRAENEI"] = "DRAENEI", ["GOBLIN"] = "GOBLIN",
    ["WORGEN"] = "WORGEN", ["EMBER"] = "HUMAN", ["TÖRPE"] = "DWARF", ["TORPE"] = "DWARF",
    ["ÉJELF"] = "NIGHTELF", ["EJELF"] = "NIGHTELF", ["ÉJIELF"] = "NIGHTELF",
    ["ÉLŐHOLT"] = "UNDEAD", ["ELOHOLT"] = "UNDEAD", ["GNÓM"] = "GNOME", ["VÉRELF"] = "BLOODELF",
}

local EQUIPMENT_SLOTS = {
    -- Left Column (8 slots)
    { id = 1,  name = "Head",      inv = "HeadSlot",          tex = 136517, col = "LEFT",  row = 1, enchantable = true },
    { id = 2,  name = "Neck",      inv = "NeckSlot",          tex = 136519, col = "LEFT",  row = 2, enchantable = false },
    { id = 3,  name = "Shoulder",  inv = "ShoulderSlot",      tex = 136526, col = "LEFT",  row = 3, enchantable = true },
    { id = 15, name = "Back",      inv = "BackSlot",          tex = 136513, col = "LEFT",  row = 4, enchantable = true },
    { id = 5,  name = "Chest",     inv = "ChestSlot",         tex = 136513, col = "LEFT",  row = 5, enchantable = true },
    { id = 4,  name = "Shirt",     inv = "ShirtSlot",         tex = 136524, col = "LEFT",  row = 6, enchantable = false },
    { id = 19, name = "Tabard",    inv = "TabardSlot",        tex = 136527, col = "LEFT",  row = 7, enchantable = false },
    { id = 9,  name = "Wrist",     inv = "WristSlot",         tex = 136531, col = "LEFT",  row = 8, enchantable = true },

    -- Right Column (8 slots)
    { id = 10, name = "Hands",     inv = "HandsSlot",         tex = 136516, col = "RIGHT", row = 1, enchantable = true },
    { id = 6,  name = "Waist",     inv = "WaistSlot",         tex = 136530, col = "RIGHT", row = 2, enchantable = false },
    { id = 7,  name = "Legs",      inv = "LegsSlot",          tex = 136518, col = "RIGHT", row = 3, enchantable = true },
    { id = 8,  name = "Feet",      inv = "FeetSlot",          tex = 136514, col = "RIGHT", row = 4, enchantable = true },
    { id = 11, name = "Finger 1",  inv = "Finger0Slot",       tex = 136515, col = "RIGHT", row = 5, enchantable = false },
    { id = 12, name = "Finger 2",  inv = "Finger1Slot",       tex = 136515, col = "RIGHT", row = 6, enchantable = false },
    { id = 13, name = "Trinket 1", inv = "Trinket0Slot",      tex = 136529, col = "RIGHT", row = 7, enchantable = false },
    { id = 14, name = "Trinket 2", inv = "Trinket1Slot",      tex = 136529, col = "RIGHT", row = 8, enchantable = false },

    -- Bottom Row (Weapons - 3 slots)
    { id = 16, name = "Main Hand", inv = "MainHandSlot",      tex = 136520, col = "BOTTOM", row = 1, enchantable = true },
    { id = 17, name = "Off Hand",  inv = "SecondaryHandSlot", tex = 136525, col = "BOTTOM", row = 2, enchantable = true },
    { id = 18, name = "Ranged",    inv = "RangedSlot",        tex = 136521, col = "BOTTOM", row = 3, enchantable = true },
}

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62 }, -- Poor
    [1] = { 1.00, 1.00, 1.00 }, -- Common
    [2] = { 0.12, 1.00, 0.00 }, -- Uncommon
    [3] = { 0.00, 0.44, 0.87 }, -- Rare
    [4] = { 0.64, 0.21, 0.93 }, -- Epic
    [5] = { 1.00, 0.50, 0.00 }, -- Legendary
}

InspectModal.EQUIPMENT_SLOTS = EQUIPMENT_SLOTS
InspectModal.QUALITY_COLORS = QUALITY_COLORS
InspectModal.SLOT_FALLBACK_FILE_IDS = SLOT_FALLBACK_FILE_IDS
InspectModal.RACE_GENDER_DISPLAY_IDS = RACE_GENDER_DISPLAY_IDS
InspectModal.RACE_NAME_MAP = RACE_NAME_MAP

local function ParseEnchantFromLink(link)
    if not link then return false, nil end
    local enchantId = string.match(link, "item:%d+:(%d+)")
    local eid = tonumber(enchantId) or 0
    return (eid > 0), eid
end
InspectModal.ParseEnchantFromLink = ParseEnchantFromLink

local function GetPreloadScanner()
    if not preloadScanner then
        preloadScanner = CreateFrame("GameTooltip", "GLFInspectPreloadScanner", nil, "GameTooltipTemplate")
        preloadScanner:SetOwner(WorldFrame, "ANCHOR_NONE")
    end
    return preloadScanner
end

local function GetSlotItemInfo(link)
    if not link then return nil end
    local getItemFunc = (GLF.Compat and GLF.Compat.GetItemInfo) or GetItemInfo
    if not getItemFunc then return nil end
    local name, itemLink, rarity, level, minLevel, itemType, itemSubType, stackCount, equipLoc, texture = getItemFunc(link)
    local itemId = tonumber(string.match(link, "item:(%d+)"))

    if not name and itemId then
        name, itemLink, rarity, level, minLevel, itemType, itemSubType, stackCount, equipLoc, texture = getItemFunc(itemId)
    end

    if not texture and itemId then
        if C_Item and C_Item.GetItemIconByID then
            texture = C_Item.GetItemIconByID(itemId)
        end
        if not texture and GetItemIcon then
            texture = GetItemIcon(itemId)
        end
    end

    -- Trigger server query via scanning tooltip if not yet cached
    if not name and itemId then
        local scanner = GetPreloadScanner()
        if scanner then
            pcall(function() scanner:SetHyperlink("item:" .. itemId) end)
        end
        if C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, itemId)
        end
    end

    return {
        name = name,
        link = itemLink or link,
        rarity = rarity or 1,
        level = level or 0,
        texture = texture,
    }
end
InspectModal.GetSlotItemInfo = GetSlotItemInfo
InspectModal.GetPreloadScanner = GetPreloadScanner

local function GetInspectedGearStore()
    if not GLF.db then return nil end
    if not GLF.db.factionrealm then
        GLF.db.factionrealm = {}
    end
    if not GLF.db.factionrealm.inspectedGear then
        if GLF.db.inspectedGear then
            GLF.db.factionrealm.inspectedGear = GLF.db.inspectedGear
        else
            GLF.db.factionrealm.inspectedGear = {}
        end
    end
    GLF.db.inspectedGear = GLF.db.factionrealm.inspectedGear
    return GLF.db.factionrealm.inspectedGear
end

local function GetCachedInspectEntry(name)
    if not name or name == "" then return nil end
    local store = GetInspectedGearStore()
    if not store then return nil end
    if store[name] then return store[name] end
    local clean = GLF:ShortName(name)
    if store[clean] then return store[clean] end
    for peerName, entry in pairs(store) do
        if GLF:IsSamePlayer(peerName, name) then
            return entry
        end
    end
    return nil
end
InspectModal.GetInspectedGearStore = GetInspectedGearStore
InspectModal.GetCachedInspectEntry = GetCachedInspectEntry
GLF.GetCachedInspectEntry = GetCachedInspectEntry

function InspectModal:CreateEquipmentSlots(f)
    self.slots = {}

    local leftStartY = -64
    local rightStartY = -64
    local slotSpacingY = 46

    for _, sDef in ipairs(EQUIPMENT_SLOTS) do
        local slotBtn = CreateFrame("Button", nil, f)
        slotBtn:SetSize(40, 40)
        slotBtn.def = sDef

        -- Resolve exact Blizzard native silhouette texture for this slot
        local _, defaultTexture = (C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfo and C_PaperDollInfo.GetInventorySlotInfo(sDef.inv)) or GetInventorySlotInfo(sDef.inv)
        slotBtn.defaultTexture = defaultTexture or SLOT_FALLBACK_FILE_IDS[sDef.inv] or sDef.tex

        -- Icon Texture
        local icon = slotBtn:CreateTexture(nil, "BACKGROUND")
        icon:SetPoint("TOPLEFT", slotBtn, "TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", slotBtn, "BOTTOMRIGHT", -2, 2)
        if slotBtn.defaultTexture then
            icon:SetTexture(slotBtn.defaultTexture)
            icon:SetVertexColor(0.5, 0.55, 0.65, 0.7)
        end
        slotBtn.icon = icon

        -- Rarity / Quality 4-side borders
        local bTop = slotBtn:CreateTexture(nil, "OVERLAY")
        bTop:SetPoint("TOPLEFT", slotBtn, "TOPLEFT", 0, 0)
        bTop:SetPoint("TOPRIGHT", slotBtn, "TOPRIGHT", 0, 0)
        bTop:SetHeight(2)

        local bBot = slotBtn:CreateTexture(nil, "OVERLAY")
        bBot:SetPoint("BOTTOMLEFT", slotBtn, "BOTTOMLEFT", 0, 0)
        bBot:SetPoint("BOTTOMRIGHT", slotBtn, "BOTTOMRIGHT", 0, 0)
        bBot:SetHeight(2)

        local bLft = slotBtn:CreateTexture(nil, "OVERLAY")
        bLft:SetPoint("TOPLEFT", slotBtn, "TOPLEFT", 0, 0)
        bLft:SetPoint("BOTTOMLEFT", slotBtn, "BOTTOMLEFT", 0, 0)
        bLft:SetWidth(2)

        local bRgt = slotBtn:CreateTexture(nil, "OVERLAY")
        bRgt:SetPoint("TOPRIGHT", slotBtn, "TOPRIGHT", 0, 0)
        bRgt:SetPoint("BOTTOMRIGHT", slotBtn, "BOTTOMRIGHT", 0, 0)
        bRgt:SetWidth(2)

        slotBtn.borders = { bTop, bBot, bLft, bRgt }
        slotBtn.SetBorderColor = function(selfSlot, r, g, blue, a)
            for _, borderTex in ipairs(selfSlot.borders) do
                borderTex:SetColorTexture(r, g, blue, a or 1)
            end
        end
        slotBtn:SetBorderColor(0.25, 0.28, 0.35, 1)

        -- High-contrast Enchant Alert Badge
        local enchBadgeFrame = CreateFrame("Frame", nil, slotBtn)
        enchBadgeFrame:SetSize(16, 16)
        enchBadgeFrame:SetPoint("BOTTOMRIGHT", slotBtn, "BOTTOMRIGHT", 2, -2)
        enchBadgeFrame:SetFrameLevel(slotBtn:GetFrameLevel() + 5)
        Theme:ApplyPanelStyle(enchBadgeFrame, { 0.85, 0.08, 0.08, 0.95 }, { 1.0, 0.85, 0.20, 1.0 })
        enchBadgeFrame:Hide()
        slotBtn.enchBadgeFrame = enchBadgeFrame

        local enchBadge = enchBadgeFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        enchBadge:SetPoint("CENTER", enchBadgeFrame, "CENTER", 0, 0)
        enchBadge:SetText("!")
        slotBtn.enchBadge = enchBadge

        -- Tooltip and click handlers
        slotBtn:SetScript("OnEnter", function(selfBtn)
            if selfBtn.itemLink then
                GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(selfBtn.itemLink)
                if sDef.enchantable then
                    if selfBtn.hasEnchant then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14:0:0|t |cff38D975Enchanted|r")
                    else
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14:0:0|t |cffFF6B6BNo Enchant Equipped|r")
                    end
                end
                GameTooltip:Show()
            else
                GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
                GameTooltip:AddLine(sDef.name, 1, 0.82, 0)
                GameTooltip:AddLine("Empty Equipment Slot", 0.6, 0.6, 0.6)
                GameTooltip:Show()
            end
        end)

        slotBtn:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        slotBtn:SetScript("OnClick", function(selfBtn)
            if selfBtn.itemLink and IsShiftKeyDown() then
                if ChatEdit_InsertLink then
                    ChatEdit_InsertLink(selfBtn.itemLink)
                end
            end
        end)

        -- Positioning
        if sDef.col == "LEFT" then
            slotBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 14, leftStartY - ((sDef.row - 1) * slotSpacingY))
        elseif sDef.col == "RIGHT" then
            slotBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, rightStartY - ((sDef.row - 1) * slotSpacingY))
        elseif sDef.col == "BOTTOM" then
            local weaponOffset = (sDef.row - 2) * 54
            slotBtn:SetPoint("BOTTOM", f, "BOTTOM", weaponOffset, 16)
        end

        self.slots[sDef.id] = slotBtn
    end
end

-- ============================================================================
-- Equipment & Slot Live Refresher (Handles async item loading & server events)
-- ============================================================================
function InspectModal:RefreshEquipmentDisplay(forceWireLoading)
    local f = self.frame
    if not f or not self.currentCharacter then return end

    local cleanName = self.currentCharacter
    local targetUnit = self.currentUnit
    local charClass = self.currentCharacterClass or "WARRIOR"
    local charRace = self.currentCharacterRace or "Human"
    local charSex = self.currentCharacterSex or 2
    local cachedEntry = GetCachedInspectEntry(cleanName)

    local totalILvl = 0
    local itemCount = 0
    local totalEnchantable = 0
    local enchantedCount = 0
    local equippedSlotCount = 0
    local gearData = {}

    for _, sDef in ipairs(EQUIPMENT_SLOTS) do
        local slotId = sDef.id
        local itemLink = nil
        if targetUnit then
            itemLink = GetInventoryItemLink(targetUnit, slotId)
        end
        if not itemLink and cachedEntry and cachedEntry.slots then
            itemLink = cachedEntry.slots[slotId]
        end

        local slotBtn = self.slots[slotId]
        if slotBtn then
            slotBtn.itemLink = itemLink

            if itemLink then
                equippedSlotCount = equippedSlotCount + 1
                gearData[slotId] = itemLink

                local itemId = tonumber(string.match(itemLink, "item:(%d+)"))
                local info = GetSlotItemInfo(itemLink)
                local texture = (info and info.texture)
                if not texture and itemId then
                    if C_Item and C_Item.GetItemIconByID then
                        texture = C_Item.GetItemIconByID(itemId)
                    end
                    if not texture and GetItemIcon then
                        texture = GetItemIcon(itemId)
                    end
                end

                if texture then
                    slotBtn.icon:SetTexture(texture)
                    slotBtn.icon:SetVertexColor(1, 1, 1, 1)
                    slotBtn.icon:SetAlpha(1.0)
                    slotBtn.icon:Show()
                elseif slotBtn.defaultTexture then
                    slotBtn.icon:SetTexture(slotBtn.defaultTexture)
                    slotBtn.icon:SetVertexColor(0.85, 0.85, 0.60, 0.85)
                    slotBtn.icon:SetAlpha(0.85)
                    slotBtn.icon:Show()
                else
                    slotBtn.icon:Hide()
                end

                local rarity = (info and info.rarity) or 1
                local qColor = QUALITY_COLORS[rarity] or { 0.4, 0.4, 0.4 }
                slotBtn:SetBorderColor(qColor[1], qColor[2], qColor[3], 1)

                local hasEnch, eid = ParseEnchantFromLink(itemLink)
                slotBtn.hasEnchant = hasEnch

                if sDef.enchantable then
                    totalEnchantable = totalEnchantable + 1
                    if hasEnch then
                        enchantedCount = enchantedCount + 1
                        if slotBtn.enchBadgeFrame then slotBtn.enchBadgeFrame:Hide() end
                    else
                        if slotBtn.enchBadgeFrame then
                            slotBtn.enchBadgeFrame:Show()
                            slotBtn.enchBadge:SetText("|cffFFFFFF!|r")
                        end
                    end
                else
                    if slotBtn.enchBadgeFrame then slotBtn.enchBadgeFrame:Hide() end
                end

                -- Average iLvl (exclude Shirt and Tabard)
                if slotId ~= 4 and slotId ~= 19 then
                    local iLvl = (info and info.level) or 0
                    if iLvl > 0 then
                        totalILvl = totalILvl + iLvl
                        itemCount = itemCount + 1
                    end
                end
            else
                if slotBtn.defaultTexture then
                    slotBtn.icon:SetTexture(slotBtn.defaultTexture)
                    slotBtn.icon:SetVertexColor(0.50, 0.55, 0.65, 0.75)
                    slotBtn.icon:SetAlpha(0.65)
                    slotBtn.icon:Show()
                else
                    slotBtn.icon:Hide()
                end
                slotBtn:SetBorderColor(0.20, 0.22, 0.28, 0.8)
                if slotBtn.enchBadgeFrame then slotBtn.enchBadgeFrame:Hide() end
                slotBtn.hasEnchant = false
            end
        end
    end

    self.currentGearData = gearData

    -- Calculate Average iLvl & GearScore
    local avgILvl = (itemCount > 0) and (totalILvl / itemCount) or 0
    if avgILvl > 0 then
        f.ilvlValue:SetText(string.format("|cffFFD700%.1f|r |cff8892A0(%d items)|r", avgILvl, itemCount))
    elseif equippedSlotCount > 0 then
        f.ilvlValue:SetText(string.format("|cffFFD700Loading Items...|r |cff8892A0(%d/%d)|r", itemCount, equippedSlotCount))
    else
        f.ilvlValue:SetText("|cff8892A0--.- (No Gear Data)|r")
    end

    local gsScore = nil
    if targetUnit then
        if _G.TacoTip and _G.TacoTip.GetScore then
            pcall(function() gsScore = _G.TacoTip:GetScore(targetUnit) end)
        elseif _G.GearScore_GetScore then
            pcall(function() gsScore = _G.GearScore_GetScore(cleanName, targetUnit) end)
        end
    end
    if not gsScore and avgILvl > 0 then
        gsScore = math.floor(avgILvl * 16.5)
    end
    f.gsValue:SetText(gsScore and string.format("|cff66CCFF%d|r", gsScore) or "|cff8892A0--|r")

    -- 2D Armory Card vs 3D Model View Management (Option 2)
    self:UpdateArmoryCard(cleanName, targetUnit, charClass, charLevel, charRace, charSex, self.currentTalents, avgILvl, itemCount, equippedSlotCount, gsScore, cachedEntry)

    local isNearby = targetUnit and UnitExists(targetUnit) and (targetUnit == "player" or (CheckInteractDistance and CheckInteractDistance(targetUnit, 1)))

    if isNearby then
        -- Live target in close range: Always display live 3D player model!
        if f.armoryCard then f.armoryCard:Hide() end
        if f.model then f.model:Show() end
        if f.dragHint then f.dragHint:Show() end
        if f.toggleTo2DBtn then f.toggleTo2DBtn:Hide() end
        self:UpdateModelDisplay(cleanName, targetUnit, charClass, charRace, charSex, gearData, equippedSlotCount)
    else
        -- Remote character (Option 2): Default to 2D Armory Card
        if self.prefer3DView then
            if f.armoryCard then f.armoryCard:Hide() end
            if f.model then f.model:Show() end
            if f.dragHint then f.dragHint:Show() end
            if f.toggleTo2DBtn then f.toggleTo2DBtn:Show() end
            self:UpdateModelDisplay(cleanName, nil, charClass, charRace, charSex, gearData, equippedSlotCount)
        else
            if f.model then f.model:Hide() end
            if f.dragHint then f.dragHint:Hide() end
            if f.toggleTo2DBtn then f.toggleTo2DBtn:Hide() end
            if f.armoryCard then f.armoryCard:Show() end
        end
    end

    if (equippedSlotCount or 0) == 0 and not targetUnit and f.modelEmpty then
        if forceWireLoading then
            f.modelEmpty:SetText("|cff00E5FF[Network Handshake Active]|r\n|cff8892A0Requesting Character Gear via Server Whisper...|r\n\n|cffE5B842Awaiting P2P echo response...|r")
        else
            f.modelEmpty:SetText("|cff8892A0Requesting Character Gear...\n(Connecting via Guild Sync)|r")
        end
        f.modelEmpty:Show()
    else
        if f.modelEmpty then f.modelEmpty:Hide() end
    end

    -- Enchant Summary
    local iconReady = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t"
    if totalEnchantable > 0 then
        if enchantedCount == totalEnchantable then
            f.enchantSummary:SetText(string.format("Enchants: |cff38D975%s Fully Enchanted (%d/%d slots)|r", iconReady, enchantedCount, totalEnchantable))
        else
            local missing = totalEnchantable - enchantedCount
            f.enchantSummary:SetText(string.format("Enchants: |cffFFD700%d/%d Enchanted|r  |cffFF6B6B(%d Missing)|r", enchantedCount, totalEnchantable, missing))
        end
    else
        if equippedSlotCount > 0 then
            f.enchantSummary:SetText("Enchants: |cff8892A0No enchantable items equipped|r")
        else
            f.enchantSummary:SetText("Enchants: |cff8892A0--|r")
        end
    end

    return gearData, itemCount, equippedSlotCount
end
