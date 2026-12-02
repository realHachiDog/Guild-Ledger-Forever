-- ============================================================================
-- Guild Ledger: Forever - UI/Widgets.lua
-- Reusable Polestar-Style Modern UI Components
-- Includes: Buttons, EditBoxes, TogglePills, ProgressBars, ScrollCanvas & DropdownMenu
-- ============================================================================

local _, GLF = ...
local Theme = GLF.UI.Theme

local Widgets = {}
GLF.UI.Widgets = Widgets

-- Creates a sleek flat button with hover border transition
function Widgets:CreateButton(parent, text, width, height, onClick, isAccentGold)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width or 110, height or 26)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local defaultBg = isAccentGold and { 0.24, 0.19, 0.07, 0.95 } or { 0.14, 0.17, 0.22, 0.95 }
    local hoverBg   = isAccentGold and { 0.34, 0.27, 0.10, 1.00 } or { 0.20, 0.25, 0.32, 1.00 }
    local defBorder = isAccentGold and Theme.borderGold or Theme.borderSubtle
    local hovBorder = isAccentGold and Theme.accentGold or Theme.borderCyan

    Theme:ApplyPanelStyle(btn, defaultBg, defBorder)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(label, 11)
    label:SetPoint("TOPLEFT", btn, "TOPLEFT", 4, -2)
    label:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -4, 2)
    label:SetJustifyH("CENTER")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    label:SetText(text or "Button")
    if isAccentGold then
        label:SetTextColor(unpack(Theme.accentGold))
    else
        label:SetTextColor(unpack(Theme.textPrimary))
    end
    btn.label = label
    btn.text = label

    btn.isEnabledState = true
    btn.disabledReason = nil

    btn:SetScript("OnEnter", function(self)
        if not self.isEnabledState then
            if self.disabledReason then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("|cffF56565Rank Permission Required|r")
                GameTooltip:AddLine(self.disabledReason, 0.85, 0.85, 0.85, true)
                GameTooltip:Show()
            end
            return
        end
        Theme:ApplyPanelStyle(self, hoverBg, hovBorder)
    end)
    btn:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
        if not self.isEnabledState then return end
        Theme:ApplyPanelStyle(self, defaultBg, defBorder)
    end)
    btn:SetScript("OnClick", function(self, button)
        if not self.isEnabledState then
            if self.disabledReason then
                GLF:Print("|cffF56565" .. self.disabledReason .. "|r")
            end
            return
        end
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
        if onClick then onClick(self, button) end
    end)

    function btn:SetText(newText)
        self.label:SetText(newText)
    end

    function btn:SetEnabledState(enabled, disabledReason)
        self.isEnabledState = enabled and true or false
        self.disabledReason = disabledReason
        if self.isEnabledState then
            Theme:ApplyPanelStyle(self, defaultBg, defBorder)
            if isAccentGold then
                self.label:SetTextColor(unpack(Theme.accentGold))
            else
                self.label:SetTextColor(unpack(Theme.textPrimary))
            end
        else
            Theme:ApplyPanelStyle(self, { 0.08, 0.09, 0.12, 0.70 }, Theme.borderSubtle)
            self.label:SetTextColor(0.45, 0.48, 0.52, 0.85)
        end
    end

    return btn
end

-- Creates a clean dark input EditBox with optional placeholder
function Widgets:CreateEditBox(parent, width, height, placeholder)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width or 180, height or 26)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    if Theme and Theme.ApplyFont then
        Theme:ApplyFont(box, 12)
    elseif Theme and Theme.fontPath and box.SetFont then
        box:SetFont(Theme.fontPath, 12, "")
    end
    box:SetTextInsets(8, 8, 0, 0)
    Theme:ApplyPanelStyle(box, Theme.bgInput, Theme.borderSubtle)

    local ph = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    Theme:ApplyFont(ph, 11)
    ph:SetPoint("LEFT", box, "LEFT", 8, 0)
    ph:SetPoint("RIGHT", box, "RIGHT", -8, 0)
    ph:SetHeight(16)
    ph:SetJustifyH("LEFT")
    ph:SetJustifyV("MIDDLE")
    ph:SetWordWrap(false)
    ph:SetText(placeholder or "")
    ph:SetTextColor(unpack(Theme.textMuted))
    box.placeholder = ph

    box:SetScript("OnEditFocusGained", function(self)
        Theme:ApplyPanelStyle(self, Theme.bgInput, Theme.borderCyan)
        self.placeholder:Hide()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        Theme:ApplyPanelStyle(self, Theme.bgInput, Theme.borderSubtle)
        if self:GetText() == "" then
            self.placeholder:Show()
        end
    end)
    box:SetScript("OnTextChanged", function(self, userInput)
        if self:GetText() ~= "" or self:HasFocus() then
            self.placeholder:Hide()
        else
            self.placeholder:Show()
        end
        if self.onTextChanged then
            self.onTextChanged(self:GetText(), userInput)
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if self.onEnterPressed then
            self.onEnterPressed(self:GetText())
        end
    end)

    return box
end

