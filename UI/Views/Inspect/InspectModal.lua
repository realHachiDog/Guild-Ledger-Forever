-- ============================================================================
-- Guild Ledger: Forever - UI/Views/Inspect/InspectModal.lua
-- Character Dossier Master Coordinator, Window Frame & Talent Tree Overlay
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

local InspectModal = GLF.UI.InspectModal or {}
GLF.UI.InspectModal = InspectModal
InspectModal.frame = InspectModal.frame or nil
InspectModal.slots = InspectModal.slots or {}
InspectModal.currentCharacter = nil
InspectModal.currentData = nil
InspectModal.activeArmoryTab = InspectModal.activeArmoryTab or 1

local function GetCachedInspectEntry(name)
    return InspectModal.GetCachedInspectEntry and InspectModal.GetCachedInspectEntry(name)
end

local function GetInspectedGearStore()
    return InspectModal.GetInspectedGearStore and InspectModal:GetInspectedGearStore()
end

local function ParseTalentData(talentStr, charClass)
    if not talentStr or talentStr == "" then return nil end
    local trees = {}
    local normClass = charClass and string.upper(charClass)
    local dbClass = normClass and GLF.TalentDB and GLF.TalentDB.Classes and GLF.TalentDB.Classes[normClass]
    local tIdx = 0

    for tabChunk in string.gmatch(talentStr, "([^;]+)") do
        tIdx = tIdx + 1
        local tabName, pointsStr, icon, spentRaw = string.match(tabChunk, "^([^=]+)=(%d+)=([^=]*)=(.*)$")
        if tabName then
            local grid = {}
            for r = 1, 7 do
                grid[r] = {}
                for c = 1, 4 do grid[r][c] = nil end
            end

            -- Pre-fill all authentic talents for this spec from GLF.TalentDB
            local dbSpec = dbClass and dbClass[tIdx]
            if dbSpec and dbSpec.talents then
                for tNodeId, tData in pairs(dbSpec.talents) do
                    local row, col = tData.row, tData.col
                    if row >= 1 and row <= 7 and col >= 1 and col <= 4 then
                        grid[row][col] = {
                            nodeID = tNodeId,
                            index = tNodeId,
                            spellID = tData.spellID,
                            name = tData.name,
                            icon = tData.icon,
                            rank = 0,
                            maxRank = tData.maxRank or 1,
                            row = row,
                            col = col,
                            treeIdx = tIdx,
                        }
                    end
                end
            end

            local tree = {
                name = (dbSpec and dbSpec.name) or tabName,
                points = tonumber(pointsStr) or 0,
                icon = tonumber(icon) or icon,
                talents = {},
                grid = grid,
            }
            if spentRaw and spentRaw ~= "" then
                for talToken in string.gmatch(spentRaw, "([^,]+)") do
                    local idx, rank, maxRank, row, col, talIcon, talName, spId = string.match(talToken, "^(%d+):(%d+):(%d+):(%d+):(%d+):([^:]*):([^:]*):?(%d*)$")
                    if not idx then
                        idx, rank, maxRank, row, col, talIcon, talName = string.match(talToken, "^(%d+):(%d+):(%d+):(%d+):(%d+):([^:]*):(.*)$")
                    end
                    if idx and rank then
                        local iconVal = tonumber(talIcon) or talIcon
                        local r = tonumber(row) or 1
                        local c = tonumber(col) or 1
                        if r < 1 then r = 1 end; if r > 7 then r = 7 end
                        if c < 1 then c = 1 end; if c > 4 then c = 4 end
                        local rk = tonumber(rank) or 0
                        local mx = tonumber(maxRank) or 1
                        local sid = tonumber(spId) or nil

                        local talObj = tree.grid[r] and tree.grid[r][c]
                        if not talObj then
                            talObj = {
                                index = tonumber(idx),
                                rank = rk,
                                maxRank = mx,
                                row = r,
                                col = c,
                                icon = iconVal,
                                name = talName,
                                spellID = sid,
                                treeIdx = tIdx,
                            }
                            if tree.grid[r] then tree.grid[r][c] = talObj end
                        else
                            talObj.rank = rk
                            if mx > 1 then talObj.maxRank = mx end
                            if sid and sid > 0 then talObj.spellID = sid end
                        end
                        if rk > 0 then
                            table.insert(tree.talents, talObj)
                        end
                    end
                end
            end
            table.insert(trees, tree)
        end
    end
    return (#trees > 0) and trees or nil
end

local function EncodeTalentData(trees)
    if not trees then return "" end
    local parts = {}
    for _, tr in ipairs(trees) do
        local spent = {}
        for _, tal in ipairs(tr.talents or {}) do
            local safeName = string.gsub(tal.name or "", "[;:=,]", "")
            local iconStr = tostring(tal.icon or "")
            table.insert(spent, string.format("%d:%d:%d:%d:%d:%s:%s:%s",
                tal.index or 0, tal.rank or 0, tal.maxRank or 1,
                tal.row or 1, tal.col or 1, iconStr, safeName, tostring(tal.spellID or 0)))
        end
        local safeTabName = string.gsub(tr.name or "", "[;:=,]", "")
        table.insert(parts, string.format("%s=%d=%s=%s", safeTabName, tr.points or 0, tostring(tr.icon or ""), table.concat(spent, ",")))
    end
    return table.concat(parts, ";")
end
InspectModal.EncodeTalentData = EncodeTalentData
InspectModal.ParseTalentData = ParseTalentData

local function ResolveTabInfo(tabIndex, isInspect)
    -- 1. Primary: GetTalentTabInfo (Authentic Classic/Forever Talent Tree API)
    if GetTalentTabInfo then
        local calls = {
            function() return GetTalentTabInfo(tabIndex) end,
            function() return GetTalentTabInfo(tabIndex, isInspect) end,
        }
        for _, fn in ipairs(calls) do
            local res = { pcall(fn) }
            if res[1] and res[2] ~= nil then
                local name = res[2]
                local icon = (type(res[3]) == "string") and res[3] or ""
                local points = tonumber(res[4]) or 0
                -- WotLK shift: (id, name, desc, icon, pointsSpent, bg)
                if type(name) == "number" and type(res[3]) == "string" then
                    name = res[3]
                    icon = (type(res[5]) == "string") and res[5] or ""
                    points = tonumber(res[6]) or 0
                end
                if type(name) == "string" and name ~= "" then
                    return name, icon, points
                end
            end
        end
    end

    -- 2. Fallback: GetSpecializationInfo
    if GetSpecializationInfo then
        local ok, sId, name, desc, icon, role, pStat, pts = pcall(GetSpecializationInfo, tabIndex, isInspect)
        if ok and name and type(name) == "string" and name ~= "" then
            return name, icon or "", tonumber(pts) or 0
        end
    end

    return "Tree " .. tabIndex, "", 0
end

local function ScanSpecTalents(tabIndex, isInspect)
    local talents = {}

    local count = 0
    if GetNumTalents then
        local ok, n = pcall(GetNumTalents, tabIndex)
        if (not ok or not n or n <= 0) and isInspect then
            ok, n = pcall(GetNumTalents, tabIndex, true)
        end
        if ok and type(n) == "number" and n > 0 then
            count = n
        end
    end
    if count <= 0 then count = 35 end

    if GetTalentInfo then
        for i = 1, count do
            local ok, a, b, c, d, e, f = pcall(GetTalentInfo, tabIndex, i)
            if (not ok or not a) and isInspect then
                ok, a, b, c, d, e, f = pcall(GetTalentInfo, tabIndex, i, true)
            end
            if ok and a and type(a) == "string" then
                local talName = a
                local talIcon = (type(b) == "string") and b or ""
                local talTier = tonumber(c) or 1
                local talCol = tonumber(d) or 1
                local talRank = tonumber(e) or 0
                local talMaxRank = tonumber(f) or 5

                if talRank > 0 then
                    table.insert(talents, {
                        index = i,
                        name = talName,
                        icon = talIcon,
                        tier = talTier,
                        col = talCol,
                        rank = talRank,
                        maxRank = talMaxRank,
                    })
                end
            end
        end
    end

    return talents
end

local CLASS_TALENT_METADATA = {
    ["WARLOCK"] = {
        [11629] = { name = "Affliction", icon = "Interface\\Icons\\Spell_Shadow_DeathCoil" },
        [11636] = { name = "Demonology", icon = "Interface\\Icons\\Spell_Shadow_Metamorphosis" },
        [11637] = { name = "Destruction", icon = "Interface\\Icons\\Spell_Shadow_RainOfFire" },
        order = { 11629, 11636, 11637 },
    },
    ["MAGE"] = {
        [11582] = { name = "Arcane", icon = "Interface\\Icons\\Spell_Holy_MagicalSentry" },
        [11594] = { name = "Fire", icon = "Interface\\Icons\\Spell_Fire_FireBolt02" },
        [11601] = { name = "Frost", icon = "Interface\\Icons\\Spell_Frost_FrostBolt02" },
        order = { 11582, 11594, 11601 },
    },
    ["DRUID"] = {
        [11328] = { name = "Balance", icon = "Interface\\Icons\\Spell_Nature_StarFall" },
        [11347] = { name = "Feral Combat", icon = "Interface\\Icons\\Ability_Racial_BearForm" },
        [11340] = { name = "Restoration", icon = "Interface\\Icons\\Spell_Nature_HealingTouch" },
        order = { 11328, 11347, 11340 },
    },
    ["HUNTER"] = {
        [11372] = { name = "Beast Mastery", icon = "Interface\\Icons\\Ability_Hunter_BeastTaming" },
        [11371] = { name = "Marksmanship", icon = "Interface\\Icons\\Ability_Marksmanship" },
        [11370] = { name = "Survival", icon = "Interface\\Icons\\Ability_Hunter_SwiftStrike" },
        order = { 11372, 11371, 11370 },
    },
    ["PALADIN"] = {
        [11486] = { name = "Holy", icon = "Interface\\Icons\\Spell_Holy_HolyBolt" },
        [11541] = { name = "Protection", icon = "Interface\\Icons\\Spell_Holy_DevotionAura" },
        [11559] = { name = "Retribution", icon = "Interface\\Icons\\Spell_Holy_AuraOfLight" },
        order = { 11486, 11541, 11559 },
    },
    ["PRIEST"] = {
        [11608] = { name = "Discipline", icon = "Interface\\Icons\\Spell_Holy_WordFortitude" },
        [11615] = { name = "Holy", icon = "Interface\\Icons\\Spell_Holy_GuardianSpirit" },
        [11622] = { name = "Shadow", icon = "Interface\\Icons\\Spell_Shadow_ShadowWordPain" },
        order = { 11608, 11615, 11622 },
    },
    ["ROGUE"] = {
        [11580] = { name = "Assassination", icon = "Interface\\Icons\\Ability_Rogue_Eviscerate" },
        [11573] = { name = "Combat", icon = "Interface\\Icons\\Ability_BackStab" },
        [11572] = { name = "Subtlety", icon = "Interface\\Icons\\Ability_Stealth" },
        order = { 11580, 11573, 11572 },
    },
    ["SHAMAN"] = {
        [11326] = { name = "Elemental", icon = "Interface\\Icons\\Spell_Nature_Lightning" },
        [11363] = { name = "Enhancement", icon = "Interface\\Icons\\Spell_Nature_LightningShield" },
        [11362] = { name = "Restoration", icon = "Interface\\Icons\\Spell_Nature_MagicImmunity" },
        order = { 11326, 11363, 11362 },
    },
    ["WARRIOR"] = {
        [11650] = { name = "Arms", icon = "Interface\\Icons\\Ability_Rogue_Eviscerate" },
        [11657] = { name = "Fury", icon = "Interface\\Icons\\Ability_Warrior_InnerRage" },
        [11670] = { name = "Protection", icon = "Interface\\Icons\\INV_Shield_06" },
        order = { 11650, 11657, 11670 },
    },
}

local function GetSpecIconForClassTree(charClass, treeIdx)
    local cls = string.upper(charClass or "WARRIOR")
    local meta = CLASS_TALENT_METADATA[cls]
    if meta and meta.order then
        local gid = meta.order[treeIdx]
        if gid and meta[gid] and meta[gid].icon then
            return meta[gid].icon
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end
InspectModal.GetSpecIconForClassTree = GetSpecIconForClassTree

local CLASS_TALENT_BG = {
    ["WARLOCK"] = { "WarlockCurses", "WarlockSummoning", "WarlockDestruction" },
    ["MAGE"] = { "MageArcane", "MageFire", "MageFrost" },
    ["WARRIOR"] = { "WarriorArms", "WarriorFury", "WarriorProtection" },
    ["ROGUE"] = { "RogueAssassination", "RogueCombat", "RogueSubtlety" },
    ["PRIEST"] = { "PriestDiscipline", "PriestHoly", "PriestShadow" },
    ["DRUID"] = { "DruidBalance", "DruidFeralCombat", "DruidRestoration" },
    ["HUNTER"] = { "HunterBeastMastery", "HunterMarksmanship", "HunterSurvival" },
    ["PALADIN"] = { "PaladinHoly", "PaladinProtection", "PaladinCombat" },
    ["SHAMAN"] = { "ShamanElementalCombat", "ShamanEnhancement", "ShamanRestoration" },
}

local function GetLiveUnitTalentData(unit)
    if not unit or not UnitExists(unit) then return nil end
    local isInspect = not UnitIsUnit(unit, "player")

    -- 1. Modern WoW Forever C_Traits Engine (For local player or loopback inspect)
    if not isInspect and C_ClassTalents and C_Traits then
        local okCfg, cfgID = pcall(C_ClassTalents.GetActiveConfigID)
        if okCfg and cfgID then
            local okInfo, cfgInfo = pcall(C_Traits.GetConfigInfo, cfgID)
            local treeID = okInfo and cfgInfo and cfgInfo.treeIDs and cfgInfo.treeIDs[1]
            if treeID and C_Traits.GetGroupDisplayInfoByTreeID then
                local okGroups, groups = pcall(C_Traits.GetGroupDisplayInfoByTreeID, treeID)
                if okGroups and groups and #groups > 0 then
                    local _, classFileName = UnitClass(unit)
                    local classMeta = CLASS_TALENT_METADATA[classFileName]
                    local dbClass = GLF.TalentDB and GLF.TalentDB.Classes and GLF.TalentDB.Classes[classFileName]
                    local trees = {}

                    for i, g in ipairs(groups) do
                        local gid = g.groupID or g.id or (classMeta and classMeta.order and classMeta.order[i])
                        local meta = classMeta and classMeta[gid]
                        local dbSpec = dbClass and dbClass[i]
                        local tName = (dbSpec and dbSpec.name) or (meta and meta.name) or g.name or ("Tree " .. i)
                        local tIcon = (meta and meta.icon) or g.icon or ""
                        local spent = 0

                        if C_Traits.GetGroupCurrencyInfo then
                            local okCur, curInfo = pcall(C_Traits.GetGroupCurrencyInfo, cfgID, { gid })
                            if okCur and curInfo and curInfo[1] and curInfo[1].currencyInfos and curInfo[1].currencyInfos[1] then
                                spent = curInfo[1].currencyInfos[1].spent or 0
                            end
                        end

                        local grid = {}
                        for gr = 1, 7 do
                            grid[gr] = {}
                            for gc = 1, 4 do grid[gr][gc] = nil end
                        end

                        -- Pre-populate all authentic talents for this spec from GLF.TalentDB
                        if dbSpec and dbSpec.talents then
                            for tNodeId, tData in pairs(dbSpec.talents) do
                                local row, col = tData.row, tData.col
                                if row >= 1 and row <= 7 and col >= 1 and col <= 4 then
                                    grid[row][col] = {
                                        nodeID = tNodeId,
                                        index = tNodeId,
                                        spellID = tData.spellID,
                                        name = tData.name,
                                        icon = tData.icon,
                                        rank = 0,
                                        maxRank = tData.maxRank or 1,
                                        row = row,
                                        col = col,
                                        treeIdx = i,
                                    }
                                end
                            end
                        end

                        table.insert(trees, {
                            name = tName,
                            points = spent,
                            icon = tIcon,
                            groupID = gid,
                            grid = grid,
                            talents = {},
                        })
                    end

                    -- Now overlay active player ranks from C_Traits
                    if C_Traits.GetTreeNodes and C_Traits.GetNodeInfo then
                        local okNodes, nodes = pcall(C_Traits.GetTreeNodes, treeID)
                        if okNodes and nodes and #nodes > 0 then
                            for _, nID in ipairs(nodes) do
                                local okN, nInfo = pcall(C_Traits.GetNodeInfo, cfgID, nID)
                                if okN and nInfo then
                                    local r = nInfo.activeRank or nInfo.currentRank or 0
                                    local maxR = nInfo.maxRanks or 5

                                    -- Check if node is mapped in TalentDB
                                    local dbNode = GLF.TalentDB and GLF.TalentDB.Nodes and GLF.TalentDB.Nodes[nID]
                                    if dbNode and dbNode[1] == classFileName then
                                        local treeIdx = dbNode[2]
                                        local row = dbNode[3]
                                        local col = dbNode[4]
                                        local dbMaxR = dbNode[5]
                                        local spellID = dbNode[6]
                                        local sName = dbNode[7]
                                        local sIcon = dbNode[8]

                                        local tr = trees[treeIdx]
                                        if tr and tr.grid and tr.grid[row] then
                                            local existing = tr.grid[row][col]
                                            if not existing then
                                                existing = {
                                                    nodeID = nID,
                                                    index = nID,
                                                    spellID = spellID,
                                                    name = sName,
                                                    icon = sIcon,
                                                    maxRank = maxR or dbMaxR or 1,
                                                    row = row,
                                                    col = col,
                                                    treeIdx = treeIdx,
                                                }
                                                tr.grid[row][col] = existing
                                            end
                                            existing.rank = r
                                            if maxR and maxR > 0 then existing.maxRank = maxR end
                                            if r > 0 then
                                                table.insert(tr.talents, existing)
                                            end
                                        end
                                    else
                                        -- Dynamic coordinate fallback
                                        local entryID = (nInfo.activeEntry and nInfo.activeEntry.entryID) or (nInfo.entryIDs and nInfo.entryIDs[1])
                                        local sName, sIcon, spellID = nil, nil, nil
                                        if entryID and C_Traits.GetEntryInfo then
                                            local okE, entryInfo = pcall(C_Traits.GetEntryInfo, cfgID, entryID)
                                            if okE and entryInfo and entryInfo.definitionID and C_Traits.GetDefinitionInfo then
                                                local okD, defInfo = pcall(C_Traits.GetDefinitionInfo, entryInfo.definitionID)
                                                if okD and defInfo then
                                                    spellID = defInfo.spellID
                                                    sName = defInfo.overrideName
                                                    sIcon = defInfo.overrideIcon
                                                end
                                            end
                                        end

                                        if not sName and spellID then
                                            if C_Spell and C_Spell.GetSpellInfo then
                                                local okS, sObj = pcall(C_Spell.GetSpellInfo, spellID)
                                                if okS and sObj then
                                                    sName = sObj.name
                                                    sIcon = sIcon or sObj.iconID
                                                end
                                            elseif GetSpellInfo then
                                                local okS, name, _, icon = pcall(GetSpellInfo, spellID)
                                                if okS and name then
                                                    sName = name
                                                    sIcon = sIcon or icon
                                                end
                                            end
                                        end

                                        local posX = tonumber(nInfo.posX) or 0
                                        local posY = tonumber(nInfo.posY) or 0
                                        local treeIdx = 1
                                        if posX >= 3500 and posX < 8000 then treeIdx = 2 elseif posX >= 8000 then treeIdx = 3 end
                                        local baseX = (treeIdx == 1 and 420) or (treeIdx == 2 and 5020) or 9620
                                        local col = math.floor((posX - baseX) / 600) + 1
                                        local row = math.floor((posY - 2130) / 600) + 1
                                        if col >= 1 and col <= 4 and row >= 1 and row <= 7 then
                                            local tr = trees[treeIdx] or trees[1]
                                            local existing = tr.grid[row][col]
                                            if not existing then
                                                existing = {
                                                    nodeID = nID,
                                                    index = nID,
                                                    spellID = spellID,
                                                    name = sName or ("Talent " .. nID),
                                                    icon = sIcon or "",
                                                    rank = r,
                                                    maxRank = maxR,
                                                    row = row,
                                                    col = col,
                                                    treeIdx = treeIdx,
                                                }
                                                tr.grid[row][col] = existing
                                            else
                                                existing.rank = r
                                            end
                                            if r > 0 then table.insert(tr.talents, existing) end
                                        end
                                    end
                                end
                            end
                        end
                    end

                    if #trees > 0 then
                        return trees
                    end
                end
            end
        end
    end

    -- 2. Classic Fallback (GetTalentTabInfo / GetTalentInfo)
    local numTabs = 0
    if GetNumTalentTabs then
        local ok, n = pcall(GetNumTalentTabs)
        if (not ok or type(n) ~= "number" or n <= 0) and isInspect then
            ok, n = pcall(GetNumTalentTabs, true)
        end
        if ok and type(n) == "number" and n > 0 then
            numTabs = n
        end
    end
    if numTabs <= 0 then numTabs = 3 end

    local trees = {}
    for t = 1, numTabs do
        local tName, tIcon, tPoints = ResolveTabInfo(t, isInspect)
        local talents = ScanSpecTalents(t, isInspect)

        local calculatedPoints = 0
        for _, tal in ipairs(talents) do
            calculatedPoints = calculatedPoints + (tal.rank or 0)
        end

        if calculatedPoints > tPoints then
            tPoints = calculatedPoints
        end

        table.insert(trees, {
            name = tName,
            points = tPoints,
            icon = tIcon,
            talents = talents,
        })
    end

    return (#trees > 0) and trees or nil
end
InspectModal.GetLiveUnitTalentData = GetLiveUnitTalentData

InspectModal.currentTalents = nil

function InspectModal:ToggleTalentView()
    local f = self.frame
    if not f then return end
    if f.talentPanel and f.talentPanel:IsShown() then
        f.talentPanel:Hide()
        f:SetSize(660, 530)
        f.centerCard:Show()
        for _, slot in pairs(self.slots or {}) do slot:Show() end
        f.talentsBtn:SetText("Talents")
    else
        f:SetSize(870, 560)
        f.centerCard:Hide()
        for _, slot in pairs(self.slots or {}) do slot:Hide() end
        f.talentPanel:Show()
        f.talentsBtn:SetText("View Gear")
        self:RenderTalentPanel()
    end
end

function InspectModal:RenderTalentPanel()
    local f = self.frame
    if not f or not f.talentPanel or not f.talentPanel:IsShown() then return end

    local trees = self.currentTalents
    if not trees or #trees == 0 then
        if f.emptyTalentText then
            f.emptyTalentText:SetText("|cff8892A0No talent data available for this character yet.\n(Connecting via Guild Sync or live inspect...)|r")
            f.emptyTalentText:Show()
        end
        return
    end

    if f.emptyTalentText then f.emptyTalentText:Hide() end

    -- Initialize the 3 Side-by-Side Tree Column Frames once
    if not f.treePanels then
        f.treePanels = {}
        local colWidth = 268
        local colHeight = 442
        local startX = 5
        local spacingX = 14

        local treeColors = {
            { 0.03, 0.02, 0.05, 0.95 }, -- Tree 1: Dark Violet / Shadow base
            { 0.02, 0.04, 0.03, 0.95 }, -- Tree 2: Fel Green base
            { 0.04, 0.02, 0.02, 0.95 }, -- Tree 3: Fire Amber base
        }

        for t = 1, 3 do
            local panel = CreateFrame("Frame", nil, f.talentPanel)
            panel:SetSize(colWidth, colHeight)
            panel:SetPoint("TOPLEFT", f.talentPanel, "TOPLEFT", startX + (t - 1) * (colWidth + spacingX), -6)
            Theme:ApplyPanelStyle(panel, treeColors[t] or Theme.bgCard, Theme.borderSubtle)

            -- 4-quadrant Blizzard authentic talent tree artwork
            -- Sub-layer 1 on BACKGROUND is ABOVE panel._glfBg (sub-layer 0) so the art is bright and vibrant!
            local artW = colWidth - 4
            local artH = colHeight - 48
            local leftW = math.floor(artW * (256 / 320))
            local topH = math.floor(artH * (256 / 384))

            local bgTL = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
            bgTL:SetSize(leftW, topH)
            bgTL:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -44)
            bgTL:SetAlpha(0.78)
            panel.bgTopLeft = bgTL

            local bgTR = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
            bgTR:SetSize(artW - leftW, topH)
            bgTR:SetPoint("TOPLEFT", bgTL, "TOPRIGHT", 0, 0)
            bgTR:SetAlpha(0.78)
            panel.bgTopRight = bgTR

            local bgBL = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
            bgBL:SetSize(leftW, artH - topH)
            bgBL:SetPoint("TOPLEFT", bgTL, "BOTTOMLEFT", 0, 0)
            bgBL:SetAlpha(0.78)
            panel.bgBottomLeft = bgBL

            local bgBR = panel:CreateTexture(nil, "BACKGROUND", nil, 1)
            bgBR:SetSize(artW - leftW, artH - topH)
            bgBR:SetPoint("TOPLEFT", bgTL, "BOTTOMRIGHT", 0, 0)
            bgBR:SetAlpha(0.78)
            panel.bgBottomRight = bgBR

            -- Header Bar (FrameLevel + 5 so its cyan border is never clipped or occluded)
            local hdr = CreateFrame("Frame", nil, panel)
            hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -4)
            hdr:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4, -4)
            hdr:SetHeight(38)
            hdr:SetFrameLevel(panel:GetFrameLevel() + 5)
            Theme:ApplyPanelStyle(hdr, { 0.06, 0.08, 0.12, 0.95 }, Theme.borderCyan)

            local iconBox = CreateFrame("Frame", nil, hdr)
            iconBox:SetSize(28, 28)
            iconBox:SetPoint("LEFT", hdr, "LEFT", 6, 0)
            Theme:ApplyPanelStyle(iconBox, Theme.bgInput, Theme.borderSubtle)

            local specIcon = iconBox:CreateTexture(nil, "ARTWORK")
            specIcon:SetPoint("TOPLEFT", iconBox, "TOPLEFT", 1, -1)
            specIcon:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -1, 1)
            panel.specIcon = specIcon

            local titleText = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
            titleText:SetPoint("LEFT", iconBox, "RIGHT", 8, 0)
            panel.titleText = titleText

            local pointsBadge = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            pointsBadge:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)
            panel.pointsBadge = pointsBadge

            -- Grid of 4 cols x 7 rows
            panel.buttons = {}
            local btnSize = 36
            local btnSpacing = 10
            local gridStartX = math.floor((colWidth - (4 * btnSize + 3 * btnSpacing)) / 2)
            local gridStartY = -52

            for r = 1, 7 do
                panel.buttons[r] = {}
                for c = 1, 4 do
                    local btn = CreateFrame("Button", nil, panel)
                    btn:SetSize(btnSize, btnSize)
                    btn:SetPoint("TOPLEFT", panel, "TOPLEFT", gridStartX + (c - 1) * (btnSize + btnSpacing), gridStartY - (r - 1) * (btnSize + btnSpacing))
                    btn:SetFrameLevel(panel:GetFrameLevel() + 2)

                    local bIcon = btn:CreateTexture(nil, "ARTWORK")
                    bIcon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
                    bIcon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
                    btn.icon = bIcon

                    local bTop = btn:CreateTexture(nil, "OVERLAY"); bTop:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0); bTop:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0); bTop:SetHeight(2)
                    local bBot = btn:CreateTexture(nil, "OVERLAY"); bBot:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0); bBot:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0); bBot:SetHeight(2)
                    local bLft = btn:CreateTexture(nil, "OVERLAY"); bLft:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0); bLft:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0); bLft:SetWidth(2)
                    local bRgt = btn:CreateTexture(nil, "OVERLAY"); bRgt:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0); bRgt:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0); bRgt:SetWidth(2)
                    btn.borders = { bTop, bBot, bLft, bRgt }
                    btn.SetBorderColor = function(sB, cr, cg, cb, ca)
                        for _, bo in ipairs(sB.borders) do bo:SetColorTexture(cr, cg, cb, ca or 1) end
                    end

                    -- Rank Pill at Bottom Right
                    local pill = CreateFrame("Frame", nil, btn)
                    pill:SetSize(22, 13)
                    pill:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
                    Theme:ApplyPanelStyle(pill, { 0, 0, 0, 0.85 }, Theme.borderSubtle)

                    local rankText = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    rankText:SetPoint("CENTER", pill, "CENTER", 0, 0)
                    btn.rankText = rankText
                    btn.pill = pill

                    panel.buttons[r][c] = btn
                end
            end

            f.treePanels[t] = panel
        end
    end

    -- Update 3 Tree Columns with actual tree points and grid buttons
    local totalSpent = 0
    local ratio = {}
    for t = 1, 3 do
        local tr = trees[t]
        local panel = f.treePanels[t]
        if tr and panel then
            local rankSum = 0
            if tr.talents then
                for _, talObj in ipairs(tr.talents) do
                    rankSum = rankSum + (talObj.rank or 0)
                end
            end
            local pts = (rankSum > 0) and rankSum or (tr.points or 0)
            tr.points = pts

            totalSpent = totalSpent + pts
            table.insert(ratio, tostring(pts))

            panel.titleText:SetText("|cffFFD700" .. (tr.name or ("Tree " .. t)) .. "|r")
            panel.pointsBadge:SetText(string.format("|cff38D975%d pts|r", pts))

            local treeIcon = (tr.icon and tr.icon ~= "") and tr.icon or GetSpecIconForClassTree(InspectModal.currentCharacterClass, t)
            if treeIcon and treeIcon ~= "" then
                panel.specIcon:SetTexture(treeIcon)
                panel.specIcon:Show()
            else
                panel.specIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            end

            -- Update authentic Blizzard talent tree background artwork
            local cClass = InspectModal.currentCharacterClass or "WARLOCK"
            local bgList = CLASS_TALENT_BG[cClass] or CLASS_TALENT_BG["WARLOCK"]
            local bgName = bgList and bgList[t]
            if bgName and panel.bgTopLeft then
                panel.bgTopLeft:SetTexture("Interface\\TalentFrame\\" .. bgName .. "-TopLeft")
                panel.bgTopRight:SetTexture("Interface\\TalentFrame\\" .. bgName .. "-TopRight")
                panel.bgBottomLeft:SetTexture("Interface\\TalentFrame\\" .. bgName .. "-BottomLeft")
                panel.bgBottomRight:SetTexture("Interface\\TalentFrame\\" .. bgName .. "-BottomRight")
            end

            for r = 1, 7 do
                for c = 1, 4 do
                    local btn = panel.buttons[r][c]
                    local tal = tr.grid and tr.grid[r] and tr.grid[r][c]
                    if tal then
                        local iconTex = nil
                        if tal.icon and tal.icon ~= "" and tal.icon ~= "nil" then
                            if not string.find(tal.icon, "[/\\]") then
                                iconTex = "Interface\\Icons\\" .. tal.icon
                            else
                                iconTex = tal.icon
                            end
                        end

                        if not iconTex and tal.spellID and tal.spellID > 0 then
                            if C_Spell and C_Spell.GetSpellTexture then
                                local okT, tex = pcall(C_Spell.GetSpellTexture, tal.spellID)
                                if okT and tex then iconTex = tex end
                            elseif GetSpellTexture then
                                local okT, tex = pcall(GetSpellTexture, tal.spellID)
                                if okT and tex then iconTex = tex end
                            end
                        end

                        btn.icon:SetTexture(iconTex or "Interface\\Icons\\INV_Misc_QuestionMark")
                        if tal.rank and tal.rank > 0 then
                            btn.icon:SetDesaturated(false)
                            btn.icon:SetVertexColor(1, 1, 1, 1)
                            btn:SetBorderColor(1, 0.82, 0.2, 1) -- Gold border
                            btn.rankText:SetText(string.format("|cff38D975%d/%d|r", tal.rank, tal.maxRank or 5))
                            btn.pill:Show()
                        else
                            btn.icon:SetDesaturated(true)
                            btn.icon:SetVertexColor(0.55, 0.55, 0.55, 0.9)
                            btn:SetBorderColor(0.24, 0.26, 0.32, 0.8)
                            btn.pill:Hide()
                        end

                        btn:SetScript("OnEnter", function(b)
                            b:SetBorderColor(1, 0.9, 0.3, 1)
                            GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                            local shown = false
                            if tal.spellID and GameTooltip.SetSpellByID then
                                shown = pcall(GameTooltip.SetSpellByID, GameTooltip, tal.spellID)
                            end
                            if not shown then
                                GameTooltip:AddLine(tal.name or "Talent", 1, 0.85, 0)
                                GameTooltip:AddLine(string.format("Rank %d / %d", tal.rank or 0, tal.maxRank or 1), 0.2, 0.9, 0.4)
                                GameTooltip:AddLine(string.format("%s Tree - Row %d, Col %d", tr.name, r, c), 0.6, 0.6, 0.6)
                            end
                            GameTooltip:Show()
                        end)
                        btn:SetScript("OnLeave", function(b)
                            if tal.rank and tal.rank > 0 then
                                b:SetBorderColor(1, 0.82, 0.2, 1)
                            else
                                b:SetBorderColor(0.24, 0.26, 0.32, 0.8)
                            end
                            GameTooltip:Hide()
                        end)

                        btn:Show()
                    else
                        btn:Hide()
                    end
                end
            end
            panel:Show()
        elseif panel then
            panel:Hide()
        end
    end

    -- Update bottom footer overview text
    if f.tFooterText then
        local mainSpec = (trees[1] and trees[1].points >= (trees[2] and trees[2].points or 0) and trees[1].points >= (trees[3] and trees[3].points or 0)) and trees[1].name
            or (trees[2] and trees[2].points >= (trees[3] and trees[3].points or 0)) and trees[2].name
            or (trees[3] and trees[3].name) or "Talents"
        f.tFooterText:SetText(string.format("Spec: |cffFFD700%s|r |cff66CCFF(%s)|r   -   Total Points Spent: |cff38D975%d|r", mainSpec, table.concat(ratio, "/"), totalSpent))
    end
