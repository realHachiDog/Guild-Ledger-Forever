-- ============================================================================
-- Guild Ledger: Forever - UI/Views/Inspect/InspectArmory.lua
-- 2D Armory Dossier, C-Menu Combat Stats & P2P Wire Network Sync (GLF2)
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets

local InspectModal = GLF.UI.InspectModal or {}
GLF.UI.InspectModal = InspectModal

local EQUIPMENT_SLOTS = InspectModal.EQUIPMENT_SLOTS

local function GetInspectedGearStore()
    return InspectModal.GetInspectedGearStore and InspectModal:GetInspectedGearStore()
end

local function GetCachedInspectEntry(name)
    return InspectModal.GetCachedInspectEntry and InspectModal.GetCachedInspectEntry(name)
end

local function GetPreloadScanner()
    return InspectModal.GetPreloadScanner and InspectModal.GetPreloadScanner()
end

local function ParseTalentData(talentStr, charClass)
    return InspectModal and InspectModal.ParseTalentData and InspectModal.ParseTalentData(talentStr, charClass)
end

local function GetSpecRole(charClass, mainSpecName)
    local cls = string.upper(charClass or "")
    local spec = string.upper(mainSpecName or "")
    if cls == "WARRIOR" then
        if spec == "PROTECTION" then return "TANK" else return "MELEE" end
    elseif cls == "PALADIN" then
        if spec == "HOLY" then return "HEALER"
        elseif spec == "PROTECTION" then return "TANK"
        else return "MELEE" end
    elseif cls == "DRUID" then
        if spec == "RESTORATION" then return "HEALER"
        elseif string.find(spec, "FERAL") or string.find(spec, "BEAR") then return "TANK"
        else return "RANGED" end
    elseif cls == "PRIEST" then
        if spec == "SHADOW" then return "RANGED" else return "HEALER" end
    elseif cls == "SHAMAN" then
        if spec == "RESTORATION" then return "HEALER"
        elseif spec == "ENHANCEMENT" then return "MELEE"
        else return "RANGED" end
    elseif cls == "ROGUE" then
        return "MELEE"
    elseif cls == "HUNTER" or cls == "MAGE" or cls == "WARLOCK" then
        return "RANGED"
    end
    return "DPS"
end

local function FormatStatNumber(val)
    if not val then return "0" end
    local n = math.floor(tonumber(val) or 0)
    local formatted = tostring(n)
    while true do
        local k
        formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return formatted
end

local CLASS_BASE_STATS = {
    ["ROGUE"]   = {
        hp = 3850, power = 100,  pType = 3, str = 110, agi = 285, sta = 230, int = 45,  spi = 55,  arm = 2450, ap = 780, sp = 0,   crit = 22.4,
        def = 300, dodge = 19.4, parry = 6.5, block = 0.0, rFire = 45, rNat = 20, rFrost = 15, rShad = 50, rArc = 10, rHoly = 0,
        mhMin = 135, mhMax = 252, mhSpd = 2.60, ohMin = 98, ohMax = 185, ohSpd = 1.80, rngMin = 75, rngMax = 140, rngSpd = 2.50,
        skills = "Daggers,300,300^Swords,300,300^Bows,300,300^Defense,300,300",
    },
    ["WARRIOR"] = {
        hp = 4650, power = 100,  pType = 1, str = 245, agi = 120, sta = 320, int = 35,  spi = 45,  arm = 5800, ap = 690, sp = 0,   crit = 18.2,
        def = 300, dodge = 7.2, parry = 8.6, block = 15.4, rFire = 55, rNat = 35, rFrost = 40, rShad = 30, rArc = 15, rHoly = 0,
        mhMin = 185, mhMax = 345, mhSpd = 3.60, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 85, rngMax = 160, rngSpd = 2.80,
        skills = "Two-Handed Swords,300,300^Axes,300,300^Shields,300,300^Defense,300,300",
    },
    ["WARLOCK"] = {
        hp = 3420, power = 4150, pType = 0, str = 55,  agi = 60,  sta = 210, int = 285, spi = 215, arm = 1120, ap = 110, sp = 310, crit = 12.8,
        def = 300, dodge = 3.5, parry = 0.0, block = 0.0, rFire = 60, rNat = 20, rFrost = 30, rShad = 85, rArc = 25, rHoly = 0,
        mhMin = 55, mhMax = 95, mhSpd = 2.00, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 68, rngMax = 126, rngSpd = 1.70,
        skills = "Wands,300,300^Staves,300,300^Daggers,300,300^Defense,300,300",
    },
    ["MAGE"]    = {
        hp = 2950, power = 4650, pType = 0, str = 40,  agi = 45,  sta = 180, int = 320, spi = 240, arm = 980,  ap = 85,  sp = 360, crit = 14.5,
        def = 300, dodge = 3.2, parry = 0.0, block = 0.0, rFire = 40, rNat = 25, rFrost = 75, rShad = 30, rArc = 65, rHoly = 0,
        mhMin = 48, mhMax = 85, mhSpd = 2.00, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 72, rngMax = 134, rngSpd = 1.60,
        skills = "Wands,300,300^Staves,300,300^Swords,300,300^Defense,300,300",
    },
    ["PRIEST"]  = {
        hp = 3100, power = 4800, pType = 0, str = 45,  agi = 50,  sta = 190, int = 305, spi = 290, arm = 1020, ap = 90,  sp = 340, crit = 11.2,
        def = 300, dodge = 3.4, parry = 0.0, block = 0.0, rFire = 30, rNat = 25, rFrost = 20, rShad = 70, rArc = 30, rHoly = 80,
        mhMin = 50, mhMax = 90, mhSpd = 2.10, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 65, rngMax = 120, rngSpd = 1.80,
        skills = "Wands,300,300^Maces,300,300^Staves,300,300^Defense,300,300",
    },
    ["HUNTER"]  = {
        hp = 3650, power = 3200, pType = 0, str = 85,  agi = 270, sta = 220, int = 140, spi = 110, arm = 2680, ap = 820, sp = 0,   crit = 21.0,
        def = 300, dodge = 14.2, parry = 5.8, block = 0.0, rFire = 35, rNat = 50, rFrost = 30, rShad = 25, rArc = 15, rHoly = 0,
        mhMin = 95, mhMax = 175, mhSpd = 2.40, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 155, rngMax = 290, rngSpd = 2.90,
        skills = "Bows,300,300^Guns,300,300^Crossbows,300,300^Defense,300,300",
    },
    ["PALADIN"] = {
        hp = 4100, power = 3800, pType = 0, str = 195, agi = 85,  sta = 260, int = 190, spi = 160, arm = 5200, ap = 520, sp = 180, crit = 14.0,
        def = 300, dodge = 6.2, parry = 7.5, block = 12.8, rFire = 40, rNat = 25, rFrost = 35, rShad = 50, rArc = 20, rHoly = 90,
        mhMin = 120, mhMax = 225, mhSpd = 2.70, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 0, rngMax = 0, rngSpd = 0,
        skills = "Two-Handed Maces,300,300^Swords,300,300^Shields,300,300^Defense,300,300",
    },
    ["DRUID"]   = {
        hp = 3750, power = 3950, pType = 0, str = 110, agi = 95,  sta = 230, int = 220, spi = 230, arm = 2150, ap = 340, sp = 210, crit = 13.5,
        def = 300, dodge = 8.5, parry = 0.0, block = 0.0, rFire = 30, rNat = 65, rFrost = 25, rShad = 35, rArc = 30, rHoly = 0,
        mhMin = 90, mhMax = 165, mhSpd = 2.50, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 0, rngMax = 0, rngSpd = 0,
        skills = "Staves,300,300^Maces,300,300^Unarmed,300,300^Defense,300,300",
    },
    ["SHAMAN"]  = {
        hp = 3700, power = 4050, pType = 0, str = 130, agi = 80,  sta = 240, int = 230, spi = 210, arm = 3100, ap = 390, sp = 220, crit = 13.8,
        def = 300, dodge = 7.4, parry = 5.2, block = 11.5, rFire = 50, rNat = 60, rFrost = 40, rShad = 30, rArc = 15, rHoly = 0,
        mhMin = 110, mhMax = 205, mhSpd = 2.60, ohMin = 0, ohMax = 0, ohSpd = 0, rngMin = 0, rngMax = 0, rngSpd = 0,
        skills = "One-Handed Maces,300,300^Axes,300,300^Shields,300,300^Defense,300,300",
    },
}

local function SafeNumber(val, default)
    if val == nil then return default or 0 end
    local ok, res = pcall(function() return val + 0 end)
    if ok and type(res) == "number" then
        return res
    end
    return default or 0
end

