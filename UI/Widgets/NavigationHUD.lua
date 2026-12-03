-- ============================================================================
-- Guild Ledger: Forever - UI/Widgets/NavigationHUD.lua
-- Polestar-grade 3D Navigation Arrow, Segment-Projection Path Follower & Auto-Reroute
-- ============================================================================

local GLF = GuildLedgerForever
if not GLF then return end

GLF.UI = GLF.UI or {}
local NavigationHUD = {}
GLF.UI.NavigationHUD = NavigationHUD

local MEDIA = "Interface\\AddOns\\GuildLedgerForever\\Media\\Nav\\"
local FRAMES, COLS, CELL, SHEET = 100, 10, 102, 1024
local TWO_PI = 2 * math.pi
local STEP = TWO_PI / FRAMES
local SPRITE = 72
local DIAL = 54
local MIX_STEP = 1 / 512

-- Path follower tuning (inspired by Polestar Nav/Follow.lua)
local WINDOW_YARDS = 140      -- forward search window along path for segment projection
local HYST_YARDS = 3.0        -- hysteresis to prevent hairpin flip-flopping
local LOOKAHEAD_YARDS = 32.0  -- how far ahead along the path the arrow glides
local CORRIDOR_PAD = 8.0      -- max perpendicular deviation before stopping lookahead at a corner
local STRAY_REROUTE_YD = 28.0 -- distance off-path that triggers automatic local rejoin re-routing
local REROUTE_COOLDOWN = 2.5  -- minimum seconds between automatic re-route requests
local ARRIVE_DIST = 10.0

local sqrt, atan2, abs, min, max, floor = math.sqrt, math.atan2, math.abs, math.min, math.max, math.floor

local hudFrame = nil
local activeNavData = nil
local navmeshPoints = nil
local distLeft = nil -- distLeft[i] = remaining path yards from vertex i to end
local currentSegIdx = 1
local currentBearing = nil
local autoDismissTimer = nil
local lastRerouteTime = 0
local isDetailedPath = false
local isSearchingPath = false

local function isSecret(v)
    return issecretvalue and issecretvalue(v)
end

local function ArrowBlend(angle)
    local u = (angle % TWO_PI) / STEP
    local f = floor(u + 0.5)
    local s = u - f
    return f % FRAMES, (s < 0 and f - 1 or f + 1) % FRAMES, abs(s)
end

local function ArrowFrameCoords(index)
    local col = index % COLS
    local row = (index - col) / COLS
    return col * CELL / SHEET, (col + 1) * CELL / SHEET, row * CELL / SHEET, (row + 1) * CELL / SHEET
end

local function FormatTime(seconds)
    if GLF and GLF.FormatTime then return GLF:FormatTime(seconds) end
    seconds = max(0, floor((seconds or 0) + 0.5))
    return string.format("%d:%02d", floor(seconds / 60), seconds % 60)
end

local function RebuildPathMetrics(points)
    if not points or #points < 2 then
        distLeft = nil
        return
    end
    local n = #points
    distLeft = {}
    distLeft[n] = 0
    for i = n - 1, 1, -1 do
        local ax, ay = points[i].x or points[i][1], points[i].y or points[i][2]
        local bx, by = points[i + 1].x or points[i + 1][1], points[i + 1].y or points[i + 1][2]
        local dx, dy = bx - ax, by - ay
        distLeft[i] = distLeft[i + 1] + sqrt(dx * dx + dy * dy)
    end
end

-- Project player (px, py) onto the path segments starting from currentSegIdx
-- Returns: bestSegIdx, projX, projY, bestDist, remainYards
local function ProjectOntoPath(px, py, catchUp)
    local pts = navmeshPoints
    local n = pts and #pts or 0
    if n < 2 then return 1, px, py, 0, 0 end

    local startSeg = catchUp and 1 or currentSegIdx
    if startSeg < 1 then startSeg = 1 end
    if startSeg > n - 1 then startSeg = n - 1 end

    local bestSeg = startSeg
    local bestDistSq = math.huge
    local bestProjX, bestProjY = px, py
    local bestT = 0
    local walked = 0

    for i = startSeg, n - 1 do
        local ax, ay = pts[i].x or pts[i][1], pts[i].y or pts[i][2]
        local bx, by = pts[i + 1].x or pts[i + 1][1], pts[i + 1].y or pts[i + 1][2]
        local dx, dy = bx - ax, by - ay
        local lenSq = dx * dx + dy * dy
        local t = 0
        if lenSq > 1e-6 then
            t = ((px - ax) * dx + (py - ay) * dy) / lenSq
            if t < 0 then t = 0 elseif t > 1 then t = 1 end
        end
        local cx = ax + dx * t
        local cy = ay + dy * t
        local ex, ey = px - cx, py - cy
        local dSq = ex * ex + ey * ey

        if i == startSeg then
            bestSeg = i
            bestDistSq = dSq
            bestProjX, bestProjY = cx, cy
            bestT = t
        else
            -- Hysteresis: later segment takes over if strictly closer (by HYST if not catching up)
            local bestD = sqrt(bestDistSq)
            local curD = sqrt(dSq)
            local margin = catchUp and 0 or HYST_YARDS
            if curD + margin < bestD or (bestT >= 0.98 and curD <= bestD + 1.0) then
                bestSeg = i
                bestDistSq = dSq
                bestProjX, bestProjY = cx, cy
                bestT = t
            end
        end

        walked = walked + sqrt(lenSq)
        if not catchUp and walked > WINDOW_YARDS and i > startSeg + 8 then
            break
        end
    end

    currentSegIdx = bestSeg
    local bx, by = pts[bestSeg + 1].x or pts[bestSeg + 1][1], pts[bestSeg + 1].y or pts[bestSeg + 1][2]
    local remOnSeg = sqrt((bx - bestProjX) ^ 2 + (by - bestProjY) ^ 2)
    local remainYards = remOnSeg + (distLeft and distLeft[bestSeg + 1] or 0)

    return bestSeg, bestProjX, bestProjY, sqrt(bestDistSq), remainYards