-- Attaches an interactive, mailbox-style Auto-Complete popup dropdown to an EditBox
function Widgets:AttachAutoComplete(editBox, getCandidatesFunc, onSelectCallback)
    if not editBox then return end

    local pop = CreateFrame("Frame", nil, UIParent)
    pop:SetFrameStrata("DIALOG")
    pop:SetFrameLevel(110)
    pop:SetClampedToScreen(true)
    Theme:ApplyPanelStyle(pop, { 0.08, 0.10, 0.14, 0.98 }, Theme.borderCyan)
    pop:Hide()

    local currentMatches = {}
    local rowButtons = {}

    local function GetRowButton(idx)
        if rowButtons[idx] then return rowButtons[idx] end
        local btn = CreateFrame("Button", nil, pop)
        btn:SetHeight(22)
        btn:SetPoint("LEFT", pop, "LEFT", 4, 0)
        btn:SetPoint("RIGHT", pop, "RIGHT", -4, 0)

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(0.2, 0.5, 0.8, 0.25)

        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(txt, 11)
        txt:SetPoint("LEFT", btn, "LEFT", 6, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
        txt:SetHeight(16)
        txt:SetJustifyH("LEFT")
        txt:SetJustifyV("MIDDLE")
        txt:SetWordWrap(false)
        btn.label = txt

        btn:SetScript("OnClick", function()
            local chosen = btn.candidateName
            if chosen then
                editBox:SetText(chosen)
                editBox:ClearFocus()
                pop:Hide()
                if onSelectCallback then onSelectCallback(chosen) end
            end
        end)

        rowButtons[idx] = btn
        return btn
    end

    local function RefreshMatches(query)
        if not query or query == "" or #query < 1 then
            pop:Hide()
            currentMatches = {}
            return
        end

        local matches = getCandidatesFunc and getCandidatesFunc(query) or {}
        currentMatches = matches
        if #matches == 0 then
            pop:Hide()
            return
        end

        local maxShow = math.min(5, #matches)
        for i = 1, maxShow do
            local btn = GetRowButton(i)
            btn.candidateName = matches[i]
            btn.label:SetText(string.format("|cff66CCFF%s|r", matches[i]))
            btn:SetPoint("TOP", pop, "TOP", 0, -2 - ((i - 1) * 22))
            btn:Show()
        end
        for i = maxShow + 1, #rowButtons do
            rowButtons[i]:Hide()
        end

        pop:SetWidth(math.max(160, editBox:GetWidth()))
        pop:SetHeight(maxShow * 22 + 4)
        pop:ClearAllPoints()
        pop:SetPoint("TOPLEFT", editBox, "BOTTOMLEFT", 0, -2)
        pop:Show()
    end

    local origTextChanged = editBox:GetScript("OnTextChanged")
    editBox:SetScript("OnTextChanged", function(self, userInput)
        if origTextChanged then origTextChanged(self, userInput) end
        if userInput and self:HasFocus() then
            RefreshMatches(strtrim(self:GetText()))
        else
            pop:Hide()
        end
    end)

    local origFocusLost = editBox:GetScript("OnEditFocusLost")
    editBox:SetScript("OnEditFocusLost", function(self)
        if origFocusLost then origFocusLost(self) end
        C_Timer.After(0.25, function()
            if not editBox:HasFocus() then pop:Hide() end
        end)
    end)

    local origTabPressed = editBox:GetScript("OnTabPressed")
    editBox:SetScript("OnTabPressed", function(self)
        if pop:IsShown() and #currentMatches > 0 then
            local chosen = currentMatches[1]
            self:SetText(chosen)
            pop:Hide()
            if onSelectCallback then onSelectCallback(chosen) end
            return
        end
        if origTabPressed then origTabPressed(self) end
    end)

    local origEscape = editBox:GetScript("OnEscapePressed")
    editBox:SetScript("OnEscapePressed", function(self)
        if pop:IsShown() then
            pop:Hide()
            return
        end
        if origEscape then origEscape(self) end
    end)

    return pop
end

-- Creates a Toggle Pill / Check Button (ASCII-safe for all WoW client fonts)
function Widgets:CreateTogglePill(parent, text, width, height, initialState, onChange)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width or 76, height or 24)
    btn.checked = initialState and true or false

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(label, 11)
    label:SetPoint("TOPLEFT", btn, "TOPLEFT", 4, -2)
    label:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -4, 2)
    label:SetJustifyH("CENTER")
    label:SetJustifyV("MIDDLE")
    label:SetWordWrap(false)
    btn.label = label
    btn.text = label

    local currentText = text or ""
    local function RefreshVisual()
        if btn.checked then
            Theme:ApplyPanelStyle(btn, { 0.14, 0.28, 0.38, 0.95 }, Theme.borderCyan)
            label:SetText("|cff66CCFF[x] " .. currentText .. "|r")
        else
            Theme:ApplyPanelStyle(btn, Theme.bgInput, Theme.borderSubtle)
            label:SetText("|cff8892A0[ ] " .. currentText .. "|r")
        end
    end

    btn:SetScript("OnClick", function(self)
        self.checked = not self.checked
        RefreshVisual()
        if onChange then onChange(self.checked) end
    end)

    function btn:SetText(newText)
        currentText = newText or ""
        RefreshVisual()
    end

    function btn:SetChecked(val)
        self.checked = val and true or false
        RefreshVisual()
    end

    function btn:GetChecked()
        return self.checked
    end

    RefreshVisual()
    return btn
