-- ============================================================================
-- Guild Ledger: Forever - Data/ForeverBattlegrounds.lua
-- Battleground & World PvP Catalog for WoW: Forever (WSG, AB, AV, WPvP)
-- ============================================================================

local _, GLF = ...

GLF.Data = GLF.Data or {}

GLF.Data.Battlegrounds = {
    -- Warsong Gulch (10v10 Capture the Flag)
    {
        key = "WSG",
        name = "Warsong Gulch",
        category = "BG",
        maxSize = 10,
        icon = "Interface\\Icons\\INV_BannerPVP_02",
        zone = "Ashenvale / Barrens",
        brackets = {
            { key = "WSG_19", label = "WSG (10-19)", minLevel = 10, maxLevel = 19 },
            { key = "WSG_29", label = "WSG (20-29)", minLevel = 20, maxLevel = 29 },
            { key = "WSG_39", label = "WSG (30-39)", minLevel = 30, maxLevel = 39 },
            { key = "WSG_49", label = "WSG (40-49)", minLevel = 40, maxLevel = 49 },
            { key = "WSG_59", label = "WSG (50-59)", minLevel = 50, maxLevel = 59 },
            { key = "WSG_60", label = "WSG (Level 60)", minLevel = 60, maxLevel = 60 },
        },
    },

    -- Arathi Basin (15v15 Resource Domination)
    {
        key = "AB",
        name = "Arathi Basin",
        category = "BG",
        maxSize = 15,
        icon = "Interface\\Icons\\INV_Jewelry_Amulet_07",
        zone = "Arathi Highlands",
        brackets = {
            { key = "AB_29", label = "Arathi Basin (20-29)", minLevel = 20, maxLevel = 29 },
            { key = "AB_39", label = "Arathi Basin (30-39)", minLevel = 30, maxLevel = 39 },
            { key = "AB_49", label = "Arathi Basin (40-49)", minLevel = 40, maxLevel = 49 },
            { key = "AB_59", label = "Arathi Basin (50-59)", minLevel = 50, maxLevel = 59 },
            { key = "AB_60", label = "Arathi Basin (Level 60)", minLevel = 60, maxLevel = 60 },
        },
    },

    -- Alterac Valley (40v40 Epic Warfare)
    {
        key = "AV",
        name = "Alterac Valley",
        category = "BG",
        maxSize = 40,
        icon = "Interface\\Icons\\INV_Jewelry_Necklace_21",
        zone = "Alterac Mountains",
        brackets = {
            { key = "AV_60", label = "Alterac Valley (51-60)", minLevel = 51, maxLevel = 60 },
        },
    },

    -- World PvP / Guild Defense Hotspots
    {
        key = "WPVP_TM",
        name = "Southshore vs Tarren Mill",
        category = "WPVP",
        maxSize = 40,
        icon = "Interface\\Icons\\Spell_Shadow_DeathScream",
        zone = "Hillsbrad Foothills",
        brackets = {
            { key = "WPVP_TM_ALL", label = "Tarren Mill War (Any Level)", minLevel = 20, maxLevel = 60 },
        },
    },
    {
        key = "WPVP_STV",
        name = "Stranglethorn Vale (Gank Defense)",
        category = "WPVP",
        maxSize = 10,
        icon = "Interface\\Icons\\Ability_Rogue_Ambush",
        zone = "Stranglethorn Vale",
        brackets = {
            { key = "WPVP_STV_ALL", label = "STV Defense / Hunt (30-60)", minLevel = 30, maxLevel = 60 },
        },
    },
    {
        key = "WPVP_CUSTOM",
        name = "World PvP / Guild Defense (Custom)",
        category = "WPVP",
        maxSize = 40,
        icon = "Interface\\Icons\\achievement_arena_2v2_1",
        zone = "World",
        brackets = {
            { key = "WPVP_CUSTOM_ANY", label = "Custom World Defense (Any)", minLevel = 1, maxLevel = 60 },
        },
    },
}

-- Flattened list of selectable PvP activities (by bracket)
GLF.Data.PvPActivities = {}
GLF.Data.PvPActivityByKey = {}

for _, bg in ipairs(GLF.Data.Battlegrounds) do
    for _, brk in ipairs(bg.brackets) do
        local act = {
            key = brk.key,
            bgKey = bg.key,
            bgName = bg.name,
            label = brk.label,
            category = bg.category,
            maxSize = bg.maxSize,
            icon = bg.icon,
            zone = bg.zone,
            minLevel = brk.minLevel,
            maxLevel = brk.maxLevel,
        }
        table.insert(GLF.Data.PvPActivities, act)
        GLF.Data.PvPActivityByKey[brk.key] = act
    end
end

function GLF:GetPvPActivityInfo(key)
    return self.Data.PvPActivityByKey[key]
end

function GLF:GetRecommendedPvPActivity(playerLevel)
    playerLevel = playerLevel or (UnitLevel and UnitLevel("player")) or 60
    for _, act in ipairs(self.Data.PvPActivities) do
        if act.category == "BG" and playerLevel >= act.minLevel and playerLevel <= act.maxLevel then
            return act.key
        end
    end
    return "WSG_19"
end