end

function InspectModal:GetOrCreateFrame()
    if self.frame then return self.frame end

    local f = CreateFrame("Frame", "GuildLedgerInspectModalFrame", UIParent)
    f:SetSize(660, 530)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    Theme:ApplyPanelStyle(f, Theme.bgMain, Theme.borderGold)
    tinsert(UISpecialFrames, "GuildLedgerInspectModalFrame")
    f:SetScript("OnHide", function()
        InspectModal.lastDressedCharacter = nil
        InspectModal.dressedSlots = {}
        InspectModal.prefer3DView = false
        if f.model then
            f.model.isRotating = false
        end
    end)
    self.frame = f

    -- Top Header
    local hdr = CreateFrame("Frame", nil, f)
    hdr:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    hdr:SetHeight(50)
    Theme:ApplyPanelStyle(hdr, { 0.08, 0.10, 0.15, 0.98 }, Theme.borderCyan)

    local portrait = hdr:CreateTexture(nil, "OVERLAY")
    portrait:SetSize(36, 36)
    portrait:SetPoint("LEFT", hdr, "LEFT", 10, 0)
    portrait:SetTexture("Interface\\Icons\\inv_misc_summerfest_brazierblue")
    f.portrait = portrait

    local charTitle = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    charTitle:SetPoint("TOPLEFT", portrait, "TOPRIGHT", 10, -1)
    charTitle:SetText("Character Dossier")
    f.charTitle = charTitle

    local charSub = hdr:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    charSub:SetPoint("TOPLEFT", charTitle, "BOTTOMLEFT", 0, -4)
    charSub:SetText("Equipment, iLvl, attunements & raid lockout status")
    f.charSub = charSub

    local closeBtn = Widgets:CreateButton(hdr, "X", 26, 22, function() f:Hide() end)
    closeBtn:SetPoint("RIGHT", hdr, "RIGHT", -10, 0)

    -- Whisper Button in header
    local whisperBtn = Widgets:CreateButton(hdr, "Whisper", 72, 22, function()
        if InspectModal.currentCharacter then
            ChatFrame_OpenChat("/w " .. InspectModal.currentCharacter .. " ")
        end
    end)
    whisperBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    f.whisperBtn = whisperBtn

    -- Invite Button in header
    local invBtn = Widgets:CreateButton(hdr, "Invite", 64, 22, function()
        if InspectModal.currentCharacter and GLF.Compat and GLF.Compat.InviteUnit then
            GLF.Compat.InviteUnit(InspectModal.currentCharacter)
        end
    end)
    invBtn:SetPoint("RIGHT", whisperBtn, "LEFT", -6, 0)
    f.invBtn = invBtn

    -- Talents Button in header
    local talentsBtn = Widgets:CreateButton(hdr, "Talents", 72, 22, function()
        InspectModal:ToggleTalentView()
    end)
    talentsBtn:SetPoint("RIGHT", invBtn, "LEFT", -6, 0)
    f.talentsBtn = talentsBtn

    -- Ensure title and subtitle stop before header action buttons (prevent overlap)
    charTitle:SetPoint("RIGHT", talentsBtn, "LEFT", -10, 0)
    charTitle:SetJustifyH("LEFT")
    charSub:SetPoint("RIGHT", talentsBtn, "LEFT", -10, 0)
    charSub:SetJustifyH("LEFT")

    -- ========================================================================
    -- Center Area: 3D Model Pedestal (Left) & Stats Dossier Card (Right)
    -- ========================================================================
    local centerCard = CreateFrame("Frame", nil, f)
    centerCard:SetPoint("TOPLEFT", f, "TOPLEFT", 68, -56)
    centerCard:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -68, 66)
    Theme:ApplyPanelStyle(centerCard, { 0.05, 0.07, 0.11, 0.90 }, Theme.borderSubtle)
    f.centerCard = centerCard

    -- 1. Left Half: 3D Model Pedestal Frame (Width: 250)
    local modelCard = CreateFrame("Frame", nil, centerCard)
    modelCard:SetPoint("TOPLEFT", centerCard, "TOPLEFT", 6, -6)
    modelCard:SetPoint("BOTTOMLEFT", centerCard, "BOTTOMLEFT", 6, 6)
    modelCard:SetWidth(250)
    Theme:ApplyPanelStyle(modelCard, { 0.03, 0.04, 0.07, 0.95 }, Theme.borderSubtle)
    f.modelCard = modelCard

    -- Initialize 3D Mannequin & 2D Armory Card
    self:CreateModelView(modelCard, f)
    self:CreateArmoryCard(modelCard, f)

    local modelEmpty = modelCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    modelEmpty:SetPoint("CENTER", modelCard, "CENTER", 0, 0)
    modelEmpty:SetJustifyH("CENTER")
    modelEmpty:SetText("|cff8892A0Requesting Character Gear...\n(Connecting via Guild Sync)|r")
    modelEmpty:Hide()
    f.modelEmpty = modelEmpty

    -- 2. Right Half: Dedicated Stat Dossier Pane
    local dossierPane = CreateFrame("Frame", nil, centerCard)
    dossierPane:SetPoint("TOPLEFT", modelCard, "TOPRIGHT", 8, 0)
    dossierPane:SetPoint("BOTTOMRIGHT", centerCard, "BOTTOMRIGHT", -6, 6)
    f.dossierPane = dossierPane

    -- Average iLvl Card (Top Right)
    local ilvlBanner = CreateFrame("Frame", nil, dossierPane)
    ilvlBanner:SetPoint("TOPLEFT", dossierPane, "TOPLEFT", 0, 0)
    ilvlBanner:SetPoint("TOPRIGHT", dossierPane, "TOPRIGHT", 0, 0)
    ilvlBanner:SetHeight(50)
    Theme:ApplyPanelStyle(ilvlBanner, { 0.06, 0.08, 0.12, 0.90 }, Theme.borderGold)

    local ilvlLabel = ilvlBanner:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ilvlLabel:SetPoint("TOPLEFT", ilvlBanner, "TOPLEFT", 10, -6)
    ilvlLabel:SetText("AVERAGE ITEM LEVEL")

    local ilvlValue = ilvlBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    ilvlValue:SetPoint("TOPLEFT", ilvlLabel, "BOTTOMLEFT", 0, -2)
    ilvlValue:SetText("|cffFFD700--.-|r")
    f.ilvlValue = ilvlValue

    -- GearScore / TacoTip Box (Middle Right)
    local gsBanner = CreateFrame("Frame", nil, dossierPane)
    gsBanner:SetPoint("TOPLEFT", ilvlBanner, "BOTTOMLEFT", 0, -6)
    gsBanner:SetPoint("TOPRIGHT", dossierPane, "TOPRIGHT", 0, 0)
    gsBanner:SetHeight(50)
    Theme:ApplyPanelStyle(gsBanner, { 0.06, 0.08, 0.12, 0.90 }, Theme.borderCyan)

    local gsLabel = gsBanner:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    gsLabel:SetPoint("TOPLEFT", gsBanner, "TOPLEFT", 10, -6)
    gsLabel:SetText("GEARSCORE")

    local gsValue = gsBanner:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    gsValue:SetPoint("TOPLEFT", gsLabel, "BOTTOMLEFT", 0, -2)
    gsValue:SetText("|cff66CCFF--|r")
    f.gsValue = gsValue

    -- Attunements & Readiness Card (Bottom Right)
    local dossierCard = CreateFrame("Frame", nil, dossierPane)
    dossierCard:SetPoint("TOPLEFT", gsBanner, "BOTTOMLEFT", 0, -6)
    dossierCard:SetPoint("BOTTOMRIGHT", dossierPane, "BOTTOMRIGHT", 0, 0)
    Theme:ApplyPanelStyle(dossierCard, { 0.06, 0.08, 0.12, 0.95 }, Theme.borderSubtle)
    f.dossierCard = dossierCard

    local dTitle = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    dTitle:SetPoint("TOPLEFT", dossierCard, "TOPLEFT", 10, -8)
    dTitle:SetText("|cffE5B842RAID ATTUNEMENTS & TALENTS|r")

    -- Talent Summary in Dossier
    local talentSummary = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    talentSummary:SetPoint("TOPLEFT", dTitle, "BOTTOMLEFT", 0, -5)
    talentSummary:SetPoint("RIGHT", dossierCard, "RIGHT", -10, 0)
    talentSummary:SetJustifyH("LEFT")
    f.talentSummary = talentSummary

    local talentTreesLine = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    talentTreesLine:SetPoint("TOPLEFT", talentSummary, "BOTTOMLEFT", 0, -3)
    talentTreesLine:SetPoint("RIGHT", dossierCard, "RIGHT", -10, 0)
    talentTreesLine:SetJustifyH("LEFT")
    f.talentTreesLine = talentTreesLine

    -- Attunement Badges
    local attunementsText = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    attunementsText:SetPoint("TOPLEFT", talentTreesLine, "BOTTOMLEFT", 0, -6)
    attunementsText:SetPoint("RIGHT", dossierCard, "RIGHT", -10, 0)
    attunementsText:SetJustifyH("LEFT")
    attunementsText:SetWordWrap(true)
    f.attunementsText = attunementsText

    -- Enchant Summary
    local enchantSummary = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    enchantSummary:SetPoint("TOPLEFT", attunementsText, "BOTTOMLEFT", 0, -8)
    enchantSummary:SetPoint("RIGHT", dossierCard, "RIGHT", -10, 0)
    enchantSummary:SetJustifyH("LEFT")
    enchantSummary:SetWordWrap(true)
    f.enchantSummary = enchantSummary

    -- Lockouts Summary
    local lockoutsTitle = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    lockoutsTitle:SetPoint("TOPLEFT", enchantSummary, "BOTTOMLEFT", 0, -8)
    lockoutsTitle:SetText("|cff66CCFFActive Lockouts:|r")

    local lockoutsText = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lockoutsText:SetPoint("TOPLEFT", lockoutsTitle, "BOTTOMLEFT", 0, -3)
    lockoutsText:SetPoint("RIGHT", dossierCard, "RIGHT", -10, 0)
    lockoutsText:SetJustifyH("LEFT")
    lockoutsText:SetWordWrap(true)
    f.lockoutsText = lockoutsText

    -- Readiness & Durability text (confined neatly inside dossierCard)
    local readinessText = dossierCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    readinessText:SetPoint("BOTTOMLEFT", dossierCard, "BOTTOMLEFT", 10, 8)
    readinessText:SetPoint("RIGHT", dossierCard, "RIGHT", -10, 0)
    readinessText:SetJustifyH("LEFT")
    readinessText:SetWordWrap(true)
    f.readinessText = readinessText

    -- ========================================================================
    -- Talent Tree Overlay Panel (Toggled via "Talents" Button) - 3 Columns Side-by-Side
    -- ========================================================================
    local talentPanel = CreateFrame("Frame", nil, f)
    talentPanel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -54)
    talentPanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    Theme:ApplyPanelStyle(talentPanel, { 0.03, 0.04, 0.07, 0.98 }, { 0, 0, 0, 0 })
    talentPanel:Hide()
    f.talentPanel = talentPanel

    local emptyTalentText = talentPanel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTalentText:SetPoint("CENTER", talentPanel, "CENTER", 0, 0)
    emptyTalentText:SetText("|cff8892A0No talent data available for this character yet.\n(Connecting via Guild Sync or live inspect...)|r")
    emptyTalentText:Hide()
    f.emptyTalentText = emptyTalentText

    -- Bottom summary footer (perfectly flush with the 3 talent trees at startX = 5, endX = 837)
    local tFooter = CreateFrame("Frame", nil, talentPanel)
    tFooter:SetPoint("BOTTOMLEFT", talentPanel, "BOTTOMLEFT", 5, 8)
    tFooter:SetPoint("BOTTOMRIGHT", talentPanel, "BOTTOMRIGHT", -5, 8)
    tFooter:SetHeight(32)
    Theme:ApplyPanelStyle(tFooter, { 0.05, 0.07, 0.11, 0.95 }, Theme.borderSubtle)
    f.tFooter = tFooter

    local tFooterText = tFooter:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    tFooterText:SetPoint("LEFT", tFooter, "LEFT", 12, 0)
    tFooterText:SetText("Specialization Overview")
    f.tFooterText = tFooterText

    local tBackBtn = Widgets:CreateButton(tFooter, "Back to Gear & Model", 170, 24, function()
        InspectModal:ToggleTalentView()
    end)
    tBackBtn:SetPoint("RIGHT", tFooter, "RIGHT", -6, 0)

    -- Build 19 Paperdoll Equipment Slots
    self:CreateEquipmentSlots(f)

    if Theme and Theme.ApplyFontToHierarchy then
        Theme:ApplyFontToHierarchy(f)
    end

    return f
