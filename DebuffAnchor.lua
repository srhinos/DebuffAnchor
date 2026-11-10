local addonName = ...

-- Nothing here hooks Blizzard code: a hook runs inside Blizzard's call and taints whatever Blizzard
-- runs after it, which breaks secret aura values and buff cancelling in combat. All work happens
-- in this add-on's own events, timers and Edit Mode callbacks instead.

local SIDES = { "OFF", "ABOVE", "BELOW", "LEFT", "RIGHT" }
local SIDE_LABELS = { OFF = "Off", ABOVE = "Above", BELOW = "Below", LEFT = "Left", RIGHT = "Right" }
local DEFAULTS = { side = "ABOVE", spacing = 0 }

local db
local scheduled
local warnedLoop
local driver = CreateFrame("Frame")
local panel, sideButtons

-- Blizzard sizes the Buff Frame for its icon limit, so its edges never move as buffs come and go.
-- This returns the part its shown buffs fill, in Buff Frame units from its bottom left. The frame
-- also holds the collapse button on the side the icons start from, which is left out the way
-- AuraFrameMixin:UpdateSize adds it in.
local function BuffBlock()
    local container = BuffFrame.AuraContainer
    local stride = container.iconStride or 1
    local maxLines = math.ceil(BuffFrame.maxAuras / stride)
    local shown = BuffFrame.ConsolidatedBuffs:IsShown() and 1 or 0
    for _, aura in ipairs(BuffFrame.auraFrames) do
        if aura:IsShown() then
            shown = shown + 1
        end
    end
    local lines = math.min(math.ceil(shown / stride), maxLines)
    local width, height = BuffFrame:GetSize()
    local left, bottom, right, top = 0, 0, width, height
    local button = BuffFrame.CollapseAndExpandButton
    if container.isHorizontal then
        local used = height * lines / maxLines
        if container.addIconsToTop then top = used else bottom = height - used end
        local inset = button:GetWidth() * button:GetScale()
        if container.addIconsToRight then left = inset else right = width - inset end
    else
        local used = width * lines / maxLines
        if container.addIconsToRight then right = used else left = width - used end
        local inset = button:GetHeight() * button:GetScale()
        if container.addIconsToTop then bottom = inset else top = height - inset end
    end
    return left, bottom, right, top, lines, maxLines
end

-- The Debuff Frame's first icon sits in the corner it grows from, so that corner goes against the buffs.
-- Returns its point and offsets from the Buff Frame's bottom left, in Debuff Frame units.
local function Target()
    local left, bottom, right, top = BuffBlock()
    local debuffs = DebuffFrame.AuraContainer
    local h = debuffs.addIconsToRight and "LEFT" or "RIGHT"
    local v = debuffs.addIconsToTop and "BOTTOM" or "TOP"
    local alignX = h == "LEFT" and left or right
    local alignY = v == "BOTTOM" and bottom or top
    local point, x, y, dx, dy
    if db.side == "ABOVE" then
        point, x, y, dx, dy = "BOTTOM" .. h, alignX, top, 0, 1
    elseif db.side == "BELOW" then
        point, x, y, dx, dy = "TOP" .. h, alignX, bottom, 0, -1
    elseif db.side == "LEFT" then
        point, x, y, dx, dy = v .. "RIGHT", left, alignY, -1, 0
    else
        point, x, y, dx, dy = v .. "LEFT", right, alignY, 1, 0
    end
    local scale = BuffFrame:GetEffectiveScale() / DebuffFrame:GetEffectiveScale()
    return point, x * scale + dx * db.spacing, y * scale + dy * db.spacing
end

-- Puts the Debuff Frame back where Edit Mode keeps it.
local function Restore()
    local anchor = DebuffFrame.systemInfo and DebuffFrame.systemInfo.anchorInfo
    if not anchor then
        return
    end
    local scale = DebuffFrame:GetScale()
    DebuffFrame:ClearAllPoints()
    DebuffFrame:SetPoint(anchor.point, anchor.relativeTo, anchor.relativePoint, anchor.offsetX / scale, anchor.offsetY / scale)
end

local function Apply()
    scheduled = false
    if not db or db.side == "OFF" or DebuffFrame.isDragging then
        return
    end
    if InCombatLockdown() and DebuffFrame:IsProtected() then
        driver:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end

    local point, x, y = Target()
    local current, relativeTo, relativePoint, currentX, currentY = DebuffFrame:GetPoint(1)
    if DebuffFrame:GetNumPoints() == 1 and current == point and relativeTo == BuffFrame and relativePoint == "BOTTOMLEFT"
        and math.abs(currentX - x) < 0.01 and math.abs(currentY - y) < 0.01 then
        return
    end

    DebuffFrame:ClearAllPoints()
    if not pcall(DebuffFrame.SetPoint, DebuffFrame, point, BuffFrame, "BOTTOMLEFT", x, y) then
        Restore()
        if not warnedLoop then
            warnedLoop = true
            print("|cff33ff99Debuff Anchor:|r the Buff Frame is anchored to the Debuff Frame. Move the Buff Frame in Edit Mode so it stands on its own.")
        end
    end
