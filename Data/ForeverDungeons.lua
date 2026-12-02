-- ============================================================================
-- Guild Ledger: Forever - Data/ForeverDungeons.lua
-- Complete Dungeon Catalog for WoW: Forever (Classic + 9 New Forever Dungeons)
-- ============================================================================

local _, GLF = ...

GLF.Data.Dungeons = {
    -- Leveling Dungeons (13 - 35)
    { key = "RFC",   name = "Ragefire Chasm",              minLevel = 13, maxLevel = 18, zone = "Orgrimmar",           isForeverNew = false },
    { key = "HOT",   name = "Hall of Thanes",              minLevel = 13, maxLevel = 20, zone = "Ironforge",           isForeverNew = true  },
    { key = "ROL",   name = "Ruins of Lordaeron",          minLevel = 15, maxLevel = 22, zone = "Tirisfal Glades",     isForeverNew = true  },
    { key = "DM",    name = "The Deadmines",               minLevel = 17, maxLevel = 24, zone = "Westfall",            isForeverNew = false },
    { key = "WC",    name = "Wailing Caverns",             minLevel = 17, maxLevel = 24, zone = "The Barrens",         isForeverNew = false },
    { key = "SFK",   name = "Shadowfang Keep",             minLevel = 22, maxLevel = 30, zone = "Silverpine Forest",   isForeverNew = false },
    { key = "BFD",   name = "Blackfathom Deeps",           minLevel = 24, maxLevel = 32, zone = "Ashenvale",           isForeverNew = false },
    { key = "EXS",   name = "Excavation Site",             minLevel = 26, maxLevel = 33, zone = "Wetlands",            isForeverNew = true  },
    { key = "STOCK", name = "The Stockade",                minLevel = 24, maxLevel = 32, zone = "Stormwind City",      isForeverNew = false },
    { key = "COD",   name = "City of Dalaran",             minLevel = 28, maxLevel = 35, zone = "Alterac Mountains",   isForeverNew = true  },
    { key = "GNOM",  name = "Gnomeregan",                  minLevel = 29, maxLevel = 38, zone = "Dun Morogh",          isForeverNew = false },
    { key = "RFK",   name = "Razorfen Kraul",              minLevel = 29, maxLevel = 38, zone = "The Barrens",         isForeverNew = false },

    -- Mid-Range Dungeons (30 - 52)
    { key = "SM_GY", name = "Scarlet Monastery: Graveyard",minLevel = 30, maxLevel = 36, zone = "Tirisfal Glades",     isForeverNew = false },
    { key = "SM_LIB",name = "Scarlet Monastery: Library",  minLevel = 32, maxLevel = 39, zone = "Tirisfal Glades",     isForeverNew = false },
    { key = "TDC",   name = "The Drowned City",            minLevel = 35, maxLevel = 42, zone = "Stranglethorn Vale",  isForeverNew = true  },
    { key = "SM_ARM",name = "Scarlet Monastery: Armory",   minLevel = 36, maxLevel = 42, zone = "Tirisfal Glades",     isForeverNew = false },
    { key = "SM_CAT",name = "Scarlet Monastery: Cathedral",minLevel = 38, maxLevel = 45, zone = "Tirisfal Glades",     isForeverNew = false },
    { key = "RFD",   name = "Razorfen Downs",              minLevel = 37, maxLevel = 46, zone = "The Barrens",         isForeverNew = false },
    { key = "KDS",   name = "Krol'dok Stronghold",         minLevel = 40, maxLevel = 47, zone = "The Riverglades",     isForeverNew = true  },
    { key = "ULD",   name = "Uldaman",                     minLevel = 41, maxLevel = 51, zone = "Badlands",            isForeverNew = false },
    { key = "ZF",    name = "Zul'Farrak",                  minLevel = 44, maxLevel = 54, zone = "Tanaris",             isForeverNew = false },
    { key = "MAUR",  name = "Maraudon",                    minLevel = 46, maxLevel = 55, zone = "Desolace",            isForeverNew = false },
    { key = "AIP",   name = "Alcaz Island Prison",         minLevel = 48, maxLevel = 55, zone = "Dustwallow Marsh",    isForeverNew = true  },
    { key = "ST",    name = "Temple of Atal'Hakkar",       minLevel = 50, maxLevel = 56, zone = "Swamp of Sorrows",    isForeverNew = false },

    -- Endgame / Pre-BiS Dungeons (52 - 60)
    { key = "BRD",   name = "Blackrock Depths",            minLevel = 52, maxLevel = 60, zone = "Blackrock Mountain",  isForeverNew = false },
    { key = "BMH",   name = "Blackmaw Hold",               minLevel = 55, maxLevel = 60, zone = "Azshara",             isForeverNew = true  },
    { key = "LBRS",  name = "Lower Blackrock Spire",       minLevel = 55, maxLevel = 60, zone = "Blackrock Mountain",  isForeverNew = false },
    { key = "DM_E",  name = "Dire Maul: East",             minLevel = 55, maxLevel = 60, zone = "Feralas",             isForeverNew = false },
    { key = "DM_W",  name = "Dire Maul: West",             minLevel = 57, maxLevel = 60, zone = "Feralas",             isForeverNew = false },
    { key = "DM_N",  name = "Dire Maul: North (Tribute)",  minLevel = 57, maxLevel = 60, zone = "Feralas",             isForeverNew = false },
    { key = "STRAT", name = "Stratholme (Live / Undead)",  minLevel = 58, maxLevel = 60, zone = "Eastern Plaguelands", isForeverNew = false },
    { key = "SCHOLO",name = "Scholomance",                 minLevel = 58, maxLevel = 60, zone = "Western Plaguelands", isForeverNew = false },
    { key = "SHT",   name = "Shaper's Terrace",            minLevel = 58, maxLevel = 60, zone = "Un'Goro Crater",      isForeverNew = true  },
    { key = "UBRS",  name = "Upper Blackrock Spire (10)",  minLevel = 58, maxLevel = 60, zone = "Blackrock Mountain",  isForeverNew = false },
}

GLF.Data.DungeonByKey = {}
for _, d in ipairs(GLF.Data.Dungeons) do
    GLF.Data.DungeonByKey[d.key] = d
end

function GLF:GetDungeonInfo(key)
    return self.Data.DungeonByKey[key]
end
