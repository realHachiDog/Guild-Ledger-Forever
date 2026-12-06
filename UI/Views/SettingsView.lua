-- ============================================================================
-- Guild Ledger: Forever - UI/Views/SettingsView.lua
-- Modern 5-Tab Settings & Preferences View:
--   1. GPS & Travel   (3D Arrow, Auto-Pin, /way, Teleports, Map/Minimap Lines,
--                      Flight HUD, Taxi Highlight, Deeprun Tram, Help Auto-GPS)
--   2. Map & Party    (Location Bridge, Party Routes, Map Buttons, Member Pins,
--                      Dungeons, Known vs Undiscovered Flight Masters)
--   3. Alerts & Audio (LFG Toast/Sound, I Need Help Toast, Achievement Banner/Sound,
--                      Officer Invite Tickets)
--   4. System & UI    (Language, Minimap Icon, Guild-Only Chat Badges, Layer Hop,
--                      Manual Sync, Wizard, Diagnostics)
--   5. Rank Badges    (Guild Master PvP Rank Badge Customization)
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme
local Widgets = GLF.UI.Widgets
local L = GLF.L

local SettingsView = {
    activeTab = "NAV",
}
GLF.Views["SETTINGS"] = SettingsView

local function GetS()
    if GLF and GLF.db then
        GLF.db.settings = GLF.db.settings or {}
        return GLF.db.settings
    end
    return {}
end

local function CreateCard(parent, titleText, subText, borderColor)
    local card = CreateFrame("Frame", nil, parent)
    card._glfFrame = true
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, -4)
    card:SetPoint("RIGHT", parent, "RIGHT", -4, 0)
    Theme:ApplyPanelStyle(card, Theme.bgCard, borderColor or Theme.borderSubtle)

    local hdr = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(hdr) end
    hdr:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -12)
    hdr:SetText(titleText)

    local sub = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(sub) end
    sub:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -3)
    sub:SetPoint("RIGHT", card, "RIGHT", -14, 0)
    sub:SetJustifyH("LEFT")
    sub:SetText(subText or "")

    card._nextY = -50
    card.hdr = hdr
    card.sub = sub
    return card
end

local function AddRow(card, titleText, subText, height)
    local h = height or 40
    local row = CreateFrame("Frame", nil, card)
    row._glfFrame = true
    row:SetPoint("TOPLEFT", card, "TOPLEFT", 14, card._nextY)
    row:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, card._nextY)
    row:SetHeight(h)

    local t = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(t) end
    t:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    t:SetText(titleText or "")
    row.title = t

    local s = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(s) end
    s:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -2)
    s:SetPoint("RIGHT", row, "RIGHT", -230, 0)
    s:SetJustifyH("LEFT")
    s:SetText(subText or "")
    row.sub = s

    card._nextY = card._nextY - h - 8
    card:SetHeight(math.abs(card._nextY) + 12)
    return row
end

local function AddToggleRow(card, titleText, subText, pillLabel, initialChecked, onChanged)
    local row = AddRow(card, titleText, subText, 40)
    local toggle = Widgets:CreateTogglePill(row, pillLabel, 110, 24, initialChecked, onChanged)
    toggle:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.toggle = toggle
    return row, toggle
end