end

-- Compute smooth sliding lookahead aim point along the path corridor
local function ComputeLookaheadAim(px, py, segIdx, projX, projY, strayDist)
    local pts = navmeshPoints
    local n = pts and #pts or 0
    if n < 2 then
        return activeNavData.targetX, activeNavData.targetY
    end

    -- If player strayed moderately off-path, aim slightly ahead of projection so they merge smoothly
    local aheadBudget = (strayDist > 20) and 18.0 or LOOKAHEAD_YARDS
    local walked = 0
    local prevX, prevY = projX, projY
    local aimX, aimY = projX, projY

    for i = segIdx + 1, n do
        local vx, vy = pts[i].x or pts[i][1], pts[i].y or pts[i][2]
        local segDX, segDY = vx - prevX, vy - prevY
        local segLen = sqrt(segDX * segDX + segDY * segDY)

        if segLen > 0.05 then
            if walked + segLen >= aheadBudget then
                local frac = (aheadBudget - walked) / segLen
                local candX = prevX + segDX * frac
                local candY = prevY + segDY * frac

                -- Check corridor straightness against previous intermediate vertex
                if i > segIdx + 1 then
                    local chordX, chordY = candX - projX, candY - projY
                    local chordLen = sqrt(chordX * chordX + chordY * chordY)
                    if chordLen > 1 then
                        local perp = abs((prevX - projX) * chordY - (prevY - projY) * chordX) / chordLen
                        if perp > CORRIDOR_PAD then
                            return prevX, prevY
                        end
                    end
                end
                return candX, candY
            end

            -- Check if advancing to vertex i bends outside corridor
            if i > segIdx + 1 then
                local chordX, chordY = vx - projX, vy - projY
                local chordLen = sqrt(chordX * chordX + chordY * chordY)
                if chordLen > 1 then
                    local perp = abs((prevX - projX) * chordY - (prevY - projY) * chordX) / chordLen
                    if perp > CORRIDOR_PAD then
                        return prevX, prevY
                    end
                end
            end

            walked = walked + segLen
            aimX, aimY = vx, vy
            prevX, prevY = vx, vy
        end
    end

    return aimX, aimY
end