end

-- ============================================================================
-- Custom Polestar-Style Scrollable Dropdown Menu
-- items: array of { value = ..., text = ..., search = ... }
-- ============================================================================
local activeDropdownPopup = nil
local dropdownOverlay = nil

local function GetOrCreateDropdownOverlay()
    if dropdownOverlay then return dropdownOverlay end
    local cover = CreateFrame("Button", "GLF_DropdownOutsideClickCover", UIParent)
    cover:SetAllPoints(UIParent)
    cover:SetFrameStrata("TOOLTIP")
    cover:SetFrameLevel(110)
    cover:EnableMouse(true)
    cover:RegisterForClicks("LeftButtonDown", "RightButtonDown", "LeftButtonUp", "RightButtonUp")
    cover:SetScript("OnClick", function()
        Widgets:CloseActiveDropdown()
    end)
    cover:Hide()
    dropdownOverlay = cover
    return cover
end

function Widgets:CloseActiveDropdown()
    if activeDropdownPopup and activeDropdownPopup:IsShown() then
        activeDropdownPopup:Hide()
    end
    if dropdownOverlay and dropdownOverlay:IsShown() then
        dropdownOverlay:Hide()
    end
    activeDropdownPopup = nil
end

function Widgets:HasActiveDropdownOpen()
    return (activeDropdownPopup and activeDropdownPopup:IsShown()) and true or false
end

