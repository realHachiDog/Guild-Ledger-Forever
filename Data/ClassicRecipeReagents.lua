-- ============================================================================
-- Guild Ledger: Forever - Data/ClassicRecipeReagents.lua
-- Built-in Seed Database of Essential Classic & WoW: Forever Recipes & Reagents
-- High-demand endgame consumables, enchants, bags, gear, and engineering items.
-- Automatically enriches globalRecipeReagents on first boot with 0 network latency!
-- ============================================================================

local _, GLF = ...

GLF.ClassicRecipeReagents = {
    -- ========================================================================
    -- ENCHANTING
    -- ========================================================================
    ["Runed Copper Rod"] = {
        prof = "Enchanting",
        outputItemID = 6218,
        mats = {
            { itemID = 6217, name = "Copper Rod", count = 1 },
            { itemID = 10940, name = "Strange Dust", count = 1 },
            { itemID = 10938, name = "Lesser Magic Essence", count = 1 },
        }
    },
    ["Runed Silver Rod"] = {
        prof = "Enchanting",
        outputItemID = 6339,
        mats = {
            { itemID = 6338, name = "Silver Rod", count = 1 },
            { itemID = 10940, name = "Strange Dust", count = 6 },
            { itemID = 10939, name = "Greater Magic Essence", count = 3 },
            { itemID = 1210, name = "Shadowgem", count = 1 },
        }
    },
    ["Runed Golden Rod"] = {
        prof = "Enchanting",
        outputItemID = 11130,
        mats = {
            { itemID = 11128, name = "Golden Rod", count = 1 },
            { itemID = 11083, name = "Soul Dust", count = 2 },
            { itemID = 11082, name = "Greater Astral Essence", count = 2 },
            { itemID = 5498, name = "Iridescent Pearl", count = 1 },
        }
    },
    ["Runed Truesilver Rod"] = {
        prof = "Enchanting",
        outputItemID = 11145,
        mats = {
            { itemID = 11144, name = "Truesilver Rod", count = 1 },
            { itemID = 11176, name = "Vision Dust", count = 2 },
            { itemID = 11175, name = "Greater Mystic Essence", count = 2 },
            { itemID = 7971, name = "Black Pearl", count = 1 },
        }
    },
    ["Runed Arcanite Rod"] = {
        prof = "Enchanting",
        outputItemID = 16207,
        mats = {
            { itemID = 16206, name = "Arcanite Rod", count = 1 },
            { itemID = 11178, name = "Dream Dust", count = 10 },
            { itemID = 16203, name = "Greater Nether Essence", count = 4 },
            { itemID = 16204, name = "Illusion Dust", count = 4 },
            { itemID = 14344, name = "Large Brilliant Shard", count = 2 },
            { itemID = 13926, name = "Golden Pearl", count = 1 },
        }
    },
    ["Minor Wizard Oil"] = {
        prof = "Enchanting",
        outputItemID = 20744,
        mats = {
            { itemID = 2447, name = "Peacebloom", count = 2 },
            { itemID = 765, name = "Silverleaf", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Lesser Wizard Oil"] = {
        prof = "Enchanting",
        outputItemID = 20746,
        mats = {
            { itemID = 3820, name = "Stranglekelp", count = 3 },
            { itemID = 3355, name = "Wild Steelbloom", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Wizard Oil"] = {
        prof = "Enchanting",
        outputItemID = 20750,
        mats = {
            { itemID = 4625, name = "Firebloom", count = 3 },
            { itemID = 13464, name = "Golden Sansam", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Brilliant Wizard Oil"] = {
        prof = "Enchanting",
        outputItemID = 20749,
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 2 },
            { itemID = 4625, name = "Firebloom", count = 3 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Minor Mana Oil"] = {
        prof = "Enchanting",
        outputItemID = 20745,
        mats = {
            { itemID = 785, name = "Mageroyal", count = 3 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Lesser Mana Oil"] = {
        prof = "Enchanting",
        outputItemID = 20747,
        mats = {
            { itemID = 3818, name = "Fadeleaf", count = 3 },
            { itemID = 3355, name = "Wild Steelbloom", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Brilliant Mana Oil"] = {
        prof = "Enchanting",
        outputItemID = 20748,
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 2 },
            { itemID = 8831, name = "Purple Lotus", count = 3 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Enchant Weapon - Crusader"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 4 },
            { itemID = 12811, name = "Righteous Orb", count = 2 },
        }
    },
    ["Enchant Weapon - Healing Power"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 4 },
            { itemID = 16202, name = "Lesser Eternal Essence", count = 4 },
            { itemID = 12808, name = "Essence of Undeath", count = 4 },
            { itemID = 12811, name = "Righteous Orb", count = 2 },
        }
    },
    ["Enchant Weapon - Spell Power"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 4 },
            { itemID = 16203, name = "Greater Nether Essence", count = 12 },
            { itemID = 4625, name = "Firebloom", count = 4 },
            { itemID = 7076, name = "Elemental Earth", count = 4 },
            { itemID = 7080, name = "Elemental Water", count = 4 },
            { itemID = 7069, name = "Elemental Air", count = 4 },
        }
    },
    ["Enchant Weapon - Agility"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 6 },
            { itemID = 16203, name = "Greater Nether Essence", count = 6 },
            { itemID = 16204, name = "Illusion Dust", count = 4 },
            { itemID = 13423, name = "Stonescale Oil", count = 2 },
        }
    },
    ["Enchant 2H Weapon - Agility"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 10 },
            { itemID = 16203, name = "Greater Nether Essence", count = 6 },
            { itemID = 16204, name = "Illusion Dust", count = 14 },
            { itemID = 13423, name = "Stonescale Oil", count = 4 },
        }
    },
    ["Enchant Weapon - Superior Striking"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 2 },
            { itemID = 16203, name = "Greater Nether Essence", count = 10 },
        }
    },
    ["Enchant Weapon - Fiery Weapon"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 11177, name = "Small Radiant Shard", count = 4 },
            { itemID = 7078, name = "Essence of Fire", count = 1 },
        }
    },
    ["Enchant Weapon - Lifestealing"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 6 },
            { itemID = 12808, name = "Essence of Undeath", count = 6 },
            { itemID = 12803, name = "Living Essence", count = 6 },
        }
    },
    ["Enchant Chest - Greater Stats"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 14344, name = "Large Brilliant Shard", count = 4 },
            { itemID = 16203, name = "Greater Nether Essence", count = 10 },
            { itemID = 16204, name = "Illusion Dust", count = 15 },
        }
    },
    ["Enchant Chest - Major Health"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16204, name = "Illusion Dust", count = 6 },
            { itemID = 14343, name = "Small Brilliant Shard", count = 1 },
        }
    },
    ["Enchant Chest - Major Mana"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16203, name = "Greater Nether Essence", count = 3 },
            { itemID = 14343, name = "Small Brilliant Shard", count = 1 },
        }
    },
    ["Enchant Cloak - Greater Resistance"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16202, name = "Lesser Eternal Essence", count = 2 },
            { itemID = 7077, name = "Heart of Fire", count = 1 },
            { itemID = 7076, name = "Elemental Earth", count = 1 },
            { itemID = 7080, name = "Elemental Water", count = 1 },
            { itemID = 7069, name = "Elemental Air", count = 1 },
        }
    },
    ["Enchant Cloak - Subtlety"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 20725, name = "Nexus Crystal", count = 2 },
            { itemID = 14344, name = "Large Brilliant Shard", count = 4 },
            { itemID = 12803, name = "Living Essence", count = 2 },
        }
    },
    ["Enchant Boots - Greater Agility"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16203, name = "Greater Nether Essence", count = 8 },
        }
    },
    ["Enchant Boots - Minor Speed"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 11177, name = "Small Radiant Shard", count = 1 },
            { itemID = 7909, name = "Aquamarine", count = 1 },
            { itemID = 16202, name = "Lesser Eternal Essence", count = 1 },
        }
    },
    ["Enchant Bracer - Superior Stamina"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16204, name = "Illusion Dust", count = 15 },
        }
    },
    ["Enchant Bracer - Superior Strength"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16204, name = "Illusion Dust", count = 6 },
            { itemID = 16203, name = "Greater Nether Essence", count = 6 },
        }
    },
    ["Enchant Gloves - Superior Agility"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 16202, name = "Lesser Eternal Essence", count = 3 },
            { itemID = 16204, name = "Illusion Dust", count = 3 },
        }
    },
    ["Enchant Gloves - Threat"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 20725, name = "Nexus Crystal", count = 4 },
            { itemID = 14344, name = "Large Brilliant Shard", count = 6 },
            { itemID = 16006, name = "Expert Goldminer's Helmet", count = 8 },
        }
    },
    ["Enchant Gloves - Healing Power"] = {
        prof = "Enchanting",
        mats = {
            { itemID = 20725, name = "Nexus Crystal", count = 3 },
            { itemID = 14344, name = "Large Brilliant Shard", count = 8 },
            { itemID = 12811, name = "Righteous Orb", count = 2 },
        }
    },

    -- ========================================================================
    -- ALCHEMY
    -- ========================================================================
    ["Flask of the Titans"] = {
        prof = "Alchemy",
        outputItemID = 13510,
        mats = {
            { itemID = 8845, name = "Gromsblood", count = 30 },
            { itemID = 13423, name = "Stonescale Oil", count = 10 },
            { itemID = 13468, name = "Black Lotus", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Flask of Supreme Power"] = {
        prof = "Alchemy",
        outputItemID = 13512,
        mats = {
            { itemID = 13463, name = "Dreamfoil", count = 30 },
            { itemID = 13465, name = "Mountain Silversage", count = 10 },
            { itemID = 13468, name = "Black Lotus", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Flask of Distilled Wisdom"] = {
        prof = "Alchemy",
        outputItemID = 13511,
        mats = {
            { itemID = 13463, name = "Dreamfoil", count = 30 },
            { itemID = 13467, name = "Icecap", count = 10 },
            { itemID = 13468, name = "Black Lotus", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Flask of Chromatic Resistance"] = {
        prof = "Alchemy",
        outputItemID = 13513,
        mats = {
            { itemID = 13467, name = "Icecap", count = 30 },
            { itemID = 13465, name = "Mountain Silversage", count = 10 },
            { itemID = 13468, name = "Black Lotus", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Greater Fire Protection Potion"] = {
        prof = "Alchemy",
        outputItemID = 13457,
        mats = {
            { itemID = 12190, name = "Dreamless Sleep Potion", count = 1 },
            { itemID = 7068, name = "Elemental Fire", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Greater Nature Protection Potion"] = {
        prof = "Alchemy",
        outputItemID = 13458,
        mats = {
            { itemID = 7076, name = "Elemental Earth", count = 1 },
            { itemID = 13463, name = "Dreamfoil", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Greater Frost Protection Potion"] = {
        prof = "Alchemy",
        outputItemID = 13456,
        mats = {
            { itemID = 7080, name = "Elemental Water", count = 1 },
            { itemID = 13467, name = "Icecap", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Greater Shadow Protection Potion"] = {
        prof = "Alchemy",
        outputItemID = 13459,
        mats = {
            { itemID = 10285, name = "Shadow Silk", count = 1 },
            { itemID = 13463, name = "Dreamfoil", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Greater Arcane Protection Potion"] = {
        prof = "Alchemy",
        outputItemID = 13461,
        mats = {
            { itemID = 11178, name = "Dream Dust", count = 1 },
            { itemID = 13463, name = "Dreamfoil", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Major Healing Potion"] = {
        prof = "Alchemy",
        outputItemID = 13446,
        mats = {
            { itemID = 13464, name = "Golden Sansam", count = 2 },
            { itemID = 13465, name = "Mountain Silversage", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Major Mana Potion"] = {
        prof = "Alchemy",
        outputItemID = 13444,
        mats = {
            { itemID = 13463, name = "Dreamfoil", count = 3 },
            { itemID = 13467, name = "Icecap", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Elixir of the Mongoose"] = {
        prof = "Alchemy",
        outputItemID = 13452,
        mats = {
            { itemID = 13465, name = "Mountain Silversage", count = 2 },
            { itemID = 13466, name = "Plaguebloom", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Greater Arcane Elixir"] = {
        prof = "Alchemy",
        outputItemID = 13454,
        mats = {
            { itemID = 13463, name = "Dreamfoil", count = 3 },
            { itemID = 13465, name = "Mountain Silversage", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Elixir of Giants"] = {
        prof = "Alchemy",
        outputItemID = 9206,
        mats = {
            { itemID = 8838, name = "Sungrass", count = 1 },
            { itemID = 8845, name = "Gromsblood", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Free Action Potion"] = {
        prof = "Alchemy",
        outputItemID = 5634,
        mats = {
            { itemID = 6370, name = "Blackmouth Oil", count = 2 },
            { itemID = 3820, name = "Stranglekelp", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Living Action Potion"] = {
        prof = "Alchemy",
        outputItemID = 20008,
        mats = {
            { itemID = 13467, name = "Icecap", count = 2 },
            { itemID = 13465, name = "Mountain Silversage", count = 2 },
            { itemID = 7077, name = "Heart of Fire", count = 2 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Invisibility Potion"] = {
        prof = "Alchemy",
        outputItemID = 9172,
        mats = {
            { itemID = 8839, name = "Ghost Mushroom", count = 1 },
            { itemID = 8838, name = "Sungrass", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Swiftness Potion"] = {
        prof = "Alchemy",
        outputItemID = 2459,
        mats = {
            { itemID = 2453, name = "Swiftthistle", count = 1 },
            { itemID = 2450, name = "Briarthorn", count = 1 },
            { itemID = 3371, name = "Crystal Vial", count = 1 },
        }
    },
    ["Transmute: Arcanite"] = {
        prof = "Alchemy",
        outputItemID = 12360,
        mats = {
            { itemID = 12359, name = "Thorium Bar", count = 1 },
            { itemID = 12363, name = "Arcane Crystal", count = 1 },
        }
    },

    -- ========================================================================
    -- BLACKSMITHING
    -- ========================================================================
    ["Lionheart Helm"] = {
        prof = "Blacksmithing",
        outputItemID = 12640,
        mats = {
            { itemID = 12360, name = "Arcanite Bar", count = 80 },
            { itemID = 12727, name = "Blue Sapphire", count = 12 },
            { itemID = 12800, name = "Azerothian Diamond", count = 2 },
            { itemID = 12814, name = "Huge Emerald", count = 40 },
        }
    },
    ["Titanic Leggings"] = {
        prof = "Blacksmithing",
        outputItemID = 22385,
        mats = {
            { itemID = 12360, name = "Arcanite Bar", count = 12 },
            { itemID = 7076, name = "Core of Earth", count = 20 },
            { itemID = 12808, name = "Essence of Earth", count = 10 },
            { itemID = 12800, name = "Azerothian Diamond", count = 2 },
        }
    },
    ["Stronghold Gauntlets"] = {
        prof = "Blacksmithing",
        outputItemID = 12639,
        mats = {
            { itemID = 12360, name = "Arcanite Bar", count = 12 },
            { itemID = 12655, name = "Enchanted Thorium Bar", count = 12 },
            { itemID = 12727, name = "Blue Sapphire", count = 4 },
            { itemID = 12800, name = "Azerothian Diamond", count = 2 },
        }
    },
    ["Arcanite Reaper"] = {
        prof = "Blacksmithing",
        outputItemID = 12784,
        mats = {
            { itemID = 12360, name = "Arcanite Bar", count = 20 },
            { itemID = 12644, name = "Dense Grinding Stone", count = 2 },
            { itemID = 12810, name = "Enchanted Leather", count = 6 },
        }
    },
    ["Arcanite Champion"] = {
        prof = "Blacksmithing",
        outputItemID = 12790,
        mats = {
            { itemID = 12360, name = "Arcanite Bar", count = 15 },
            { itemID = 12655, name = "Enchanted Thorium Bar", count = 10 },
            { itemID = 12800, name = "Azerothian Diamond", count = 2 },
        }
    },
    ["Nightfall"] = {
        prof = "Blacksmithing",
        outputItemID = 19169,
        mats = {
            { itemID = 12360, name = "Arcanite Bar", count = 12 },
            { itemID = 11371, name = "Dark Iron Bar", count = 10 },
            { itemID = 17010, name = "Fiery Core", count = 2 },
            { itemID = 17011, name = "Lava Core", count = 2 },
            { itemID = 14344, name = "Large Brilliant Shard", count = 4 },
        }
    },
    ["Sulfuron Hammer"] = {
        prof = "Blacksmithing",
        outputItemID = 17193,
        mats = {
            { itemID = 17203, name = "Sulfuron Ingot", count = 8 },
            { itemID = 11371, name = "Dark Iron Bar", count = 20 },
            { itemID = 12360, name = "Arcanite Bar", count = 50 },
            { itemID = 7078, name = "Essence of Fire", count = 25 },
            { itemID = 11382, name = "Blood of the Mountain", count = 10 },
            { itemID = 17011, name = "Lava Core", count = 10 },
            { itemID = 17010, name = "Fiery Core", count = 10 },
        }
    },
    ["Dark Iron Bracers"] = {
        prof = "Blacksmithing",
        outputItemID = 17014,
        mats = {
            { itemID = 11371, name = "Dark Iron Bar", count = 4 },
            { itemID = 17010, name = "Fiery Core", count = 1 },
            { itemID = 17011, name = "Lava Core", count = 1 },
        }
    },
    ["Dark Iron Helm"] = {
        prof = "Blacksmithing",
        outputItemID = 19148,
        mats = {
            { itemID = 11371, name = "Dark Iron Bar", count = 8 },
            { itemID = 17010, name = "Fiery Core", count = 2 },
            { itemID = 11382, name = "Blood of the Mountain", count = 2 },
        }
    },
    ["Enchanted Thorium Breastplate"] = {
        prof = "Blacksmithing",
        outputItemID = 12618,
        mats = {
            { itemID = 12655, name = "Enchanted Thorium Bar", count = 20 },
            { itemID = 12360, name = "Arcanite Bar", count = 4 },
            { itemID = 12814, name = "Huge Emerald", count = 4 },
            { itemID = 12800, name = "Azerothian Diamond", count = 2 },
        }
    },
    ["Enchanted Thorium Leggings"] = {
        prof = "Blacksmithing",
        outputItemID = 12619,
        mats = {
            { itemID = 12655, name = "Enchanted Thorium Bar", count = 16 },
            { itemID = 12360, name = "Arcanite Bar", count = 4 },
            { itemID = 12727, name = "Blue Sapphire", count = 2 },
            { itemID = 12800, name = "Azerothian Diamond", count = 2 },
        }
    },
    ["Enchanted Thorium Helm"] = {
        prof = "Blacksmithing",
        outputItemID = 12620,
        mats = {
            { itemID = 12655, name = "Enchanted Thorium Bar", count = 16 },
            { itemID = 12360, name = "Arcanite Bar", count = 2 },
            { itemID = 12727, name = "Blue Sapphire", count = 2 },
            { itemID = 14344, name = "Large Brilliant Shard", count = 1 },
        }
    },

    -- ========================================================================
    -- LEATHERWORKING
    -- ========================================================================
    ["Devilsaur Gauntlets"] = {
        prof = "Leatherworking",
        outputItemID = 15063,
        mats = {
            { itemID = 15407, name = "Devilsaur Leather", count = 14 },
            { itemID = 8170, name = "Rugged Leather", count = 24 },
            { itemID = 14341, name = "Rune Thread", count = 1 },
        }
    },
    ["Devilsaur Leggings"] = {
        prof = "Leatherworking",
        outputItemID = 15062,
        mats = {
            { itemID = 15407, name = "Devilsaur Leather", count = 14 },
            { itemID = 8170, name = "Rugged Leather", count = 30 },
            { itemID = 14341, name = "Rune Thread", count = 1 },
        }
    },
    ["Hide of the Wild"] = {
        prof = "Leatherworking",
        outputItemID = 18510,
        mats = {
            { itemID = 15407, name = "Cured Rugged Hide", count = 12 },
            { itemID = 12803, name = "Living Essence", count = 12 },
            { itemID = 10286, name = "Ironweb Spider Silk", count = 4 },
            { itemID = 12810, name = "Enchanted Leather", count = 8 },
            { itemID = 14341, name = "Rune Thread", count = 2 },
        }
    },
    ["Corehound Belt"] = {
        prof = "Leatherworking",
        outputItemID = 19162,
        mats = {
            { itemID = 17012, name = "Corehound Leather", count = 12 },
            { itemID = 17010, name = "Fiery Core", count = 2 },
            { itemID = 17011, name = "Lava Core", count = 2 },
            { itemID = 15407, name = "Cured Rugged Hide", count = 4 },
            { itemID = 14341, name = "Rune Thread", count = 4 },
        }
    },
    ["Shifting Cloak"] = {
        prof = "Leatherworking",
        outputItemID = 18511,
        mats = {
            { itemID = 15407, name = "Cured Rugged Hide", count = 8 },
            { itemID = 12809, name = "Guardian Stone", count = 8 },
            { itemID = 13423, name = "Stonescale Oil", count = 4 },
            { itemID = 14341, name = "Rune Thread", count = 2 },
        }
    },
    ["Warbear Harness"] = {
        prof = "Leatherworking",
        outputItemID = 15064,
        mats = {
            { itemID = 15416, name = "Warbear Leather", count = 28 },
            { itemID = 8170, name = "Rugged Leather", count = 12 },
            { itemID = 14341, name = "Rune Thread", count = 1 },
        }
    },
    ["Warbear Woolies"] = {
        prof = "Leatherworking",
        outputItemID = 15065,
        mats = {
            { itemID = 15416, name = "Warbear Leather", count = 24 },
            { itemID = 8170, name = "Rugged Leather", count = 14 },
            { itemID = 14341, name = "Rune Thread", count = 1 },
        }
    },
    ["Black Dragonscale Breastplate"] = {
        prof = "Leatherworking",
        outputItemID = 15050,
        mats = {
            { itemID = 15414, name = "Black Dragonscale", count = 40 },
            { itemID = 15407, name = "Cured Rugged Hide", count = 3 },
            { itemID = 14341, name = "Rune Thread", count = 3 },
        }
    },
    ["Black Dragonscale Leggings"] = {
        prof = "Leatherworking",
        outputItemID = 15052,
        mats = {
            { itemID = 15414, name = "Black Dragonscale", count = 40 },
            { itemID = 15407, name = "Cured Rugged Hide", count = 3 },
            { itemID = 14341, name = "Rune Thread", count = 3 },
        }
    },
    ["Black Dragonscale Boots"] = {
        prof = "Leatherworking",
        outputItemID = 16984,
        mats = {
            { itemID = 15414, name = "Black Dragonscale", count = 30 },
            { itemID = 15407, name = "Cured Rugged Hide", count = 3 },
            { itemID = 14341, name = "Rune Thread", count = 3 },
        }
    },
    ["Black Dragonscale Shoulders"] = {
        prof = "Leatherworking",
        outputItemID = 15051,
        mats = {
            { itemID = 15414, name = "Black Dragonscale", count = 30 },
            { itemID = 15407, name = "Cured Rugged Hide", count = 3 },
            { itemID = 14341, name = "Rune Thread", count = 3 },
        }
    },
    ["Cured Rugged Hide"] = {
        prof = "Leatherworking",
        outputItemID = 15407,
        mats = {
            { itemID = 8169, name = "Rugged Hide", count = 1 },
            { itemID = 15846, name = "Refined Deeprock Salt", count = 1 },
        }
    },
    ["Rugged Armor Kit"] = {
        prof = "Leatherworking",
        outputItemID = 15564,
        mats = {
            { itemID = 8170, name = "Rugged Leather", count = 5 },
        }
    },
    ["Thick Armor Kit"] = {
        prof = "Leatherworking",
        outputItemID = 8173,
        mats = {
            { itemID = 4304, name = "Thick Leather", count = 5 },
            { itemID = 4291, name = "Silken Thread", count = 1 },
        }
    },

    -- ========================================================================
    -- TAILORING
    -- ========================================================================
    ["Mooncloth"] = {
        prof = "Tailoring",
        outputItemID = 14342,
        mats = {
            { itemID = 14256, name = "Felcloth", count = 2 },
        }
    },
    ["Mooncloth Bag"] = {
        prof = "Tailoring",
        outputItemID = 14155,
        mats = {
            { itemID = 14342, name = "Mooncloth", count = 4 },
            { itemID = 14341, name = "Rune Thread", count = 1 },
        }
    },
    ["Bottomless Bag"] = {
        prof = "Tailoring",
        outputItemID = 14156,
        mats = {
            { itemID = 14342, name = "Mooncloth", count = 8 },
            { itemID = 14047, name = "Runecloth", count = 12 },
            { itemID = 14154, name = "Core Felcloth Bag", count = 2 },
            { itemID = 14341, name = "Rune Thread", count = 2 },
        }
    },
    ["Runecloth Bag"] = {
        prof = "Tailoring",
        outputItemID = 14046,
        mats = {
            { itemID = 14048, name = "Bolt of Runecloth", count = 5 },
            { itemID = 8170, name = "Rugged Leather", count = 2 },
            { itemID = 14341, name = "Rune Thread", count = 1 },
        }
    },
    ["Mageweave Bag"] = {
        prof = "Tailoring",
        outputItemID = 10050,
        mats = {
            { itemID = 4339, name = "Bolt of Mageweave", count = 4 },
            { itemID = 4291, name = "Silken Thread", count = 2 },
        }
    },
    ["Silk Pack"] = {
        prof = "Tailoring",
        outputItemID = 5764,
        mats = {
            { itemID = 4305, name = "Bolt of Silk Cloth", count = 3 },
            { itemID = 8343, name = "Heavy Silken Thread", count = 2 },
        }
    },
    ["Woolen Bag"] = {
        prof = "Tailoring",
        outputItemID = 4240,
        mats = {
            { itemID = 2997, name = "Bolt of Woolen Cloth", count = 3 },
            { itemID = 2321, name = "Fine Thread", count = 1 },
        }
    },
    ["Linen Bag"] = {
        prof = "Tailoring",
        outputItemID = 4238,
        mats = {
            { itemID = 2996, name = "Bolt of Linen Cloth", count = 3 },
            { itemID = 2320, name = "Coarse Thread", count = 1 },
        }
    },
    ["Bloodvine Vest"] = {
        prof = "Tailoring",
        outputItemID = 19682,
        mats = {
            { itemID = 19726, name = "Bloodvine", count = 3 },
            { itemID = 14342, name = "Mooncloth", count = 3 },
            { itemID = 10286, name = "Ironweb Spider Silk", count = 4 },
            { itemID = 14341, name = "Rune Thread", count = 4 },
        }
    },
    ["Bloodvine Leggings"] = {
        prof = "Tailoring",
        outputItemID = 19683,
        mats = {
            { itemID = 19726, name = "Bloodvine", count = 4 },
            { itemID = 14342, name = "Mooncloth", count = 4 },
            { itemID = 10286, name = "Ironweb Spider Silk", count = 4 },
            { itemID = 14341, name = "Rune Thread", count = 4 },
        }
    },
    ["Bloodvine Boots"] = {
        prof = "Tailoring",
        outputItemID = 19684,
        mats = {
            { itemID = 19726, name = "Bloodvine", count = 3 },
            { itemID = 14342, name = "Mooncloth", count = 3 },
            { itemID = 10286, name = "Ironweb Spider Silk", count = 4 },
            { itemID = 14341, name = "Rune Thread", count = 4 },
        }
    },
    ["Robe of the Archmage"] = {
        prof = "Tailoring",
        outputItemID = 14152,
        mats = {
            { itemID = 14048, name = "Bolt of Runecloth", count = 10 },
            { itemID = 7078, name = "Essence of Fire", count = 10 },
            { itemID = 7080, name = "Essence of Water", count = 10 },
            { itemID = 12808, name = "Essence of Earth", count = 10 },
            { itemID = 13423, name = "Stonescale Oil", count = 10 },
            { itemID = 14341, name = "Rune Thread", count = 2 },
        }
    },
    ["Robe of the Void"] = {
        prof = "Tailoring",
        outputItemID = 14153,
        mats = {
            { itemID = 14048, name = "Bolt of Runecloth", count = 40 },
            { itemID = 14256, name = "Felcloth", count = 12 },
            { itemID = 12662, name = "Demonic Rune", count = 20 },
            { itemID = 12808, name = "Essence of Undeath", count = 12 },
            { itemID = 14341, name = "Rune Thread", count = 4 },
        }
    },
    ["Truefaith Vestments"] = {
        prof = "Tailoring",
        outputItemID = 14154,
        mats = {
            { itemID = 14048, name = "Bolt of Runecloth", count = 10 },
            { itemID = 14342, name = "Mooncloth", count = 10 },
            { itemID = 12811, name = "Righteous Orb", count = 4 },
            { itemID = 13926, name = "Golden Pearl", count = 4 },
            { itemID = 16204, name = "Illusion Dust", count = 10 },
            { itemID = 14341, name = "Rune Thread", count = 2 },
        }
    },

    -- ========================================================================
    -- ENGINEERING
    -- ========================================================================
    ["Goblin Sapper Charge"] = {
        prof = "Engineering",
        outputItemID = 10646,
        mats = {
            { itemID = 10559, name = "Mithril Casing", count = 1 },
            { itemID = 10505, name = "Solid Blasting Powder", count = 1 },
            { itemID = 10560, name = "Unstable Trigger", count = 1 },
        }
    },
    ["Dense Dynamite"] = {
        prof = "Engineering",
        outputItemID = 18641,
        mats = {
            { itemID = 18587, name = "Dense Blasting Powder", count = 2 },
            { itemID = 14047, name = "Runecloth", count = 3 },
        }
    },
    ["Solid Dynamite"] = {
        prof = "Engineering",
        outputItemID = 10507,
        mats = {
            { itemID = 10505, name = "Solid Blasting Powder", count = 2 },
            { itemID = 4306, name = "Silk Cloth", count = 1 },
        }
    },
    ["Iron Grenade"] = {
        prof = "Engineering",
        outputItemID = 4390,
        mats = {
            { itemID = 3575, name = "Iron Bar", count = 1 },
            { itemID = 4377, name = "Heavy Blasting Powder", count = 1 },
            { itemID = 4306, name = "Silk Cloth", count = 1 },
        }
    },
    ["Target Dummy"] = {
        prof = "Engineering",
        outputItemID = 4366,
        mats = {
            { itemID = 4371, name = "Bronze Framework", count = 1 },
            { itemID = 4375, name = "Whirring Bronze Gizmo", count = 1 },
            { itemID = 4377, name = "Heavy Blasting Powder", count = 1 },
            { itemID = 2592, name = "Wool Cloth", count = 1 },
        }
    },
    ["Advanced Target Dummy"] = {
        prof = "Engineering",
        outputItemID = 4392,
        mats = {
            { itemID = 4389, name = "Iron Strut", count = 1 },
            { itemID = 4371, name = "Bronze Framework", count = 1 },
            { itemID = 4382, name = "Gyrochronatom", count = 1 },
            { itemID = 4377, name = "Heavy Blasting Powder", count = 1 },
        }
    },
    ["Field Repair Bot 74A"] = {
        prof = "Engineering",
        outputItemID = 18232,
        mats = {
            { itemID = 12359, name = "Thorium Bar", count = 16 },
            { itemID = 7191, name = "Fused Wiring", count = 2 },
            { itemID = 7077, name = "Heart of Fire", count = 1 },
            { itemID = 7076, name = "Elemental Earth", count = 1 },
        }
    },
    ["Salt Shaker"] = {
        prof = "Engineering",
        outputItemID = 15846,
        mats = {
            { itemID = 10559, name = "Mithril Casing", count = 1 },
            { itemID = 4382, name = "Gyrochronatom", count = 1 },
            { itemID = 10560, name = "Unstable Trigger", count = 1 },
            { itemID = 15846, name = "Deeprock Salt", count = 1 },
        }
    },

    -- ========================================================================
    -- FIRST AID & COOKING
    -- ========================================================================
    ["Heavy Runecloth Bandage"] = {
        prof = "First Aid",
        outputItemID = 14530,
        mats = {
            { itemID = 14047, name = "Runecloth", count = 2 },
        }
    },
    ["Runecloth Bandage"] = {
        prof = "First Aid",
        outputItemID = 14529,
        mats = {
            { itemID = 14047, name = "Runecloth", count = 1 },
        }
    },
    ["Heavy Mageweave Bandage"] = {
        prof = "First Aid",
        outputItemID = 8545,
        mats = {
            { itemID = 4338, name = "Mageweave Cloth", count = 2 },
        }
    },
    ["Mageweave Bandage"] = {
        prof = "First Aid",
        outputItemID = 8544,
        mats = {
            { itemID = 4338, name = "Mageweave Cloth", count = 1 },
        }
    },
    ["Heavy Silk Bandage"] = {
        prof = "First Aid",
        outputItemID = 6451,
        mats = {
            { itemID = 4306, name = "Silk Cloth", count = 2 },
        }
    },
    ["Silk Bandage"] = {
        prof = "First Aid",
        outputItemID = 6450,
        mats = {
            { itemID = 4306, name = "Silk Cloth", count = 1 },
        }
    },
    ["Savory Deviate Delight"] = {
        prof = "Cooking",
        outputItemID = 6657,
        mats = {
            { itemID = 6522, name = "Deviate Fish", count = 1 },
            { itemID = 2678, name = "Mild Spices", count = 1 },
        }
    },
    ["Nightfin Soup"] = {
        prof = "Cooking",
        outputItemID = 13931,
        mats = {
            { itemID = 13759, name = "Raw Nightfin Snapper", count = 1 },
            { itemID = 159, name = "Refreshing Spring Water", count = 1 },
        }
    },
    ["Grilled Squid"] = {
        prof = "Cooking",
        outputItemID = 13928,
        mats = {
            { itemID = 13755, name = "Raw Winter Squid", count = 1 },
            { itemID = 3713, name = "Soothing Spices", count = 1 },
        }
    },
    ["Smoked Desert Dumplings"] = {
        prof = "Cooking",
        outputItemID = 20452,
        mats = {
            { itemID = 20424, name = "Sandworm Meat", count = 1 },
            { itemID = 3713, name = "Soothing Spices", count = 1 },
        }
    },
}
