-- ============================================================================
-- Guild Ledger: Forever - Data/WorldMapPOIData.lua
-- Comprehensive World Map Points of Interest (Dungeons, Raids, Flight Masters)
-- Sourced for WoW: Forever (Classic 1-60 + 9 New Forever Dungeons + Flight Network)
-- ============================================================================

local _, GLF = ...

GLF.WorldMapPOIData = GLF.WorldMapPOIData or {}

-- ----------------------------------------------------------------------------
-- 1. Instance Entrances (Dungeons & Raids)
-- Format:
--   { continent, worldX, worldY, { { mapID, name, isRaid, minLevel, maxLevel }, ... } }
--   or { nil, mapX, mapY, { ... }, map = uiMapID }
-- ----------------------------------------------------------------------------
GLF.WorldMapPOIData.instances = {
    -- Classic Dungeons & Raids
    { 0, -231.0, 1571.6, { { 33, "Shadowfang Keep", false, 20, 30 } } },
    { 0, -8762.4, 848.0, { { 34, "Stormwind Stockade", false, 24, 32 } } },
    { 0, -11207.8, 1681.2, { { 36, "Deadmines", false, 17, 26 } } },
    { 1, -751.1, -2209.2, { { 43, "Wailing Caverns", false, 15, 24 } } },
    { 1, -4459.4, -1660.2, { { 47, "Razorfen Kraul", false, 29, 38 } } },
    { 1, 4249.1, 748.4, { { 48, "Blackfathom Deeps", false, 24, 32 } } },
    { 0, -6060.2, -2955.0, { { 70, "Uldaman", false, 41, 51 } } },
    { 0, -5162.7, 931.6, { { 90, "Gnomeregan", false, 29, 38 } } },
    { 0, -10170.1, -3996.0, { { 109, "Sunken Temple", false, 50, 60 } } },
    { 1, -4662.9, -2535.9, { { 129, "Razorfen Downs", false, 37, 46 } } },
    { 0, 2892.2, -811.3, {
        { 189, "Scarlet Monastery - Graveyard", false, 30, 38 },
        { 189, "Scarlet Monastery - Library", false, 33, 41 },
        { 189, "Scarlet Monastery - Armory", false, 36, 44 },
        { 189, "Scarlet Monastery - Cathedral", false, 38, 46 },
    } },
    { 1, -6790.6, -2891.3, { { 209, "Zul'Farrak", false, 44, 54 } } },
    { 0, -7522.5, -1233.0, {
        { 229, "Lower Blackrock Spire", false, 55, 60 },
        { 229, "Upper Blackrock Spire", false, 59, 60 },
        { 409, "Molten Core", true, 60, 60 },
        { 469, "Blackwing Lair", true, 60, 60 },
    } },
    { 0, -7178.1, -928.6, { { 230, "Blackrock Depths", false, 52, 60 } } },
    { 1, -4753.3, -3752.4, { { 249, "Onyxia's Lair", true, 60, 60 } } },
    { 0, 1274.8, -2552.6, { { 289, "Scholomance", false, 58, 60 } } },
    { 0, -11916.1, -1224.6, { { 309, "Zul'Gurub", true, 60, 60 } } },
    { 0, 3392.3, -3378.5, { { 329, "Stratholme", false, 58, 60 } } },
    { 1, -1432.7, 2925.0, { { 349, "Maraudon", false, 46, 55 } } },
    { 1, 1816.8, -4423.4, { { 389, "Ragefire Chasm", false, 13, 18 } } },
    { 1, -3908.0, 1130.0, {
        { 429, "Dire Maul - East", false, 54, 60 },
        { 429, "Dire Maul - West", false, 56, 60 },
        { 429, "Dire Maul - North", false, 56, 60 },
    } },
    { 1, -8114.5, 1526.4, {
        { 509, "Ruins of Ahn'Qiraj", true, 60, 60 },
        { 531, "Ahn'Qiraj Temple", true, 60, 60 },
    } },

    -- 9 New WoW: Forever Custom Dungeons (Direct Zone Map Coordinates)
    { nil, 0.085, 0.593, { { 2959, "City of Dalaran", false, 28, 35 } }, map = 1416 },
    { nil, 0.213, 0.278, { { 2970, "The Drowned City", false, 35, 42 } }, map = 1434 },
    { nil, 0.386, 0.332, { { 2974, "Blackmaw Hold", false, 55, 60 } }, map = 1447 },
    { nil, 0.753, 0.141, { { 2994, "Alcaz Prison", false, 48, 55 } }, map = 1445 },
    { nil, 0.478, 0.562, { { 2998, "Excavation Site: Wetlands", false, 26, 33 } }, map = 1437 },
    { nil, 0.725, 0.114, { { 2999, "Ruins of Lordaeron", false, 15, 22 } }, map = 1458 },
    { nil, 0.481, 0.061, { { 3001, "Shaper's Terrace", false, 58, 60 } }, map = 1449 },
    { nil, 0.375, 0.373, { { 3039, "Krol'dok Stronghold", false, 40, 47 } }, map = 2548 },
    { nil, 0.277, 0.479, { { 3065, "The Hall of Thanes", false, 13, 20 } }, map = 1455 },
}

