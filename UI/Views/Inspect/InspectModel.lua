-- ============================================================================
-- Guild Ledger: Forever - UI/Views/Inspect/InspectModel.lua
-- 3D Character DressUpModel, 360-Degree Mouse Drag Rotation & Mannequin Dresser
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

local InspectModal = GLF.UI.InspectModal or {}
GLF.UI.InspectModal = InspectModal

local EQUIPMENT_SLOTS = InspectModal.EQUIPMENT_SLOTS

local RACE_NAME_MAP = InspectModal.RACE_NAME_MAP or {
    ["HUMAN"] = "HUMAN", ["ORC"] = "ORC", ["DWARF"] = "DWARF", ["NIGHTELF"] = "NIGHTELF",
    ["SCOURGE"] = "UNDEAD", ["UNDEAD"] = "UNDEAD", ["TAUREN"] = "TAUREN", ["GNOME"] = "GNOME",
    ["TROLL"] = "TROLL", ["BLOODELF"] = "BLOODELF", ["DRAENEI"] = "DRAENEI", ["GOBLIN"] = "GOBLIN",
    ["WORGEN"] = "WORGEN", ["EMBER"] = "HUMAN", ["TORPE"] = "DWARF", ["EJELF"] = "NIGHTELF",
    ["ELOHOLT"] = "UNDEAD", ["GNOM"] = "GNOME", ["VERELF"] = "BLOODELF",
}