local function CreateNavigationHUD()
    local f = CreateFrame("Frame", "GLFNavigationHUD", UIParent)
    f:SetSize(220, 105)
    local savedPos = GLF and GLF.db and GLF.db.navHudPos
    if savedPos and savedPos.point then
        f:SetPoint(savedPos.point, UIParent, savedPos.relPoint or savedPos.point, savedPos.x or 0, savedPos.y or -170)
    else
        f:SetPoint("TOP", UIParent, "TOP", 0, -170)
    end
    f:SetFrameStrata("MEDIUM")
    f:SetFrameLevel(20)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, xOfs, yOfs = self:GetPoint()
        if GLF and GLF.db and point then
            GLF.db.navHudPos = {
                point = point,
                relPoint = relPoint or point,
                x = xOfs or 0,
                y = yOfs or 0,
            }
        end
    end)
    f:SetClampedToScreen(true)
    f._glfFrame = true

    -- Dial container for the 3D Arrow
    local dial = CreateFrame("Frame", nil, f)
    dial:SetSize(DIAL, DIAL)
    dial:SetPoint("TOP", f, "TOP", 0, 0)
    f.dial = dial

    -- Halo / Glow behind arrow
    local halo = dial:CreateTexture(nil, "BACKGROUND")
    halo:SetTexture(MEDIA .. "glow")
    halo:SetSize(DIAL * 1.5, DIAL * 1.5)
    halo:SetPoint("CENTER")
    halo:SetBlendMode("ADD")
    halo:SetVertexColor(0.0, 0.75, 1.0, 0.4)
    f.halo = halo

    -- Base 3D Arrow Sprite Layer
    local sheet = dial:CreateTexture(nil, "ARTWORK")
    sheet:SetTexture(MEDIA .. "arrow3d")
    sheet:SetSize(SPRITE, SPRITE)
    sheet:SetPoint("CENTER")
    sheet:SetVertexColor(0.1, 0.9, 0.45, 1.0)
    f.sheet = sheet

    -- Cross-fade 3D Arrow Sprite Layer
    local sheet2 = dial:CreateTexture(nil, "ARTWORK")
    sheet2:SetTexture(MEDIA .. "arrow3d")
    sheet2:SetSize(SPRITE, SPRITE)
    sheet2:SetPoint("CENTER")
    sheet2:SetVertexColor(0.1, 0.9, 0.45, 0)
    f.sheet2 = sheet2

    -- Specular highlight 1
    local sheetSpec = dial:CreateTexture(nil, "ARTWORK", nil, 2)
    sheetSpec:SetTexture(MEDIA .. "arrow3d-spec")
    sheetSpec:SetSize(SPRITE, SPRITE)
    sheetSpec:SetPoint("CENTER")
    sheetSpec:SetBlendMode("ADD")
    f.sheetSpec = sheetSpec

    -- Specular highlight 2
    local sheetSpec2 = dial:CreateTexture(nil, "ARTWORK", nil, 2)
    sheetSpec2:SetTexture(MEDIA .. "arrow3d-spec")
    sheetSpec2:SetSize(SPRITE, SPRITE)
    sheetSpec2:SetPoint("CENTER")
    sheetSpec2:SetBlendMode("ADD")
    sheetSpec2:SetVertexColor(1, 1, 1, 0)
    f.sheetSpec2 = sheetSpec2

    -- Arrival Pulse Ring
    local ring = dial:CreateTexture(nil, "OVERLAY")
    ring:SetTexture(MEDIA .. "arrived")
    ring:SetSize(DIAL, DIAL)
    ring:SetPoint("CENTER")
    ring:SetVertexColor(0.2, 1.0, 0.4, 0.9)
    ring:Hide()
    f.ring = ring

    -- Distance Text
    local distText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    distText:SetPoint("TOP", dial, "BOTTOM", 0, -2)
    distText:SetJustifyH("CENTER")
    distText:SetText("0 yd")
    f.distText = distText

    -- Target Name / Destination Label
    local labelText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    labelText:SetPoint("TOP", distText, "BOTTOM", 0, -2)
    labelText:SetPoint("LEFT", f, "LEFT", 10, 0)
    labelText:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    labelText:SetJustifyH("CENTER")
    labelText:SetWordWrap(false)
    local L = GLF.L or {}
    labelText:SetText(L["TRAVEL_DESTINATION_DEFAULT"] or "Destination")
    f.labelText = labelText

    -- ETA info
    local etaText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    etaText:SetPoint("TOP", labelText, "BOTTOM", 0, -1)
    etaText:SetJustifyH("CENTER")
    etaText:SetText("ETA: 0:00")
    f.etaText = etaText

    -- Right-click on the HUD arrow to dismiss / clear navigation (clean, no floating X button!)
    f:SetScript("OnMouseUp", function(_, btn)
        if btn == "RightButton" then
            if GameTooltip and GameTooltip:IsOwned(f) then
                GameTooltip:Hide()
            end
            NavigationHUD:HideHUD()
        end
    end)

    f:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local L = GLF.L or {}
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:ClearLines()
        local title = (activeNavData and (activeNavData.finalDestName or activeNavData.targetName))
            or L["NAV_HUD_TT_TITLE"] or "Travel GPS"
        GameTooltip:AddLine(title, 1.0, 0.84, 0.25)
        GameTooltip:AddLine(L["NAV_HUD_TT_LEFT"] or "|cff38D975Left-Drag:|r Move HUD position", 0.9, 0.9, 0.9)
        GameTooltip:AddLine(L["NAV_HUD_TT_RIGHT"] or "|cffF56565Right-Click:|r Stop GPS & clear route", 0.9, 0.9, 0.9)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)

    -- Collapsible Mini Journey Plan Panel below the HUD (click header bar or [-]/[+] to collapse/expand!)
    local jPanel = CreateFrame("Frame", "GLFNavigationJourneyPanel", f, "BackdropTemplate")
    jPanel:SetWidth(240)
    jPanel:SetPoint("TOP", f, "BOTTOM", 0, -4)
    jPanel:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    jPanel:SetBackdropColor(0.06, 0.08, 0.12, 0.90)
    jPanel:SetBackdropBorderColor(0.22, 0.30, 0.42, 0.85)
    jPanel._glfFrame = true
    jPanel:Hide()

    local jHeaderBtn = CreateFrame("Button", nil, jPanel)
    jHeaderBtn:SetPoint("TOPLEFT", jPanel, "TOPLEFT", 2, -2)
    jHeaderBtn:SetPoint("TOPRIGHT", jPanel, "TOPRIGHT", -2, -2)
    jHeaderBtn:SetHeight(20)
    local jHeaderHl = jHeaderBtn:CreateTexture(nil, "HIGHLIGHT")
    jHeaderHl:SetAllPoints()
    jHeaderHl:SetColorTexture(1, 1, 1, 0.08)

    local jToggleIcon = jHeaderBtn:CreateTexture(nil, "OVERLAY")
    jToggleIcon:SetSize(14, 14)
    jToggleIcon:SetPoint("RIGHT", jHeaderBtn, "RIGHT", -5, 0)
    jToggleIcon:SetTexture(MEDIA .. "chevron-up")
    jToggleIcon:SetVertexColor(0.45, 0.82, 1.0, 0.9)
    jPanel.toggleIcon = jToggleIcon

    local jHeader = jHeaderBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    jHeader:SetPoint("LEFT", jHeaderBtn, "LEFT", 6, 0)
    jHeader:SetPoint("RIGHT", jToggleIcon, "LEFT", -6, 0)
    jHeader:SetJustifyH("LEFT")
    jPanel.header = jHeader
    jPanel.rows = {}
    jPanel.stepCount = 0
    f.journeyPanel = jPanel
    f.journeyExpanded = (GLF and GLF.db and GLF.db.navJourneyExpanded == false) and false or true

    local function RefreshJourneyCollapse()
        if f.journeyExpanded then
            jToggleIcon:SetTexture(MEDIA .. "chevron-up")
            for i = 1, jPanel.stepCount do
                if jPanel.rows[i] then jPanel.rows[i]:Show() end
            end
            jPanel:SetHeight(26 + (jPanel.stepCount * 15))
        else
            jToggleIcon:SetTexture(MEDIA .. "chevron-down")
            for i = 1, #jPanel.rows do
                if jPanel.rows[i] then jPanel.rows[i]:Hide() end
            end
            jPanel:SetHeight(24)
        end
    end
    f.RefreshJourneyCollapse = RefreshJourneyCollapse

    jHeaderBtn:SetScript("OnEnter", function()
        jToggleIcon:SetVertexColor(1.0, 0.85, 0.35, 1.0)
    end)
    jHeaderBtn:SetScript("OnLeave", function()
        jToggleIcon:SetVertexColor(0.45, 0.82, 1.0, 0.9)
    end)
    jHeaderBtn:SetScript("OnClick", function()
        f.journeyExpanded = not f.journeyExpanded
        if GLF and GLF.db then
            GLF.db.navJourneyExpanded = f.journeyExpanded
        end
        RefreshJourneyCollapse()
    end)

    -- Secure Cast Button for Hearthstone / Class Teleports (parented to UIParent so hiding HUD in combat NEVER causes taint!)
    local castBtn = CreateFrame("Button", "GLFTravelCastButton", UIParent, "SecureActionButtonTemplate,BackdropTemplate")
    castBtn:SetSize(38, 38)
    castBtn:SetFrameStrata("MEDIUM")
    castBtn:SetFrameLevel(22)
    castBtn:SetPoint("TOP", f, "BOTTOM", 0, -4)
    castBtn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    castBtn._glfFrame = true
    castBtn:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1.5,
        insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    castBtn:SetBackdropColor(0.05, 0.07, 0.10, 0.95)
    castBtn:SetBackdropBorderColor(0.22, 0.90, 0.45, 0.95)

    local cIcon = castBtn:CreateTexture(nil, "ARTWORK")
    cIcon:SetPoint("TOPLEFT", 3, -3)
    cIcon:SetPoint("BOTTOMRIGHT", -3, 3)
    cIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    castBtn.icon = cIcon

    local cHl = castBtn:CreateTexture(nil, "HIGHLIGHT")
    cHl:SetPoint("TOPLEFT", 2, -2)
    cHl:SetPoint("BOTTOMRIGHT", -2, 2)
    cHl:SetColorTexture(1, 1, 1, 0.18)

    castBtn:SetScript("OnEnter", function(selfB)
        GameTooltip:SetOwner(selfB, "ANCHOR_RIGHT")
        if selfB.castKind == "item" and selfB.castId then
            GameTooltip:SetItemByID(selfB.castId)
        elseif selfB.castKind == "spell" and selfB.castId then
            GameTooltip:SetSpellByID(selfB.castId)
        end
        GameTooltip:Show()
    end)
    castBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    castBtn:Hide()
    f.castBtn = castBtn

    f.shownFrame = -1
    f.nextFrame = -1
    f.mix = 0

    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFontToHierarchy then
        GLF.UI.Theme:ApplyFontToHierarchy(f)
    end

    return f