function Widgets:CreateDropdown(parent, width, height, items, initialValue, onSelect)
    local dd = CreateFrame("Button", nil, parent)
    dd:SetSize(width or 220, height or 26)
    dd:EnableMouse(true)
    dd:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    Theme:ApplyPanelStyle(dd, Theme.bgInput, Theme.borderGold)

    local selectedText = dd:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Theme:ApplyFont(selectedText, 11)
    selectedText:SetPoint("LEFT", dd, "LEFT", 8, 0)
    selectedText:SetPoint("RIGHT", dd, "RIGHT", -24, 0)
    selectedText:SetHeight(16)
    selectedText:SetJustifyH("LEFT")
    selectedText:SetJustifyV("MIDDLE")
    selectedText:SetWordWrap(false)
    dd.selectedText = selectedText

    local arrowBadge = dd:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    arrowBadge:SetPoint("RIGHT", dd, "RIGHT", -7, 0)
    arrowBadge:SetText("|cffE5B842[v]|r")

    dd.items = items or {}
    dd.selectedValue = initialValue

    -- Floating Popup List Frame (Parented to UIParent at TOOLTIP strata so it never clips)
    local popup = CreateFrame("Frame", nil, UIParent)
    popup:SetSize(math.max(width or 220, 250), 260)
    popup:SetFrameStrata("TOOLTIP")
    popup:SetFrameLevel(150)
    popup:EnableMouse(true)
    Theme:ApplyPanelStyle(popup, { 0.05, 0.06, 0.09, 0.99 }, Theme.borderGold)
    popup:Hide()
    dd.popup = popup

    local scrollFrame = CreateFrame("ScrollFrame", nil, popup, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", popup, "TOPLEFT", 4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -24, 4)
    scrollFrame:SetFrameLevel(152)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(popup:GetWidth() - 30, 250)
    content:SetFrameLevel(154)
    scrollFrame:SetScrollChild(content)
    popup.content = content
    popup.optionBtns = {}

    function dd:RebuildPopupRows()
        local w = popup:GetWidth() - 30
        content:SetWidth(w)
        for _, b in ipairs(popup.optionBtns) do b:Hide() end

        for idx, item in ipairs(self.items) do
            local opt = popup.optionBtns[idx]
            if not opt then
                opt = CreateFrame("Button", nil, content)
                opt:SetHeight(24)
                opt:SetFrameLevel(156)
                opt:EnableMouse(true)
                opt:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                Theme:ApplyPanelStyle(opt, Theme.bgCard, Theme.borderSubtle)

                local lbl = opt:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                Theme:ApplyFont(lbl, 11)
                lbl:SetPoint("LEFT", opt, "LEFT", 8, 0)
                lbl:SetPoint("RIGHT", opt, "RIGHT", -8, 0)
                lbl:SetHeight(16)
                lbl:SetJustifyH("LEFT")
                lbl:SetJustifyV("MIDDLE")
                lbl:SetWordWrap(false)
                opt.label = lbl

                opt:SetScript("OnEnter", function(selfBtn)
                    Theme:ApplyPanelStyle(selfBtn, Theme.bgCardHover, Theme.borderCyan)
                end)
                opt:SetScript("OnLeave", function(selfBtn)
                    if selfBtn.itemValue == dd.selectedValue then
                        Theme:ApplyPanelStyle(selfBtn, { 0.16, 0.22, 0.30, 0.98 }, Theme.borderGold)
                    else
                        Theme:ApplyPanelStyle(selfBtn, Theme.bgCard, Theme.borderSubtle)
                    end
                end)

                popup.optionBtns[idx] = opt
            end

            opt:SetWidth(w)
            opt:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -((idx - 1) * 25))
            opt.itemValue = item.value
            opt.label:SetText(item.text or tostring(item.value))

            if item.value == self.selectedValue then
                Theme:ApplyPanelStyle(opt, { 0.16, 0.22, 0.30, 0.98 }, Theme.borderGold)
            else
                Theme:ApplyPanelStyle(opt, Theme.bgCard, Theme.borderSubtle)
            end

            opt:SetScript("OnClick", function()
                if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
                dd:SetValue(item.value, true)
                Widgets:CloseActiveDropdown()
            end)

            opt:Show()
        end

        local totalH = #self.items * 25 + 8
        content:SetHeight(math.max(40, totalH))
        popup:SetHeight(math.min(280, math.max(54, totalH + 6)))
    end

    function dd:SetItems(newItems)
        self.items = newItems or {}
        self:RebuildPopupRows()
    end

    function dd:SetValue(val, fireCallback)
        self.selectedValue = val
        local foundText = nil
        for _, item in ipairs(self.items) do
            if item.value == val then
                foundText = item.text
                break
            end
        end
        if not foundText and self.items[1] then
            self.selectedValue = self.items[1].value
            foundText = self.items[1].text
        end
        self.selectedText:SetText(foundText or "Select...")
        if fireCallback and onSelect then
            onSelect(self.selectedValue, foundText)
        end
    end

    function dd:GetValue()
        return self.selectedValue
    end

    dd.isEnabledState = true
    dd.disabledReason = nil

    function dd:SetEnabledState(enabled, reason)
        self.isEnabledState = (enabled ~= false)
        self.disabledReason = reason
        if self.isEnabledState then
            self:Enable()
            self:SetAlpha(1.0)
            if self.selectedText then
                local col = Theme.textPrimary or { 0.94, 0.95, 0.98, 1.00 }
                self.selectedText:SetTextColor(unpack(col))
            end
        else
            self:Disable()
            self:SetAlpha(0.50)
            if self.selectedText then
                local col = Theme.textDisabled or Theme.textMuted or { 0.45, 0.48, 0.54, 0.70 }
                self.selectedText:SetTextColor(unpack(col))
            end
            if popup and popup:IsShown() then popup:Hide() end
        end
    end

    dd:SetScript("OnEnter", function(self)
        if not self.isEnabledState and self.disabledReason then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("|cffF56565Rank Permission Required|r")
            GameTooltip:AddLine(self.disabledReason, 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    dd:SetScript("OnLeave", function(self)
        GameTooltip:Hide()
    end)

    dd:SetScript("OnClick", function(self)
        if not self.isEnabledState then return end
        if popup:IsShown() then
            Widgets:CloseActiveDropdown()
        else
            Widgets:CloseActiveDropdown()
            self:RebuildPopupRows()
            popup:ClearAllPoints()
            popup:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
            local cover = GetOrCreateDropdownOverlay()
            cover:Show()
            popup:Show()
            activeDropdownPopup = popup
        end
    end)

    dd:SetScript("OnHide", function()
        Widgets:CloseActiveDropdown()
    end)

    dd:SetValue(initialValue, false)
    return dd
end

-- Creates an animated, high-contrast Progress Bar (inspired by the native Profession RankBar)
-- Features:
--   1. Deep Royal-Blue -> Cyan-Teal gradient fill so #FFD700 Gold & White text is 100% readable
--   2. Crisp black font OUTLINE + drop shadow on a top overlay layer
--   3. Smooth fill animation + gliding light-sheen wave + glowing leading-edge Spark (only runs when visible!)
function Widgets:CreateProgressBar(parent, width, height)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(width or 400, height or 22)
    bar:SetClipsChildren(true)
    Theme:ApplyPanelStyle(bar, { 0.03, 0.04, 0.06, 0.96 }, Theme.borderGold)

    -- Base textured fill with horizontal gradient
    local fill = bar:CreateTexture(nil, "ARTWORK", nil, 1)
    fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 1)
    fill:SetWidth(2)
    fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar.fill = fill

    -- Dual-layer vivid online fill (used when displaying online vs total members)
    local onlineFill = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    onlineFill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
    onlineFill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 1)
    onlineFill:SetWidth(2)
    onlineFill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    onlineFill:Hide()
    bar.onlineFill = onlineFill

    -- Breathing golden inner aura across the filled bar
    local breathGlow = bar:CreateTexture(nil, "ARTWORK", nil, 2)
    breathGlow:SetAllPoints(fill)
    breathGlow:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    breathGlow:SetBlendMode("ADD")
    breathGlow:SetVertexColor(0.95, 0.68, 0.15, 0.18)
    bar.breathGlow = breathGlow

    -- Subtle top glass highlight along the filled area
    local topGloss = bar:CreateTexture(nil, "ARTWORK", nil, 3)
    topGloss:SetPoint("TOPLEFT", fill, "TOPLEFT", 0, 0)
    topGloss:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, 0)
    topGloss:SetHeight(math.max(4, math.floor((height or 22) * 0.38)))
    topGloss:SetColorTexture(1, 0.92, 0.70, 0.10)
    bar.topGloss = topGloss

    -- Soft warm golden shimmer wave gliding across the bar
    local sheen = bar:CreateTexture(nil, "ARTWORK", nil, 4)
    sheen:SetSize(54, (height or 22) - 2)
    sheen:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    sheen:SetBlendMode("ADD")
    sheen:SetVertexColor(1.0, 0.82, 0.32, 0.35)
    bar.sheen = sheen

    -- Glowing leading-edge golden spark at the right tip of the fill
    local spark = bar:CreateTexture(nil, "ARTWORK", nil, 5)
    spark:SetSize(24, (height or 22) * 1.70)
    spark:SetPoint("CENTER", fill, "RIGHT", 0, 0)
    spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    spark:SetBlendMode("ADD")
    spark:SetVertexColor(1.0, 0.85, 0.38, 0.95)
    bar.spark = spark

    -- High-contrast outlined text on its own top frame so it is ALWAYS above the glow & spark
    local textLayer = CreateFrame("Frame", nil, bar)
    textLayer:SetAllPoints(bar)
    textLayer:SetFrameLevel(bar:GetFrameLevel() + 5)

    local text = textLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", textLayer, "CENTER", 0, 0)
    local fontPath, fontSize = text:GetFont()
    local finalSize = (fontSize and type(fontSize) == "number" and fontSize >= 8) and fontSize or 11
    if fontPath then
        local ok = text:SetFont(fontPath, finalSize, "OUTLINE")
        if not ok then
            text:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", finalSize, "OUTLINE")
        end
    end
    text:SetTextColor(1.0, 1.0, 1.0, 1.0)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)
    bar.text = text

    bar.targetPercent = 0
    bar.currentPercent = 0
    bar.sheenPhase = 0

    local function ApplyFillGradient(selfBar, pct)
        if selfBar.customColor then
            local cc = selfBar.customColor
            selfBar.fill:SetVertexColor(cc.r, cc.g, cc.b, 0.90)
            selfBar.breathGlow:SetVertexColor(cc.r, cc.g, cc.b, 0.25)
            selfBar.spark:SetVertexColor(math.min(1, cc.r * 1.3), math.min(1, cc.g * 1.3), math.min(1, cc.b * 1.3), 0.95)
            selfBar.sheen:SetVertexColor(cc.r, cc.g, cc.b, 0.35)
            return
        end
        if pct >= 100 then
            if selfBar.fill.SetGradient and CreateColor then
                selfBar.fill:SetVertexColor(1, 1, 1, 1)
                selfBar.fill:SetGradient("HORIZONTAL", CreateColor(0.08, 0.38, 0.20, 0.96), CreateColor(0.18, 0.65, 0.36, 0.96))
            else
                selfBar.fill:SetVertexColor(0.14, 0.55, 0.30, 0.96)
            end
            selfBar.breathGlow:SetVertexColor(0.35, 0.95, 0.55, 0.22)
            selfBar.spark:SetVertexColor(0.65, 1.0, 0.78, 0.95)
            selfBar.sheen:SetVertexColor(0.65, 1.0, 0.78, 0.35)
        else
            -- Style #4: Deep Onyx-Bronze -> Burnished Copper-Gold gradient
            -- Dark enough so bright #FFD700 Gold & White text with black outline stands out crisply!
            if selfBar.fill.SetGradient and CreateColor then
                selfBar.fill:SetVertexColor(1, 1, 1, 1)
                selfBar.fill:SetGradient("HORIZONTAL", CreateColor(0.20, 0.11, 0.02, 0.97), CreateColor(0.48, 0.30, 0.05, 0.97))
            else
                selfBar.fill:SetVertexColor(0.36, 0.22, 0.04, 0.97)
            end
            selfBar.breathGlow:SetVertexColor(0.95, 0.68, 0.15, 0.22)
            selfBar.spark:SetVertexColor(1.0, 0.85, 0.38, 0.95)
            selfBar.sheen:SetVertexColor(1.0, 0.82, 0.32, 0.35)
        end
    end

    local animThrottle = 0
    bar:SetScript("OnUpdate", function(selfBar, elapsed)
        if not selfBar:IsVisible() then return end
        local target = selfBar.targetPercent or 0
        if target <= 0 then return end

        -- Smoothly interpolate currentPercent toward targetPercent
        local cur = selfBar.currentPercent or 0
        local isChanging = math.abs(target - cur) > 0.15

        if isChanging then
            cur = cur + (target - cur) * math.min(1, elapsed * 6.0)
            selfBar.currentPercent = cur
            local maxW = math.max(2, selfBar:GetWidth() - 2)
            local fillW = math.max(2, (cur / 100) * maxW)
            selfBar.fill:SetWidth(fillW)
        else
            if cur ~= target then
                selfBar.currentPercent = target
                local maxW = math.max(2, selfBar:GetWidth() - 2)
                local fillW = math.max(2, (target / 100) * maxW)
                selfBar.fill:SetWidth(fillW)
            end
        end

        -- Throttle glow and sheen animations to ~25 FPS to save CPU and reduce C++ layout reflows
        animThrottle = animThrottle + elapsed
        if animThrottle < 0.04 then return end
        local dt = animThrottle
        animThrottle = 0

        local now = GetTime()
        -- Slow, rhythmic "Breathing" pulse (0.0 .. 1.0 sine wave)
        local breathWave = (math.sin(now * 2.4) + 1.0) * 0.5
        selfBar.breathGlow:SetAlpha(0.06 + 0.26 * breathWave)
        selfBar.spark:SetAlpha(0.60 + 0.40 * breathWave)

        -- Subtle warm shimmer gliding slowly across the bronze-gold bar
        local maxW = math.max(2, selfBar:GetWidth() - 2)
        local fillW = math.max(2, ((selfBar.currentPercent or 0) / 100) * maxW)
        selfBar.sheenPhase = (selfBar.sheenPhase + dt * 0.38) % 1.50
        if fillW > 24 and selfBar.sheenPhase <= 1.0 then
            local offsetX = (selfBar.sheenPhase * fillW) - 20
            selfBar.sheen:ClearAllPoints()
            selfBar.sheen:SetPoint("LEFT", selfBar.fill, "LEFT", offsetX, 0)
            local edgeFade = math.sin(selfBar.sheenPhase * math.pi)
            selfBar.sheen:SetAlpha(0.32 * edgeFade)
            selfBar.sheen:Show()
        else
            selfBar.sheen:Hide()
        end
    end)

    function bar:SetProgress(percent, labelText)
        percent = math.max(0, math.min(100, tonumber(percent) or 0))
        self.targetPercent = percent
        local maxW = math.max(2, self:GetWidth() - 2)
        if self.onlineFill then self.onlineFill:Hide() end

        if percent <= 0 then
            self.currentPercent = 0
            self.fill:Hide()
            self.breathGlow:Hide()
            self.topGloss:Hide()
            self.sheen:Hide()
            self.spark:Hide()
        else
            self.currentPercent = percent
            local fillW = math.max(2, (self.currentPercent / 100) * maxW)
            self.fill:SetWidth(fillW)
            self.fill:Show()
            self.breathGlow:Show()
            self.topGloss:Show()
            self.spark:Show()
            ApplyFillGradient(self, percent)
        end

        self.text:SetText(labelText or string.format("%.1f%%", percent))
    end

    function bar:SetDualProgress(totalPercent, onlinePercent, labelText)
        totalPercent = math.max(0, math.min(100, tonumber(totalPercent) or 0))
        onlinePercent = math.max(0, math.min(totalPercent, tonumber(onlinePercent) or 0))
        self.targetPercent = totalPercent
        local maxW = math.max(2, self:GetWidth() - 2)

        if totalPercent <= 0 then
            self.currentPercent = 0
            self.fill:Hide()
            if self.onlineFill then self.onlineFill:Hide() end
            self.breathGlow:Hide()
            self.topGloss:Hide()
            self.sheen:Hide()
            self.spark:Hide()
        else
            self.currentPercent = totalPercent
            local fillW = math.max(2, (self.currentPercent / 100) * maxW)
            self.fill:SetWidth(fillW)
            self.fill:Show()
            self.breathGlow:Show()
            self.topGloss:Show()
            self.spark:Show()

            -- Base fill: subtle opacity showing total class ratio
            if self.customColor then
                local cc = self.customColor
                self.fill:SetVertexColor(cc.r, cc.g, cc.b, 0.38)
            else
                self.fill:SetVertexColor(0.36, 0.22, 0.04, 0.38)
            end

            -- Online fill: bright, vivid, saturated foreground bar
            if self.onlineFill then
                if onlinePercent > 0 then
                    local onW = math.max(2, (onlinePercent / 100) * maxW)
                    self.onlineFill:SetWidth(onW)
                    if self.customColor then
                        local cc = self.customColor
                        self.onlineFill:SetVertexColor(cc.r, cc.g, cc.b, 0.95)
                    else
                        self.onlineFill:SetVertexColor(0.85, 0.65, 0.15, 0.95)
                    end
                    self.onlineFill:Show()
                else
                    self.onlineFill:Hide()
                end
            end
        end

        if labelText ~= nil then
            self.text:SetText(labelText)
        else
            self.text:SetText(string.format("%.1f%%", totalPercent))
        end
    end

    function bar:SetCustomColor(r, g, b)
        if r then
            if type(r) == "table" then
                self.customColor = { r = r.r or r[1] or 1, g = r.g or r[2] or 1, b = r.b or r[3] or 1 }
            else
                self.customColor = { r = r, g = g, b = b }
            end
        else
            self.customColor = nil
        end
        ApplyFillGradient(self, self.currentPercent or 0)
    end

    return bar