function InspectModal:ResolveCharacterStats(targetUnit, charClass, charLevel, cachedEntry)
    charClass = string.upper(charClass or "WARRIOR")
    charLevel = tonumber(charLevel) or 60

    local base = CLASS_BASE_STATS[charClass] or CLASS_BASE_STATS["WARRIOR"]
    local scale = (charLevel < 60) and math.max(0.15, charLevel / 60) or 1.0

    local s = {
        hp = math.floor(base.hp * scale),
        power = (base.pType == 1 or base.pType == 3) and base.power or math.floor(base.power * scale),
        pType = base.pType,
        str = math.floor(base.str * scale),
        agi = math.floor(base.agi * scale),
        sta = math.floor(base.sta * scale),
        int = math.floor(base.int * scale),
        spi = math.floor(base.spi * scale),
        arm = math.floor(base.arm * scale),
        ap = math.floor(base.ap * scale),
        sp = math.floor(base.sp * scale),
        crit = base.crit,
        def = math.floor((base.def or 300) * scale),
        dodge = base.dodge or 0.0,
        parry = base.parry or 0.0,
        block = base.block or 0.0,
        rFire = base.rFire or 0,
        rNat = base.rNat or 0,
        rFrost = base.rFrost or 0,
        rShad = base.rShad or 0,
        rArc = base.rArc or 0,
        rHoly = base.rHoly or 0,
        mhMin = math.floor((base.mhMin or 0) * scale),
        mhMax = math.floor((base.mhMax or 0) * scale),
        mhSpd = base.mhSpd or 2.0,
        ohMin = math.floor((base.ohMin or 0) * scale),
        ohMax = math.floor((base.ohMax or 0) * scale),
        ohSpd = base.ohSpd or 0,
        rngMin = math.floor((base.rngMin or 0) * scale),
        rngMax = math.floor((base.rngMax or 0) * scale),
        rngSpd = base.rngSpd or 0,
        skills = {},
    }
    if base.skills then
        for item in string.gmatch(base.skills, "([^%^]+)") do
            local name, r, m = string.match(item, "^([^,]+),(%d+),(%d+)$")
            if name then
                table.insert(s.skills, { name = name, rank = math.floor(tonumber(r) * scale), max = math.floor(tonumber(m) * scale) })
            end
        end
    end

    -- 1. Local Player Live Stats (Exact)
    if targetUnit == "player" then
        local okHp, hp = pcall(UnitHealthMax, "player")
        if okHp and SafeNumber(hp, 0) > 0 then s.hp = SafeNumber(hp) end

        local okPType, pType = pcall(UnitPowerType, "player")
        if okPType then s.pType = SafeNumber(pType, s.pType) end

        local okPower, power = pcall(UnitPowerMax, "player")
        if okPower and SafeNumber(power, 0) > 0 then s.power = SafeNumber(power) end

        s.str = SafeNumber(UnitStat("player", 1), s.str)
        s.agi = SafeNumber(UnitStat("player", 2), s.agi)
        s.sta = SafeNumber(UnitStat("player", 3), s.sta)
        s.int = SafeNumber(UnitStat("player", 4), s.int)
        s.spi = SafeNumber(UnitStat("player", 5), s.spi)

        local baseArm, effArm = UnitArmor("player")
        s.arm = SafeNumber(effArm or baseArm, s.arm)

        s.rHoly  = SafeNumber(select(2, UnitResistance("player", 1)), s.rHoly)
        s.rFire  = SafeNumber(select(2, UnitResistance("player", 2)), s.rFire)
        s.rNat   = SafeNumber(select(2, UnitResistance("player", 3)), s.rNat)
        s.rFrost = SafeNumber(select(2, UnitResistance("player", 4)), s.rFrost)
        s.rShad  = SafeNumber(select(2, UnitResistance("player", 5)), s.rShad)
        s.rArc   = SafeNumber(select(2, UnitResistance("player", 6)), s.rArc)

        local baseAP, posBuff, negBuff = UnitAttackPower("player")
        s.ap = SafeNumber((baseAP or 0) + (posBuff or 0) + (negBuff or 0), s.ap)
        s.crit = SafeNumber(GetCritChance and GetCritChance(), s.crit)
        s.sp = SafeNumber(GetSpellBonusDamage and GetSpellBonusDamage(2), s.sp)

        local baseDef, modDef = 0, 0
        if UnitDefense then
            local bD, mD = UnitDefense("player")
            baseDef = bD or 0
            modDef = mD or 0
        end
        s.def = SafeNumber(baseDef + modDef, s.def)
        s.dodge = SafeNumber(GetDodgeChance and GetDodgeChance(), s.dodge)
        s.parry = SafeNumber(GetParryChance and GetParryChance(), s.parry)
        s.block = SafeNumber(GetBlockChance and GetBlockChance(), s.block)

        local minDmg, maxDmg, minOffHandDmg, maxOffHandDmg = 0, 0, 0, 0
        if UnitDamage then
            minDmg, maxDmg, minOffHandDmg, maxOffHandDmg = UnitDamage("player")
        end
        local mainSpeed, offSpeed = 2.0, 0
        if UnitAttackSpeed then
            mainSpeed, offSpeed = UnitAttackSpeed("player")
        end
        s.mhMin = math.floor(SafeNumber(minDmg, 0))
        s.mhMax = math.ceil(SafeNumber(maxDmg, 0))
        s.mhSpd = tonumber(string.format("%.2f", SafeNumber(mainSpeed, 2.0))) or 2.0
        if offSpeed and offSpeed > 0 and minOffHandDmg and minOffHandDmg > 0 then
            s.ohMin = math.floor(SafeNumber(minOffHandDmg, 0))
            s.ohMax = math.ceil(SafeNumber(maxOffHandDmg, 0))
            s.ohSpd = tonumber(string.format("%.2f", SafeNumber(offSpeed, 2.0))) or 2.0
        else
            s.ohMin = 0
            s.ohMax = 0
            s.ohSpd = 0
        end

        local rangedSpeed, minRanged, maxRanged = 0, 0, 0
        if UnitRangedDamage then
            rangedSpeed, minRanged, maxRanged = UnitRangedDamage("player")
        end
        if rangedSpeed and rangedSpeed > 0 and minRanged and minRanged > 0 then
            s.rngMin = math.floor(SafeNumber(minRanged, 0))
            s.rngMax = math.ceil(SafeNumber(maxRanged, 0))
            s.rngSpd = tonumber(string.format("%.2f", SafeNumber(rangedSpeed, 2.0))) or 2.0
        else
            s.rngMin = 0
            s.rngMax = 0
            s.rngSpd = 0
        end

        local skillList = {}
        local inWeaponSection = false
        local numSkills = GetNumSkillLines and GetNumSkillLines() or 0
        for i = 1, numSkills do
            local skillName, isHeader, _, skillRank, _, _, skillMaxRank = GetSkillLineInfo(i)
            if isHeader then
                if string.find(string.lower(skillName or ""), "weapon") then
                    inWeaponSection = true
                else
                    inWeaponSection = false
                end
            elseif inWeaponSection and skillName then
                table.insert(skillList, { name = skillName, rank = skillRank or 0, max = skillMaxRank or 300 })
                if #skillList >= 3 then break end
            end
        end
        table.insert(skillList, 1, { name = "Defense", rank = math.floor(s.def), max = charLevel * 5 })
        s.skills = skillList
        return s
    end

    -- 2. Wire Data from P2P Sync Cache
    if cachedEntry and cachedEntry.stats and cachedEntry.stats ~= "" then
        local raw = cachedEntry.stats
        local p1, p2, p3, p4 = string.match(raw, "^([^;]+);?([^;]*);?([^;]*);?([^;]*)$")
        if p1 then
            local maxHp, maxPower, pType, s1, s2, s3, s4, s5, arm, ap, sp, crit = string.match(
                p1,
                "^(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):([%d%.]+)$"
            )
            if maxHp then
                s.hp = tonumber(maxHp)
                s.power = tonumber(maxPower)
                s.pType = tonumber(pType)
                s.str = tonumber(s1)
                s.agi = tonumber(s2)
                s.sta = tonumber(s3)
                s.int = tonumber(s4)
                s.spi = tonumber(s5)
                s.arm = tonumber(arm)
                s.ap = tonumber(ap)
                s.sp = tonumber(sp)
                s.crit = tonumber(crit)

                if p2 and p2 ~= "" then
                    local def, dodge, parry, block, rF, rN, rFr, rS, rA, rH = string.match(
                        p2,
                        "^([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):(%d+):(%d+):(%d+):(%d+):(%d+):?(%d*)$"
                    )
                    if def then
                        s.def = tonumber(def)
                        s.dodge = tonumber(dodge)
                        s.parry = tonumber(parry)
                        s.block = tonumber(block)
                        s.rFire = tonumber(rF)
                        s.rNat = tonumber(rN)
                        s.rFrost = tonumber(rFr)
                        s.rShad = tonumber(rS)
                        s.rArc = tonumber(rA)
                        s.rHoly = tonumber(rH) or 0
                    end
                end

                if p3 and p3 ~= "" then
                    local mhMin, mhMax, mhSpd, ohMin, ohMax, ohSpd, rngMin, rngMax, rngSpd = string.match(
                        p3,
                        "^([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+):([%d%.]+)$"
                    )
                    if mhMin then
                        s.mhMin = tonumber(mhMin)
                        s.mhMax = tonumber(mhMax)
                        s.mhSpd = tonumber(mhSpd)
                        s.ohMin = tonumber(ohMin)
                        s.ohMax = tonumber(ohMax)
                        s.ohSpd = tonumber(ohSpd)
                        s.rngMin = tonumber(rngMin)
                        s.rngMax = tonumber(rngMax)
                        s.rngSpd = tonumber(rngSpd)
                    end
                end

                if p4 and p4 ~= "" then
                    s.skills = {}
                    for item in string.gmatch(p4, "([^%^]+)") do
                        local name, r, m = string.match(item, "^([^,]+),(%d+),(%d+)$")
                        if name then
                            table.insert(s.skills, { name = name, rank = tonumber(r), max = tonumber(m) })
                        end
                    end
                end

                return s
            end
        end
    end

    -- 3. Realistic Class Baseline fallback
    return s
end