end

local function UpdateArrowRotation(f, angleRad)
    local fIdx, gIdx, w = ArrowBlend(angleRad)

    if fIdx ~= f.shownFrame then
        f.shownFrame = fIdx
        local l, r, t, b = ArrowFrameCoords(fIdx)
        f.sheet:SetTexCoord(l, r, t, b)
        f.sheetSpec:SetTexCoord(l, r, t, b)
    end

    if gIdx ~= f.nextFrame then
        f.nextFrame = gIdx
        local l, r, t, b = ArrowFrameCoords(gIdx)
        f.sheet2:SetTexCoord(l, r, t, b)
        f.sheetSpec2:SetTexCoord(l, r, t, b)
    end

    if abs(w - f.mix) >= MIX_STEP then
        f.mix = w
        f.sheet2:SetVertexColor(f.tintR or 0.1, f.tintG or 0.9, f.tintB or 0.45, w)
        f.sheetSpec:SetVertexColor(1, 1, 1, 1 - w)
        f.sheetSpec2:SetVertexColor(1, 1, 1, w)
    end
end

local pendingCastUpdate = nil
local combatCastFrame = CreateFrame("Frame")
combatCastFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
combatCastFrame:SetScript("OnEvent", function()
    if pendingCastUpdate then
        local fn = pendingCastUpdate
        pendingCastUpdate = nil
        pcall(fn)
    end
end)