end

-- Creates a scrollable container using UIPanelScrollFrameTemplate (automatically scales on window resize!)
function Widgets:CreateScrollCanvas(parent, width, height)
    local container = CreateFrame("Frame", nil, parent)
    container:SetSize(width or 300, height or 300)
    Theme:ApplyPanelStyle(container, { 0.05, 0.06, 0.08, 0.95 }, Theme.borderSubtle)

    local scrollFrame = CreateFrame("ScrollFrame", nil, container, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", container, "TOPLEFT", 4, -4)
    scrollFrame:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -24, 4)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(math.max(50, (width or 300) - 30), height or 300)
    scrollFrame:SetScrollChild(content)

    container:SetScript("OnSizeChanged", function(self, newW)
        if newW and newW > 40 then
            content:SetWidth(newW - 30)
        end
    end)

    -- Empty state message helper
    local emptyText = container:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    Theme:ApplyFont(emptyText, 12)
    emptyText:SetPoint("LEFT", container, "LEFT", 18, 0)
    emptyText:SetPoint("RIGHT", container, "RIGHT", -32, 0)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetTextColor(unpack(Theme.textMuted))
    emptyText:Hide()
    container.emptyText = emptyText

    function container:SetEmptyState(visible, message)
        if visible then
            self.emptyText:SetText(message or "No entries found.")
            self.emptyText:Show()
        else
            self.emptyText:Hide()
        end
    end

    container.scrollFrame = scrollFrame
    container.content = content
    return container