function SettingsView:Create(parent)
    local f = CreateFrame("Frame", nil, parent)
    f._glfFrame = true
    f:SetAllPoints(parent)
    self.frame = f

    -- Top Header Panel
    local header = CreateFrame("Frame", nil, f)
    header._glfFrame = true
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -14)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
    header:SetHeight(42)
    Theme:ApplyPanelStyle(header, Theme.bgCard, Theme.borderCyan)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(title) end
    title:SetPoint("LEFT", header, "LEFT", 14, 0)
    title:SetText("|cff66CCFF" .. (L["SETTINGS_HEADER_TITLE"] or "SETTINGS & PREFERENCES") .. "|r |cff8892A0(" .. (L["SETTINGS_HEADER_SUB"] or "GPS, map, alerts & system") .. ")|r")

    -- 5-Tab Bar directly below Header
    local tabBar = CreateFrame("Frame", nil, f)
    tabBar._glfFrame = true
    tabBar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -8)
    tabBar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -8)
    tabBar:SetHeight(30)

    local tabDefs = {
        { id = "NAV",    label = L["SETTINGS_TAB_NAV"]    or "GPS & Travel",   border = Theme.borderCyan },
        { id = "MAP",    label = L["SETTINGS_TAB_MAP"]    or "Map & Party",    border = Theme.borderCyan },
        { id = "NOTIF",  label = L["SETTINGS_TAB_NOTIF"]  or "Alerts & Audio", border = Theme.borderGold },
        { id = "SYS",    label = L["SETTINGS_TAB_SYS"]    or "System & UI",    border = Theme.borderSubtle },
        { id = "BADGES", label = L["SETTINGS_TAB_BADGES"] or "Rank Badges",    border = Theme.borderGold },
        { id = "SEASON", label = L["SETTINGS_TAB_SEASON"] or "Seasonal",       border = Theme.borderCyan },
    }
    self.tabBtns = {}
    self.tabPanels = {}
    self.tabHeights = {}

    local prevBtn = nil
    for _, td in ipairs(tabDefs) do
        local btn = Widgets:CreateButton(tabBar, td.label, 112, 28, function()
            SettingsView:SelectTab(td.id)
        end)
        if prevBtn then
            btn:SetPoint("LEFT", prevBtn, "RIGHT", 5, 0)
        else
            btn:SetPoint("LEFT", tabBar, "LEFT", 0, 0)
        end
        btn._tabId = td.id
        btn._tabBorder = td.border
        self.tabBtns[td.id] = btn
        prevBtn = btn
    end

    -- Scrollable Content Canvas
    local scroll = Widgets:CreateScrollCanvas(f, 700, 440)
    scroll:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    self.scroll = scroll
    local content = scroll.content
    self.content = content

    local s = GetS()

    -- ========================================================================
    -- TAB 1: GPS & TRAVEL
    -- ========================================================================
    local navPanel = CreateFrame("Frame", nil, content)
    navPanel:SetAllPoints(content)
    self.tabPanels["NAV"] = navPanel

    local navCard = CreateCard(
        navPanel,
        "|cff66CCFF" .. (L["SETTINGS_SEC_NAV_TITLE"] or "GPS NAVIGATION & TRAVEL") .. "|r",
        L["SETTINGS_SEC_NAV_SUB"] or "Toggle individual GPS, route drawing, flight HUD, and Deeprun Tram features independently.",
        Theme.borderCyan
    )

    -- 1. Master 3D GPS & Navigation Toggle
    local _, navEnabledToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_ENABLED_TITLE"] or "Built-in GPS & 3D Navigation Arrow",
        L["SETTINGS_NAV_ENABLED_SUB"] or "Enable Guild Ledger's 3D navigation arrow and route planner. Disable if you prefer another GPS addon.",
        L["SETTINGS_TOGGLE_GPS"] or "GPS Arrow",
        s.navEnabled ~= false,
        function(checked)
            GetS().navEnabled = checked
            if not checked then
                if GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearJourney then
                    GLF.Modules.MultimodalRouter:ClearJourney()
                end
                if GLF.UI and GLF.UI.NavigationHUD and GLF.UI.NavigationHUD.HideHUD then
                    GLF.UI.NavigationHUD:HideHUD(true)
                end
            end
            if GLF.UI and GLF.UI.RoutePainter then
                GLF.UI.RoutePainter.needsRedraw = true
                GLF.UI.RoutePainter:RedrawWorldMap()
                GLF.UI.RoutePainter:RedrawMinimap()
            end
        end
    )
    self.navEnabledToggle = navEnabledToggle

    -- 2. Auto-GPS on Map Pin
    local _, navAutoPinToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_AUTOPIN_TITLE"] or "Auto-Route on Map Pin Placement",
        L["SETTINGS_NAV_AUTOPIN_SUB"] or "Automatically plan a GPS route when you place a map pin (Ctrl+Click). If off, pins stay as plain markers.",
        L["SETTINGS_TOGGLE_AUTOPIN"] or "Auto-Pin",
        s.navAutoPin ~= false,
        function(checked)
            GetS().navAutoPin = checked
        end
    )
    self.navAutoPinToggle = navAutoPinToggle

    -- 3. /way Slash Command
    local _, navWayToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_WAY_TITLE"] or "/way Slash Command Support",
        L["SETTINGS_NAV_WAY_SUB"] or "Handle /way coordinates in Guild Ledger (automatically yields if TomTom or Polestar is active).",
        "/way",
        s.navWayCommand ~= false,
        function(checked)
            GetS().navWayCommand = checked
        end
    )
    self.navWayToggle = navWayToggle

    -- 4. Hearthstone & Class Teleports in Route Planner
    local _, navTeleportsToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_TELEPORTS_TITLE"] or "Include Hearthstone & Class Teleports",
        L["SETTINGS_NAV_TELEPORTS_SUB"] or "Suggest Hearthstone, Mage Teleports, Druid Moonglade, or Shaman Astral Recall when faster.",
        L["SETTINGS_TOGGLE_TELEPORTS"] or "Teleports",
        s.navUseTeleports ~= false,
        function(checked)
            GetS().navUseTeleports = checked
        end
    )
    self.navTeleportsToggle = navTeleportsToggle

    -- 4b. Walking Route Style (Fastest / Balanced / Roads)
    local rowNavStyle = AddRow(
        navCard,
        L["SETTINGS_NAV_STYLE_TITLE"] or "Walking Route Style",
        L["SETTINGS_NAV_STYLE_SUB"] or "Choose how strongly the GPS prefers roads over off-road shortcuts.",
        40
    )
    local navStyleItems = {
        { value = "fastest",  text = L["SETTINGS_NAV_STYLE_FASTEST"]  or "Fastest" },
        { value = "balanced", text = L["SETTINGS_NAV_STYLE_BALANCED"] or "Balanced" },
        { value = "roads",    text = L["SETTINGS_NAV_STYLE_ROADS"]    or "Roads" },
    }
    local navStyleDropdown = Widgets:CreateDropdown(rowNavStyle, 170, 24, navStyleItems, s.navRouteStyle or "balanced", function(val)
        GetS().navRouteStyle = val
        if GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.RefreshRouteStyle then
            GLF.Modules.MultimodalRouter:RefreshRouteStyle()
        end
    end)
    navStyleDropdown:SetPoint("RIGHT", rowNavStyle, "RIGHT", 0, 0)
    self.navStyleDropdown = navStyleDropdown

    -- 5. World Map Route Line
    local _, navWorldLineToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_WMLINE_TITLE"] or "Draw Route Line on World Map",
        L["SETTINGS_NAV_WMLINE_SUB"] or "Display the planned walking, flight, and transit route lines on the World Map.",
        L["SETTINGS_TOGGLE_WMLINE"] or "World Map",
        s.navShowWorldMapLine ~= false,
        function(checked)
            GetS().navShowWorldMapLine = checked
            if GLF.UI and GLF.UI.RoutePainter then
                GLF.UI.RoutePainter.needsRedraw = true
                GLF.UI.RoutePainter:RedrawWorldMap()
            end
        end
    )
    self.navWorldLineToggle = navWorldLineToggle

    -- 6. Minimap Route Line
    local _, navMinimapLineToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_MMLINE_TITLE"] or "Draw Route Line on Minimap",
        L["SETTINGS_NAV_MMLINE_SUB"] or "Display the live walking path directly on your Minimap.",
        L["SETTINGS_TOGGLE_MMLINE"] or "Minimap",
        s.navShowMinimapLine ~= false,
        function(checked)
            GetS().navShowMinimapLine = checked
            if GLF.UI and GLF.UI.RoutePainter then
                GLF.UI.RoutePainter:RedrawMinimap()
            end
        end
    )
    self.navMinimapLineToggle = navMinimapLineToggle

    -- 7. Reset 3D Arrow Position
    local rowArrowPos = AddRow(
        navCard,
        L["SETTINGS_NAV_RESET_POS_TITLE"] or "3D Navigation Arrow Position",
        L["SETTINGS_NAV_RESET_POS_SUB"] or "The 3D arrow can be dragged anywhere on screen. Click to reset back to top-center.",
        40
    )
    local resetArrowBtn = Widgets:CreateButton(rowArrowPos, L["SETTINGS_TOAST_RESET_BTN"] or "Reset Position", 120, 24, function()
        if GLF.db then GLF.db.navHudPos = nil end
        if _G.GLFNavigationHUDFrame then
            _G.GLFNavigationHUDFrame:ClearAllPoints()
            _G.GLFNavigationHUDFrame:SetPoint("TOP", UIParent, "TOP", 0, -140)
        end
        GLF:Print("|cff38D975[Travel GPS]|r " .. (L["SETTINGS_NAV_POS_RESET_MSG"] or "Navigation arrow position reset to default."))
    end)
    resetArrowBtn:SetPoint("RIGHT", rowArrowPos, "RIGHT", 0, 0)

    -- 8. Flight & Transit HUD Bar + Test Button
    local rowFlightHUD = AddRow(
        navCard,
        L["SETTINGS_FLIGHT_HUD_TITLE"] or "Flight & Transit Floating HUD Bar",
        L["SETTINGS_FLIGHT_HUD_SUB"] or "Show a movable progress bar with ETA countdown during taxi flights, boats, zeppelins, and tram rides.",
        40
    )
    local testFlightBtn = Widgets:CreateButton(rowFlightHUD, L["SETTINGS_FLIGHT_HUD_TEST_BTN"] or "Test HUD Bar", 94, 24, function()
        if GLF.UI and GLF.UI.ShowFlightTimerHUD then
            GLF.UI:ShowFlightTimerHUD({
                fromName = "Ironforge, Dun Morogh",
                toName = "Southshore, Hillsbrad",
                totalDuration = 120,
                startTime = GetTime(),
                isEstimate = false,
                isTest = true,
            })
        end
    end)
    testFlightBtn:SetPoint("RIGHT", rowFlightHUD, "RIGHT", 0, 0)
    local flightToggle = Widgets:CreateTogglePill(rowFlightHUD, "Flight HUD", 104, 24, s.enableFlightHUD ~= false, function(checked)
        GetS().enableFlightHUD = checked
        if not checked and GLF.UI and GLF.UI.HideTravelHUD then
            GLF.UI:HideTravelHUD()
        end
    end)
    flightToggle:SetPoint("RIGHT", testFlightBtn, "LEFT", -8, 0)
    self.flightToggle = flightToggle

    -- 9. Taxi Map Destination Highlight
    local _, navTaxiToggle = AddToggleRow(
        navCard,
        L["SETTINGS_NAV_TAXI_HL_TITLE"] or "Taxi Map GPS Destination Highlight",
        L["SETTINGS_NAV_TAXI_HL_SUB"] or "Pulse a green GPS highlight over your planned destination when talking to a Flight Master.",
        L["SETTINGS_TOGGLE_TAXI_HL"] or "Taxi Highlight",
        s.navTaxiHighlight ~= false,
        function(checked)
            GetS().navTaxiHighlight = checked
        end
    )
    self.navTaxiToggle = navTaxiToggle

    -- 10. Deeprun Tram Minimap Tracks
    local _, tramMMToggle = AddToggleRow(
        navCard,
        L["SETTINGS_TRAM_MM_TITLE"] or "Deeprun Tram Minimap Track Lines (1 / 2)",
        L["SETTINGS_TRAM_MM_SUB"] or "Draw green (arriving next) and red track rails with 1 & 2 badges on the Minimap inside Deeprun Tram.",
        L["SETTINGS_TOGGLE_TRAM_MM"] or "Tram Tracks",
        s.tramMinimapTracks ~= false,
        function(checked)
            GetS().tramMinimapTracks = checked
        end
    )
    self.tramMMToggle = tramMMToggle

    -- 11. Deeprun Tram Platform Status Pill
    local _, tramPillToggle = AddToggleRow(
        navCard,
        L["SETTINGS_TRAM_PILL_TITLE"] or "Deeprun Tram Platform Status Pill",
        L["SETTINGS_TRAM_PILL_SUB"] or "Show which track you are standing on beneath the arrival countdown and warn if the next train is on the other track.",
        L["SETTINGS_TOGGLE_TRAM_PILL"] or "Platform Pill",
        s.tramPlatformPill ~= false,
        function(checked)
            GetS().tramPlatformPill = checked
        end
    )
    self.tramPillToggle = tramPillToggle

    -- 12. I Need Help Auto-GPS on Assist
    local _, helpAutoGpsToggle = AddToggleRow(
        navCard,
        L["SETTINGS_HELP_AUTOGPS_TITLE"] or "Auto-GPS on 'I Need Help' Assist",
        L["SETTINGS_HELP_AUTOGPS_SUB"] or "Automatically start GPS routing to the requester when clicking the Assist button.",
        L["SETTINGS_TOGGLE_AUTOGPS"] or "Auto-GPS",
        s.helpAutoGpsOnAssist ~= false,
        function(checked)
            GetS().helpAutoGpsOnAssist = checked
        end
    )
    self.helpAutoGpsToggle = helpAutoGpsToggle

    self.tabHeights["NAV"] = navCard:GetHeight() + 24

    -- ========================================================================
    -- TAB 2: WORLD MAP & PARTY
    -- ========================================================================
    local mapPanel = CreateFrame("Frame", nil, content)
    mapPanel:SetAllPoints(content)
    mapPanel:Hide()
    self.tabPanels["MAP"] = mapPanel

    local mapCard = CreateCard(
        mapPanel,
        "|cff66CCFF" .. (L["SETTINGS_CAT_MAP"] or "WORLD MAP & PARTY OVERLAYS") .. "|r",
        L["SETTINGS_CAT_MAP_SUB"] or "Configure World Map buttons, party member routes, guild pins, dungeons, and discovered/undiscovered flight points.",
        Theme.borderCyan
    )

    local isOpenMapLoaded = (GLF.LocationBridge and GLF.LocationBridge.IsOpenMapActive and GLF.LocationBridge:IsOpenMapActive())
    local statusNote = isOpenMapLoaded and " |cff38D975(OpenMap Active)|r" or " |cffA0AEC0(Standalone Mode)|r"

    local _, locShareToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_LOCATION_TITLE"] or "OpenMap Location Bridge & Sharing",
        (L["SETTINGS_LOCATION_SUB"] or "Share live coordinates with guildmates and display guild member locations.") .. statusNote,
        L["SETTINGS_LOCATION_TOGGLE"] or "Location Sync",
        s.locationSharing ~= false,
        function(checked)
            GetS().locationSharing = checked
            if GLF.LocationBridge and GLF.LocationBridge.SetEnabled then
                GLF.LocationBridge:SetEnabled(checked)
            end
        end
    )
    self.locShareToggle = locShareToggle

    local _, partyRoutesToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_PARTY_ROUTES_TITLE"] or "Party Member Routes on World Map",
        L["SETTINGS_PARTY_ROUTES_SUB"] or "Draw party members' planned routes to the dungeon entrance in their class colors.",
        L["SETTINGS_TOGGLE_PARTY_ROUTES"] or "Party Routes",
        not (GLF.db and GLF.db.showPartyRoutes == false),
        function(checked)
            if GLF.db then GLF.db.showPartyRoutes = checked end
            if GLF.UI and GLF.UI.WorldMapTransitButton and GLF.UI.WorldMapTransitButton.UpdatePartyRouteButtonVisual then
                GLF.UI.WorldMapTransitButton:UpdatePartyRouteButtonVisual()
            end
            if GLF.UI and GLF.UI.RoutePainter then
                if not checked and GLF.UI.RoutePainter.ClearFocusedMemberRoute then
                    GLF.UI.RoutePainter:ClearFocusedMemberRoute()
                end
                if GLF.UI.RoutePainter.RefreshPartyRoutes then
                    GLF.UI.RoutePainter:RefreshPartyRoutes(true)
                end
                GLF.UI.RoutePainter.needsRedraw = true
                GLF.UI.RoutePainter:RedrawWorldMap()
            end
        end
    )
    self.partyRoutesToggle = partyRoutesToggle

    local _, mapTransitBtnsToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_MAP_TRANSIT_BTNS_TITLE"] or "World Map Timetable & Party Route Buttons",
        L["SETTINGS_MAP_TRANSIT_BTNS_SUB"] or "Show the circular Timetable and Party Routes shortcut buttons in the top-left corner of the World Map.",
        L["SETTINGS_TOGGLE_MAP_BTNS"] or "Map Buttons",
        s.showWorldMapTransitBtns ~= false,
        function(checked)
            GetS().showWorldMapTransitBtns = checked
            if GLF.UI and GLF.UI.WorldMapTransitButton and GLF.UI.WorldMapTransitButton.ApplyVisibility then
                GLF.UI.WorldMapTransitButton:ApplyVisibility()
            end
        end
    )
    self.mapTransitBtnsToggle = mapTransitBtnsToggle

    local _, mapPinsToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_MAP_PINS_TITLE"] or "Guild Member Pins & Presence Badge",
        L["SETTINGS_MAP_PINS_SUB"] or "Display real-time guild member dots and zone presence badges on the World Map.",
        L["SETTINGS_MAP_PINS_TOGGLE"] or "Member Pins",
        s.showMapPins ~= false,
        function(checked)
            GetS().showMapPins = checked
            if GLF.LocationBridge and GLF.LocationBridge.UpdateNativeMapOverlay then
                GLF.LocationBridge:UpdateNativeMapOverlay()
            end
        end
    )
    self.mapPinsToggle = mapPinsToggle

    local _, mapDungeonsToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_MAP_DUNGEONS_TITLE"] or "Dungeon & Raid Entrances",
        L["SETTINGS_MAP_DUNGEONS_SUB"] or "Display entrance portals and recommended level ranges for dungeons and raids on the map.",
        L["SETTINGS_MAP_DUNGEONS_TOGGLE"] or "Dungeons",
        s.showMapDungeons ~= false,
        function(checked)
            GetS().showMapDungeons = checked
            if GLF.LocationBridge and GLF.LocationBridge.UpdateNativeMapOverlay then
                GLF.LocationBridge:UpdateNativeMapOverlay()
            end
        end
    )
    self.mapDungeonsToggle = mapDungeonsToggle

    -- Known (Discovered) Flight Masters
    local _, mapFlightsKnownToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_MAP_FLIGHTS_KNOWN_TITLE"] or "Flight Masters — Discovered (Green)",
        L["SETTINGS_MAP_FLIGHTS_KNOWN_SUB"] or "Show flight masters your character has already discovered on the World Map.",
        L["SETTINGS_TOGGLE_KNOWN_FM"] or "Discovered",
        s.showMapFlightNodesKnown ~= false,
        function(checked)
            GetS().showMapFlightNodesKnown = checked
            GetS().showMapFlightNodes = checked or (GetS().showMapFlightNodesUnknown ~= false)
            if GLF.LocationBridge and GLF.LocationBridge.UpdateNativeMapOverlay then
                GLF.LocationBridge:UpdateNativeMapOverlay()
            end
        end
    )
    self.mapFlightsKnownToggle = mapFlightsKnownToggle

    -- Unknown (Undiscovered) Flight Masters
    local _, mapFlightsUnknownToggle = AddToggleRow(
        mapCard,
        L["SETTINGS_MAP_FLIGHTS_UNKNOWN_TITLE"] or "Flight Masters — Undiscovered (Amber)",
        L["SETTINGS_MAP_FLIGHTS_UNKNOWN_SUB"] or "Show flight masters your character has not learned yet so you can easily find and unlock them.",
        L["SETTINGS_TOGGLE_UNKNOWN_FM"] or "Undiscovered",
        s.showMapFlightNodesUnknown ~= false,
        function(checked)
            GetS().showMapFlightNodesUnknown = checked
            GetS().showMapFlightNodes = checked or (GetS().showMapFlightNodesKnown ~= false)
            if GLF.LocationBridge and GLF.LocationBridge.UpdateNativeMapOverlay then
                GLF.LocationBridge:UpdateNativeMapOverlay()
            end
        end
    )
    self.mapFlightsUnknownToggle = mapFlightsUnknownToggle

    self.tabHeights["MAP"] = mapCard:GetHeight() + 24

    -- ========================================================================
    -- TAB 3: ALERTS & AUDIO
    -- ========================================================================
    local notifPanel = CreateFrame("Frame", nil, content)
    notifPanel:SetAllPoints(content)
    notifPanel:Hide()
    self.tabPanels["NOTIF"] = notifPanel

    local notifCard = CreateCard(
        notifPanel,
        "|cffE5B842" .. (L["SETTINGS_SEC_NOTIF_TITLE"] or "NOTIFICATIONS, TOASTS & AUDIO") .. "|r",
        L["SETTINGS_SEC_NOTIF_SUB"] or "Configure floating push notifications, celebration banners, and sound effects.",
        Theme.borderGold
    )

    -- 1. LFG Toast + Test Button
    local rowLfgToast = AddRow(
        notifCard,
        L["SETTINGS_TOAST_TITLE"] or "Dungeon Finder Push Notification Card",
        L["SETTINGS_TOAST_SUB"] or "Show a floating card on screen when a new guild dungeon group is listed.",
        40
    )
    local testToastBtn = Widgets:CreateButton(rowLfgToast, "Test Toast", 88, 24, function()
        if GLF.Views["DUNGEONS"] and GLF.Views["DUNGEONS"].ShowLFGToast then
            local _, myClass = UnitClass("player")
            GLF.Views["DUNGEONS"]:ShowLFGToast({
                leader = GLF:GetPlayerShortName() or "TestLeader",
                class = myClass or "WARRIOR",
                dungeonKey = "STOCK",
                needTank = false,
                needHealer = true,
                needDPS = true,
                note = "Test Push Notification from Settings!",
                memberCount = 3,
                updatedAt = GetServerTime(),
            }, true)
        end
    end)
    testToastBtn:SetPoint("RIGHT", rowLfgToast, "RIGHT", 0, 0)
    local toastToggle = Widgets:CreateTogglePill(rowLfgToast, "LFG Toast", 104, 24, s.lfgToastEnabled ~= false, function(checked)
        GetS().lfgToastEnabled = checked
    end)
    toastToggle:SetPoint("RIGHT", testToastBtn, "LEFT", -8, 0)
    self.toastToggle = toastToggle

    -- 2. I Need Help Toast Toggle
    local _, helpToastToggle = AddToggleRow(
        notifCard,
        L["SETTINGS_HELP_TOAST_TITLE"] or "'I Need Help' Push Notification Card",
        L["SETTINGS_HELP_TOAST_SUB"] or "Show a floating notification card when a guildmate posts an Elite, Chain, or PvP help request.",
        L["SETTINGS_TOGGLE_HELP_TOAST"] or "Help Toast",
        s.questHelpToastEnabled ~= false,
        function(checked)
            GetS().questHelpToastEnabled = checked
        end
    )
    self.helpToastToggle = helpToastToggle

    -- 3. Reset Toast Positions
    local rowToastPos = AddRow(
        notifCard,
        L["SETTINGS_TOAST_POS_TITLE"] or "Toast Card Screen Position",
        L["SETTINGS_TOAST_POS_SUB"] or "Toast cards are draggable anywhere on your screen. Click to reset back to default top-center.",
        40
    )
    local resetPosBtn = Widgets:CreateButton(rowToastPos, L["SETTINGS_TOAST_RESET_BTN"] or "Reset Position", 120, 24, function()
        GetS().lfgToastPosition = nil
        GetS().questHelpToastPosition = nil
        GLF:Print("Reset notification toast positions back to screen defaults.")
    end)
    resetPosBtn:SetPoint("RIGHT", rowToastPos, "RIGHT", 0, 0)

    -- 4. LFG Sound Toggle
    local _, soundToggle = AddToggleRow(
        notifCard,
        L["SETTINGS_SOUND_TITLE"] or "Dungeon Finder Sound Alerts",
        L["SETTINGS_SOUND_SUB"] or "Play an audio cue when a dungeon group is listed or an applicant applies.",
        "Sound Alerts",
        s.soundAlerts ~= false,
        function(checked)
            GetS().soundAlerts = checked
        end
    )
    self.soundToggle = soundToggle

    -- 5. LFG Sound Preset Dropdown + Play
    local rowSoundPick = AddRow(
        notifCard,
        L["SETTINGS_PRESET_TITLE"] or "Notification Sound Effect (10 Choices)",
        L["SETTINGS_PRESET_SUB"] or "Choose which built-in sound effect plays for dungeon notifications:",
        40
    )
    local playSoundBtn = Widgets:CreateButton(rowSoundPick, "> Play", 72, 24, function()
        local selectedKey = GetS().lfgSoundChoice or "TELL_MESSAGE"
        if GLF.PlayLFGSound then GLF:PlayLFGSound(selectedKey) end
    end, true)
    playSoundBtn:SetPoint("RIGHT", rowSoundPick, "RIGHT", 0, 0)
    local soundItems = {}
    for _, sp in ipairs(GLF.SOUND_PRESETS or {}) do
        table.insert(soundItems, { value = sp.key, text = sp.name })
    end
    local soundDropdown = Widgets:CreateDropdown(rowSoundPick, 220, 24, soundItems, s.lfgSoundChoice or "TELL_MESSAGE", function(val)
        GetS().lfgSoundChoice = val
        if GLF.PlayLFGSound then GLF:PlayLFGSound(val) end
    end)
    soundDropdown:SetPoint("RIGHT", playSoundBtn, "LEFT", -8, 0)
    self.soundDropdown = soundDropdown

    -- 6. Guild Achievement Banner Toast Toggle + Test Button
    local rowAchToast = AddRow(
        notifCard,
        L["SETTINGS_ACH_TOAST_TITLE"] or "Guild Achievement Celebration Banner",
        L["SETTINGS_ACH_TOAST_SUB"] or "Show the celebratory on-screen toast banner when a guild achievement unlocks.",
        40
    )
    local testAchBtn = Widgets:CreateButton(rowAchToast, "Test Popup", 92, 24, function()
        if GLF.Modules.AchievementManager and GLF.Modules.AchievementManager.ShowAchievementToast then
            GLF.Modules.AchievementManager:ShowAchievementToast({
                id = "ACH_D_RFK",
                title = "Razorfen Kraul: Guild Run",
                description = "Defeat Charlga Razorflank in Razorfen Kraul with a guild group.",
                icon = "Interface\\Icons\\INV_Misc_Coin_02",
                xp = 1500,
                category = "DUNGEONS",
            }, GLF:GetPlayerShortName() or "Guild Member", true)
            if GLF.Modules.AchievementManager.PlayAchievementSound then
                GLF.Modules.AchievementManager:PlayAchievementSound()
            end
        end
    end)
    testAchBtn:SetPoint("RIGHT", rowAchToast, "RIGHT", 0, 0)
    local achToastToggle = Widgets:CreateTogglePill(rowAchToast, L["SETTINGS_TOGGLE_ACH_TOAST"] or "Ach Banner", 104, 24, s.achievementToastEnabled ~= false, function(checked)
        GetS().achievementToastEnabled = checked
    end)
    achToastToggle:SetPoint("RIGHT", testAchBtn, "LEFT", -8, 0)
    self.achToastToggle = achToastToggle

    -- 7. Guild Achievement Fanfare Sound + Dropdown
    local rowAchSound = AddRow(
        notifCard,
        L["SETTINGS_ACH_SOUND_TITLE"] or "Guild Achievement Audio Fanfare",
        L["SETTINGS_ACH_SOUND_SUB"] or "Toggle playback and select the fanfare sound effect when guild achievements unlock.",
        40
    )
    local playAchSoundBtn = Widgets:CreateButton(rowAchSound, "> Play", 72, 24, function()
        local selectedKey = GetS().achievementSoundChoice or "LEVEL_UP"
        if GLF.Modules.AchievementManager and GLF.Modules.AchievementManager.PlayAchievementSound then
            GLF.Modules.AchievementManager:PlayAchievementSound(selectedKey)
        end
    end, true)
    playAchSoundBtn:SetPoint("RIGHT", rowAchSound, "RIGHT", 0, 0)
    local achSoundItems = {}
    for _, sp in ipairs(GLF.SOUND_PRESETS or {}) do
        table.insert(achSoundItems, { value = sp.key, text = sp.name })
    end
    local achSoundDropdown = Widgets:CreateDropdown(rowAchSound, 185, 24, achSoundItems, s.achievementSoundChoice or "LEVEL_UP", function(val)
        GetS().achievementSoundChoice = val
        if GLF.Modules.AchievementManager and GLF.Modules.AchievementManager.PlayAchievementSound then
            GLF.Modules.AchievementManager:PlayAchievementSound(val)
        end
    end)
    achSoundDropdown:SetPoint("RIGHT", playAchSoundBtn, "LEFT", -6, 0)
    self.achSoundDropdown = achSoundDropdown
    local achSoundToggle = Widgets:CreateTogglePill(rowAchSound, "Fanfare", 86, 24, s.achievementSoundEnabled ~= false, function(checked)
        GetS().achievementSoundEnabled = checked
    end)
    achSoundToggle:SetPoint("RIGHT", achSoundDropdown, "LEFT", -6, 0)
    self.achSoundToggle = achSoundToggle

    -- 8. Officer Invite Ticket Popups
    local _, officerTicketToggle = AddToggleRow(
        notifCard,
        L["SETTINGS_OFFICER_TICKETS_TITLE"] or "Officer Invite Ticket Popups",
        L["SETTINGS_OFFICER_TICKETS_SUB"] or "Display one-click invite tickets with verified Main info when an unguilded alt requests an invite.",
        "Tickets",
        s.enableInviteTicketToast ~= false,
        function(checked)
            GetS().enableInviteTicketToast = checked
        end
    )
    self.officerTicketToggle = officerTicketToggle

    self.tabHeights["NOTIF"] = notifCard:GetHeight() + 24

    -- ========================================================================
    -- TAB 4: SYSTEM & INTERFACE
    -- ========================================================================
    local sysPanel = CreateFrame("Frame", nil, content)
    sysPanel:SetAllPoints(content)
    sysPanel:Hide()
    self.tabPanels["SYS"] = sysPanel

    local sysCard = CreateCard(
        sysPanel,
        "|cff66CCFF" .. (L["SETTINGS_SEC_SYS_TITLE"] or "SYSTEM & INTERFACE PREFERENCES") .. "|r",
        L["SETTINGS_SEC_SYS_SUB"] or "Manage language, minimap button, guild chat badges, layer help, and sync diagnostics.",
        Theme.borderSubtle
    )

    -- 1. Language
    local rowLang = AddRow(sysCard, L["SETTINGS_LANG_TITLE"] or "Interface Language", L["SETTINGS_LANG_SUB"] or "Select the addon interface language (requires UI reload).", 40)
    local langItems = {
        { value = "enUS", text = "English (Master)" },
        { value = "huHU", text = "Magyar (Hungarian)" },
        { value = "deDE", text = "Deutsch (German)" },
    }
    local langDropdown = Widgets:CreateDropdown(rowLang, 190, 24, langItems, GLF:GetLocale(), function(val)
        if val ~= GLF:GetLocale() then
            GLF:SetLocale(val)
            SettingsView:ShowReloadConfirmModal(val)
        end
    end)
    langDropdown:SetPoint("RIGHT", rowLang, "RIGHT", 0, 0)
    self.langDropdown = langDropdown

    -- 2. Minimap Shortcut Button
    local _, minimapToggle = AddToggleRow(
        sysCard,
        L["SETTINGS_MINIMAP_TITLE"] or "Minimap Coin Button",
        L["SETTINGS_MINIMAP_SUB"] or "Show the draggable Guild Ledger shortcut icon attached to your minimap border.",
        "Minimap Icon",
        not s.hideMinimapBtn,
        function(checked)
            GetS().hideMinimapBtn = not checked
            if _G.GuildLedgerForeverMinimapButton then
                if checked then _G.GuildLedgerForeverMinimapButton:Show() else _G.GuildLedgerForeverMinimapButton:Hide() end
            end
        end
    )
    self.minimapToggle = minimapToggle

    -- 3. Guild Chat Rank Badges (Guild & Officer Chat Only)
    local _, chatBadgeToggle = AddToggleRow(
        sysCard,
        "|TInterface\\Icons\\inv_misc_summerfest_brazierblue:14:14:0:0|t " .. (L["SETTINGS_BADGES_TITLE"] or "Guild Chat Rank Badges"),
        L["SETTINGS_BADGES_GUILD_ONLY_SUB"] or "Show rank crests next to addon users in Guild and Officer chat only.",
        "Chat Badge",
        s.chatBadgeEnabled ~= false,
        function(checked)
            GetS().chatBadgeEnabled = checked
        end
    )
    self.chatBadgeToggle = chatBadgeToggle

    -- 3b. Guild Chat Member Hover Tooltip
    local _, chatTooltipToggle = AddToggleRow(
        sysCard,
        L["SETTINGS_CHAT_TOOLTIP_TITLE"] or "Guild Chat Member Tooltip",
        L["SETTINGS_CHAT_TOOLTIP_SUB"] or "Show level, class, rank, zone, main/alt, and notes when hovering over a guildmate's name in chat.",
        L["SETTINGS_TOGGLE_CHAT_TOOLTIP"] or "Chat Tooltip",
        s.chatMemberTooltip ~= false,
        function(checked)
            GetS().chatMemberTooltip = checked
        end
    )
    self.chatTooltipToggle = chatTooltipToggle

    -- 4. Layer Hop Help
    local _, layerHopToggle = AddToggleRow(
        sysCard,
        L["SETTINGS_LAYER_HOP_TITLE"] or "Allow Layer Hop Assistance",
        L["SETTINGS_LAYER_HOP_SUB"] or "Allow guildmates to request quick layer-hop invites from you when out of combat.",
        L["SETTINGS_TOGGLE_LAYER_HOP"] or "Layer Hop",
        s.allowLayerHopHelp ~= false,
        function(checked)
            GetS().allowLayerHopHelp = checked
        end
    )
    self.layerHopToggle = layerHopToggle

    -- 5. Manual Sync Button
    local rowSync = AddRow(
        sysCard,
        L["SETTINGS_SYNC_TITLE"] or "Manual Peer State Synchronization",
        L["SETTINGS_SYNC_SUB"] or "Force an immediate P2P Gossip handshake with online guild peers.",
        40
    )
    local syncBtn = Widgets:CreateButton(rowSync, L["SETTINGS_FORCE_SYNC_BTN"] or "Sync Guild", 110, 24, function()
        if GLF.SyncEngine and GLF.SyncEngine.BroadcastStateSummary then
            GLF.SyncEngine:BroadcastStateSummary()
            GLF:Print("|cff38D975[Sync]|r " .. (L["SETTINGS_SYNC_STARTED"] or "Broadcasted guild state summary to online peers."))
        end
    end)
    syncBtn:SetPoint("RIGHT", rowSync, "RIGHT", 0, 0)

    -- 6. Onboarding Wizard
    local rowWizard = AddRow(
        sysCard,
        L["SETTINGS_WIZARD_TITLE"] or "Quick Onboarding Setup Wizard",
        L["SETTINGS_WIZARD_SUB"] or "Re-run the first-time setup wizard to configure your Main/Alt status and link external alts.",
        40
    )
    local wizardBtn = Widgets:CreateButton(rowWizard, L["SETTINGS_RUN_WIZARD_BTN"] or "Run Wizard", 110, 24, function()
        if GLF.UI and GLF.UI.ShowOnboardingWizard then
            GLF.UI:ShowOnboardingWizard(true)
        end
    end)
    wizardBtn:SetPoint("RIGHT", rowWizard, "RIGHT", 0, 0)

    -- 7. Whisper Fallback
    local _, whisperToggle = AddToggleRow(
        sysCard,
        L["SETTINGS_GOSSIP_TITLE"] or "Officer Whisper Gossip Fallback",
        L["SETTINGS_GOSSIP_SUB"] or "Use encrypted Whisper fallback when the GUILD addon channel silently drops packets.",
        "Whisper Sync",
        s.whisperFallbackEnabled ~= false,
        function(checked)
            GetS().whisperFallbackEnabled = checked
        end
    )
    self.whisperToggle = whisperToggle

    -- 8. Legacy Addon Protection
    local _, legacyToggle = AddToggleRow(
        sysCard,
        L["SETTINGS_LEGACY_TITLE"] or "|cffFF9900Legacy Addon Protection|r (< v1.6.3 Sync Filter)",
        L["SETTINGS_LEGACY_SUB"] or "Block packet flooding and infinite recipe loops from outdated clients below v1.6.3.",
        "Legacy Filter",
        s.dropLegacyPackets ~= false,
        function(checked)
            GetS().dropLegacyPackets = checked
        end
    )
    self.legacyToggle = legacyToggle

    -- 9. Debug Mode
    local _, debugToggle = AddToggleRow(
        sysCard,
        L["SETTINGS_DEBUG_TITLE"] or "Diagnostic Debug Logging",
        L["SETTINGS_DEBUG_SUB"] or "Print detailed sync, travel, and module diagnostic logs to chat.",
        "Debug Mode",
        s.debugMode == true,
        function(checked)
            GetS().debugMode = checked
        end
    )
    self.debugToggle = debugToggle

    self.tabHeights["SYS"] = sysCard:GetHeight() + 24

    -- ========================================================================
    -- TAB 5: GUILD RANK CHAT BADGES CUSTOMIZATION
    -- ========================================================================
    local badgesPanel = CreateFrame("Frame", nil, content)
    badgesPanel:SetAllPoints(content)
    badgesPanel:Hide()
    self.tabPanels["BADGES"] = badgesPanel

    local rankCard = CreateFrame("Frame", nil, badgesPanel)
    rankCard._glfFrame = true
    rankCard:SetPoint("TOPLEFT", badgesPanel, "TOPLEFT", 4, -4)
    rankCard:SetPoint("RIGHT", badgesPanel, "RIGHT", -4, 0)
    rankCard:SetHeight(280)
    Theme:ApplyPanelStyle(rankCard, Theme.bgCard, Theme.borderGold)
    self.rankCard = rankCard

    local rHeader = rankCard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(rHeader) end
    rHeader:SetPoint("TOPLEFT", rankCard, "TOPLEFT", 14, -12)
    rHeader:SetText("|cffFFD700" .. (L["SETTINGS_RANK_BADGES_TITLE"] or "GUILD RANK CHAT BADGES CUSTOMIZATION") .. "|r")

    local rSub = rankCard:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    if Theme and Theme.ApplyFont then Theme:ApplyFont(rSub) end
    rSub:SetPoint("TOPLEFT", rHeader, "BOTTOMLEFT", 0, -3)
    rSub:SetPoint("RIGHT", rankCard, "RIGHT", -160, 0)
    rSub:SetJustifyH("LEFT")
    rSub:SetText(L["SETTINGS_RANK_BADGES_SUB"] or "Assign customizable PvP badges to each guild rank (Guild & Officer chat only).")

    local resetBadgesBtn = Widgets:CreateButton(rankCard, "Reset to Defaults", 136, 24, function()
        if not (GLF:IsPlayerGuildMaster() or GLF:IsMasterDeveloper()) then
            GLF:Print("|cffF56565Only the Guild Master can modify guild rank badges.|r")
            return
        end
        GLF:ResetRankBadgesToDefault()
        GLF:Print("All guild rank badges reset to default descending PvP crests (a_15 -> a_01).")
        self:RefreshRankBadgeRows()
    end)
    resetBadgesBtn:SetPoint("TOPRIGHT", rankCard, "TOPRIGHT", -14, -12)
    self.resetBadgesBtn = resetBadgesBtn
    self.tabHeights["BADGES"] = 320

    -- Auto-refresh rank badges when peer sync updates them
    GLF:On("GLF_RANK_BADGES_UPDATED", function()
        if self.frame and self.frame:IsShown() then
            self:RefreshRankBadgeRows()
        end
    end)

    -- ========================================================================
    -- TAB 6: SEASONAL THEMES
    -- ========================================================================
    local seasonPanel = CreateFrame("Frame", nil, content)
    seasonPanel:SetAllPoints(content)
    self.tabPanels["SEASON"] = seasonPanel

    local function RefreshLiveSeason(resetDrift)
        if GLF.UI and GLF.UI.mainFrame and GLF.UI.mainFrame._refreshWinterSnow then
            GLF.UI.mainFrame._refreshWinterSnow(resetDrift)
        end
        if GLF.UI and GLF.UI.RefreshTravelHUDSnow then
            GLF.UI:RefreshTravelHUDSnow(resetDrift)
        end
    end

    local seasonCard = CreateCard(
        seasonPanel, 0,
        "|cff66CCFF" .. (L["SETTINGS_SEC_SEASON_TITLE"] or "SEASONAL AMBIENT THEMES") .. "|r",
        L["SETTINGS_SEC_SEASON_SUB"] or "GPU-accelerated seasonal effects above the Guild Ledger window (zero FPS impact).",
        Theme.borderCyan
    )

    -- 1. Master Enable Toggle
    local _, seasonEnabledToggle = AddToggleRow(
        seasonCard,
        L["SETTINGS_SEASON_ENABLED_TITLE"] or "Enable Seasonal Ambient Effects",
        L["SETTINGS_SEASON_ENABLED_SUB"] or "Display seasonal particle effects above the main Guild Ledger window.",
        L["SETTINGS_TAB_SEASON"] or "Seasonal",
        s.seasonalEffects ~= false,
        function(checked)
            GetS().seasonalEffects = checked
            RefreshLiveSeason(true)
        end
    )
    self.seasonEnabledToggle = seasonEnabledToggle

    -- 2. Theme Mode Dropdown
    local rowSeasonMode = AddRow(
        seasonCard,
        L["SETTINGS_SEASON_MODE_TITLE"] or "Active Seasonal Theme",
        L["SETTINGS_SEASON_MODE_SUB"] or "Choose automatic calendar dates or force a specific seasonal theme (more seasons coming soon).",
        40
    )
    local seasonModeItems = {
        { value = "auto",   text = L["SETTINGS_SEASON_MODE_AUTO"]   or "Auto (Dec 1 - Jan 31)" },
        { value = "winter", text = L["SETTINGS_SEASON_MODE_WINTER"] or "Winter Snowfall (Always On)" },
        { value = "off",    text = L["SETTINGS_SEASON_MODE_OFF"]    or "Disabled" },
    }
    local seasonModeDropdown = Widgets:CreateDropdown(rowSeasonMode, 220, 24, seasonModeItems, s.seasonalThemeMode or "auto", function(val)
        GetS().seasonalThemeMode = val
        RefreshLiveSeason(true)
    end)
    seasonModeDropdown:SetPoint("RIGHT", rowSeasonMode, "RIGHT", 0, 0)
    self.seasonModeDropdown = seasonModeDropdown

    -- 3. Accumulating Snowdrift Toggle
    local _, seasonDriftToggle = AddToggleRow(
        seasonCard,
        L["SETTINGS_SEASON_DRIFT_TITLE"] or "Accumulating Snowdrift on Top Border",
        L["SETTINGS_SEASON_DRIFT_SUB"] or "Let falling snowflakes gradually build a soft snowbank along the top edge of the window.",
        "Snowdrift",
        s.seasonalSnowDrift ~= false,
        function(checked)
            GetS().seasonalSnowDrift = checked
            RefreshLiveSeason(true)
        end
    )
    self.seasonDriftToggle = seasonDriftToggle

    self.tabHeights["SEASON"] = FinalizeCard(seasonCard) + 24

    self:SelectTab(self.activeTab or "NAV")
    return f