end

-- ============================================================================
-- Open & Render Inspect Modal
-- ============================================================================
function InspectModal:InspectCharacter(targetUnitOrName, forceWireLoading, isSyncUpdate)
    local f = self:GetOrCreateFrame()
    local cleanName = GLF:ShortName(targetUnitOrName)
    self.currentCharacter = cleanName
    f:Show()

    local isLocalPlayer = GLF:IsSamePlayer(cleanName, GLF:GetPlayerShortName())
    local targetUnit = nil
    if not forceWireLoading then
        if isLocalPlayer then
            targetUnit = "player"
        elseif UnitExists("target") and GLF:IsSamePlayer(GLF:GetUnitFullName("target"), cleanName) then
            targetUnit = "target"
        elseif UnitExists("mouseover") and GLF:IsSamePlayer(GLF:GetUnitFullName("mouseover"), cleanName) then
            targetUnit = "mouseover"
        elseif IsInGroup() then
            if IsInRaid() then
                for i = 1, 40 do
                    local u = "raid" .. i
                    if UnitExists(u) and GLF:IsSamePlayer(GLF:GetUnitFullName(u), cleanName) then
                        targetUnit = u
                        break
                    end
                end
            else
                for i = 1, 4 do
                    local u = "party" .. i
                    if UnitExists(u) and GLF:IsSamePlayer(GLF:GetUnitFullName(u), cleanName) then
                        targetUnit = u
                        break
                    end
                end
            end
        end
    end

    -- If a live unit was found in party/raid/target, trigger client native inspection
    if targetUnit and not isLocalPlayer and NotifyInspect then
        pcall(NotifyInspect, targetUnit)
    end

    -- Header Info
    local rMap = GLF.GetAllGuildRosterMap and GLF:GetAllGuildRosterMap() or {}
    local r = rMap[cleanName]
    local cachedEntry = GetCachedInspectEntry(cleanName)
    local charClass = (targetUnit and select(2, UnitClass(targetUnit))) or (cachedEntry and cachedEntry.class) or (r and r.class) or "WARRIOR"
    charClass = string.upper(charClass)
    local charLevel = (targetUnit and UnitLevel(targetUnit)) or (cachedEntry and cachedEntry.level) or (r and r.level) or 60
    local charRank = (r and r.rank) or "Member"
    local charRace = (targetUnit and select(1, UnitRace(targetUnit))) or (cachedEntry and cachedEntry.race) or (r and r.race) or "Human"
    local charSex = (targetUnit and UnitSex(targetUnit)) or (cachedEntry and cachedEntry.sex) or 2
    self.currentCharacterClass = charClass
    self.currentCharacterRace = charRace
    self.currentCharacterSex = charSex
    self.currentUnit = targetUnit

    local updated = cachedEntry and cachedEntry.updatedAt
    local timeStr = "Live / Current"
    local nowTime = GetServerTime()
    if not nowTime or nowTime <= 0 then nowTime = time() end
    if updated and updated > 0 then
        local diff = nowTime - updated
        if diff < 60 then
            timeStr = "Just now"
        elseif diff < 3600 then
            timeStr = string.format("%d mins ago", math.floor(diff / 60))
        elseif diff < 86400 then
            timeStr = string.format("%d hours ago", math.floor(diff / 3600))
        else
            timeStr = string.format("%d days ago", math.floor(diff / 86400))
        end
    end

    local isStored = (not targetUnit and not (r and r.online) and cachedEntry)
    local statusStr = "|cff8892A0Offline / Stored|r"
    if targetUnit and UnitExists(targetUnit) then
        statusStr = "|cff38D975Live Target|r"
    elseif r and r.online then
        statusStr = string.format("|cff38D975Online|r |cff8892A0(%s)|r", timeStr)
    elseif cachedEntry then
        statusStr = string.format("|cff8892A0Offline / Stored (|r|cffCCCCCC%s|r|cff8892A0)|r", timeStr)
    end

    local titleSuffix = isStored and " |cff8892A0[Stored Profile]|r" or ""
    f.charTitle:SetText(Theme:ColorizeClass(cleanName, charClass) .. titleSuffix)
    f.charSub:SetText(string.format("Level %d %s %s   -   Guild Rank: |cffFFD700%s|r   -   Status: %s", charLevel, charRace, charClass, charRank, statusStr))

    -- Read & Process Talents (Live Unit or Cached P2P DB)
    local liveTrees = nil
    if targetUnit then
        local candidate = GetLiveUnitTalentData(targetUnit)
        if candidate and #candidate > 0 then
            local totalPoints = 0
            for _, tr in ipairs(candidate) do
                totalPoints = totalPoints + (tr.points or 0)
            end
            if totalPoints > 0 then
                liveTrees = candidate
            end
        end
    end
    local talentWire = (liveTrees and EncodeTalentData(liveTrees)) or (cachedEntry and cachedEntry.talents)
    local trees = liveTrees or ParseTalentData(talentWire, charClass)
    InspectModal.currentTalents = trees

    -- Render equipment, iLvl, enchant badges, model mannequin
    local gearData, itemCount, equippedSlotCount = self:RefreshEquipmentDisplay(forceWireLoading)

    -- Save to cache if we just scanned a live unit with valid gear
    if targetUnit and equippedSlotCount and equippedSlotCount > 0 then
        local store = GetInspectedGearStore()
        if store then
            store[cleanName] = {
                slots = gearData,
                talents = talentWire or "",
                updatedAt = nowTime,
                class = charClass,
                race = charRace,
                sex = charSex,
                level = charLevel,
            }
        end
    end

    -- If target is remote (or out of interact distance) and online, request P2P inspect data from peer
    if not isLocalPlayer and not isSyncUpdate then
        local isOnline = (r and r.online) or (targetUnit and UnitIsConnected(targetUnit)) or false
        local isNearby = targetUnit and UnitExists(targetUnit) and CheckInteractDistance and CheckInteractDistance(targetUnit, 1)
        local hasCachedGear = cachedEntry and cachedEntry.slots and next(cachedEntry.slots)
        local isStale = not cachedEntry or not cachedEntry.updatedAt or (nowTime - cachedEntry.updatedAt) > 30
        if isOnline and not isNearby and (not hasCachedGear or isStale or forceWireLoading) then
            self:RequestP2PInspect(cleanName)
        end
    end

    -- Talent Summary in Dossier
    if trees and #trees > 0 then
        local maxPoints = -1
        local mainSpec = trees[1].name
        local ratio = {}
        local iconParts = {}
        for _, tr in ipairs(trees) do
            local pts = tr.points or 0
            table.insert(ratio, tostring(pts))
            if pts > maxPoints then
                maxPoints = pts
                mainSpec = tr.name
            end
            local iconStr = (tr.icon and tr.icon ~= "") and ("|T" .. tr.icon .. ":14:14:0:0|t ") or ""
            table.insert(iconParts, string.format("%s%s: |cffFFD700%d|r", iconStr, tr.name, pts))
        end
        f.talentSummary:SetText(string.format("Spec: |cffFFD700%s|r |cff66CCFF(%s)|r", mainSpec, table.concat(ratio, "/")))
        f.talentTreesLine:SetText(table.concat(iconParts, "  "))
    else
        f.talentSummary:SetText("Spec: |cff8892A0No Talent Data (Inspect in Party/Sync)|r")
        f.talentTreesLine:SetText("|cff666666Click [Talents] above to view details|r")
    end

    if f.talentPanel and f.talentPanel:IsShown() then
        self:RenderTalentPanel()
    end

    -- Attunements & Dossier
    local gdb = GLF:GetGuildDB()
    local lockRec = gdb and gdb.raids and gdb.raids.memberLockouts and gdb.raids.memberLockouts[cleanName]

    local isOny = (lockRec and lockRec.onyxiaAttuned)
    if isLocalPlayer and GLF.Modules.LockoutScanner then
        isOny = GLF.Modules.LockoutScanner:CheckOnyxiaAttunement()
    end
    local iconReady = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12:0:0|t"
    local iconNotReady = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:12:12:0:0|t"
    local onyBadge = isOny and string.format("|cff38D975%s Onyxia Key|r", iconReady) or string.format("|cff8892A0%s No Onyxia Key|r", iconNotReady)
    local mcBadge = string.format("|cff38D975%s MC Attuned|r", iconReady)
    local bwlBadge = string.format("|cff38D975%s BWL Attuned|r", iconReady)
    local naxxBadge = "|cff8892A0[Pending]|r"
    f.attunementsText:SetText(string.format("MC: %s\nOnyxia: %s\nBWL: %s\nNaxx: %s", mcBadge, onyBadge, bwlBadge, naxxBadge))

    -- Lockouts
    local now = GetServerTime()
    local lockedList = {}
    if lockRec and lockRec.instances then
        for instName, instData in pairs(lockRec.instances) do
            local rem = (instData.resetAt or 0) - now
            if rem > 0 then
                local hours = math.floor(rem / 3600)
                table.insert(lockedList, string.format("|cffFF6B6B%s (%dh rem)|r", instName, hours))
            end
        end
    end

    if #lockedList > 0 then
        f.lockoutsText:SetText(table.concat(lockedList, "  |  "))
    else
        f.lockoutsText:SetText("|cff38D975Clean (No active raid lockouts - Eligible)|r")
    end

    -- Readiness & Durability (cleanly bound within dossier card)
    local dur = (lockRec and lockRec.durabilityPct) or 100
    local pots = (lockRec and (lockRec.healPots or 0) + (lockRec.manaPots or 0)) or 0
    local elix = (lockRec and lockRec.elixirs) or 0
    f.readinessText:SetText(string.format("Durability: |cffFFD700%d%%|r   -   Potions: |cff66CCFF%d|r   -   Elixirs: |cff66CCFF%d|r", dur, pots, elix))

    f:Show()
end

function GLF.UI:ShowInspectModal(unitOrName)
    InspectModal:InspectCharacter(unitOrName)
end

-- Refresh modal when native inspect data arrives from server (for party/raid/target inspect)
GLF:RegisterGameEvent("INSPECT_READY", function(_, guid)
    if InspectModal.frame and InspectModal.frame:IsShown() and InspectModal.currentCharacter then
        InspectModal:InspectCharacter(InspectModal.currentCharacter, false, true)
    end
end)

-- Live refresh when client receives item info data from game server (solves async item cache)
GLF:RegisterGameEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
    if InspectModal.frame and InspectModal.frame:IsShown() and InspectModal.currentCharacter then
        if not InspectModal._refreshPending then
            InspectModal._refreshPending = true
            if C_Timer and C_Timer.After then
                C_Timer.After(0.15, function()
                    InspectModal._refreshPending = false
                    if InspectModal.frame and InspectModal.frame:IsShown() and InspectModal.currentCharacter then
                        InspectModal:RefreshEquipmentDisplay()
                    end
                end)
            else
                InspectModal._refreshPending = false
                InspectModal:RefreshEquipmentDisplay()
            end
        end
    end
end)