function InspectModal:CreateArmoryCard(modelCard, f)
    local armoryCard = CreateFrame("Frame", nil, modelCard)
    armoryCard:SetPoint("TOPLEFT", modelCard, "TOPLEFT", 0, 0)
    armoryCard:SetPoint("BOTTOMRIGHT", modelCard, "BOTTOMRIGHT", 0, 0)
    Theme:ApplyPanelStyle(armoryCard, { 0.04, 0.05, 0.07, 0.98 }, Theme.borderSubtle)
    armoryCard:Hide()
    f.armoryCard = armoryCard

    local crestBox = CreateFrame("Frame", nil, armoryCard)
    crestBox:SetSize(36, 36)
    crestBox:SetPoint("TOPLEFT", armoryCard, "TOPLEFT", 12, -8)
    Theme:ApplyPanelStyle(crestBox, Theme.bgCard, Theme.borderGold)

    local crestTex = crestBox:CreateTexture(nil, "ARTWORK")
    crestTex:SetPoint("TOPLEFT", crestBox, "TOPLEFT", 2, -2)
    crestTex:SetPoint("BOTTOMRIGHT", crestBox, "BOTTOMRIGHT", -2, 2)
    armoryCard.crestTex = crestTex

    local aRoleBadge = armoryCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    aRoleBadge:SetPoint("TOPLEFT", crestBox, "TOPRIGHT", 10, -1)
    armoryCard.roleBadge = aRoleBadge

    local aCardSub = armoryCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    aCardSub:SetPoint("BOTTOMLEFT", crestBox, "BOTTOMRIGHT", 10, 2)
    aCardSub:SetText("Armory Dossier")
    armoryCard.cardSub = aCardSub

    -- Tab Selection Navigation for Armory Dossier (Attributes / Defense / Weapons)
    local function MakeArmoryTabBtn(parent, text, tabIndex)
        local btn = CreateFrame("Button", nil, parent)
        btn:SetSize(74, 20)
        btn:EnableMouse(true)
        btn:RegisterForClicks("LeftButtonUp")
        btn:SetFrameLevel(parent:GetFrameLevel() + 5)
        Theme:ApplyPanelStyle(btn, { 0.04, 0.05, 0.07, 0.75 }, { 0.20, 0.24, 0.32, 0.7 })

        -- Native Blizzard button highlight texture for permanent, flicker-free hover glow
        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetColorTexture(0.20, 0.38, 0.65, 0.30)
        btn:SetHighlightTexture(hl)

        local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lbl:SetPoint("CENTER", btn, "CENTER", 0, 0)
        lbl:SetText(text)
        lbl:SetTextColor(0.55, 0.60, 0.70)
        btn.label = lbl

        btn:SetScript("OnClick", function()
            InspectModal:SelectArmoryTab(tabIndex)
        end)
        btn:SetScript("OnEnter", function(self)
            if InspectModal.activeArmoryTab ~= tabIndex then
                self.label:SetTextColor(0.95, 0.95, 0.95)
                if self._glfBorders then
                    for _, b in ipairs(self._glfBorders) do
                        b:SetColorTexture(unpack(Theme.borderCyan))
                    end
                end
            end
        end)
        btn:SetScript("OnLeave", function(self)
            if InspectModal.activeArmoryTab ~= tabIndex then
                self.label:SetTextColor(0.55, 0.60, 0.70)
                if self._glfBorders then
                    local defB = { 0.20, 0.24, 0.32, 0.7 }
                    for _, b in ipairs(self._glfBorders) do
                        b:SetColorTexture(unpack(defB))
                    end
                end
            end
        end)
        return btn
    end

    local tabBtnAttr = MakeArmoryTabBtn(armoryCard, "Attributes", 1)
    tabBtnAttr:SetPoint("TOPLEFT", armoryCard, "TOPLEFT", 10, -47)
    armoryCard.tabBtnAttr = tabBtnAttr

    local tabBtnDef = MakeArmoryTabBtn(armoryCard, "Defense", 2)
    tabBtnDef:SetPoint("LEFT", tabBtnAttr, "RIGHT", 4, 0)
    armoryCard.tabBtnDef = tabBtnDef

    local tabBtnWeap = MakeArmoryTabBtn(armoryCard, "Weapons", 3)
    tabBtnWeap:SetPoint("LEFT", tabBtnDef, "RIGHT", 4, 0)
    armoryCard.tabBtnWeap = tabBtnWeap
    local vitalsBox = CreateFrame("Frame", nil, armoryCard)
    vitalsBox:SetSize(234, 52)
    vitalsBox:SetPoint("TOP", armoryCard, "TOP", 0, -70)
    Theme:ApplyPanelStyle(vitalsBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.vitalsBox = vitalsBox

    local hpBar = CreateFrame("StatusBar", nil, vitalsBox)
    hpBar:SetSize(218, 18)
    hpBar:SetPoint("TOP", vitalsBox, "TOP", 0, -6)
    hpBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    hpBar:SetStatusBarColor(0.12, 0.75, 0.25)
    hpBar:SetMinMaxValues(0, 100)
    hpBar:SetValue(100)

    local hpBg = hpBar:CreateTexture(nil, "BACKGROUND")
    hpBg:SetAllPoints(hpBar)
    hpBg:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    hpBg:SetVertexColor(0.1, 0.25, 0.1, 0.6)

    local hpText = hpBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hpText:SetPoint("CENTER", hpBar, "CENTER", 0, 0)
    armoryCard.hpBar = hpBar
    armoryCard.hpText = hpText

    local powerBar = CreateFrame("StatusBar", nil, vitalsBox)
    powerBar:SetSize(218, 18)
    powerBar:SetPoint("BOTTOM", vitalsBox, "BOTTOM", 0, 6)
    powerBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    powerBar:SetStatusBarColor(0.15, 0.45, 0.95)
    powerBar:SetMinMaxValues(0, 100)
    powerBar:SetValue(100)

    local powerBg = powerBar:CreateTexture(nil, "BACKGROUND")
    powerBg:SetAllPoints(powerBar)
    powerBg:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    powerBg:SetVertexColor(0.08, 0.12, 0.25, 0.6)

    local powerText = powerBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    powerText:SetPoint("CENTER", powerBar, "CENTER", 0, 0)
    armoryCard.powerBar = powerBar
    armoryCard.powerBg = powerBg
    armoryCard.powerText = powerText

    -- 2. Primary Attributes Box (Height: 96)
    local attribBox = CreateFrame("Frame", nil, armoryCard)
    attribBox:SetSize(234, 96)
    attribBox:SetPoint("TOP", vitalsBox, "BOTTOM", 0, -5)
    Theme:ApplyPanelStyle(attribBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.attribBox = attribBox

    local attribTitle = attribBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    attribTitle:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 8, -5)
    attribTitle:SetText("|cffFFD700PRIMARY ATTRIBUTES|r")

    local strLbl = attribBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    strLbl:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 8, -23)
    strLbl:SetText("Strength:")
    local strVal = attribBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    strVal:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 66, -23)
    armoryCard.strVal = strVal

    local agiLbl = attribBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    agiLbl:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 8, -46)
    agiLbl:SetText("Agility:")
    local agiVal = attribBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    agiVal:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 66, -46)
    armoryCard.agiVal = agiVal

    local staLbl = attribBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    staLbl:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 8, -69)
    staLbl:SetText("Stamina:")
    local staVal = attribBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    staVal:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 66, -69)
    armoryCard.staVal = staVal

    local intLbl = attribBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    intLbl:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 120, -23)
    intLbl:SetText("Intellect:")
    local intVal = attribBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    intVal:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 176, -23)
    armoryCard.intVal = intVal

    local spiLbl = attribBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    spiLbl:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 120, -46)
    spiLbl:SetText("Spirit:")
    local spiVal = attribBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    spiVal:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 176, -46)
    armoryCard.spiVal = spiVal

    local armLbl = attribBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    armLbl:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 120, -69)
    armLbl:SetText("Armor:")
    local armVal = attribBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    armVal:SetPoint("TOPLEFT", attribBox, "TOPLEFT", 176, -69)
    armoryCard.armVal = armVal

    -- 3. Combat & Offense Box (Height: 70)
    local combatBox = CreateFrame("Frame", nil, armoryCard)
    combatBox:SetSize(234, 70)
    combatBox:SetPoint("TOP", attribBox, "BOTTOM", 0, -5)
    Theme:ApplyPanelStyle(combatBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.combatBox = combatBox

    local combatTitle = combatBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    combatTitle:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 8, -5)
    combatTitle:SetText("|cffFFD700COMBAT & OFFENSE|r")

    local powLbl = combatBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    powLbl:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 8, -23)
    powLbl:SetText("Power:")
    local powVal = combatBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    powVal:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 72, -23)
    armoryCard.powLbl = powLbl
    armoryCard.powVal = powVal

    local critLbl = combatBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    critLbl:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 8, -46)
    critLbl:SetText("Crit:")
    local critVal = combatBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    critVal:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 72, -46)
    armoryCard.critVal = critVal

    local spdLbl = combatBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    spdLbl:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 120, -23)
    spdLbl:SetText("Speed:")
    local spdVal = combatBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    spdVal:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 166, -23)
    spdVal:SetText("|cffFFFFFF100%|r")
    armoryCard.spdVal = spdVal

    local specLbl = combatBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    specLbl:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 120, -46)
    specLbl:SetText("Spec:")
    local specVal = combatBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    specVal:SetPoint("TOPLEFT", combatBox, "TOPLEFT", 166, -46)
    armoryCard.specVal = specVal

    -- ========================================================================
    -- TAB 2: Defense & Magic Resistances
    -- ========================================================================
    local defBox = CreateFrame("Frame", nil, armoryCard)
    defBox:SetSize(234, 114)
    defBox:SetPoint("TOP", armoryCard, "TOP", 0, -70)
    Theme:ApplyPanelStyle(defBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.defBox = defBox

    local defTitle = defBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    defTitle:SetPoint("TOPLEFT", defBox, "TOPLEFT", 8, -5)
    defTitle:SetText("|cffFFD700DEFENSE MODIFIERS|r")

    -- Row 1: Armor & Damage Reduction
    local dArmLbl = defBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dArmLbl:SetPoint("TOPLEFT", defBox, "TOPLEFT", 8, -23)
    dArmLbl:SetText("Armor:")
    local dArmVal = defBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dArmVal:SetPoint("TOPLEFT", defBox, "TOPLEFT", 62, -23)
    armoryCard.dArmVal = dArmVal

    -- Row 2: Defense Skill & Dodge
    local dSkillLbl = defBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dSkillLbl:SetPoint("TOPLEFT", defBox, "TOPLEFT", 8, -46)
    dSkillLbl:SetText("Defense:")
    local dSkillVal = defBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dSkillVal:SetPoint("TOPLEFT", defBox, "TOPLEFT", 62, -46)
    armoryCard.dSkillVal = dSkillVal

    local dDodgeLbl = defBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dDodgeLbl:SetPoint("TOPLEFT", defBox, "TOPLEFT", 124, -46)
    dDodgeLbl:SetText("Dodge:")
    local dDodgeVal = defBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dDodgeVal:SetPoint("TOPLEFT", defBox, "TOPLEFT", 172, -46)
    armoryCard.dDodgeVal = dDodgeVal

    -- Row 3: Parry & Block
    local dParryLbl = defBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dParryLbl:SetPoint("TOPLEFT", defBox, "TOPLEFT", 8, -69)
    dParryLbl:SetText("Parry:")
    local dParryVal = defBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dParryVal:SetPoint("TOPLEFT", defBox, "TOPLEFT", 62, -69)
    armoryCard.dParryVal = dParryVal

    local dBlockLbl = defBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dBlockLbl:SetPoint("TOPLEFT", defBox, "TOPLEFT", 124, -69)
    dBlockLbl:SetText("Block:")
    local dBlockVal = defBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dBlockVal:SetPoint("TOPLEFT", defBox, "TOPLEFT", 172, -69)
    armoryCard.dBlockVal = dBlockVal

    -- Row 4: Total Avoidance
    local dAvoidLbl = defBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dAvoidLbl:SetPoint("TOPLEFT", defBox, "TOPLEFT", 8, -92)
    dAvoidLbl:SetText("Avoidance:")
    local dAvoidVal = defBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dAvoidVal:SetPoint("TOPLEFT", defBox, "TOPLEFT", 76, -92)
    armoryCard.dAvoidVal = dAvoidVal

    -- Resistances Box (Height: 114)
    local resistBox = CreateFrame("Frame", nil, armoryCard)
    resistBox:SetSize(234, 114)
    resistBox:SetPoint("TOP", defBox, "BOTTOM", 0, -5)
    Theme:ApplyPanelStyle(resistBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.resistBox = resistBox

    local resTitle = resistBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    resTitle:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 8, -5)
    resTitle:SetText("|cffFFD700MAGIC RESISTANCES|r")

    -- Row 1: Fire & Nature
    local rFireLbl = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rFireLbl:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 8, -25)
    rFireLbl:SetText("|cffFF4500Fire:|r")
    local rFireVal = resistBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rFireVal:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 62, -25)
    armoryCard.rFireVal = rFireVal

    local rNatLbl = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rNatLbl:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 124, -25)
    rNatLbl:SetText("|cff00FF00Nature:|r")
    local rNatVal = resistBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rNatVal:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 176, -25)
    armoryCard.rNatVal = rNatVal

    -- Row 2: Frost & Shadow
    local rFrostLbl = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rFrostLbl:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 8, -48)
    rFrostLbl:SetText("|cff00BFFFFrost:|r")
    local rFrostVal = resistBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rFrostVal:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 62, -48)
    armoryCard.rFrostVal = rFrostVal

    local rShadLbl = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rShadLbl:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 124, -48)
    rShadLbl:SetText("|cffAA55FFShadow:|r")
    local rShadVal = resistBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rShadVal:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 176, -48)
    armoryCard.rShadVal = rShadVal

    -- Row 3: Arcane & Holy
    local rArcLbl = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rArcLbl:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 8, -71)
    rArcLbl:SetText("|cffFF77FFArcane:|r")
    local rArcVal = resistBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rArcVal:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 62, -71)
    armoryCard.rArcVal = rArcVal

    local rHolyLbl = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rHolyLbl:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 124, -71)
    rHolyLbl:SetText("|cffFFE680Holy:|r")
    local rHolyVal = resistBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rHolyVal:SetPoint("TOPLEFT", resistBox, "TOPLEFT", 176, -71)
    armoryCard.rHolyVal = rHolyVal

    local resNote = resistBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    resNote:SetPoint("BOTTOMLEFT", resistBox, "BOTTOMLEFT", 8, 6)
    resNote:SetText("|cff8892A0Includes passives, auras & gear|r")

    -- ========================================================================
    -- TAB 3: Equipped Weapons & Weapon Skills
    -- ========================================================================
    local weapBox = CreateFrame("Frame", nil, armoryCard)
    weapBox:SetSize(234, 118)
    weapBox:SetPoint("TOP", armoryCard, "TOP", 0, -70)
    Theme:ApplyPanelStyle(weapBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.weapBox = weapBox

    local weapTitle = weapBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    weapTitle:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -5)
    weapTitle:SetText("|cffFFD700EQUIPPED WEAPONS|r")

    -- Main Hand
    local mhLbl = weapBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    mhLbl:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -23)
    mhLbl:SetText("|cff00E5FFMain Hand:|r")
    local mhVal = weapBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mhVal:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -37)
    armoryCard.mhVal = mhVal

    -- Off Hand
    local ohLbl = weapBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ohLbl:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -54)
    ohLbl:SetText("|cff00E5FFOff Hand:|r")
    local ohVal = weapBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ohVal:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -68)
    armoryCard.ohVal = ohVal

    -- Ranged / Wand
    local rngLbl = weapBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rngLbl:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -85)
    rngLbl:SetText("|cff00E5FFRanged / Wand:|r")
    local rngVal = weapBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rngVal:SetPoint("TOPLEFT", weapBox, "TOPLEFT", 8, -99)
    armoryCard.rngVal = rngVal

    -- Weapon Skills Box (Height: 110)
    local skillBox = CreateFrame("Frame", nil, armoryCard)
    skillBox:SetSize(234, 110)
    skillBox:SetPoint("TOP", weapBox, "BOTTOM", 0, -5)
    Theme:ApplyPanelStyle(skillBox, { 0.05, 0.06, 0.09, 0.95 }, Theme.borderSubtle)
    armoryCard.skillBox = skillBox

    local skTitle = skillBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    skTitle:SetPoint("TOPLEFT", skillBox, "TOPLEFT", 8, -5)
    skTitle:SetText("|cffFFD700WEAPON SKILLS|r")

    local skillRows = {}
    for i = 1, 4 do
        local rLbl = skillBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        local yOff = -23 - (i - 1) * 20
        rLbl:SetPoint("TOPLEFT", skillBox, "TOPLEFT", 8, yOff)
        local rVal = skillBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rVal:SetPoint("TOPRIGHT", skillBox, "TOPRIGHT", -8, yOff)
        table.insert(skillRows, { lbl = rLbl, val = rVal })
    end
    armoryCard.skillRows = skillRows

    -- Default to Tab 1 (Attributes)
    InspectModal:SelectArmoryTab(1)

    -- Sync Note & Toggle to 3D Mannequin Button
    local syncNote = armoryCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    syncNote:SetPoint("BOTTOM", armoryCard, "BOTTOM", 0, 36)
    armoryCard.syncNote = syncNote

    local toggleTo3DBtn = Widgets:CreateButton(armoryCard, "View 3D Mannequin >", 180, 22, function()
        InspectModal.prefer3DView = true
        armoryCard:Hide()
        if f.model then f.model:Show() end
        if f.dragHint then f.dragHint:Show() end
        if f.toggleTo2DBtn then f.toggleTo2DBtn:Show() end
        if InspectModal.currentCharacter then
            InspectModal:UpdateModelDisplay(InspectModal.currentCharacter, InspectModal.currentUnit, InspectModal.currentCharacterClass, InspectModal.currentCharacterRace, InspectModal.currentCharacterSex, InspectModal.currentGearData, 17, true)
        end
    end)
    toggleTo3DBtn:SetPoint("BOTTOM", armoryCard, "BOTTOM", 0, 10)
    armoryCard.toggleTo3DBtn = toggleTo3DBtn