local function UpdateCastAndJourneyUI(f, navData)
    if not f then return end
    local L = GLF.L or {}

    -- 1. Update Secure Cast Button (Hearthstone / Class Teleport) out of combat
    local firstSt = navData and navData.firstStep
    local wantCast = firstSt and (firstSt.action == "HEARTH" or firstSt.action == "TELEPORT")
    local function ApplyCastButton()
        if not f.castBtn then return end
        if wantCast then
            if firstSt.action == "HEARTH" or firstSt.item then
                local itemId = firstSt.item or 6948
                local icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemId)) or (GetItemIcon and GetItemIcon(itemId)) or 134414
                f.castBtn.castKind = "item"
                f.castBtn.castId = itemId
                f.castBtn.icon:SetTexture(icon)
                f.castBtn:SetAttribute("type", "item")
                f.castBtn:SetAttribute("item", "item:" .. tostring(itemId))
                f.castBtn:SetAttribute("spell", nil)
                f.castBtn:Show()
            elseif firstSt.spell then
                local spellId = firstSt.spell
                local sName = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellId)) or (GetSpellInfo and GetSpellInfo(spellId)) or spellId
                local icon = (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellId)) or (GetSpellTexture and GetSpellTexture(spellId)) or 134400
                f.castBtn.castKind = "spell"
                f.castBtn.castId = spellId
                f.castBtn.icon:SetTexture(icon)
                f.castBtn:SetAttribute("type", "spell")
                f.castBtn:SetAttribute("spell", sName)
                f.castBtn:SetAttribute("item", nil)
                f.castBtn:Show()
            else
                f.castBtn:Hide()
            end
        else
            f.castBtn:Hide()
        end
    end

    if InCombatLockdown and InCombatLockdown() then
        pendingCastUpdate = ApplyCastButton
    else
        pendingCastUpdate = nil
        ApplyCastButton()
    end

    -- 2. Update Collapsible Mini Journey Plan Panel
    local steps = navData and navData.allSteps
    if steps and #steps >= 2 and f.journeyPanel then
        local jp = f.journeyPanel
        local totalStr = navData.totalSec and (" (" .. FormatTime(navData.totalSec) .. ")") or ""
        jp.header:SetText("|cffE5B842" .. (L["NAV_JOURNEY_TITLE"] or "Journey Plan") .. "|r|cffA0AEC0" .. totalStr .. "|r")

        for i = 1, math.max(#steps, #jp.rows) do
            local st = steps[i]
            if st then
                local row = jp.rows[i]
                if not row then
                    row = jp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    row:SetPoint("TOPLEFT", jp, "TOPLEFT", 8, -22 - ((i - 1) * 15))
                    row:SetPoint("TOPRIGHT", jp, "TOPRIGHT", -8, -22 - ((i - 1) * 15))
                    row:SetJustifyH("LEFT")
                    row:SetWordWrap(false)
                    if GLF.UI and GLF.UI.Theme and GLF.UI.Theme.ApplyFont then
                        GLF.UI.Theme:ApplyFont(row)
                    end
                    jp.rows[i] = row
                end
                local durStr = st.duration and (" |cff8892A0(" .. FormatTime(st.duration) .. ")|r") or ""
                if i == 1 then
                    row:SetText(string.format("|cff38D975%d. %s|r%s", i, st.text or "", durStr))
                else
                    row:SetText(string.format("|cffC0C8D4%d. %s|r%s", i, st.text or "", durStr))
                end
                row:Show()
            elseif jp.rows[i] then
                jp.rows[i]:Hide()
            end
        end

        jp.stepCount = #steps
        jp:ClearAllPoints()
        if wantCast and f.castBtn then
            jp:SetPoint("TOP", f.castBtn, "BOTTOM", 0, -4)
        else
            jp:SetPoint("TOP", f, "BOTTOM", 0, -4)
        end

        jp:Show()
        if f.RefreshJourneyCollapse then
            f.RefreshJourneyCollapse()
        end
    else
        if f.journeyPanel then f.journeyPanel:Hide() end
    end
end

function NavigationHUD:StartNavigation(navData)
    activeNavData = navData
    navmeshPoints = navData.points or nil
    currentSegIdx = 1
    currentBearing = nil
    isDetailedPath = false
    isSearchingPath = false
    lastRerouteTime = GetTime and GetTime() or 0
    RebuildPathMetrics(navmeshPoints)

    if not hudFrame then
        hudFrame = CreateNavigationHUD()
    end

    -- Lazy-init native GPU Fade-In / Fade-Out AnimationGroups (0-CPU overhead)
    if not hudFrame.fadeInAnim then
        local fin = hudFrame:CreateAnimationGroup()
        local aIn = fin:CreateAnimation("Alpha")
        aIn:SetFromAlpha(0)
        aIn:SetToAlpha(1)
        aIn:SetDuration(0.28)
        aIn:SetSmoothing("OUT")
        fin:SetScript("OnFinished", function()
            if hudFrame then hudFrame:SetAlpha(1) end
        end)
        hudFrame.fadeInAnim = fin

        local fout = hudFrame:CreateAnimationGroup()
        local aOut = fout:CreateAnimation("Alpha")
        aOut:SetFromAlpha(1)
        aOut:SetToAlpha(0)
        aOut:SetDuration(0.35)
        aOut:SetSmoothing("IN")
        fout:SetScript("OnFinished", function()
            if hudFrame and not activeNavData then
                hudFrame:Hide()
                hudFrame:SetAlpha(1)
            end
        end)
        hudFrame.fadeOutAnim = fout
    end

    local wasHiddenOrFading = (not hudFrame:IsShown()) or (hudFrame.fadeOutAnim:IsPlaying()) or (hudFrame:GetAlpha() < 0.95)
    if hudFrame.fadeOutAnim:IsPlaying() then
        hudFrame.fadeOutAnim:Stop()
    end

    local L = GLF.L or {}
    hudFrame.labelText:SetText(navData.targetName or (L["TRAVEL_DESTINATION_DEFAULT"] or "Destination"))
    hudFrame:Show()
    if wasHiddenOrFading then
        hudFrame:SetAlpha(0)
        hudFrame.fadeInAnim:Stop()
        hudFrame.fadeInAnim:Play()
    else
        hudFrame:SetAlpha(1)
    end
    hudFrame.ring:Hide()
    hudFrame.sheet:Show()
    hudFrame.sheet2:Show()
    hudFrame.sheetSpec:Show()
    hudFrame.sheetSpec2:Show()
    hudFrame.halo:Show()
    UpdateCastAndJourneyUI(hudFrame, navData)

    if autoDismissTimer then
        autoDismissTimer:Cancel()
        autoDismissTimer = nil
    end

    self:HookUpdateScript()
end

function NavigationHUD:SetSearching(searching)
    isSearchingPath = searching and true or false
end

function NavigationHUD:SetNavmeshPath(points, silent, isDetailed)
    if not points or #points < 2 then return end
    navmeshPoints = points
    currentSegIdx = 1
    if isDetailed ~= false then
        isDetailedPath = true
        isSearchingPath = false
    end
    RebuildPathMetrics(points)

    -- Immediately catch up projection to player's current position (in case player kept moving during search)
    if UnitPosition then
        local ok, x, y = pcall(UnitPosition, "player")
        if ok and x and y then
            local segIdx, projX, projY = ProjectOntoPath(x, y, true)
            if GLF.UI and GLF.UI.RoutePainter then
                GLF.UI.RoutePainter:SetProgress(segIdx + 1, projX, projY)
            end
        end
    end

    if not silent and GLF and GLF.Print then
        local L = GLF.L or {}
        GLF:Print("|cff38D975[Travel GPS]|r " .. string.format(L["NAV_ROUTE_COMPUTED_FMT"] or "Route calculated (%d waypoints).", #points))
    end
end

function NavigationHUD:HideHUD(keepJourney, instant)
    activeNavData = nil
    navmeshPoints = nil
    distLeft = nil
    currentSegIdx = 1
    isDetailedPath = false

    if autoDismissTimer then
        autoDismissTimer:Cancel()
        autoDismissTimer = nil
    end

    if hudFrame then
        hudFrame:SetScript("OnUpdate", nil)
        if hudFrame.castBtn then
            if InCombatLockdown and InCombatLockdown() then
                pendingCastUpdate = function()
                    if hudFrame and hudFrame.castBtn then hudFrame.castBtn:Hide() end
                end
            else
                pendingCastUpdate = nil
                hudFrame.castBtn:Hide()
            end
        end
        if hudFrame.fadeInAnim and hudFrame.fadeInAnim:IsPlaying() then
            hudFrame.fadeInAnim:Stop()
        end
        if not instant and hudFrame:IsShown() and hudFrame.fadeOutAnim then
            if not hudFrame.fadeOutAnim:IsPlaying() then
                hudFrame.fadeOutAnim:Play()
            end
        else
            if hudFrame.fadeOutAnim and hudFrame.fadeOutAnim:IsPlaying() then
                hudFrame.fadeOutAnim:Stop()
            end
            hudFrame:Hide()
            hudFrame:SetAlpha(1)
        end
    end

    if GLF.UI and GLF.UI.RoutePainter then
        GLF.UI.RoutePainter:ClearRoute()
    end

    if not keepJourney and GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearJourney then
        GLF.Modules.MultimodalRouter:ClearJourney()
    end
end

function NavigationHUD:HookUpdateScript()
    if not hudFrame then return end

    hudFrame:SetScript("OnUpdate", function(self, elapsed)
        if not activeNavData then
            self:Hide()
            return
        end

        local L = GLF.L or {}
        local pX, pY, pZ, pInst
        if UnitPosition then
            local ok, x, y, z, inst = pcall(UnitPosition, "player")
            if ok and x and y then
                pX, pY, pZ, pInst = x, y, z, inst
            end
        end

        -- 0. Hearthstone / Class Teleport cast step prompt
        local firstSt = activeNavData.firstStep
        if firstSt and (firstSt.action == "HEARTH" or firstSt.action == "TELEPORT") then
            self.ring:Show()
            self.sheet:Hide()
            self.sheet2:Hide()
            self.sheetSpec:Hide()
            self.sheetSpec2:Hide()
            self.halo:Hide()
            self.distText:SetText("|cff38D975" .. (firstSt.text or "Teleport") .. "|r")
            self.labelText:SetText(activeNavData.finalDestName or "")
            self.etaText:SetText("|cffFFD700" .. (L["NAV_CAST_HINT"] or "Click button below to cast!") .. "|r")
            return
        end

        -- 1. Live Flight (Taxi) guidance: keep HUD alive & show flight destination
        local onTaxi = (GLF.Compat and GLF.Compat.IsOnTaxi and GLF.Compat.IsOnTaxi()) or (UnitOnTaxi and UnitOnTaxi("player"))
        if onTaxi then
            self.ring:Hide()
            self.sheet:Hide()
            self.sheet2:Hide()
            self.sheetSpec:Hide()
            self.sheetSpec2:Hide()
            self.halo:Hide()
            local nextSt = activeNavData.nextStep
            local flyDest = (nextSt and nextSt.toName) or activeNavData.finalDestName or (L["TRAVEL_DESTINATION_DEFAULT"] or "Destination")
            self.distText:SetText("|cff66CCFF" .. string.format(L["NAV_FLYING_TO_FMT"] or "Flying -> %s", flyDest) .. "|r")
            self.labelText:SetText(activeNavData.finalDestName or activeNavData.targetName or "")
            self.etaText:SetText("")
            return
        end

        -- 2. Live Deeprun Tram (Instance 369) inside-station & boarding/exiting guidance!
        -- Polestar verified coords: Stormwind end uy ≈ 2510, Ironforge end uy ≈ 28
        if pInst == 369 and pX and pY then
            local tramDest = activeNavData.tramDest
            if not tramDest then
                -- Infer destination from which end we entered (SW ≈ 2500 -> go to IF; IF ≈ 20 -> go to SW)
                tramDest = (pY >= 1250) and "Ironforge" or "Stormwind"
                activeNavData.tramDest = tramDest
            end

            local goingToIF = (tramDest == "Ironforge")
            local aimX, aimY
            if goingToIF then
                if pY > 1800 then
                    -- At Stormwind platform: guide player onto the tram tracks
                    aimX, aimY = -20, 2500
                    self.labelText:SetText("|cff38D975" .. string.format(L["NAV_TRAM_BOARD_FMT"] or "Board Deeprun Tram -> %s", "Ironforge") .. "|r")
                    local dPlat = sqrt((pX - aimX)^2 + (pY - aimY)^2)
                    self.distText:SetText(string.format("%d yd", floor(dPlat + 0.5)))
                    self.etaText:SetText(activeNavData.finalDestName or "")
                elseif pY < 220 then
                    -- Arrived at Ironforge platform: guide straight to the Ironforge exit portal!
                    aimX, aimY = -20, -85
                    self.labelText:SetText("|cffFFD700" .. string.format(L["NAV_TRAM_EXIT_FMT"] or "Get off! Exit to %s", "Ironforge") .. "|r")
                    local dExit = sqrt((pX - aimX)^2 + (pY - aimY)^2)
                    self.distText:SetText(string.format("%d yd", floor(dExit + 0.5)))
                    self.etaText:SetText(activeNavData.finalDestName or "")
                else
                    -- Riding inside the tunnel towards Ironforge
                    self.ring:Hide()
                    self.sheet:Hide()
                    self.sheet2:Hide()
                    self.sheetSpec:Hide()
                    self.sheetSpec2:Hide()
                    self.halo:Hide()
                    local remSec = max(1, floor(((pY - 28.2) / 2482.3) * 73.6))
                    self.distText:SetText("|cff66CCFF" .. string.format(L["NAV_TRAM_RIDE_FMT"] or "Riding Tram -> %s", "Ironforge") .. "|r")
                    self.labelText:SetText(activeNavData.finalDestName or "")
                    self.etaText:SetText(string.format("ETA: %s", FormatTime(remSec)))
                    return
                end
            else
                if pY < 700 then
                    -- At Ironforge platform: guide player onto the tram tracks
                    aimX, aimY = -20, 20
                    self.labelText:SetText("|cff38D975" .. string.format(L["NAV_TRAM_BOARD_FMT"] or "Board Deeprun Tram -> %s", "Stormwind") .. "|r")
                    local dPlat = sqrt((pX - aimX)^2 + (pY - aimY)^2)
                    self.distText:SetText(string.format("%d yd", floor(dPlat + 0.5)))
                    self.etaText:SetText(activeNavData.finalDestName or "")
                elseif pY > 2280 then
                    -- Arrived at Stormwind platform: guide straight to the Stormwind exit portal!
                    aimX, aimY = -20, 2600
                    self.labelText:SetText("|cffFFD700" .. string.format(L["NAV_TRAM_EXIT_FMT"] or "Get off! Exit to %s", "Stormwind") .. "|r")
                    local dExit = sqrt((pX - aimX)^2 + (pY - aimY)^2)
                    self.distText:SetText(string.format("%d yd", floor(dExit + 0.5)))
                    self.etaText:SetText(activeNavData.finalDestName or "")
                else
                    -- Riding inside the tunnel towards Stormwind
                    self.ring:Hide()
                    self.sheet:Hide()
                    self.sheet2:Hide()
                    self.sheetSpec:Hide()
                    self.sheetSpec2:Hide()
                    self.halo:Hide()
                    local remSec = max(1, floor(((2510.5 - pY) / 2482.3) * 73.6))
                    self.distText:SetText("|cff66CCFF" .. string.format(L["NAV_TRAM_RIDE_FMT"] or "Riding Tram -> %s", "Stormwind") .. "|r")
                    self.labelText:SetText(activeNavData.finalDestName or "")
                    self.etaText:SetText(string.format("ETA: %s", FormatTime(remSec)))
                    return
                end
            end

            -- Point arrow inside Deeprun Tram station
            self.ring:Hide()
            self.sheet:Show()
            self.sheet2:Show()
            self.sheetSpec:Show()
            self.sheetSpec2:Show()
            self.halo:Show()
            local targetAngle = atan2(aimY - pY, aimX - pX)
            local facing = 0
            if GetPlayerFacing then
                local okF, fVal = pcall(GetPlayerFacing)
                if okF and fVal and not isSecret(fVal) and type(fVal) == "number" then
                    facing = fVal
                end
            end
            self.tintR, self.tintG, self.tintB = 0.2, 0.95, 0.45
            self.sheet:SetVertexColor(self.tintR, self.tintG, self.tintB, 1.0)
            UpdateArrowRotation(self, (targetAngle - facing) % TWO_PI)
            return
        end

        if not pX or (activeNavData.targetContinent and pInst ~= activeNavData.targetContinent) then
            self.distText:SetText("|cffff5555" .. (L["NAV_OTHER_CONTINENT"] or "Other continent") .. "|r")
            self.etaText:SetText("")
            return
        end

        local finalDist = sqrt((pX - activeNavData.targetX) ^ 2 + (pY - activeNavData.targetY) ^ 2)

        -- Arrival check (distinguish intermediate transit/flight hub vs final destination!)
        local hasMoreSteps = activeNavData.hasMoreSteps and activeNavData.nextStep ~= nil
        local arriveThresh = hasMoreSteps and 18.0 or ARRIVE_DIST
        if finalDist <= arriveThresh then
            if hasMoreSteps then
                -- Reached intermediate hub (Flight Master, Deeprun Tram entrance, Boat/Zeppelin dock)
                -- Show clear next-action prompt and keep HUD alive!
                local ns = activeNavData.nextStep
                self.ring:Show()
                self.sheet:Hide()
                self.sheet2:Hide()
                self.sheetSpec:Hide()
                self.sheetSpec2:Hide()
                self.halo:Hide()

                if ns.action == "FLY" then
                    self.distText:SetText("|cffFFD700" .. string.format(L["NAV_TALK_FM_FMT"] or "Talk to Flight Master -> Fly to %s", ns.toName or "") .. "|r")
                elseif ns.action == "PORTAL" then
                    self.distText:SetText("|cff38D975" .. string.format(L["NAV_STEP_PORTAL_FMT"] or "Take portal -> %s", ns.toName or "") .. "|r")
                elseif ns.action == "TRANSIT" and ns.kind == "tram" then
                    self.distText:SetText("|cff38D975" .. (L["NAV_ENTER_TRAM"] or "Enter the Deeprun Tram portal!") .. "|r")
                elseif ns.action == "TRANSIT" then
                    self.distText:SetText("|cff38D975" .. string.format(L["NAV_BOARD_TRANSIT_FMT"] or "Board transport -> %s", ns.toName or "") .. "|r")
                else
                    self.distText:SetText("|cff38D975" .. (ns.text or (L["NAV_ARRIVED"] or "Arrived!")) .. "|r")
                end
                self.labelText:SetText(activeNavData.finalDestName or activeNavData.targetName or "")
                self.etaText:SetText("")
                return
            end

            self.ring:Show()
            self.sheet:Hide()
            self.sheet2:Hide()
            self.sheetSpec:Hide()
            self.sheetSpec2:Hide()
            self.halo:Hide()

            self.distText:SetText("|cff38D975" .. (L["NAV_ARRIVED"] or "Arrived!") .. "|r")
            self.etaText:SetText("")

            if not autoDismissTimer then
                autoDismissTimer = C_Timer.NewTimer(3, function()
                    NavigationHUD:HideHUD()
                    if GLF.Modules and GLF.Modules.MultimodalRouter and GLF.Modules.MultimodalRouter.ClearJourney then
                        GLF.Modules.MultimodalRouter:ClearJourney()
                    end
                    -- Auto-clear the Blizzard User Waypoint pin after the Arrived! banner finishes
                    if C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() and C_Map.ClearUserWaypoint then
                        pcall(C_Map.ClearUserWaypoint)
                    end
                end)
            end
            return
        else
            self.ring:Hide()
            self.sheet:Show()
            self.sheet2:Show()
            self.sheetSpec:Show()
            self.sheetSpec2:Show()
            self.halo:Show()
            if activeNavData.targetName then
                self.labelText:SetText(activeNavData.targetName)
            end
        end

        -- Segment projection & smooth lookahead
        local aimX = activeNavData.targetX
        local aimY = activeNavData.targetY
        local displayDist = finalDist

        if navmeshPoints and #navmeshPoints >= 2 then
            local segIdx, projX, projY, strayDist, remainYards = ProjectOntoPath(pX, pY, false)
            aimX, aimY = ComputeLookaheadAim(pX, pY, segIdx, projX, projY, strayDist)
            displayDist = max(finalDist, remainYards)

            -- Trim passed path behind the player on WorldMap & Minimap
            if GLF.UI and GLF.UI.RoutePainter then
                GLF.UI.RoutePainter:SetProgress(segIdx + 1, projX, projY)
            end

            -- Automatic re-route when straying off the calculated navmesh path
            if isDetailedPath and strayDist > STRAY_REROUTE_YD and finalDist > 30 then
                local now = GetTime and GetTime() or 0
                if (now - lastRerouteTime) >= REROUTE_COOLDOWN and not (InCombatLockdown and InCombatLockdown()) then
                    lastRerouteTime = now
                    local router = GLF.Modules and GLF.Modules.MultimodalRouter
                    if router and router.RequestReroute then
                        router:RequestReroute(activeNavData, navmeshPoints, currentSegIdx)
                    end
                end
            end
        end

        -- Distance & live-speed ETA
        self.distText:SetText(string.format("%d yd", floor(displayDist + 0.5)))

        local speed = 7.0
        if GetUnitSpeed then
            local ok, s = pcall(GetUnitSpeed, "player")
            if ok and s and not isSecret(s) and type(s) == "number" and s > 1.0 then
                speed = s
            elseif IsMounted and IsMounted() then
                speed = 14.0
            end
        end
        local etaSec = displayDist / speed
        if isSearchingPath and not isDetailedPath then
            local L = GLF.L or {}
            self.etaText:SetText("|cffE5B842" .. (L["NAV_PLANNING_ROUTE"] or "Planning route...") .. "|r")
        else
            self.etaText:SetText(string.format("ETA: %s", FormatTime(etaSec)))
        end

        -- Bearing angle (World frame: +X North, +Y West)
        -- Smooth world bearing (for aim transitions), then subtract player facing instantaneously
        -- every frame (Polestar Arrow.lua pattern: turning your character rotates the arrow immediately!)
        local dNorth = aimX - pX
        local dWest = aimY - pY
        local targetAngle = atan2(dWest, dNorth)

        if not currentBearing then
            currentBearing = targetAngle
        else
            local diff = (targetAngle - currentBearing + math.pi) % TWO_PI - math.pi
            currentBearing = (currentBearing + diff * min(1.0, elapsed * 14)) % TWO_PI
        end

        local facing = 0
        if GetPlayerFacing then
            local okF, fVal = pcall(GetPlayerFacing)
            if okF and fVal and not isSecret(fVal) and type(fVal) == "number" then
                facing = fVal
            end
        end
        local shownAngle = (currentBearing - facing) % TWO_PI

        -- Distance color gradient (Green close -> Cyan far)
        local progress = min(1.0, max(0.0, displayDist / 150))
        self.tintR = 0.1 * progress + 0.2 * (1 - progress)
        self.tintG = 0.8 * progress + 1.0 * (1 - progress)
        self.tintB = 1.0 * progress + 0.3 * (1 - progress)
        self.sheet:SetVertexColor(self.tintR, self.tintG, self.tintB, 1.0)

        UpdateArrowRotation(self, shownAngle)
    end)
end