end

function SettingsView:SelectTab(tabId)
    self.activeTab = tabId
    for id, panel in pairs(self.tabPanels or {}) do
        if id == tabId then
            panel:Show()
        else
            panel:Hide()
        end
    end
    for id, btn in pairs(self.tabBtns or {}) do
        if id == tabId then
            Theme:ApplyPanelStyle(btn, { 0.12, 0.22, 0.34, 0.98 }, btn._tabBorder or Theme.borderCyan)
        else
            Theme:ApplyPanelStyle(btn, Theme.bgCard, Theme.borderSubtle)
        end
    end
    if tabId == "BADGES" then
        self:RefreshRankBadgeRows()
    end
    if self.content then
        self.content:SetHeight(math.max(420, self.tabHeights[tabId] or 520))
    end
    if self.scroll and self.scroll.SetVerticalScroll then
        self.scroll:SetVerticalScroll(0)
    end
end

function SettingsView:RefreshRankBadgeRows()
    if not self.rankCard then return end
    local ranks = GLF:GetGuildRanksList()
    local canEdit = GLF:IsPlayerGuildMaster() or GLF:IsMasterDeveloper()
    local rowY = -56
    local rowHeight = 36
    local totalHeight = 65 + (#ranks * (rowHeight + 4)) + 12

    if self.resetBadgesBtn and self.resetBadgesBtn.SetEnabledState then
        self.resetBadgesBtn:SetEnabledState(canEdit, "Only the Guild Master or Developer can reset guild rank badges.")
    end

    self.rankCard:SetHeight(totalHeight)
    self.tabHeights["BADGES"] = totalHeight + 24
    if self.activeTab == "BADGES" and self.content then
        self.content:SetHeight(math.max(420, totalHeight + 24))
    end

    local dropdownItems = {}
    for _, opt in ipairs(GLF.PVP_BADGE_OPTIONS or {}) do
        local display
        if opt.value == "NONE" then
            display = "|cff888888(No Badge)|r"
        else
            display = string.format("|TInterface\\Icons\\%s:16:16:0:0|t  %s", opt.value, opt.name)
        end
        table.insert(dropdownItems, { value = opt.value, text = display })
    end

    self.rankRows = self.rankRows or {}
    for _, row in ipairs(self.rankRows) do
        row:Hide()
    end

    for idx, r in ipairs(ranks) do
        local row = self.rankRows[idx]
        if not row then
            row = CreateFrame("Frame", nil, self.rankCard)
            row:SetHeight(rowHeight)

            local title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            if Theme and Theme.ApplyFont then Theme:ApplyFont(title) end
            title:SetPoint("LEFT", row, "LEFT", 14, 0)
            row.title = title

            local dd = Widgets:CreateDropdown(row, 280, 24, dropdownItems, "achievement_pvp_a_15", function(val)
                if not (GLF:IsPlayerGuildMaster() or GLF:IsMasterDeveloper()) then
                    GLF:Print("|cffF56565Only the Guild Master can modify guild rank badges.|r")
                    return
                end
                if row.rankIndex ~= nil then
                    GLF:SetRankBadge(row.rankIndex, val)
                    GLF:Print(string.format("Guild Rank [%s] badge set to: %s", row.rankName or tostring(row.rankIndex), val))
                end
            end)
            dd:SetPoint("RIGHT", row, "RIGHT", -14, 0)
            row.dropdown = dd

            self.rankRows[idx] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.rankCard, "TOPLEFT", 0, rowY)
        row:SetPoint("TOPRIGHT", self.rankCard, "TOPRIGHT", 0, rowY)
        row.rankIndex = r.index
        row.rankName = r.name

        local rankColor = (r.index == 0 and "FFD700") or (r.index == 1 and "E5B842") or "FFFFFF"
        row.title:SetText(string.format("|cff%s[Rank %d] %s|r", rankColor, r.index, r.name))

        local curBadge = GLF:GetRankBadgeName(r.index)
        row.dropdown:SetValue(curBadge)

        if row.dropdown.SetEnabledState then
            row.dropdown:SetEnabledState(canEdit, "Only the Guild Master can customize rank badges.")
        elseif not canEdit then
            row.dropdown:SetAlpha(0.65)
        else
            row.dropdown:SetAlpha(1.0)
        end

        row:Show()
        rowY = rowY - rowHeight - 4
    end