end

function InspectModal:SelectArmoryTab(tabIdx)
    self.activeArmoryTab = tabIdx or 1
    local f = self.frame
    if not f or not f.armoryCard then return end
    local card = f.armoryCard

    local tabs = { card.tabBtnAttr, card.tabBtnDef, card.tabBtnWeap }
    for i, btn in ipairs(tabs) do
        if btn then
            if i == self.activeArmoryTab then
                Theme:ApplyPanelStyle(btn, { 0.14, 0.18, 0.28, 0.95 }, Theme.borderGold)
                if btn.label then btn.label:SetTextColor(1.0, 0.84, 0.0) end
            else
                Theme:ApplyPanelStyle(btn, { 0.04, 0.05, 0.07, 0.75 }, { 0.20, 0.24, 0.32, 0.7 })
                if btn.label then btn.label:SetTextColor(0.55, 0.60, 0.70) end
            end
        end
    end

    local showT1 = (self.activeArmoryTab == 1)
    if card.vitalsBox then card.vitalsBox:SetShown(showT1) end
    if card.attribBox then card.attribBox:SetShown(showT1) end
    if card.combatBox then card.combatBox:SetShown(showT1) end

    local showT2 = (self.activeArmoryTab == 2)
    if card.defBox then card.defBox:SetShown(showT2) end
    if card.resistBox then card.resistBox:SetShown(showT2) end

    local showT3 = (self.activeArmoryTab == 3)
    if card.weapBox then card.weapBox:SetShown(showT3) end
    if card.skillBox then card.skillBox:SetShown(showT3) end
end

function InspectModal:UpdateArmoryCard(cleanName, targetUnit, charClass, charLevel, charRace, charSex, trees, avgILvl, itemCount, equippedSlotCount, gsScore, cachedEntry)
    local f = self.frame
    if not f or not f.armoryCard then return end
    local card = f.armoryCard

    charClass = string.upper(charClass or "WARRIOR")
    charLevel = tonumber(charLevel) or 60
    local CLASS_COORDS = _G.CLASS_ICON_TCOORDS or {
        ["WARRIOR"] = { 0, 0.25, 0, 0.25 },
        ["MAGE"]    = { 0.25, 0.5, 0, 0.25 },
        ["ROGUE"]   = { 0.5, 0.75, 0, 0.25 },
        ["DRUID"]   = { 0.75, 1, 0, 0.25 },
        ["HUNTER"]  = { 0, 0.25, 0.25, 0.5 },
        ["SHAMAN"]  = { 0.25, 0.5, 0.25, 0.5 },
        ["PRIEST"]  = { 0.5, 0.75, 0.25, 0.5 },
        ["WARLOCK"] = { 0.75, 1, 0.25, 0.5 },
        ["PALADIN"] = { 0, 0.25, 0.5, 0.75 },
    }

    if card.crestTex then
        card.crestTex:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CharacterCreate-Classes")
        local coords = CLASS_COORDS[charClass] or CLASS_COORDS["WARRIOR"]
        card.crestTex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    end

    if card.charName then card.charName:SetText(Theme:ColorizeClass(cleanName, charClass)) end
    if card.charDesc then card.charDesc:SetText(string.format("Level %d %s %s", charLevel, charRace or "Human", charClass)) end

    -- Main Spec & Talent Ratio
    local mainSpec = "Specialization"
    if trees and #trees > 0 then
        local maxPts = -1
        for _, tr in ipairs(trees) do
            local pts = tr.points or 0
            if pts > maxPts then
                maxPts = pts
                mainSpec = tr.name
            end
        end
    end

    local role = GetSpecRole(charClass, mainSpec)
    if card.roleBadge then card.roleBadge:SetText(Theme:FormatRoleBadge(role)) end
    if card.cardSub then card.cardSub:SetText(string.format("|cff66CCFF%s %s|r", mainSpec or "", charClass)) end

    -- Resolve Character Stats (C-Menu attributes, defense, weapons & skills)
    local stats = self:ResolveCharacterStats(targetUnit or self.currentUnit, charClass, charLevel, cachedEntry)

    -- ========================================================================
    -- 1. TAB 1: Vitals, Attributes & Combat Offense
    -- ========================================================================
    card.hpBar:SetMinMaxValues(0, stats.hp > 0 and stats.hp or 100)
    card.hpBar:SetValue(stats.hp > 0 and stats.hp or 100)
    card.hpText:SetText(string.format("Health: |cffFFFFFF%s / %s|r", FormatStatNumber(stats.hp), FormatStatNumber(stats.hp)))

    card.powerBar:SetMinMaxValues(0, stats.power > 0 and stats.power or 100)
    card.powerBar:SetValue(stats.power > 0 and stats.power or 100)

    if stats.pType == 1 then -- Rage
        card.powerBar:SetStatusBarColor(0.85, 0.15, 0.15)
        if card.powerBg then card.powerBg:SetVertexColor(0.28, 0.05, 0.05, 0.6) end
        card.powerText:SetText(string.format("Rage: |cffFFFFFF%d / %d|r", stats.power, stats.power))
    elseif stats.pType == 2 then -- Focus
        card.powerBar:SetStatusBarColor(1.0, 0.50, 0.10)
        if card.powerBg then card.powerBg:SetVertexColor(0.28, 0.14, 0.03, 0.6) end
        card.powerText:SetText(string.format("Focus: |cffFFFFFF%d / %d|r", stats.power, stats.power))
    elseif stats.pType == 3 then -- Energy
        card.powerBar:SetStatusBarColor(1.0, 0.95, 0.25)
        if card.powerBg then card.powerBg:SetVertexColor(0.28, 0.26, 0.05, 0.6) end
        card.powerText:SetText(string.format("Energy: |cffFFFFFF%d / %d|r", stats.power, stats.power))
    else -- Mana (0)
        card.powerBar:SetStatusBarColor(0.10, 0.45, 0.95)
        if card.powerBg then card.powerBg:SetVertexColor(0.05, 0.12, 0.28, 0.6) end
        card.powerText:SetText(string.format("Mana: |cffFFFFFF%s / %s|r", FormatStatNumber(stats.power), FormatStatNumber(stats.power)))
    end

    card.strVal:SetText("|cffFFFFFF" .. FormatStatNumber(stats.str) .. "|r")
    card.agiVal:SetText("|cffFFFFFF" .. FormatStatNumber(stats.agi) .. "|r")
    card.staVal:SetText("|cffFFFFFF" .. FormatStatNumber(stats.sta) .. "|r")
    card.intVal:SetText("|cffFFFFFF" .. FormatStatNumber(stats.int) .. "|r")
    card.spiVal:SetText("|cffFFFFFF" .. FormatStatNumber(stats.spi) .. "|r")
    card.armVal:SetText("|cffFFFFFF" .. FormatStatNumber(stats.arm) .. "|r")

    local isCaster = (charClass == "MAGE" or charClass == "WARLOCK" or charClass == "PRIEST" or (charClass == "DRUID" and mainSpec == "Balance") or (charClass == "SHAMAN" and mainSpec == "Elemental"))
    if isCaster then
        card.powLbl:SetText("Spell Pwr:")
        card.powVal:SetText(string.format("|cffFFFFFF%d|r", stats.sp or 0))
    else
        card.powLbl:SetText("Atk Power:")
        card.powVal:SetText(string.format("|cffFFFFFF%d|r", stats.ap or 0))
    end
    card.critVal:SetText(string.format("|cffFFFFFF%.1f%%|r", stats.crit or 0))
    card.specVal:SetText(string.format("|cff66CCFF%s|r", mainSpec or "Active"))

    -- ========================================================================
    -- 2. TAB 2: Defense Modifiers & Magic Resistances
    -- ========================================================================
    local reduc = (stats.arm / (stats.arm + 400 + 85 * charLevel)) * 100
    if card.dArmVal then
        card.dArmVal:SetText(string.format("|cffFFFFFF%s|r |cff8892A0(%.1f%%)|r", FormatStatNumber(stats.arm), reduc))
    end
    if card.dSkillVal then
        card.dSkillVal:SetText(string.format("|cffFFFFFF%d|r |cff8892A0/ %d|r", stats.def or 300, charLevel * 5))
    end
    if card.dDodgeVal then
        card.dDodgeVal:SetText(string.format("|cffFFFFFF%.1f%%|r", stats.dodge or 0))
    end
    if card.dParryVal then
        if stats.parry and stats.parry > 0 then
            card.dParryVal:SetText(string.format("|cffFFFFFF%.1f%%|r", stats.parry))
        else
            card.dParryVal:SetText("|cff8892A0None|r")
        end
    end
    if card.dBlockVal then
        if stats.block and stats.block > 0 then
            card.dBlockVal:SetText(string.format("|cffFFFFFF%.1f%%|r", stats.block))
        else
            card.dBlockVal:SetText("|cff8892A0None|r")
        end
    end
    if card.dAvoidVal then
        local totAvoid = (stats.dodge or 0) + (stats.parry or 0) + (stats.block or 0)
        card.dAvoidVal:SetText(string.format("|cff00E5FF%.1f%%|r |cff8892A0(Total Avoidance)|r", totAvoid))
    end

    if card.rFireVal then card.rFireVal:SetText(string.format("|cffFFFFFF%d|r", stats.rFire or 0)) end
    if card.rNatVal then card.rNatVal:SetText(string.format("|cffFFFFFF%d|r", stats.rNat or 0)) end
    if card.rFrostVal then card.rFrostVal:SetText(string.format("|cffFFFFFF%d|r", stats.rFrost or 0)) end
    if card.rShadVal then card.rShadVal:SetText(string.format("|cffFFFFFF%d|r", stats.rShad or 0)) end
    if card.rArcVal then card.rArcVal:SetText(string.format("|cffFFFFFF%d|r", stats.rArc or 0)) end
    if card.rHolyVal then card.rHolyVal:SetText(string.format("|cffFFFFFF%d|r", stats.rHoly or 0)) end

    -- ========================================================================
    -- 3. TAB 3: Equipped Weapons & Weapon Skills
    -- ========================================================================
    if card.mhVal then
        local mhDps = (stats.mhSpd and stats.mhSpd > 0) and ((stats.mhMin + stats.mhMax) / 2 / stats.mhSpd) or 0
        card.mhVal:SetText(string.format("|cffFFFFFF%d-%d|r  |cff8892A0Spd:|r |cffFFFFFF%.2fs|r  |cff8892A0DPS:|r |cffFFD700%.1f|r",
            stats.mhMin or 0, stats.mhMax or 0, stats.mhSpd or 2.0, mhDps))
    end

    if card.ohVal then
        if stats.ohSpd and stats.ohSpd > 0 and stats.ohMax and stats.ohMax > 0 then
            local ohDps = (stats.ohMin + stats.ohMax) / 2 / stats.ohSpd
            card.ohVal:SetText(string.format("|cffFFFFFF%d-%d|r  |cff8892A0Spd:|r |cffFFFFFF%.2fs|r  |cff8892A0DPS:|r |cffFFD700%.1f|r",
                stats.ohMin, stats.ohMax, stats.ohSpd, ohDps))
        else
            card.ohVal:SetText("|cff8892A0(Empty / Shield / Off-Hand Frill)|r")
        end
    end

    if card.rngVal then
        if stats.rngSpd and stats.rngSpd > 0 and stats.rngMax and stats.rngMax > 0 then
            local rngDps = (stats.rngMin + stats.rngMax) / 2 / stats.rngSpd
            card.rngVal:SetText(string.format("|cffFFFFFF%d-%d|r  |cff8892A0Spd:|r |cffFFFFFF%.2fs|r  |cff8892A0DPS:|r |cffFFD700%.1f|r",
                stats.rngMin, stats.rngMax, stats.rngSpd, rngDps))
        else
            card.rngVal:SetText("|cff8892A0(None equipped)|r")
        end
    end

    if card.skillRows then
        local skills = stats.skills or {}
        for i = 1, 4 do
            local row = card.skillRows[i]
            if row then
                if skills[i] then
                    row.lbl:SetText(skills[i].name .. ":")
                    row.val:SetText(string.format("|cffFFFFFF%d|r |cff8892A0/ %d|r", skills[i].rank, skills[i].max))
                    row.lbl:Show()
                    row.val:Show()
                else
                    row.lbl:Hide()
                    row.val:Hide()
                end
            end
        end
    end

    -- 4. Sync Status & Timestamp
    local updated = cachedEntry and cachedEntry.updatedAt
    local timeStr = "Live / Current"
    if updated and updated > 0 then
        local diff = time() - updated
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
    card.syncNote:SetText(string.format("|TInterface\\FriendsFrame\\StatusIcon-Online:12:12:0:0|t |cff00E5FFP2P Sync Active|r  |cff8892A0(%s)|r", timeStr))

    -- Ensure active tab layout is shown
    self:SelectArmoryTab(self.activeArmoryTab or 1)
