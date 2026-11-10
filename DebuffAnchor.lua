local addonName = ...

local SIDES = { "OFF", "ABOVE", "BELOW", "LEFT", "RIGHT" }
local SIDE_LABELS = { OFF = "Off", ABOVE = "Above", BELOW = "Below", LEFT = "Left", RIGHT = "Right" }
local DEFAULTS = { side = "ABOVE", spacing = 0 }

local db
local applying
local warnedLoop
local events = CreateFrame("Frame")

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

-- Puts the Debuff Frame back where Edit Mode keeps it.
local function Restore()
    local anchor = DebuffFrame.systemInfo and DebuffFrame.systemInfo.anchorInfo
    if not anchor then
        return
    end
    local scale = DebuffFrame:GetScale()
    applying = true
    DebuffFrame:ClearAllPoints()
    DebuffFrame:SetPoint(anchor.point, anchor.relativeTo, anchor.relativePoint, anchor.offsetX / scale, anchor.offsetY / scale)
    applying = false
end

local function Apply()
    if applying or not db or db.side == "OFF" then
        return
    end
    if InCombatLockdown() and DebuffFrame:IsProtected() then
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end

    -- The Debuff Frame's first icon sits in the corner it grows from, so that corner goes against the buffs.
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
    applying = true
    DebuffFrame:ClearAllPoints()
    local ok = pcall(DebuffFrame.SetPoint, DebuffFrame, point, BuffFrame, "BOTTOMLEFT", x * scale + dx * db.spacing, y * scale + dy * db.spacing)
    applying = false
    if not ok then
        Restore()
        if not warnedLoop then
            warnedLoop = true
            print("|cff33ff99Debuff Anchor:|r the Buff Frame is anchored to the Debuff Frame. Move the Buff Frame in Edit Mode so it stands on its own.")
        end
    end
end

local function SetSide(side)
    db.side = side
    if side == "OFF" then
        Restore()
    else
        Apply()
    end
end

-- Edit Mode lays out every child of its settings dialog, so this panel only anchors to it.
local function CreatePanel()
    local dialog = EditModeSystemSettingsDialog
    local panel = CreateFrame("Frame", nil, UIParent)
    panel:SetPoint("TOPLEFT", dialog, "BOTTOMLEFT", 0, 2)
    panel:SetPoint("TOPRIGHT", dialog, "BOTTOMRIGHT", 0, 2)
    panel:SetHeight(104)
    panel:SetFrameStrata(dialog:GetFrameStrata())
    panel:EnableMouse(true)
    panel:Hide()

    local border = CreateFrame("Frame", nil, panel, "DialogBorderTranslucentTemplate")
    border:SetAllPoints()

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("TOP", 0, -16)
    title:SetText("Attach to Buff Frame")

    local side = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    side:SetPoint("TOP", title, "BOTTOM", 0, -8)
    side:SetWidth(180)
    side:SetupMenu(function(_, rootDescription)
        for _, key in ipairs(SIDES) do
            rootDescription:CreateRadio(SIDE_LABELS[key], function() return db.side == key end, SetSide, key)
        end
    end)

    local spacing = CreateFrame("Frame", nil, panel, "MinimalSliderWithSteppersTemplate")
    spacing:SetPoint("TOP", side, "BOTTOM", 0, -10)
    spacing:SetWidth(240)
    spacing:Init(db.spacing, -10, 40, 50, {
        [MinimalSliderWithSteppersMixin.Label.Left] = function() return "Spacing" end,
        [MinimalSliderWithSteppersMixin.Label.Right] = function(value) return value end,
    })
    spacing:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, value)
        db.spacing = value
        Apply()
    end, panel)

    hooksecurefunc(dialog, "AttachToSystemFrame", function(_, systemFrame)
        side:GenerateMenu()
        panel:SetShown(systemFrame == DebuffFrame)
    end)
    dialog:HookScript("OnHide", function()
        panel:Hide()
    end)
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

events:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent(event)
        Apply()
    elseif name == addonName then
        self:UnregisterEvent(event)
        DebuffAnchorDB = DebuffAnchorDB or {}
        db = setmetatable(DebuffAnchorDB, { __index = DEFAULTS })
        hooksecurefunc(BuffFrame, "UpdateAuraButtons", Apply)
        hooksecurefunc(BuffFrame, "UpdateGridLayout", Apply)
        hooksecurefunc(DebuffFrame, "UpdateGridLayout", Apply)
        hooksecurefunc(DebuffFrame, "SetPoint", Apply)
        hooksecurefunc(DebuffFrame, "OnDragStop", Apply)
        CreatePanel()
        Apply()
    end
end)
events:RegisterEvent("ADDON_LOADED")

SLASH_DEBUFFANCHOR1 = "/dba"
SlashCmdList.DEBUFFANCHOR = function(message)
    local side = message:upper():match("^%s*(%a+)")
    if SIDE_LABELS[side] then
        SetSide(side)
    end
    Diag()
end