-- ----------------------------------------------------------------------------
-- 2. Flight Masters (Taxi Nodes)
-- Format:
--   [id] = { name, continentID, worldX, worldY, factionBit (1: Alliance, 2: Horde, 3: Neutral)[, classReq] }
-- ----------------------------------------------------------------------------
GLF.WorldMapPOIData.flightNodes = {
    [2] = { "Stormwind, Elwynn", 0, -8832.8, 478.6, 1 },
    [4] = { "Sentinel Hill, Westfall", 0, -10628.9, 1036.7, 1 },
    [5] = { "Lakeshire, Redridge", 0, -9429.1, -2231.4, 1 },
    [6] = { "Ironforge, Dun Morogh", 0, -4821.8, -1155.4, 1 },
    [7] = { "Menethil Harbor, Wetlands", 0, -3792.3, -783.3, 1 },
    [8] = { "Thelsamar, Loch Modan", 0, -5421.9, -2930.0, 1 },
    [10] = { "The Sepulcher, Silverpine Forest", 0, 478.9, 1536.6, 2 },
    [11] = { "Undercity, Tirisfal", 0, 1568.6, 268.0, 2 },
    [12] = { "Darkshire, Duskwood", 0, -10515.5, -1261.7, 1 },
    [13] = { "Tarren Mill, Hillsbrad", 0, -0.1, -859.9, 2 },
    [14] = { "Southshore, Hillsbrad", 0, -711.5, -515.5, 1 },
    [16] = { "Refuge Pointe, Arathi", 0, -1240.5, -2515.1, 1 },
    [17] = { "Hammerfall, Arathi", 0, -916.3, -3496.9, 2 },
    [18] = { "Booty Bay, Stranglethorn", 0, -14444.3, 509.6, 2 },
    [19] = { "Booty Bay, Stranglethorn", 0, -14473.0, 464.1, 1 },
    [20] = { "Grom'gol, Stranglethorn", 0, -12414.2, 146.3, 2 },
    [21] = { "Kargath, Badlands", 0, -6634.0, -2180.1, 2 },
    [22] = { "Thunder Bluff, Mulgore", 1, -1197.2, 29.7, 2 },
    [23] = { "Orgrimmar, Durotar", 1, 1677.6, -4315.7, 2 },
    [25] = { "Crossroads, The Barrens", 1, -441.8, -2596.1, 2 },
    [26] = { "Auberdine, Darkshore", 1, 6341.4, 557.7, 1 },
    [27] = { "Rut'theran Village, Teldrassil", 1, 8643.6, 841.0, 1 },
    [28] = { "Astranaar, Ashenvale", 1, 2827.3, -289.2, 1 },
    [29] = { "Sun Rock Retreat, Stonetalon Mountains", 1, 966.6, 1040.3, 2 },
    [30] = { "Freewind Post, Thousand Needles", 1, -5407.7, -2414.3, 2 },
    [31] = { "Thalanaar, Feralas", 1, -4491.9, -775.9, 1 },
    [32] = { "Theramore, Dustwallow Marsh", 1, -3825.4, -4516.6, 1 },
    [33] = { "Stonetalon Peak, Stonetalon Mountains", 1, 2681.1, 1461.7, 1 },
    [37] = { "Nijel's Point, Desolace", 1, 139.2, 1325.8, 1 },
    [38] = { "Shadowprey Village, Desolace", 1, -1767.6, 3263.9, 2 },
    [39] = { "Gadgetzan, Tanaris", 1, -7224.0, -3734.6, 1 },
    [40] = { "Gadgetzan, Tanaris", 1, -7048.9, -3780.4, 2 },
    [41] = { "Feathermoon, Feralas", 1, -4373.8, 3338.6, 1 },
    [42] = { "Camp Mojache, Feralas", 1, -4419.9, 199.3, 2 },
    [43] = { "Aerie Peak, The Hinterlands", 0, 283.7, -2002.8, 1 },
    [44] = { "Valormok, Azshara", 1, 3661.5, -4390.4, 2 },
    [45] = { "Nethergarde Keep, Blasted Lands", 0, -11112.2, -3435.7, 1 },
    [48] = { "Bloodvenom Post, Felwood", 1, 5068.4, -337.2, 2 },
    [49] = { "Moonglade", 1, 7458.5, -2487.2, 1 },
    [52] = { "Everlook, Winterspring", 1, 6799.2, -4742.4, 1 },
    [53] = { "Everlook, Winterspring", 1, 6813.1, -4611.1, 2 },
    [55] = { "Brackenwall Village, Dustwallow Marsh", 1, -3147.4, -2842.2, 2 },
    [56] = { "Stonard, Swamp of Sorrows", 0, -10457.0, -3279.2, 2 },
    [58] = { "Zoram'gar Outpost, Ashenvale", 1, 3374.7, 997.0, 2 },
    [59] = { "Dun Baldar, Alterac Valley", 30, 574.2, -46.7, 1 },
    [60] = { "Frostwolf Keep, Alterac Valley", 30, -1335.4, -319.7, 2 },
    [61] = { "Splintertree Post, Ashenvale", 1, 2302.4, -2524.6, 2 },
    [62] = { "Nighthaven, Moonglade", 1, 7793.6, -2403.5, 1, "DRUID" },
    [63] = { "Nighthaven, Moonglade", 1, 7787.7, -2404.1, 2, "DRUID" },
    [64] = { "Talrendis Point, Azshara", 1, 2722.0, -3880.6, 1 },
    [65] = { "Talonbranch Glade, Felwood", 1, 6205.9, -1949.6, 1 },
    [66] = { "Chillwind Camp, Western Plaguelands", 0, 931.3, -1430.1, 1 },
    [67] = { "Light's Hope Chapel, Eastern Plaguelands", 0, 2271.1, -5340.8, 1 },
    [68] = { "Light's Hope Chapel, Eastern Plaguelands", 0, 2327.4, -5286.9, 2 },
    [69] = { "Moonglade", 1, 7470.4, -2123.4, 2 },
    [70] = { "Flame Crest, Burning Steppes", 0, -7504.0, -2187.5, 2 },
    [71] = { "Morgan's Vigil, Burning Steppes", 0, -8364.6, -2738.4, 1 },
    [72] = { "Cenarion Hold, Silithus", 1, -6811.4, 836.7, 2 },
    [73] = { "Cenarion Hold, Silithus", 1, -6761.8, 772.0, 1 },
    [74] = { "Thorium Point, Searing Gorge", 0, -6552.6, -1168.3, 1 },
    [75] = { "Thorium Point, Searing Gorge", 0, -6554.9, -1100.1, 2 },
    [76] = { "Revantusk Village, The Hinterlands", 0, -635.3, -4720.5, 2 },
    [77] = { "Camp Taurajo, The Barrens", 1, -2380.7, -1882.7, 2 },
    [79] = { "Marshal's Refuge, Un'Goro Crater", 1, -6113.8, -1142.7, 3 },
    [80] = { "Ratchet, The Barrens", 1, -894.6, -3773.0, 3 },
    [559] = { "Summit of Eternity, Mount Hyjal", 1, 5283.2, -3306.7, 3 },
    [3203] = { "Rog'mar, Riverglades", 0, -7923.7, -4783.0, 2 },
    [3242] = { "Tainted Foothills, Mount Hyjal", 1, 4393.5, -2836.4, 3 },
    [3276] = { "Farholde Keep, Riverglades", 0, -9104.1, -4830.5, 1 },
}