end

-- ============================================================================
-- Taint-Free Custom Polestar Modal Dialog (Replaces Blizzard StaticPopup_Show)
-- Prevents taint & strata collisions with secure addons like "Manners - Buff Nearby Players"
-- ============================================================================
function Widgets:GetOrCreateModalDialog()
    if self.modalDialog then return self.modalDialog end

    local modal = CreateFrame("Frame", "GuildLedgerForeverModalDialog", UIParent)
    modal:SetSize(380, 150)
    modal:SetPoint("CENTER", UIParent, "CENTER", 0, 110)
    modal:SetFrameStrata("FULLSCREEN_DIALOG")
    modal:SetToplevel(true)
    modal:SetFrameLevel(750)
    modal:SetMovable(true)
    modal:EnableMouse(true)
    modal:RegisterForDrag("LeftButton")
    modal:SetScript("OnDragStart", modal.StartMoving)
    modal:SetScript("OnDragStop", modal.StopMovingOrSizing)
    Theme:ApplyPanelStyle(modal, { 0.06, 0.08, 0.12, 0.99 }, Theme.borderGold)
    modal:Hide()

    local hdr = CreateFrame("Frame", nil, modal)
    hdr:SetPoint("TOPLEFT", modal, "TOPLEFT", 1, -1)
    hdr:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -1, -1)
    hdr:SetHeight(30)
    Theme:ApplyPanelStyle(hdr, Theme.bgHeader, Theme.borderSubtle)

    local title = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    Theme:ApplyFont(title, 12)
    title:SetPoint("LEFT", hdr, "LEFT", 12, 0)
    modal.titleText = title

    local body = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Theme:ApplyFont(body, 12)
    body:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 16, -16)
    body:SetPoint("RIGHT", modal, "RIGHT", -16, 0)
    body:SetJustifyH("CENTER")
    modal.bodyText = body

    local confirmBtn = self:CreateButton(modal, "Yes", 140, 28, nil, true)
    confirmBtn:SetFrameStrata("FULLSCREEN_DIALOG")
    confirmBtn:SetFrameLevel(760)
    confirmBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 24, 14)
    modal.confirmBtn = confirmBtn

    local cancelBtn = self:CreateButton(modal, "Cancel", 140, 28, function()
        modal:Hide()
    end)
    cancelBtn:SetFrameStrata("FULLSCREEN_DIALOG")
    cancelBtn:SetFrameLevel(760)
    cancelBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -24, 14)
    modal.cancelBtn = cancelBtn

    self.modalDialog = modal
    return modal
