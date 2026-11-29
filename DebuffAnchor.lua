local addonName = ...

-- Nothing here hooks Blizzard code: a hook runs inside Blizzard's call and taints whatever Blizzard runs after it, which breaks secret aura values and buff cancelling in combat.
-- Moves use the frame's own SetPointBase and ClearAllPointsBase: Edit Mode's SetPoint overrides record a snap and mark its anchors dirty, which would taint Edit Mode and overwrite the user's saved position.

local PREFIX = "|cff33ff99" .. C_AddOns.GetAddOnMetadata(addonName, "Title") .. ":|r "
local SIDES = { "OFF", "ABOVE", "BELOW", "LEFT", "RIGHT" }
local DEFAULTS = { side = "ABOVE", spacing = 0 }
local BUFF_CVARS = { consolidatebuffs = true, collapseexpandbuffs = true }

local db
local scheduled
local warnedLoop
local driver = CreateFrame("Frame")
local panel, sideButtons

local IS_SIDE = {}
for _, side in ipairs(SIDES) do
    IS_SIDE[side] = true
end

local function SideLabel(side)
    return side:sub(1, 1) .. side:sub(2):lower()
end

-- Blizzard sizes the Buff Frame for its icon limit, so its edges never move as buffs come and go.
-- This returns the part its shown buffs fill, in Buff Frame units from its bottom left. The frame also holds the collapse button on the side the icons start from, which is left out the way AuraFrameMixin:UpdateSize adds it in.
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
    local alignX = debuffs.addIconsToRight and left or right
    local alignY = debuffs.addIconsToTop and bottom or top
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
    DebuffFrame:ClearAllPointsBase()
    DebuffFrame:SetPointBase(anchor.point, anchor.relativeTo, anchor.relativePoint, anchor.offsetX / scale, anchor.offsetY / scale)
end

local function Apply()
    scheduled = false
    if db.side == "OFF" or DebuffFrame.isDragging then
        return
    end
    if InCombatLockdown() and DebuffFrame:IsProtected() then
        driver:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if DebuffFrame:IsFrameAnchoredToMe(BuffFrame) then
        if not warnedLoop then
            warnedLoop = true
            print(PREFIX .. "Buff Frame is anchored to the Debuff Frame; move it in Edit Mode.")
        end
        return
    end

    local point, x, y = Target()
    local current, relativeTo, relativePoint, currentX, currentY = DebuffFrame:GetPoint(1)
    if DebuffFrame:GetNumPoints() == 1 and current == point and relativeTo == BuffFrame and relativePoint == "BOTTOMLEFT"
        and ApproximatelyEqual(currentX, x, 0.01) and ApproximatelyEqual(currentY, y, 0.01) then
        return
    end
    DebuffFrame:ClearAllPointsBase()
    DebuffFrame:SetPointBase(point, BuffFrame, "BOTTOMLEFT", x, y)
end

-- Runs after Blizzard has finished updating its frames this frame.
local function Schedule()
    if not scheduled then
        scheduled = true
        C_Timer.After(0, Apply)
    end
end

local function HighlightSide()
    if not sideButtons then
        return
    end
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
        button:SetText(SideLabel(key))
        button:SetScript("OnClick", function() SetSide(key) end)
        sideButtons[key] = button
    end
    HighlightSide()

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

-- Refreshes and stack changes can't change how many buffs show. The payload may be secret in combat, so an unreadable one counts.
local function ShownBuffsMayChange(info)
    if type(info) ~= "table" then
        return true
    end
    local ok, readable = pcall(canaccesstable, info)
    if not (ok and readable) then
        return true
    end
    return info.isFullUpdate or info.addedAuras ~= nil or info.removedAuraInstanceIDs ~= nil
end

local function Diag()
    local _, _, _, _, lines, maxLines = BuffBlock()
    local buffs, debuffs = BuffFrame.AuraContainer, DebuffFrame.AuraContainer
    local point, relativeTo, relativePoint, x, y = DebuffFrame:GetPoint(1)
    print(PREFIX .. ("side=%s spacing=%s protected=%s combat=%s"):format(db.side, db.spacing, tostring(DebuffFrame:IsProtected()), tostring(InCombatLockdown())))
    print(("  buffs: %d/%d lines, %d per line, horizontal=%s up=%s right=%s"):format(lines, maxLines, buffs.iconStride or 0, tostring(buffs.isHorizontal), tostring(buffs.addIconsToTop), tostring(buffs.addIconsToRight)))
    print(("  debuffs: horizontal=%s up=%s right=%s, %s to %s %s %.1f %.1f"):format(tostring(debuffs.isHorizontal), tostring(debuffs.addIconsToTop), tostring(debuffs.addIconsToRight),
        tostring(point), relativeTo and (relativeTo:GetName() or "?") or "nil", tostring(relativePoint), x or 0, y or 0))
end

driver:SetScript("OnEvent", function(self, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then
            return
        end
        self:UnregisterEvent(event)
        DebuffAnchorDB = DebuffAnchorDB or {}
        db = setmetatable(DebuffAnchorDB, { __index = DEFAULTS })
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        self:RegisterEvent("WEAPON_ENCHANT_CHANGED")
        self:RegisterEvent("WEAPON_SLOT_CHANGED")
        self:RegisterEvent("CVAR_UPDATE")
        self:RegisterUnitEvent("UNIT_AURA", "player", "vehicle")
        EventRegistry:RegisterCallback("EditMode.Enter", function()
            if not panel then CreatePanel() end
            self:SetScript("OnUpdate", EditModeTick)
        end, self)
        EventRegistry:RegisterCallback("EditMode.Exit", function()
            self:SetScript("OnUpdate", nil)
            panel:Hide()
            Schedule()
        end, self)
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent(event)
    elseif event == "UNIT_AURA" and not ShownBuffsMayChange(arg2) then
        return
    elseif event == "CVAR_UPDATE" and not BUFF_CVARS[tostring(arg1):lower()] then
        return
    end
    Schedule()
end)
driver:RegisterEvent("ADDON_LOADED")

SLASH_DEBUFFANCHOR1 = "/dba"
SlashCmdList.DEBUFFANCHOR = function(message)
    local word = message:upper():match("^%s*(%a+)")
    if word == "DIAG" then
        Diag()
    elseif IS_SIDE[word] then
        SetSide(word)
        print(PREFIX .. SideLabel(word))
    else
        print(PREFIX .. "/dba off | above | below | left | right | diag")
    end
end