end

-- ============================================================================
-- Cross-Realm / Cross-Zone P2P Inspect Handshake Engine (GLF2)
-- ============================================================================
function InspectModal:RequestP2PInspect(targetName, isTest)
    if not targetName or targetName == "" then return end
    local clean = GLF:ShortName(targetName)
    if not isTest and GLF:IsSamePlayer(clean, GLF:GetPlayerShortName()) then return end

    InspectModal.lastRequestTime = InspectModal.lastRequestTime or {}
    local now = time()
    if not isTest and (now - (InspectModal.lastRequestTime[clean] or 0) < 6) then
        return
    end
    InspectModal.lastRequestTime[clean] = now

    GLF:Debug(string.format("[Inspect] Requesting character data from %s over GLF2...", clean))
    if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
        GLF.SyncEngine:QueueMessage("INSPECT_REQ", isTest and "TEST" or "", "WHISPER", clean, nil, "GLF2")
    end
end

local CLASS_TO_ID = {
    ["WARRIOR"] = 1, ["PALADIN"] = 2, ["HUNTER"] = 3, ["ROGUE"] = 4, ["PRIEST"] = 5,
    ["SHAMAN"] = 6, ["MAGE"] = 7, ["WARLOCK"] = 8, ["DRUID"] = 9,
}
local ID_TO_CLASS = {
    [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST",
    [6] = "SHAMAN", [7] = "MAGE", [8] = "WARLOCK", [9] = "DRUID",
}
local RACE_TO_ID = {
    ["Human"] = 1, ["Orc"] = 2, ["Dwarf"] = 3, ["NightElf"] = 4, ["Scourge"] = 5,
    ["Undead"] = 5, ["Tauren"] = 6, ["Gnome"] = 7, ["Troll"] = 8,
}
local ID_TO_RACE = {
    [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "NightElf", [5] = "Scourge",
    [6] = "Tauren", [7] = "Gnome", [8] = "Troll",
}

function InspectModal:BuildLocalInspectPayload()
    local myName = GLF:GetPlayerShortName()
    local _, myClass = UnitClass("player")
    local myRaceName, myRaceFile = UnitRace("player")
    local mySex = UnitSex("player") or 2
    local myLevel = UnitLevel("player") or 60
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    GLF.myGearUpdatedAt = now

    local gearItems = {}
    local validGear = {}
    for _, sDef in ipairs(EQUIPMENT_SLOTS) do
        local link = GetInventoryItemLink("player", sDef.id)
        if link then
            local itemId = tonumber(string.match(link, "item:(%d+)"))
            local enchId = tonumber(string.match(link, "item:%d+:(%d+)")) or 0
            if itemId and itemId > 0 then
                table.insert(gearItems, string.format("%d:%d:%d", sDef.id, itemId, enchId))
                table.insert(validGear, { slot = sDef.id, id = itemId, ench = enchId })
            end
        end
    end

    -- Extract local player's talents
    local localTrees = InspectModal.GetLiveUnitTalentData and InspectModal.GetLiveUnitTalentData("player")
    local talentWire = (localTrees and InspectModal.EncodeTalentData) and InspectModal.EncodeTalentData(localTrees) or ""

    -- Extract local player's primary attributes & combat stats (C-menu Part 1)
    local maxHp = UnitHealthMax("player") or 0
    local pType = UnitPowerType("player") or 0
    local maxPower = UnitPowerMax("player") or 0
    local s1 = UnitStat("player", 1) or 0
    local s2 = UnitStat("player", 2) or 0
    local s3 = UnitStat("player", 3) or 0
    local s4 = UnitStat("player", 4) or 0
    local s5 = UnitStat("player", 5) or 0
    local baseArm, effArm = UnitArmor("player")
    local arm = effArm or baseArm or 0
    local baseAP, posBuff, negBuff = UnitAttackPower("player")
    local ap = (baseAP or 0) + (posBuff or 0) + (negBuff or 0)
    local crit = GetCritChance and GetCritChance() or 0
    local sp = GetSpellBonusDamage and GetSpellBonusDamage(2) or 0
    local part1 = string.format("%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%.1f",
        maxHp, maxPower, pType, s1, s2, s3, s4, s5, arm, ap, sp, crit)

    -- Extract local player's defense modifiers & resistances (C-menu Part 2)
    local baseDef, modDef = 0, 0
    if UnitDefense then
        local bD, mD = UnitDefense("player")
        baseDef = bD or 0
        modDef = mD or 0
    end
    local defense = (baseDef or 0) + (modDef or 0)
    local dodge = GetDodgeChance and GetDodgeChance() or 0
    local parry = GetParryChance and GetParryChance() or 0
    local block = GetBlockChance and GetBlockChance() or 0
    local rHoly  = select(2, UnitResistance("player", 1)) or 0
    local rFire  = select(2, UnitResistance("player", 2)) or 0
    local rNat   = select(2, UnitResistance("player", 3)) or 0
    local rFrost = select(2, UnitResistance("player", 4)) or 0
    local rShad  = select(2, UnitResistance("player", 5)) or 0
    local rArc   = select(2, UnitResistance("player", 6)) or 0
    local part2 = string.format("%.0f:%.1f:%.1f:%.1f:%d:%d:%d:%d:%d:%d",
        defense, dodge, parry, block, rFire, rNat, rFrost, rShad, rArc, rHoly)

    -- Extract local player's weapon damage & speed (C-menu Part 3)
    local minDmg, maxDmg, minOffHandDmg, maxOffHandDmg = 0, 0, 0, 0
    if UnitDamage then
        minDmg, maxDmg, minOffHandDmg, maxOffHandDmg = UnitDamage("player")
    end
    local mainSpeed, offSpeed = 2.0, 0
    if UnitAttackSpeed then
        mainSpeed, offSpeed = UnitAttackSpeed("player")
    end
    local rangedSpeed, minRanged, maxRanged = 0, 0, 0
    if UnitRangedDamage then
        rangedSpeed, minRanged, maxRanged = UnitRangedDamage("player")
    end
    local mhMin = math.floor(minDmg or 0)
    local mhMax = math.ceil(maxDmg or 0)
    local mhSpd = tonumber(string.format("%.2f", mainSpeed or 2.0)) or 2.0
    local ohMin = (offSpeed and offSpeed > 0 and minOffHandDmg) and math.floor(minOffHandDmg) or 0
    local ohMax = (offSpeed and offSpeed > 0 and maxOffHandDmg) and math.ceil(maxOffHandDmg) or 0
    local ohSpd = (offSpeed and offSpeed > 0) and (tonumber(string.format("%.2f", offSpeed)) or 2.0) or 0
    local rngMin = (rangedSpeed and rangedSpeed > 0 and minRanged) and math.floor(minRanged) or 0
    local rngMax = (rangedSpeed and rangedSpeed > 0 and maxRanged) and math.ceil(maxRanged) or 0
    local rngSpd = (rangedSpeed and rangedSpeed > 0) and (tonumber(string.format("%.2f", rangedSpeed)) or 2.0) or 0
    local part3 = string.format("%d:%d:%.2f:%d:%d:%.2f:%d:%d:%.2f",
        mhMin, mhMax, mhSpd, ohMin, ohMax, ohSpd, rngMin, rngMax, rngSpd)

    -- Extract local player's weapon skills (C-menu Part 4)
    local skillItems = {}
    local inWeaponSection = false
    local numSkills = GetNumSkillLines and GetNumSkillLines() or 0
    for i = 1, numSkills do
        local skillName, isHeader, _, skillRank, _, _, skillMaxRank = GetSkillLineInfo(i)
        if isHeader then
            if string.find(string.lower(skillName or ""), "weapon") then
                inWeaponSection = true
            else
                inWeaponSection = false
            end
        elseif inWeaponSection and skillName then
            table.insert(skillItems, string.format("%s,%d,%d", skillName, skillRank or 0, skillMaxRank or 300))
            if #skillItems >= 3 then break end
        end
    end
    table.insert(skillItems, 1, string.format("Defense,%d,%d", math.floor(defense), myLevel * 5))
    local part4 = table.concat(skillItems, "^")

    local payload = ""
    if GLF.Codec and GLF.Codec.NewWriter then
        -- 100% Pure Binary GLF2 SafeBytes Serializer (1 single chunk < 210B!)
        local writer = GLF.Codec.NewWriter()
        writer:WriteByte(161) -- Magic byte for binary inspect
        writer:WriteByte(myLevel)
        writer:WriteByte(CLASS_TO_ID[myClass] or 1)
        writer:WriteByte(RACE_TO_ID[myRaceFile or myRaceName] or 1)
        writer:WriteByte(mySex or 2)
        writer:WriteUInt32(now)

        -- Slots
        writer:WriteByte(#validGear)
        for _, g in ipairs(validGear) do
            writer:WriteByte(g.slot)
            writer:WriteVarInt(g.id)
            writer:WriteVarInt(g.ench)
        end

        -- Talents: 3 trees
        if localTrees and #localTrees >= 3 then
            for tIdx = 1, 3 do
                local tr = localTrees[tIdx]
                local invested = {}
                for _, tal in ipairs((tr and tr.talents) or {}) do
                    if tal.rank and tal.rank > 0 then
                        table.insert(invested, { idx = tal.index or 0, rank = tal.rank })
                    end
                end
                writer:WriteByte(tr and tr.points or 0)
                writer:WriteByte(#invested)
                for _, inv in ipairs(invested) do
                    writer:WriteVarInt(inv.idx)
                    writer:WriteByte(inv.rank)
                end
            end
        else
            writer:WriteByte(0):WriteByte(0)
            writer:WriteByte(0):WriteByte(0)
            writer:WriteByte(0):WriteByte(0)
        end

        -- Part 1 Stats
        writer:WriteVarInt(maxHp)
        writer:WriteVarInt(maxPower)
        writer:WriteByte(pType)
        writer:WriteVarInt(s1)
        writer:WriteVarInt(s2)
        writer:WriteVarInt(s3)
        writer:WriteVarInt(s4)
        writer:WriteVarInt(s5)
        writer:WriteVarInt(arm)
        writer:WriteVarInt(ap)
        writer:WriteVarInt(sp)
        writer:WriteUInt16(math.floor((crit or 0) * 10))

        -- Part 2 Stats
        writer:WriteVarInt(defense)
        writer:WriteUInt16(math.floor((dodge or 0) * 10))
        writer:WriteUInt16(math.floor((parry or 0) * 10))
        writer:WriteUInt16(math.floor((block or 0) * 10))
        writer:WriteVarInt(rFire)
        writer:WriteVarInt(rNat)
        writer:WriteVarInt(rFrost)
        writer:WriteVarInt(rShad)
        writer:WriteVarInt(rArc)
        writer:WriteVarInt(rHoly)

        -- Part 3 Stats
        writer:WriteVarInt(mhMin)
        writer:WriteVarInt(mhMax)
        writer:WriteUInt16(math.floor(mhSpd * 100))
        writer:WriteVarInt(ohMin)
        writer:WriteVarInt(ohMax)
        writer:WriteUInt16(math.floor(ohSpd * 100))
        writer:WriteVarInt(rngMin)
        writer:WriteVarInt(rngMax)
        writer:WriteUInt16(math.floor(rngSpd * 100))

        -- Part 4 Weapon Skills
        writer:WriteByte(#skillItems)
        for _, skStr in ipairs(skillItems) do
            local skName, skRank, skMax = string.match(skStr, "^([^,]+),(%d+),(%d+)$")
            writer:WriteString(skName or "Skill")
            writer:WriteUInt16(tonumber(skRank) or 0)
            writer:WriteUInt16(tonumber(skMax) or 300)
        end

        payload = writer:GetSafePayload()
    else
        local statsWire = string.format("%s;%s;%s;%s", part1, part2, part3, part4)
        payload = GLF.SyncEngine:EncodeMap({
            target = myName,
            class = myClass or "WARRIOR",
            race = myRaceFile or myRaceName or "Human",
            sex = mySex,
            level = myLevel,
            gear = table.concat(gearItems, ";"),
            talents = talentWire,
            stats = statsWire,
            updatedAt = now,
        })
    end

    return payload, now
end

function InspectModal:OnSyncInspectRequest(sender)
    if not sender or sender == "" then return end
    local cleanSender = GLF:ShortName(sender)

    -- Rate-limiting: Enforce 5-second cooldown per requester to prevent ping-pong spam
    InspectModal.lastResponseTime = InspectModal.lastResponseTime or {}
    local now = GetServerTime()
    if (now - (InspectModal.lastResponseTime[cleanSender] or 0) < 5) then
        return
    end
    InspectModal.lastResponseTime[cleanSender] = now
    GLF:Debug(string.format("[Inspect] Received INSPECT_REQ from %s, transmitting gear & stats over GLF2...", cleanSender))

    local payload = self:BuildLocalInspectPayload()
    if payload and payload ~= "" and GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
        GLF.SyncEngine:QueueMessage("INSPECT_RES", payload, "WHISPER", cleanSender, nil, "GLF2")
    end
end

function InspectModal:DecodeInspectPayload(dataOrPayload, sender)
    if not dataOrPayload then return nil end
    local cleanSender = sender and GLF:ShortName(sender) or "Unknown"
    local clean = cleanSender
    local rec = nil
    local isBinary = false

    -- Dual-Stack Decoder: Check if this is a binary GLF2 SafeBytes frame (magic byte 161)
    if type(dataOrPayload) == "string" and GLF.Codec and GLF.Codec.NewReader then
        local raw = GLF.Codec.DecodeSafeBytes(dataOrPayload)
        if raw and string.len(raw) >= 10 and string.byte(raw, 1) == 161 then
            isBinary = true
            local reader = GLF.Codec.NewReader(dataOrPayload)
            local magic = reader:ReadByte()
            local level = reader:ReadByte()
            local classId = reader:ReadByte()
            local raceId = reader:ReadByte()
            local sex = reader:ReadByte()
            local updatedAt = reader:ReadUInt32()
            local charClass = ID_TO_CLASS[classId] or "WARRIOR"
            local charRace = ID_TO_RACE[raceId] or "Human"

            -- Gear slots
            local numGear = reader:ReadByte()
            local gear = {}
            local scanner = GetPreloadScanner()
            for _ = 1, numGear do
                local sId = reader:ReadByte()
                local itemId = reader:ReadVarInt()
                local enchId = reader:ReadVarInt()
                if itemId and itemId > 0 then
                    local fullLink = (enchId > 0) and string.format("item:%d:%d", itemId, enchId) or string.format("item:%d", itemId)
                    gear[sId] = fullLink
                    if scanner then
                        pcall(function() scanner:SetHyperlink("item:" .. itemId) end)
                    end
                    if C_Item and C_Item.RequestLoadItemDataByID then
                        pcall(C_Item.RequestLoadItemDataByID, itemId)
                    end
                    if GLF.Compat and GLF.Compat.GetItemInfo then
                        GLF.Compat.GetItemInfo(itemId)
                    elseif GetItemInfo then
                        GetItemInfo(itemId)
                    end
                end
            end

            -- Talents reconstruction using GLF.TalentDB
            local talentParts = {}
            local dbClass = GLF.TalentDB and GLF.TalentDB.Classes and GLF.TalentDB.Classes[charClass]
            for tIdx = 1, 3 do
                local dbSpec = dbClass and dbClass[tIdx]
                local treePoints = reader:ReadByte()
                local numInv = reader:ReadByte()
                local spent = {}
                for _ = 1, numInv do
                    local talIdx = reader:ReadVarInt()
                    local talRank = reader:ReadByte()
                    local talData = dbSpec and dbSpec.talents and dbSpec.talents[talIdx]
                    if not talData and GLF.TalentDB and GLF.TalentDB.Nodes and GLF.TalentDB.Nodes[talIdx] then
                        local n = GLF.TalentDB.Nodes[talIdx]
                        talData = {
                            row = n[3],
                            col = n[4],
                            maxRank = n[5],
                            spellID = n[6],
                            name = n[7],
                            icon = n[8],
                        }
                    end
                    local safeName = (talData and talData.name) or ("Talent" .. talIdx)
                    local iconStr = tostring((talData and talData.icon) or "")
                    local row = (talData and talData.row) or 1
                    local col = (talData and talData.col) or 1
                    local maxRank = (talData and talData.maxRank) or 5
                    local spId = tostring((talData and talData.spellID) or 0)
                    table.insert(spent, string.format("%d:%d:%d:%d:%d:%s:%s:%s",
                        talIdx, talRank, maxRank, row, col, iconStr, safeName, spId))
                end
                local tabName = (dbSpec and dbSpec.name) or ("Tree" .. tIdx)
                local tabIcon = tostring((dbSpec and dbSpec.icon) or "")
                table.insert(talentParts, string.format("%s=%d=%s=%s", tabName, treePoints, tabIcon, table.concat(spent, ",")))
            end
            local talentWire = table.concat(talentParts, ";")

            -- Stats
            local maxHp = reader:ReadVarInt()
            local maxPower = reader:ReadVarInt()
            local pType = reader:ReadByte()
            local s1 = reader:ReadVarInt()
            local s2 = reader:ReadVarInt()
            local s3 = reader:ReadVarInt()
            local s4 = reader:ReadVarInt()
            local s5 = reader:ReadVarInt()
            local arm = reader:ReadVarInt()
            local ap = reader:ReadVarInt()
            local sp = reader:ReadVarInt()
            local crit = (reader:ReadUInt16() or 0) / 10

            local defense = reader:ReadVarInt()
            local dodge = (reader:ReadUInt16() or 0) / 10
            local parry = (reader:ReadUInt16() or 0) / 10
            local block = (reader:ReadUInt16() or 0) / 10
            local rFire = reader:ReadVarInt()
            local rNat = reader:ReadVarInt()
            local rFrost = reader:ReadVarInt()
            local rShad = reader:ReadVarInt()
            local rArc = reader:ReadVarInt()
            local rHoly = reader:ReadVarInt()

            local mhMin = reader:ReadVarInt()
            local mhMax = reader:ReadVarInt()
            local mhSpd = (reader:ReadUInt16() or 200) / 100
            local ohMin = reader:ReadVarInt()
            local ohMax = reader:ReadVarInt()
            local ohSpd = (reader:ReadUInt16() or 0) / 100
            local rngMin = reader:ReadVarInt()
            local rngMax = reader:ReadVarInt()
            local rngSpd = (reader:ReadUInt16() or 0) / 100

            local numSkills = reader:ReadByte()
            local skillItems = {}
            for _ = 1, numSkills do
                local skName = reader:ReadString()
                local skRank = reader:ReadUInt16()
                local skMax = reader:ReadUInt16()
                table.insert(skillItems, string.format("%s,%d,%d", skName, skRank, skMax))
            end

            local part1 = string.format("%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%d:%.1f",
                maxHp, maxPower, pType, s1, s2, s3, s4, s5, arm, ap, sp, crit)
            local part2 = string.format("%.0f:%.1f:%.1f:%.1f:%d:%d:%d:%d:%d:%d",
                defense, dodge, parry, block, rFire, rNat, rFrost, rShad, rArc, rHoly)
            local part3 = string.format("%d:%d:%.2f:%d:%d:%.2f:%d:%d:%.2f",
                mhMin, mhMax, mhSpd, ohMin, ohMax, ohSpd, rngMin, rngMax, rngSpd)
            local part4 = table.concat(skillItems, "^")
            local statsWire = string.format("%s;%s;%s;%s", part1, part2, part3, part4)

            rec = {
                slots = gear,
                talents = talentWire,
                stats = statsWire,
                updatedAt = updatedAt or GetServerTime(),
                class = charClass,
                race = charRace,
                sex = sex,
                level = level,
            }
        end
    end

    if not rec then
        -- Fallback: legacy text map decoding
        local data = (type(dataOrPayload) == "table") and dataOrPayload or GLF.SyncEngine:DecodeMap(dataOrPayload)
        if not data or not (data.target or sender) then return nil end
        clean = GLF:ShortName(data.target or sender)
        local gear = {}
        local scanner = GetPreloadScanner()

        if data.gear and data.gear ~= "" then
            for token in string.gmatch(data.gear, "([^;]+)") do
                local sId, itemId, enchId = string.match(token, "^(%d+):(%d+):?(%d*)$")
                if sId and itemId then
                    local numSlot = tonumber(sId)
                    local fullLink = (enchId and enchId ~= "" and enchId ~= "0") and string.format("item:%s:%s", itemId, enchId) or string.format("item:%s", itemId)
                    gear[numSlot] = fullLink
                    local numId = tonumber(itemId)
                    if numId then
                        if scanner then pcall(function() scanner:SetHyperlink("item:" .. numId) end) end
                        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, numId) end
                        if GLF.Compat and GLF.Compat.GetItemInfo then
                            GLF.Compat.GetItemInfo(numId)
                        elseif GetItemInfo then
                            GetItemInfo(numId)
                        end
                    end
                end
            end
        end

        rec = {
            slots = gear,
            talents = data.talents or "",
            stats = data.stats or "",
            updatedAt = tonumber(data.updatedAt) or GetServerTime(),
            class = data.class or "WARRIOR",
            race = data.race or "Human",
            sex = tonumber(data.sex) or 2,
            level = tonumber(data.level) or 60,
        }
    end

    return rec, clean, isBinary
end

function InspectModal:OnSyncInspectResponse(dataOrPayload, sender)
    if not dataOrPayload or not sender then return end
    local cleanSender = GLF:ShortName(sender)
    local rec, clean, isBinary = self:DecodeInspectPayload(dataOrPayload, cleanSender)
    if not rec then return end

    local store = GetInspectedGearStore()
    if store then
        local existing = store[clean] or store[cleanSender]
        -- Last-Write-Wins: only accept newer or equal timestamp
        if not existing or (rec.updatedAt or 0) >= (existing.updatedAt or 0) then
            store[clean] = rec
            if cleanSender and cleanSender ~= clean then
                store[cleanSender] = rec
            end
            if sender and sender ~= clean and sender ~= cleanSender then
                store[sender] = rec
            end
        end
    end

    local count = 0
    if rec and rec.slots then
        for _ in pairs(rec.slots) do count = count + 1 end
    end
    GLF:Debug(string.format("[Inspect] Received %d gear slots from %s (binary=%s)", count, clean, tostring(isBinary)))

    -- Notify crawler tracking & enqueue for officer relay
    if GLF.ArmoryCrawler then
        if GLF.ArmoryCrawler.activeCrawl then
            GLF.ArmoryCrawler.activeCrawl.receivedCount = (GLF.ArmoryCrawler.activeCrawl.receivedCount or 0) + 1
        end
        GLF.ArmoryCrawler:EnqueueOfficerRelay(cleanSender, dataOrPayload)
    end

    -- Update inspect window if currently viewing this character
    if self.frame and self.frame:IsShown() and (
        GLF:IsSamePlayer(self.currentCharacter, clean) or
        (cleanSender and GLF:IsSamePlayer(self.currentCharacter, cleanSender)) or
        (sender and GLF:IsSamePlayer(self.currentCharacter, sender))
    ) then
        self:InspectCharacter(self.currentCharacter, false, true)
    end

    -- Delayed auto-refreshes to pick up items as server responses arrive
    if C_Timer and C_Timer.After then
        C_Timer.After(0.35, function()
            if InspectModal.frame and InspectModal.frame:IsShown() and InspectModal.currentCharacter then
                InspectModal:RefreshEquipmentDisplay()
            end
        end)
        C_Timer.After(0.85, function()
            if InspectModal.frame and InspectModal.frame:IsShown() and InspectModal.currentCharacter then
                InspectModal:RefreshEquipmentDisplay()
            end
        end)
    end

    -- If this was an explicit loopback test to self, print feedback
    if GLF:IsSamePlayer(clean, GLF:GetPlayerShortName()) and InspectModal._isTestLoopback then
        InspectModal._isTestLoopback = nil
        local count = 0
        local slots = rec and rec.slots or {}
        for _ in pairs(slots) do count = count + 1 end
        local tDesc = "|cff8892A0No Talents|r"
        if rec and rec.talents and rec.talents ~= "" then
            local pTrees = ParseTalentData(rec.talents, rec.class or "WARRIOR")
            if pTrees and #pTrees > 0 then
                local parts = {}
                for _, tr in ipairs(pTrees) do
                    table.insert(parts, string.format("%s: %d", tr.name, tr.points or 0))
                end
                tDesc = string.format("|cff38D975Talents: %s|r", table.concat(parts, " / "))
            end
        end
        GLF:Print(string.format("|cff38D975[Inspect Test Loopback SUCCESS]|r P2P echo from |cffFFD700%s|r (%d items | %s).", tostring(sender), count, tDesc))
    end
end

-- ============================================================================
-- Authentic Remote Inspect Simulation Engine (100% Zero False-Positive Test)
-- Simulates a remote guild member with realistic level 60 set gear & talents.
-- Forces the EXACT remote code path: targetUnit = nil, isLocalPlayer = false.
-- ============================================================================
function InspectModal:SimulateRemoteInspect(targetClass)
    local simClass = string.upper(targetClass or "ROGUE")
    if simClass == "" or not (GLF.TalentDB and GLF.TalentDB.Classes and GLF.TalentDB.Classes[simClass]) then
        simClass = "ROGUE"
    end

    local simName = "Simulated " .. string.sub(simClass, 1, 1) .. string.lower(string.sub(simClass, 2)) .. " Peer"

    -- Realistic iconic gear sets for each class
    local gearSets = {
        ["ROGUE"] = {
            [1] = 16821,  -- Shadowcraft Cap
            [2] = 19491,  -- Amulet of the Darkmoon
            [3] = 16823,  -- Shadowcraft Spaulders
            [15] = 13340, -- Cape of the Black Baron
            [5] = 16820,  -- Shadowcraft Tunic
            [9] = 16825,  -- Shadowcraft Bracers
            [10] = 16826, -- Shadowcraft Gloves
            [6] = 16827,  -- Shadowcraft Belt
            [7] = 16822,  -- Shadowcraft Pants
            [8] = 16824,  -- Shadowcraft Boots
            [11] = 19325, -- Don Julio's Band
            [12] = 13098, -- Painweaver Band
            [13] = 13965, -- Blackhand's Breadth
            [14] = 11815, -- Hand of Justice
            [16] = 18838, -- Perdition's Blade
            [17] = 18805, -- Core Hound Tooth
            [18] = 17069, -- Striker's Mark
        },
        ["WARRIOR"] = {
            [1] = 16731,  -- Helm of Valor
            [2] = 18404,  -- Onyxia Tooth Pendant
            [3] = 16733,  -- Spaulders of Valor
            [15] = 17107, -- Dragon's Blood Cape
            [5] = 16730,  -- Breastplate of Valor
            [9] = 16735,  -- Bracers of Valor
            [10] = 16737, -- Gauntlets of Valor
            [6] = 16736,  -- Belt of Valor
            [7] = 16732,  -- Legplates of Valor
            [8] = 16734,  -- Boots of Valor
            [11] = 19325, -- Don Julio's Band
            [12] = 19384, -- Master Dragonslayer's Ring
            [13] = 11815, -- Hand of Justice
            [14] = 13965, -- Blackhand's Breadth
            [16] = 19364, -- Ashkandi, Greatsword of the Brotherhood
            [18] = 17069, -- Striker's Mark
        },
        ["WARLOCK"] = {
            [1] = 16698,  -- Dreadmist Mask
            [2] = 18814,  -- Choker of the Fire Lord
            [3] = 16701,  -- Dreadmist Mantle
            [15] = 19378, -- Cloak of the Brood Lord
            [5] = 16699,  -- Dreadmist Robe
            [9] = 16700,  -- Dreadmist Bracers
            [10] = 16705, -- Dreadmist Wraps
            [6] = 16702,  -- Dreadmist Belt
            [7] = 16703,  -- Dreadmist Leggings
            [8] = 16704,  -- Dreadmist Sandals
            [11] = 19147, -- Ring of Spell Power
            [12] = 19382, -- Band of Dark Dominion
            [13] = 18820, -- Talisman of Ephemeral Power
            [14] = 12930, -- Briarwood Reed
            [16] = 18842, -- Staff of Dominance
            [18] = 18704, -- Touch of Chaos
        },
    }

    local items = gearSets[simClass] or gearSets["ROGUE"]
    local gearItems = {}
    for slotId, itemId in pairs(items) do
        table.insert(gearItems, string.format("%d:%d:0", slotId, itemId))
    end

    -- Generate synthetic talent data from TalentDB
    local dbClass = GLF.TalentDB and GLF.TalentDB.Classes and GLF.TalentDB.Classes[simClass]
    local treeParts = {}
    if dbClass then
        local targetPoints = { 31, 20, 0 }
        for tIdx = 1, 3 do
            local sp = dbClass[tIdx]
            if sp then
                local spent = {}
                local ptsToSpend = targetPoints[tIdx] or 0
                local currentSpent = 0

                if sp.talents and ptsToSpend > 0 then
                    local sortedNodes = {}
                    for nId, tData in pairs(sp.talents) do
                        table.insert(sortedNodes, { id = nId, data = tData })
                    end
                    table.sort(sortedNodes, function(a, b)
                        if (a.data.row or 1) ~= (b.data.row or 1) then
                            return (a.data.row or 1) < (b.data.row or 1)
                        end
                        return (a.data.col or 1) < (b.data.col or 1)
                    end)

                    for _, item in ipairs(sortedNodes) do
                        if currentSpent >= ptsToSpend then break end
                        local tData = item.data
                        local maxR = tData.maxRank or 1
                        local rToGive = math.min(maxR, ptsToSpend - currentSpent)
                        if rToGive > 0 then
                            currentSpent = currentSpent + rToGive
                            table.insert(spent, string.format("%d:%d:%d:%d:%d:%s:%s:%d",
                                item.id, rToGive, maxR,
                                tData.row or 1, tData.col or 1,
                                tData.icon or "", tData.name or "", tData.spellID or 0))
                        end
                    end
                end

                local specIcon = (InspectModal.GetSpecIconForClassTree and InspectModal.GetSpecIconForClassTree(simClass, tIdx)) or "Interface\\Icons\\INV_Misc_QuestionMark"
                table.insert(treeParts, string.format("%s=%d=%s=%s", sp.name or "Spec", currentSpent, specIcon, table.concat(spent, ",")))
            end
        end
    end

    local simStats = {
        ["ROGUE"]   = "3850:100:3:110:285:230:45:55:2450:780:0:22.4;300:19.4:6.5:0.0:45:20:15:50:10:0;135:252:2.60:98:185:1.80:75:140:2.50;Daggers,300,300^Swords,300,300^Bows,300,300^Defense,300,300",
        ["WARRIOR"] = "4650:100:1:245:120:320:35:45:5800:690:0:18.2;300:7.2:8.6:15.4:55:35:40:30:15:0;185:345:3.60:0:0:0:85:160:2.80;Two-Handed Swords,300,300^Axes,300,300^Shields,300,300^Defense,300,300",
        ["WARLOCK"] = "3420:4150:0:55:60:210:285:215:1120:110:310:12.8;300:3.5:0.0:0.0:60:20:30:85:25:0;55:95:2.00:0:0:0:68:126:1.70;Wands,300,300^Staves,300,300^Daggers,300,300^Defense,300,300",
    }

    local payload = {
        target = simName,
        class = simClass,
        race = (simClass == "WARLOCK" or simClass == "WARRIOR") and "Human" or "NightElf",
        sex = 2,
        level = 60,
        gear = table.concat(gearItems, ";"),
        talents = table.concat(treeParts, ";"),
        stats = simStats[simClass] or simStats["ROGUE"],
        updatedAt = time(),
    }

    GLF:Print(string.format("|cff66CCFF[Inspect Simulation]|r Launching 100%% authentic remote inspection test for |cffFFD700%s|r (%s)...", simName, simClass))
    GLF:Print("|cff8892A0[Inspect Simulation]|r Preloading item models and testing DressUp mannequin TryOn pipeline...")

    -- 1. Ingest payload through the exact P2P response pipeline (preloads items & caches wire data)
    self:OnSyncInspectResponse(payload, simName)

    -- 2. Open modal in remote view mode (isSyncUpdate = true reads from cache without dispatching network request)
    self:InspectCharacter(simName, false, true)
end

-- ============================================================================
-- Guild Armory Inverted Push Crawler (v1.7.0 Architecture)
-- Distributed, non-blocking armory synchronization for 1000-member guilds.
-- Guarantees < 2 minute completion, zero server flood, combat-gated execution.
-- ============================================================================

GLF.ArmoryCrawler = {
    activeCrawl = nil,
    relayQueue = {},
    relayTimer = nil,
    pendingCombatResponse = nil,
}

function GLF:GetOnlineArmoryCompatibleUserCount()
    local count = 0
    local members = self:GetOnlineGuildMembers() or {}
    local myShort = self:GetPlayerShortName()

    for _, m in ipairs(members) do
        local mName = m.name
        local isMe = self:IsSamePlayer(mName, myShort)
        local ver = self:GetAddonUserVersion(mName)

        -- Strictly only count members running v1.7.0 or higher who actually support Armory Crawling
        if isMe then
            count = count + 1
        elseif ver and self.CompareVersions and self:CompareVersions(ver, "1.7.0") >= 0 then
            count = count + 1
        end
    end

    return math.max(1, count)
end
GLF.GetOnlineAddonUserCount = GLF.GetOnlineArmoryCompatibleUserCount

function GLF.ArmoryCrawler:StartGuildCrawl(force)
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    local rem = (GLF.crawlCooldownUntil or 0) - now
    if rem > 0 and not force then
        return false, string.format("Armory crawl is on cooldown for %d more seconds.", rem)
    end

    if not GLF:IsPlayerOfficerOrGM() then
        return false, GLF.OFFICER_ONLY_REASON
    end

    local gdb = GLF:GetGuildDB()
    local sinceTimestamp = (gdb and gdb.syncState and gdb.syncState.lastArmoryCrawlTime) or 0
    local addonCount = GLF:GetOnlineArmoryCompatibleUserCount()
    local isCold = (sinceTimestamp == 0)

    -- Dynamic window: cold start uses staggered jitter window based on online count; incremental uses 35s
    local windowSec = isCold and math.min(110, math.max(25, math.floor(addonCount * 0.25))) or 35
    local crawlId = string.format("%d_%d", now, math.random(100, 999))

    -- Set 5-minute shared cooldown
    GLF.crawlCooldownUntil = now + 300
    if gdb and gdb.syncState then
        gdb.syncState.lastArmoryCrawlTime = now
    end

    self.activeCrawl = {
        crawlId = crawlId,
        startTime = now,
        windowSec = windowSec,
        receivedCount = 0,
        isCold = isCold,
    }

    -- Cache local player's current gear immediately
    local myShort = GLF:GetPlayerShortName()
    local myPayload, myTs = InspectModal:BuildLocalInspectPayload()
    if myPayload and myPayload ~= "" then
        InspectModal:OnSyncInspectResponse(myPayload, myShort)
    end

    -- Broadcast ARMORY_CHECK on GUILD channel
    local wireMsg = string.format("%d:%d:%s", sinceTimestamp, windowSec, crawlId)
    GLF.SyncEngine:QueueMessage("ARMORY_CHECK", wireMsg, "GUILD", nil, nil, "GLF2")

    local crawlTypeStr = isCold and "Cold Start" or "Incremental"
    GLF:Print(string.format("|cff38D975[Armory Crawl]|r Initiated %s crawl across guild (window: %ds, cooldown: 5m).", crawlTypeStr, windowSec))
    if GLF.UI and GLF.UI.Widgets and GLF.UI.Widgets.ShowNotificationToast then
        GLF.UI.Widgets:ShowNotificationToast("Armory Crawl Started", string.format("%s crawl active (%ds window)", crawlTypeStr, windowSec), "Interface\\Icons\\INV_Misc_GroupLooking")
    end

    -- Timer to conclude crawl and report results
    if C_Timer and C_Timer.After then
        C_Timer.After(windowSec + 4, function()
            if self.activeCrawl and self.activeCrawl.crawlId == crawlId then
                local recCount = self.activeCrawl.receivedCount or 0
                self.activeCrawl = nil
                GLF:Print(string.format("|cff38D975[Armory Crawl Complete]|r Synchronized %d member profile(s).", recCount))
                if GLF.UI and GLF.UI.Widgets and GLF.UI.Widgets.ShowNotificationToast then
                    GLF.UI.Widgets:ShowNotificationToast("Armory Crawl Complete", string.format("Synchronized %d member profile(s).", recCount), "Interface\\Icons\\Spell_Holy_PrayerOfFortitude")
                end
                if GLF.Views and GLF.Views["ALTS"] and GLF.Views["ALTS"].Refresh then
                    GLF.Views["ALTS"]:Refresh()
                end
            end
        end)
    end

    return true
end

function GLF.ArmoryCrawler:OnSyncArmoryCheck(body, sender, channel)
    if not body or not sender then return end
    local cleanSender = GLF:ShortName(sender)

    -- 1. Anti-Spoofing Check: Verify initiating sender is authentic Officer or GM
    if not GLF:IsNameOfficerOrGM(cleanSender) then
        GLF:Debug(string.format("[ArmoryCrawler] Rejected ARMORY_CHECK from non-officer '%s'", cleanSender))
        return
    end

    -- 2. Synchronize 5-minute cooldown across all peers
    local now = GetServerTime()
    if not now or now <= 0 then now = time() end
    GLF.crawlCooldownUntil = now + 300

    -- Don't respond to our own broadcast
    local myShort = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(cleanSender, myShort) then
        return
    end

    -- 3. Parse broadcast arguments: sinceTimestamp, windowSec, crawlId
    local sinceStr, winStr, cId = string.match(body, "^(%d+):(%d+):?(.*)$")
    local sinceTimestamp = tonumber(sinceStr) or 0
    local windowSec = tonumber(winStr) or 35

    -- 4. Check if local gear/talents changed since sinceTimestamp
    local myGearUpdatedAt = GLF.myGearUpdatedAt or 0
    if myGearUpdatedAt == 0 then
        local store = InspectModal.GetInspectedGearStore and InspectModal:GetInspectedGearStore()
        local entry = store and (store[myShort] or store[GLF:GetUnitFullName("player")])
        myGearUpdatedAt = (entry and entry.updatedAt) or now
        GLF.myGearUpdatedAt = myGearUpdatedAt
    end

    if sinceTimestamp > 0 and myGearUpdatedAt <= sinceTimestamp then
        -- Gear and talents unchanged since last crawl! Remain 100% silent (0 network traffic!)
        GLF:Debug(string.format("[ArmoryCrawler] Gear unchanged (%d <= %d). Remaining silent.", myGearUpdatedAt, sinceTimestamp))
        return
    end

    -- 5. Combat Gating: If currently in combat, defer response until combat drops
    if InCombatLockdown() or (UnitAffectingCombat and UnitAffectingCombat("player")) then
        self.pendingCombatResponse = {
            officer = cleanSender,
            windowSec = windowSec,
        }
        GLF:Debug(string.format("[ArmoryCrawler] In combat. Queued deferred crawl response for %s upon combat drop.", cleanSender))
        return
    end

    -- 6. Dynamic Jitter: Pick random delay between 1 and windowSec to smooth inbound traffic
    local jitter = math.random(1, math.max(2, windowSec))
    if C_Timer and C_Timer.After then
        C_Timer.After(jitter, function()
            self:SendCrawlResponse(cleanSender)
        end)
    else
        self:SendCrawlResponse(cleanSender)
    end
end

function GLF.ArmoryCrawler:SendCrawlResponse(officerName)
    if not officerName or officerName == "" then return end

    -- Verify combat state again at timer execution
    if InCombatLockdown() or (UnitAffectingCombat and UnitAffectingCombat("player")) then
        self.pendingCombatResponse = {
            officer = officerName,
            windowSec = 5,
        }
        return
    end

    local payload = InspectModal:BuildLocalInspectPayload()
    if not payload or payload == "" then return end

    if GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
        GLF.SyncEngine:QueueMessage("INSPECT_RES", payload, "WHISPER", officerName, nil, "GLF2")
        GLF:Debug(string.format("[ArmoryCrawler] Transmitted binary profile response to officer %s", officerName))
    end
end

-- ============================================================================
-- Token Bucket Relay to OFFICER Channel (1 profile/sec)
-- Smoothly replicates crawled profiles to other online officers without flooding
-- ============================================================================
function GLF.ArmoryCrawler:EnqueueOfficerRelay(target, rawPayload)
    if not IsInGuild() or not GLF:IsPlayerOfficerOrGM() then return end
    if not target or not rawPayload or rawPayload == "" then return end

    table.insert(self.relayQueue, {
        target = target,
        payload = rawPayload,
    })

    self:StartRelayTicker()
end

function GLF.ArmoryCrawler:StartRelayTicker()
    if self.relayTimer or #self.relayQueue == 0 then return end
    if not (C_Timer and C_Timer.NewTicker) then return end

    self.relayTimer = C_Timer.NewTicker(1.0, function()
        local item = table.remove(self.relayQueue, 1)
        if item then
            if IsInGuild() and GLF.SyncEngine and GLF.SyncEngine.QueueMessage then
                local relayWire = item.target .. ":" .. item.payload
                GLF.SyncEngine:QueueMessage("ARMORY_RELAY", relayWire, "OFFICER", nil, nil, "GLF2")
            end
        else
            if self.relayTimer then
                self.relayTimer:Cancel()
                self.relayTimer = nil
            end
        end
    end)
end

function GLF.ArmoryCrawler:OnSyncArmoryRelay(body, sender, channel)
    if not body or not sender then return end
    local cleanSender = GLF:ShortName(sender)

    -- Reject forged relay messages from non-officers
    if not GLF:IsNameOfficerOrGM(cleanSender) then return end

    -- Don't process our own relay
    local myShort = GLF:GetPlayerShortName()
    if GLF:IsSamePlayer(cleanSender, myShort) then return end

    local target, payload = string.match(body, "^([^:]+):(.+)$")
    if not target or not payload then return end

    local rec, cleanTarget = InspectModal:DecodeInspectPayload(payload, target)
    if not rec then return end

    -- Last-Write-Wins: Store only if newer or equal to existing
    local store = InspectModal.GetInspectedGearStore and InspectModal:GetInspectedGearStore()
    if store then
        local existing = store[cleanTarget] or store[target]
        if not existing or (rec.updatedAt or 0) >= (existing.updatedAt or 0) then
            store[cleanTarget] = rec
            if target and target ~= cleanTarget then
                store[target] = rec
            end
            GLF:Debug(string.format("[ArmoryRelay] Replicated profile for %s (updatedAt: %d)", cleanTarget, rec.updatedAt or 0))
        end
    end

    -- If inspect modal is open and viewing this target, refresh display
    if InspectModal.frame and InspectModal.frame:IsShown() and InspectModal.currentCharacter then
        if GLF:IsSamePlayer(InspectModal.currentCharacter, cleanTarget) or GLF:IsSamePlayer(InspectModal.currentCharacter, target) then
            InspectModal:InspectCharacter(InspectModal.currentCharacter, false, true)
        end
    end
end

-- Hook PLAYER_REGEN_ENABLED to deliver deferred combat responses
GLF:RegisterGameEvent("PLAYER_REGEN_ENABLED", function()
    if GLF.ArmoryCrawler and GLF.ArmoryCrawler.pendingCombatResponse then
        local pending = GLF.ArmoryCrawler.pendingCombatResponse
        GLF.ArmoryCrawler.pendingCombatResponse = nil
        local delay = math.random(1, 3)
        if C_Timer and C_Timer.After then
            C_Timer.After(delay, function()
                if not InCombatLockdown() then
                    GLF.ArmoryCrawler:SendCrawlResponse(pending.officer)
                end
            end)
        else
            GLF.ArmoryCrawler:SendCrawlResponse(pending.officer)
        end
    end
end)