end

function Widgets:ShowConfirmDialog(titleText, bodyText, confirmLabel, onConfirm)
    local modal = self:GetOrCreateModalDialog()
    modal.titleText:SetText(titleText or "|cffE5B842CONFIRM ACTION|r")
    modal.bodyText:SetText(bodyText or "Are you sure?")

    -- Dynamic auto-resizing so text NEVER collides with bottom buttons
    local textHeight = modal.bodyText:GetStringHeight() or 40
    local neededHeight = math.max(160, textHeight + 96)
    modal:SetSize(440, neededHeight)

    modal.confirmBtn:SetText(confirmLabel or "Yes")
    modal.confirmBtn:ClearAllPoints()
    modal.confirmBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 24, 14)
    modal.cancelBtn:Show()
    modal.confirmBtn:SetScript("OnClick", function()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
        modal:Hide()
        if onConfirm then onConfirm() end
    end)
    modal:Show()
    modal:Raise()
end

function Widgets:ShowAlertDialog(titleText, bodyText, okLabel)
    local modal = self:GetOrCreateModalDialog()
    modal.titleText:SetText(titleText or "|cffE5B842NOTICE|r")
    modal.bodyText:SetText(bodyText or "")

    -- Dynamic auto-resizing
    local textHeight = modal.bodyText:GetStringHeight() or 40
    local neededHeight = math.max(150, textHeight + 96)
    modal:SetSize(440, neededHeight)

    modal.confirmBtn:SetText(okLabel or "OK")
    modal.confirmBtn:ClearAllPoints()
    modal.confirmBtn:SetPoint("BOTTOM", modal, "BOTTOM", 0, 14)
    modal.cancelBtn:Hide()
    modal.confirmBtn:SetScript("OnClick", function()
        if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856) end
        modal:Hide()
    end)
    modal:Show()
    modal:Raise()