end

function SettingsView:Refresh()
    if not self.frame or not GLF.db or not GLF.db.settings then return end
    local s = GLF.db.settings

    -- Tab 1: GPS & Travel
    if self.navEnabledToggle then self.navEnabledToggle:SetChecked(s.navEnabled ~= false) end
    if self.navAutoPinToggle then self.navAutoPinToggle:SetChecked(s.navAutoPin ~= false) end
    if self.navWayToggle then self.navWayToggle:SetChecked(s.navWayCommand ~= false) end
    if self.navTeleportsToggle then self.navTeleportsToggle:SetChecked(s.navUseTeleports ~= false) end
    if self.navStyleDropdown then self.navStyleDropdown:SetValue(s.navRouteStyle or "balanced") end
    if self.navWorldLineToggle then self.navWorldLineToggle:SetChecked(s.navShowWorldMapLine ~= false) end
    if self.navMinimapLineToggle then self.navMinimapLineToggle:SetChecked(s.navShowMinimapLine ~= false) end
    if self.flightToggle then self.flightToggle:SetChecked(s.enableFlightHUD ~= false) end
    if self.navTaxiToggle then self.navTaxiToggle:SetChecked(s.navTaxiHighlight ~= false) end
    if self.tramMMToggle then self.tramMMToggle:SetChecked(s.tramMinimapTracks ~= false) end
    if self.tramPillToggle then self.tramPillToggle:SetChecked(s.tramPlatformPill ~= false) end
    if self.helpAutoGpsToggle then self.helpAutoGpsToggle:SetChecked(s.helpAutoGpsOnAssist ~= false) end

    -- Tab 2: Map & Party
    if self.locShareToggle then self.locShareToggle:SetChecked(s.locationSharing ~= false) end
    if self.partyRoutesToggle then self.partyRoutesToggle:SetChecked(not (GLF.db and GLF.db.showPartyRoutes == false)) end
    if self.mapTransitBtnsToggle then self.mapTransitBtnsToggle:SetChecked(s.showWorldMapTransitBtns ~= false) end
    if self.mapPinsToggle then self.mapPinsToggle:SetChecked(s.showMapPins ~= false) end
    if self.mapDungeonsToggle then self.mapDungeonsToggle:SetChecked(s.showMapDungeons ~= false) end
    if self.mapFlightsKnownToggle then self.mapFlightsKnownToggle:SetChecked(s.showMapFlightNodesKnown ~= false) end
    if self.mapFlightsUnknownToggle then self.mapFlightsUnknownToggle:SetChecked(s.showMapFlightNodesUnknown ~= false) end

    -- Tab 3: Alerts & Audio
    if self.toastToggle then self.toastToggle:SetChecked(s.lfgToastEnabled ~= false) end
    if self.helpToastToggle then self.helpToastToggle:SetChecked(s.questHelpToastEnabled ~= false) end
    if self.soundToggle then self.soundToggle:SetChecked(s.soundAlerts ~= false) end
    if self.soundDropdown then self.soundDropdown:SetValue(s.lfgSoundChoice or "TELL_MESSAGE") end
    if self.achToastToggle then self.achToastToggle:SetChecked(s.achievementToastEnabled ~= false) end
    if self.achSoundToggle then self.achSoundToggle:SetChecked(s.achievementSoundEnabled ~= false) end
    if self.achSoundDropdown then self.achSoundDropdown:SetValue(s.achievementSoundChoice or "LEVEL_UP") end
    if self.officerTicketToggle then self.officerTicketToggle:SetChecked(s.enableInviteTicketToast ~= false) end

    -- Tab 4: System & UI
    if self.langDropdown then self.langDropdown:SetValue(GLF:GetLocale()) end
    if self.minimapToggle then self.minimapToggle:SetChecked(not s.hideMinimapBtn) end
    if self.chatBadgeToggle then self.chatBadgeToggle:SetChecked(s.chatBadgeEnabled ~= false) end
    if self.chatTooltipToggle then self.chatTooltipToggle:SetChecked(s.chatMemberTooltip ~= false) end
    if self.layerHopToggle then self.layerHopToggle:SetChecked(s.allowLayerHopHelp ~= false) end
    if self.whisperToggle then self.whisperToggle:SetChecked(s.whisperFallbackEnabled ~= false) end
    if self.legacyToggle then self.legacyToggle:SetChecked(s.dropLegacyPackets ~= false) end
    if self.debugToggle then self.debugToggle:SetChecked(s.debugMode == true) end

    -- Tab 6: Seasonal Themes
    if self.seasonEnabledToggle then self.seasonEnabledToggle:SetChecked(s.seasonalEffects ~= false) end
    if self.seasonModeDropdown then self.seasonModeDropdown:SetValue(s.seasonalThemeMode or "auto") end
    if self.seasonDriftToggle then self.seasonDriftToggle:SetChecked(s.seasonalSnowDrift ~= false) end

    self:SelectTab(self.activeTab or "NAV")