local RACE_GENDER_DISPLAY_IDS = InspectModal.RACE_GENDER_DISPLAY_IDS or {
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

function InspectModal:CreateModelView(modelCard, f)
    local model = CreateFrame("DressUpModel", nil, modelCard)
    model:SetPoint("TOPLEFT", modelCard, "TOPLEFT", 2, -2)
    model:SetPoint("BOTTOMRIGHT", modelCard, "BOTTOMRIGHT", -2, 22)
    model:SetAlpha(1.0)
    model:EnableMouse(true)
    f.model = model

    -- Interactive 360-Degree Rotation via Left-Click Drag
    model:SetScript("OnMouseDown", function(selfM, button)
        if button == "LeftButton" then
            selfM.isRotating = true
            selfM.prevX = GetCursorPosition()
        end
    end)
    model:SetScript("OnMouseUp", function(selfM, button)
        if button == "LeftButton" then
            selfM.isRotating = false
        end
    end)
    model:SetScript("OnUpdate", function(selfM)
        if selfM.isRotating then
            local curX = GetCursorPosition()
            local diff = (curX - (selfM.prevX or curX)) * 0.015
            selfM.prevX = curX
            local curFacing = selfM:GetFacing() or 0
            selfM:SetFacing(curFacing + diff)
        end
    end)

    local dragHint = modelCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dragHint:SetPoint("BOTTOM", modelCard, "BOTTOM", 0, 6)
    dragHint:SetText("|cff666666< Drag to Rotate >|r")
    f.dragHint = dragHint

    -- Button to toggle back from 3D Mannequin to 2D Armory Dossier
    local toggleTo2DBtn = Widgets:CreateButton(modelCard, "View 2D Armory <", 160, 20, function()
        InspectModal.prefer3DView = false
        if f.model then f.model:Hide() end
        if f.dragHint then f.dragHint:Hide() end
        if f.toggleTo2DBtn then f.toggleTo2DBtn:Hide() end
        if f.armoryCard then f.armoryCard:Show() end
    end)
    toggleTo2DBtn:SetPoint("BOTTOM", modelCard, "BOTTOM", 0, 4)
    toggleTo2DBtn:Hide()
    f.toggleTo2DBtn = toggleTo2DBtn
end

-- 3D Model DressUp Engine (Textured, Stable Mannequin - No White Ghosts or Flickering)
-- ============================================================================
InspectModal.lastDressedCharacter = nil
InspectModal.dressedSlots = {}

function InspectModal:UpdateModelDisplay(cleanName, targetUnit, charClass, charRace, charSex, gearData, equippedSlotCount, forceRebuild)
    local f = self.frame
    if not f or not f.model then return end

    if (equippedSlotCount or 0) == 0 and not targetUnit then
        f.model:ClearModel()
        f.model:Hide()
        if f.modelEmpty then
            f.modelEmpty:Show()
        end
        self.lastDressedCharacter = nil
        self.dressedSlots = {}
        return
    end

    f.model:Show()
    if f.modelEmpty then f.modelEmpty:Hide() end

    local charKey = tostring(cleanName) .. "_" .. tostring(targetUnit or "remote")

    -- If already dressed for this character, perform incremental TryOn for late-arriving item data
    -- WITHOUT clearing the model, resetting rotation, or wiping textures (eliminates twitching & disappearing weapons)
    if self.lastDressedCharacter == charKey and not forceRebuild then
        if f.model.TryOn and gearData then
            for _, sDef in ipairs(EQUIPMENT_SLOTS) do
                local link = gearData[sDef.id]
                if link and not self.dressedSlots[sDef.id] then
                    local ok = pcall(f.model.TryOn, f.model, link)
                    if ok then
                        self.dressedSlots[sDef.id] = true
                    else
                        local numId = tonumber(string.match(link, "item:(%d+)"))
                        if numId and pcall(f.model.TryOn, f.model, numId) then
                            self.dressedSlots[sDef.id] = true
                        end
                    end
                end
            end
        end
        return
    end

    self.lastDressedCharacter = charKey
    self.dressedSlots = {}

    local ok, err = pcall(function()
        f.model:ClearModel()

        if targetUnit and f.model.SetUnit then
            f.model:SetUnit(targetUnit)
        else
            -- Remote Character / Simulation: Use the player's textured character model as the mannequin
            if f.model.SetUnit then
                f.model:SetUnit("player")
            end
        end

        if f.model.Undress then
            pcall(f.model.Undress, f.model)
        end

        if f.model.TryOn and gearData then
            for _, sDef in ipairs(EQUIPMENT_SLOTS) do
                local link = gearData[sDef.id]
                if link then
                    local tryOk = pcall(f.model.TryOn, f.model, link)
                    if tryOk then
                        self.dressedSlots[sDef.id] = true
                    else
                        local numId = tonumber(string.match(link, "item:(%d+)"))
                        if numId and pcall(f.model.TryOn, f.model, numId) then
                            self.dressedSlots[sDef.id] = true
                        end
                    end
                end
            end
        end

        if f.model.SetPortraitZoom then pcall(f.model.SetPortraitZoom, f.model, 0) end
        if f.model.SetPosition then pcall(f.model.SetPosition, f.model, 0, 0, 0) end
        if f.model.SetRotation then pcall(f.model.SetRotation, f.model, 0.1) end
    end)

    if not ok then
        GLF:Debug("[InspectModel] UpdateModelDisplay error: " .. tostring(err))
    end
end

function InspectModal:TestModel(mode, arg)
    local f = self.frame
    if not f or not f.model then
        self:InspectCharacter(GLF:GetPlayerShortName())
    end
    f = self.frame
    if not f or not f.model then return end
    f:Show()
    f.model:Show()
    if f.modelEmpty then f.modelEmpty:Hide() end

    mode = string.lower(mode or "creature")
    local id = tonumber(arg) or 4262

    GLF:Print(string.format("|cff00E5FF[Model Test]|r Mode: |cffFFD700%s|r, Arg/ID: |cff38D975%s|r", mode, tostring(arg or id)))

    f.model:ClearModel()
    local ok = false
    if mode == "creature" or mode == "c" then
        ok = pcall(f.model.SetCreature, f.model, id)
    elseif mode == "display" or mode == "d" then
        ok = pcall(f.model.SetDisplayInfo, f.model, id)
    elseif mode == "unit" or mode == "u" then
        ok = pcall(f.model.SetUnit, f.model, tostring(arg or "player"))
    elseif mode == "model" or mode == "m" then
        ok = pcall(f.model.SetModel, f.model, tostring(arg))
    end

    local fileId = f.model.GetModelFileID and f.model:GetModelFileID() or "N/A"
    GLF:Print(string.format("|cff00E5FF[Model Test Result]|r Success: %s, FileID: %s", tostring(ok), tostring(fileId)))

    -- Undress and TryOn currently inspected gear
    if f.model.Undress then f.model:Undress() end
    if f.model.TryOn and self.currentGearData then
        for _, sDef in ipairs(EQUIPMENT_SLOTS) do
            local link = self.currentGearData[sDef.id]
            if link then
                pcall(f.model.TryOn, f.model, link)
            end
        end
    end
end