end

-- Runs after Blizzard has finished updating its frames this frame.
local function Schedule()
    if not scheduled then
        scheduled = true
        C_Timer.After(0, Apply)
    end
end

local function HighlightSide()
    for key, button in pairs(sideButtons) do
        if key == db.side then button:LockHighlight() else button:UnlockHighlight() end
    end
end

local function SetSide(side)
    db.side = side
    HighlightSide()
    if side == "OFF" then
        Restore()
    else
        Apply()
    end
end

-- Not a child of Edit Mode's settings dialog, which lays out its children; it only anchors to it.
local function CreatePanel()
    local dialog = EditModeSystemSettingsDialog
    panel = CreateFrame("Frame", nil, UIParent)
    panel:SetPoint("TOPLEFT", dialog, "BOTTOMLEFT", 0, 2)
    panel:SetPoint("TOPRIGHT", dialog, "BOTTOMRIGHT", 0, 2)
    panel:SetHeight(100)
    panel:SetFrameStrata("DIALOG")
    panel:EnableMouse(true)
    panel:Hide()

    local border = CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
    border:SetAllPoints()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("TOP", 0, -16)
    title:SetText("Attach to Buff Frame")

    sideButtons = {}
    for index, key in ipairs(SIDES) do
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetSize(58, 22)
        button:SetPoint("TOP", title, "BOTTOM", (index - 3) * 60, -8)
        button:SetText(SIDE_LABELS[key])
        button:SetScript("OnClick", function() SetSide(key) end)
        sideButtons[key] = button
    end

    local spacing = CreateFrame("Frame", nil, panel, "MinimalSliderWithSteppersTemplate")
    spacing:SetPoint("TOP", title, "BOTTOM", 0, -40)
    spacing:SetWidth(240)
    spacing:Init(db.spacing, -10, 40, 50, {
        [MinimalSliderWithSteppersMixin.Label.Left] = function() return "Spacing" end,
        [MinimalSliderWithSteppersMixin.Label.Right] = function(value) return value end,
    })
    spacing:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        db.spacing = value
        Apply()
    end, panel)
end

-- While Edit Mode is open, frames move and settings change without events, so check every frame.
local function EditModeTick()
    local dialog = EditModeSystemSettingsDialog
    panel:SetShown(dialog:IsShown() and dialog.attachedToSystem == DebuffFrame)
    Apply()
end

local function Diag()
    local _, _, _, _, lines, maxLines = BuffBlock()
    local buffs, debuffs = BuffFrame.AuraContainer, DebuffFrame.AuraContainer
    local point, relativeTo, relativePoint, x, y = DebuffFrame:GetPoint(1)
    print(("|cff33ff99Debuff Anchor:|r side=%s spacing=%s protected=%s combat=%s"):format(db.side, db.spacing, tostring(DebuffFrame:IsProtected()), tostring(InCombatLockdown())))
    print(("  buffs: %d/%d lines, %d per line, horizontal=%s up=%s right=%s"):format(lines, maxLines, buffs.iconStride or 0, tostring(buffs.isHorizontal), tostring(buffs.addIconsToTop), tostring(buffs.addIconsToRight)))
    print(("  debuffs: horizontal=%s up=%s right=%s, %s to %s %s %.1f %.1f"):format(tostring(debuffs.isHorizontal), tostring(debuffs.addIconsToTop), tostring(debuffs.addIconsToRight),
        tostring(point), relativeTo and (relativeTo:GetName() or "?") or "nil", tostring(relativePoint), x or 0, y or 0))
end

driver:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" then
        if name ~= addonName then
            return
        end
        self:UnregisterEvent(event)
        DebuffAnchorDB = DebuffAnchorDB or {}
        db = setmetatable(DebuffAnchorDB, { __index = DEFAULTS })
        CreatePanel()
        HighlightSide()
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        self:RegisterEvent("WEAPON_ENCHANT_CHANGED")
        self:RegisterUnitEvent("UNIT_AURA", "player")
        EventRegistry:RegisterCallback("EditMode.Enter", function()
            self:SetScript("OnUpdate", EditModeTick)
        end, self)
        EventRegistry:RegisterCallback("EditMode.Exit", function()
            self:SetScript("OnUpdate", nil)
            panel:Hide()
            Schedule()
        end, self)
    elseif event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent(event)
        Schedule()
    else
        Schedule()
    end
end)
driver:RegisterEvent("ADDON_LOADED")

SLASH_DEBUFFANCHOR1 = "/dba"
SlashCmdList.DEBUFFANCHOR = function(message)
    local side = message:upper():match("^%s*(%a+)")
    if SIDE_LABELS[side] then
        SetSide(side)
    end
    Diag()
end