end

function SettingsView:ShowReloadConfirmModal(newLang)
    local modal = self.reloadModal
    if not modal then
        modal = CreateFrame("Frame", "GLF_ReloadConfirmModal", UIParent)
        modal:SetSize(400, 160)
        modal:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
        modal:SetFrameStrata("FULLSCREEN_DIALOG")
        modal:SetFrameLevel(900)
        modal:SetMovable(true)
        modal:EnableMouse(true)
        modal:RegisterForDrag("LeftButton")
        modal:SetScript("OnDragStart", modal.StartMoving)
        modal:SetScript("OnDragStop", modal.StopMovingOrSizing)
        Theme:ApplyPanelStyle(modal, { 0.06, 0.08, 0.12, 0.98 }, Theme.borderGold)
        tinsert(UISpecialFrames, "GLF_ReloadConfirmModal")

        local hdr = CreateFrame("Frame", nil, modal)
        hdr:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1)
        hdr:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
        hdr:SetHeight(32)
        Theme:ApplyPanelStyle(hdr, { 0.09, 0.11, 0.16, 0.98 }, Theme.borderSubtle)

        local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        Theme:ApplyFont(title)
        title:SetPoint("LEFT", hdr, "LEFT", 12, 0)
        title:SetText("|cffE5B842" .. (L["SETTINGS_LANG_TITLE"] or "Language Changed") .. "|r")
        modal.title = title

        local msg = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(msg)
        msg:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 16, -14)
        msg:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", -16, -14)
        msg:SetJustifyH("CENTER")
        modal.msg = msg

        local reloadBtn = Widgets:CreateButton(modal, L["BTN_RELOAD_UI"] or "Reload UI", 130, 26, function()
            if ReloadUI then ReloadUI() end
        end, true)
        reloadBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 45, 16)
        modal.reloadBtn = reloadBtn

        local laterBtn = Widgets:CreateButton(modal, L["BTN_LATER"] or "Later", 130, 26, function()
            modal:Hide()
        end)
        laterBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -45, 16)
        modal.laterBtn = laterBtn

        self.reloadModal = modal
    end

    modal.msg:SetText(L["SETTINGS_LANG_RELOAD_MSG"])
    modal.reloadBtn:SetText(L["BTN_RELOAD_UI"])
    modal.laterBtn:SetText(L["BTN_LATER"])
    modal:Show()
    modal:Raise()
end