end

-- ============================================================================
-- Modern Floating Notification Toast Banner (Used for Dev Push, Work Orders, etc.)
-- ============================================================================
local activeNotificationToast = nil

function Widgets:ShowNotificationToast(titleText, bodyText, iconTexture, soundKitId)
    if not activeNotificationToast then
        local toast = CreateFrame("Frame", "GLF_NotificationToast", UIParent)
        toast:SetSize(340, 68)
        toast:SetPoint("TOP", UIParent, "TOP", 0, -65)
        toast:SetFrameStrata("TOOLTIP")
        toast:SetClampedToScreen(true)
        toast:EnableMouse(true)
        Theme:ApplyPanelStyle(toast, { 0.08, 0.12, 0.18, 0.96 }, Theme.borderGold)

        -- Icon
        local icon = toast:CreateTexture(nil, "ARTWORK")
        icon:SetSize(36, 36)
        icon:SetPoint("LEFT", toast, "LEFT", 14, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        toast.icon = icon

        -- Icon Border
        local iconBorder = toast:CreateTexture(nil, "OVERLAY")
        iconBorder:SetSize(38, 38)
        iconBorder:SetPoint("CENTER", icon, "CENTER", 0, 0)
        local gc = Theme.accentGold or Theme.borderGold or { 0.90, 0.72, 0.26 }
        iconBorder:SetColorTexture(gc[1], gc[2], gc[3], 0.35)
        toast.iconBorder = iconBorder

        -- Dismiss Button (X)
        local closeBtn = CreateFrame("Button", nil, toast)
        closeBtn:SetSize(20, 20)
        closeBtn:SetPoint("TOPRIGHT", toast, "TOPRIGHT", -6, -6)
        local closeText = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        closeText:SetPoint("CENTER")
        closeText:SetText("|cffA0AEC0x|r")
        closeBtn:SetScript("OnEnter", function() closeText:SetText("|cffFFFFFFx|r") end)
        closeBtn:SetScript("OnLeave", function() closeText:SetText("|cffA0AEC0x|r") end)
        closeBtn:SetScript("OnClick", function()
            if toast.dismissTimer and toast.dismissTimer.Cancel then
                toast.dismissTimer:Cancel()
                toast.dismissTimer = nil
            end
            toast:SetScript("OnUpdate", nil)
            toast:Hide()
        end)

        -- Title
        local title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        Theme:ApplyFont(title, 12)
        title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 12, -2)
        title:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
        title:SetJustifyH("LEFT")
        title:SetTextColor(Theme.gold[1], Theme.gold[2], Theme.gold[3], 1.0)
        toast.title = title

        -- Body
        local body = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        Theme:ApplyFont(body, 11)
        body:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
        body:SetPoint("BOTTOMRIGHT", toast, "BOTTOMRIGHT", -14, 8)
        body:SetJustifyH("LEFT")
        body:SetJustifyV("TOP")
        body:SetTextColor(Theme.textPrimary[1], Theme.textPrimary[2], Theme.textPrimary[3], 1.0)
        toast.body = body

        activeNotificationToast = toast
    end

    local t = activeNotificationToast
    t.title:SetText(titleText or "|cffFFD700Notice|r")
    t.body:SetText(bodyText or "")
    t.icon:SetTexture(iconTexture or "Interface\\Icons\\inv_misc_summerfest_brazierblue")

    if soundKitId and PlaySound then
        pcall(PlaySound, soundKitId)
    end

    t:SetAlpha(1.0)
    t:Show()
    t:Raise()

    -- Auto-dismiss timer (6 seconds, cancellable)
    if t.dismissTimer and t.dismissTimer.Cancel then
        t.dismissTimer:Cancel()
        t.dismissTimer = nil
    end
    t:SetScript("OnUpdate", nil)

    if C_Timer and C_Timer.NewTimer then
        t.dismissTimer = C_Timer.NewTimer(6.0, function()
            t.dismissTimer = nil
            if t:IsShown() then
                -- Smooth fade out using t itself (zero garbage / frame leaks)
                local elapsed = 0
                t:SetScript("OnUpdate", function(self, dt)
                    elapsed = elapsed + dt
                    local alpha = 1.0 - (elapsed / 0.4)
                    if alpha <= 0 then
                        self:SetScript("OnUpdate", nil)
                        self:SetAlpha(0)
                        self:Hide()
                    else
                        self:SetAlpha(alpha)
                    end
                end)
            end
        end)
    end
end

if GLF and GLF.UI then
    GLF.UI.ShowNotificationToast = function(self, ...)
        Widgets:ShowNotificationToast(...)
    end
end
