local FP = _G.FruitPlates
local NP = FP:GetModule("NamePlates")

local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitExists = UnitExists
local math_max = math.max

-- Every plate that is not your target used to hide its target glows and
-- highlight frame again on every refresh: three calls into the client per
-- plate, many times a second, to hide what was already hidden. A flag set by
-- ShowGlow remembers whether there is anything to hide. Other code only ever
-- hides these frames directly (the totem path), never shows them, so the flag
-- can be stale only in the harmless direction: one extra Hide.
local function HideGlow(glow)
    if glow and glow._fruitplatesGlowShown then
        glow:Hide()
        glow._fruitplatesGlowShown = nil
    end
end

-- ---------------------------------------------------------------------------
-- Mouseover (hover) highlight
-- ---------------------------------------------------------------------------
-- Stacked plates share screen space, so testing each plate on its own lights up
-- everything under the cursor. Only one plate can actually be clicked, so the
-- winner is resolved once per frame across every visible plate at the same time.
--
-- Priority: the client's own highlight region wins, because that is literally
-- the plate a click would hit. When it is unavailable -- FruitPlates hides it
-- for visual cleanup, so it blinks out for a frame at a time -- the cursor box
-- test takes over, and the plate already being shown is kept rather than
-- jumping to a neighbour that happens to be marginally closer.
local hoverFrame
local hoverStamp
local hoverHeldUntil = 0

-- How long the current winner may be kept alive without fresh proof. Long
-- enough to ride out a blink, short enough that a wrong pick cannot stick.
local HOVER_HOLD = 0.2

local function IsHoverCandidate(frame)
    if not frame or not frame.IsShown or not frame:IsShown() then return false end
    if frame.isTotemPlate or frame.showTotemIcon then return false end
    return true
end

local function HasNativeHoverProof(frame)
    local native = frame.oldHighlight
    if not native or not native.IsShown then return false end

    -- The region has to stay invisible but shown for this to keep working. If
    -- anything puts its alpha back, mute it again rather than letting the raw
    -- Blizzard highlight flash over the custom plate.
    if native.GetAlpha and native.SetAlpha and native:GetAlpha() ~= 0 then
        native:SetAlpha(0)
    end

    return native:IsShown() and true or false
end

-- Returns the squared distance from the cursor to the centre of the plate's
-- clickable box, or nil when the cursor is outside it. Click-through plates are
-- collapsed to 0.001 by SetSize, so they fall out here on their own.
local function CursorDistanceToPlate(frame, rawX, rawY)
    local plate = frame.GetParent and frame:GetParent() or frame
    if not plate or not plate.GetLeft then return nil end

    local left, right = plate:GetLeft(), plate:GetRight()
    local top, bottom = plate:GetTop(), plate:GetBottom()
    if not left or not right or not top or not bottom then return nil end
    if right - left < 1 or top - bottom < 1 then return nil end

    local scale = plate.GetEffectiveScale and plate:GetEffectiveScale() or 1
    if not scale or scale <= 0 then scale = 1 end

    local x, y = rawX / scale, rawY / scale
    if x < left or x > right or y < bottom or y > top then return nil end

    -- Aim at the visible healthbar, not at the middle of the clickable box. The
    -- box carries a tall empty tail below the plate, so its centre sits well
    -- under the bar and is not where the player is pointing.
    -- Checked inline rather than through RegionVisible: that local is declared
    -- further down the file, so it is not in scope up here.
    local health = frame.Health
    if health and health.IsShown and health:IsShown() and health.GetLeft then
        local hLeft, hRight = health:GetLeft(), health:GetRight()
        local hTop, hBottom = health:GetTop(), health:GetBottom()
        if hLeft and hRight and hTop and hBottom then
            local hScale = health.GetEffectiveScale and health:GetEffectiveScale() or scale
            if not hScale or hScale <= 0 then hScale = scale end

            local hx, hy = rawX / hScale, rawY / hScale
            local dx = hx - (hLeft + hRight) * 0.5
            local dy = hy - (hTop + hBottom) * 0.5
            return dx * dx + dy * dy
        end
    end

    local dx = x - (left + right) * 0.5
    local dy = y - (top + bottom) * 0.5
    return dx * dx + dy * dy
end

local function ResolveHoverFrame(module)
    -- GetTime is fixed for the whole frame, so this runs once no matter how many
    -- plates ask or how many times Update_Highlight is called.
    local now = GetTime()
    if hoverStamp == now then return hoverFrame end
    hoverStamp = now

    local plates = module.VisiblePlates
    if not plates then
        hoverFrame = nil
        return nil
    end

    -- Pointing at a plate makes its unit the mouseover unit, so with no
    -- mouseover unit nothing can be hovered. That is most frames, and without
    -- this check each of them ran both passes below over every plate: the
    -- cheap one found nothing, and the geometry one then asked the client for
    -- six or more rectangle values per plate, every frame.
    if not UnitExists("mouseover") then
        hoverFrame = nil
        hoverHeldUntil = 0
        return nil
    end

    -- Cheap pass first. The client marks exactly one plate, and since the
    -- sensor is muted rather than hidden it is readable on essentially every
    -- frame, so the geometry pass below -- roughly ten rect queries per plate --
    -- almost never has to run at all.
    for frame in pairs(plates) do
        if IsHoverCandidate(frame) and HasNativeHoverProof(frame) then
            hoverFrame = frame
            hoverHeldUntil = now + HOVER_HOLD
            return frame
        end
    end

    local rawX, rawY
    if GetCursorPosition then rawX, rawY = GetCursorPosition() end

    local boxBest, boxBestDist
    local keepPrevious = false

    for frame in pairs(plates) do
        if IsHoverCandidate(frame) then
            local dist = rawX and CursorDistanceToPlate(frame, rawX, rawY) or nil
            if dist then
                if not boxBest or dist < boxBestDist then
                    boxBest, boxBestDist = frame, dist
                end
                if frame == hoverFrame then keepPrevious = true end
            end
        end
    end

    if keepPrevious and now < hoverHeldUntil then
        -- Proof blinked out for a frame or two. Ride it out instead of
        -- flickering to a neighbour, but only for HOVER_HOLD: holding
        -- indefinitely is what makes the highlight stick to the wrong plate
        -- when the boxes of stacked plates overlap.
    else
        hoverFrame = boxBest
        hoverHeldUntil = 0
    end

    return hoverFrame
end

-- The exact file the client uses for its own mouseover highlight is not worth
-- hardcoding: it differs between 3.3.5a builds and private-server patches. The
-- native region is already in hand, so read the path straight off it. Every
-- plate shares the same texture, so one successful lookup serves all of them.
local nativeHighlightTexture

local function GetNativeHighlightTexture(frame)
    if nativeHighlightTexture then return nativeHighlightTexture end

    local native = frame.oldHighlight
    local path = native and native.GetTexture and native:GetTexture()
    if type(path) == "string" and path ~= "" then
        nativeHighlightTexture = path
    end

    return nativeHighlightTexture
end

local function HideHoverTexture(region)
    local tex = region and region._fruitplatesHoverTex
    if tex and tex:IsShown() then tex:Hide() end
end

local function ShowHoverTexture(region, layer, path, r, g, b, alpha)
    if not region or not region.CreateTexture then return false end

    local tex = region._fruitplatesHoverTex
    if not tex then
        tex = region:CreateTexture(nil, layer or "ARTWORK")
        tex:SetAllPoints(region)
        -- ADD blending is what makes the bar brighten instead of getting
        -- covered by a flat rectangle, same as the default nameplates.
        tex:SetBlendMode("ADD")
        region._fruitplatesHoverTex = tex
    end

    local key = (path or "SOLID") .. "|" .. r .. "|" .. g .. "|" .. b
    if tex._fruitplatesHoverKey ~= key then
        if path then
            tex:SetTexture(path)
            tex:SetVertexColor(r, g, b)
        else
            -- Solid-color textures are multiplied by the vertex color, so it has
            -- to be reset when switching back from a file texture.
            tex:SetTexture(r, g, b)
            tex:SetVertexColor(1, 1, 1)
        end
        tex._fruitplatesHoverKey = key
    end

    if tex:GetAlpha() ~= alpha then tex:SetAlpha(alpha) end
    if not tex:IsShown() then tex:Show() end

    return true
end

-- Selection box: a hard 1px rectangle rather than the soft backdrop glow, built
-- from four solid textures the same way the healthbar and class icon draw their
-- own outlines. A backdrop edgeFile cannot do this cleanly because the shipped
-- border art is a blurred glow and the solid one is black, which no vertex
-- colour can lift to white.
local function CreateHoverBox(parent, name)
    local box = CreateFrame("Frame", name, parent)
    box.Top = box:CreateTexture(nil, "OVERLAY")
    box.Bottom = box:CreateTexture(nil, "OVERLAY")
    box.Left = box:CreateTexture(nil, "OVERLAY")
    box.Right = box:CreateTexture(nil, "OVERLAY")
    box:Hide()
    return box
end

local function LayoutHoverBox(box, t, r, g, b)
    if box._fruitplatesBoxT == t
        and box._fruitplatesBoxR == r
        and box._fruitplatesBoxG == g
        and box._fruitplatesBoxB == b then
        return
    end
    box._fruitplatesBoxT, box._fruitplatesBoxR = t, r
    box._fruitplatesBoxG, box._fruitplatesBoxB = g, b

    box.Top:ClearAllPoints()
    box.Top:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    box.Top:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
    box.Top:SetHeight(t)
    box.Top:SetTexture(r, g, b, 1)
    box.Top:Show()

    box.Bottom:ClearAllPoints()
    box.Bottom:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
    box.Bottom:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    box.Bottom:SetHeight(t)
    box.Bottom:SetTexture(r, g, b, 1)
    box.Bottom:Show()

    box.Left:ClearAllPoints()
    box.Left:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    box.Left:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
    box.Left:SetWidth(t)
    box.Left:SetTexture(r, g, b, 1)
    box.Left:Show()

    box.Right:ClearAllPoints()
    box.Right:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
    box.Right:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    box.Right:SetWidth(t)
    box.Right:SetTexture(r, g, b, 1)
    box.Right:Show()
end

local function HideHoverBox(box)
    if box and box:IsShown() then box:Hide() end
end

local function ShowHoverBox(box, anchor, gap, thickness, alpha, r, g, b)
    if not box or not anchor then return false end

    LayoutHoverBox(box, thickness, r, g, b)

    if box._fruitplatesBoxAnchor ~= anchor or box._fruitplatesBoxGap ~= gap then
        box._fruitplatesBoxAnchor, box._fruitplatesBoxGap = anchor, gap
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", anchor, "TOPLEFT", -gap, gap)
        box:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", gap, -gap)
    end

    -- Sit above the anchor so the line is not buried under the element's own
    -- border. The class icon lives far above the healthbar's level, so read the
    -- level off whatever this box is actually wrapping.
    if anchor.GetFrameLevel then
        local level = anchor:GetFrameLevel() + 2
        if box:GetFrameLevel() ~= level then box:SetFrameLevel(level) end
    end

    if box:GetAlpha() ~= alpha then box:SetAlpha(alpha) end
    if not box:IsShown() then box:Show() end

    return true
end

local function ClearHoverVisuals(frame)
    -- Only the hovered plate ever draws a hover visual, so every other plate
    -- can skip the six hide checks below. Set by Update_MouseoverHighlight.
    if not frame._fruitplatesHoverShown then return end
    frame._fruitplatesHoverShown = nil

    HideHoverTexture(frame.Health)
    HideHoverTexture(frame.ClassIcon)

    local hl = frame.Highlight
    if hl then
        HideGlow(hl.HoverHealthGlow)
        HideGlow(hl.HoverIconGlow)
        HideHoverBox(hl.HoverHealthBox)
        HideHoverBox(hl.HoverIconBox)
    end
end

local function RegionVisible(region)
    if not region then return false end
    if region.IsShown and not region:IsShown() then return false end
    if region.GetAlpha and region:GetAlpha() <= 0.01 then return false end
    return true
end

local function RegionBounds(region)
    if not RegionVisible(region) or not region.GetLeft then return nil end

    local left, right, top, bottom = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
    if not left or not right or not top or not bottom then return nil end
    if right <= left or top <= bottom then return nil end

    return left, right, top, bottom
end

local function IconLooksAttached(health, icon)
    local hl, hr, ht, hb = RegionBounds(health)
    local il, ir, it, ib = RegionBounds(icon)
    if not hl or not il then return false end

    local horizontalGap = 0
    if il > hr then
        horizontalGap = il - hr
    elseif hl > ir then
        horizontalGap = hl - ir
    end

    local verticalGap = 0
    if ib > ht then
        verticalGap = ib - ht
    elseif hb > it then
        verticalGap = hb - it
    end

    local iconWidth = ir - il
    local iconHeight = it - ib
    local allowedGap = math_max(iconWidth or 0, iconHeight or 0, 24)

    return horizontalGap <= allowedGap and verticalGap <= allowedGap
end

local function PickHighlightIcon(frame)
    local healthVisible = frame and RegionVisible(frame.Health)
    local classIcon = frame and frame.ClassIcon

    if classIcon and classIcon._fruitplatesStyle ~= "CIRCLE" and RegionVisible(classIcon) and (not healthVisible or IconLooksAttached(frame.Health, classIcon)) then
        return classIcon
    end

    if frame.RaidIcon and RegionVisible(frame.RaidIcon) and (not healthVisible or IconLooksAttached(frame.Health, frame.RaidIcon)) then
        return frame.RaidIcon
    end
end

local function IsNPCUnitType(unitType)
    return unitType == "ENEMY_NPC" or unitType == "FRIENDLY_NPC"
end

local function HideHighlightFrame(hl)
    HideGlow(hl.HealthGlow)
    HideGlow(hl.IconGlow)
    if hl._fruitplatesShown then
        hl:Hide()
        hl._fruitplatesShown = nil
    end
end

local function SetOutside(frame, anchor, x, y)
    if not frame or not anchor then return end

    x = tonumber(x) or 8
    y = tonumber(y) or x

    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", anchor, "TOPLEFT", -x, y)
    frame:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", x, -y)
end

local function ConfigureBackdrop(glow, edgeSize)
    edgeSize = tonumber(edgeSize) or 6
    if edgeSize < 3 then edgeSize = 3 end
    if edgeSize > 14 then edgeSize = 14 end

    local key = tostring(edgeSize)
    if glow._fruitplatesGlowEdgeSize == key then return false end

    -- Edge only, no filled center. Gives a real glow without boxing the bar.
    glow:SetBackdrop({
        edgeFile = FP:FetchMedia("border", "GlowBorder"),
        edgeSize = edgeSize,
        insets = {left = 0, right = 0, top = 0, bottom = 0},
    })

    glow._fruitplatesGlowEdgeSize = key
    return true
end

-- Runs on every refresh of the target plate (and of the hovered plate in the
-- Outline Glow style). It used to re-anchor the glow and re-send its level,
-- colour and alpha every time; re-anchoring makes the client lay the frame out
-- again. Each value is now sent only when it differs from the last one sent.
local function ShowGlow(glow, anchor, frame, size, alpha, color)
    if not glow or not anchor then return false end

    -- Backdrop edgeSize grows inward from the glow frame edge.
    -- If outside padding is smaller than edgeSize, the glow bleeds into the healthbar/missing-health area.
    -- Keep the outside offset tied to edgeSize so bigger glow grows outward instead of inward.
    local edgeSize = math_max(3, size - 2)
    if ConfigureBackdrop(glow, edgeSize) then
        -- A new backdrop resets its border colour.
        glow._fruitplatesGlowR = nil
    end

    local level = frame.Health:GetFrameLevel() or frame:GetFrameLevel() or 1
    level = math_max(level - 1, 0)
    if glow._fruitplatesGlowLevel ~= level then
        glow:SetFrameLevel(level)
        glow._fruitplatesGlowLevel = level
    end

    color = color or {}
    local r, g, b = color.r or 1, color.g or 1, color.b or 1
    if glow._fruitplatesGlowR ~= r or glow._fruitplatesGlowG ~= g
        or glow._fruitplatesGlowB ~= b or glow._fruitplatesGlowA ~= alpha then
        glow:SetBackdropBorderColor(r, g, b, alpha)
        glow:SetAlpha(alpha)
        glow._fruitplatesGlowR, glow._fruitplatesGlowG = r, g
        glow._fruitplatesGlowB, glow._fruitplatesGlowA = b, alpha
    end

    local outside = edgeSize
    if glow._fruitplatesGlowAnchor ~= anchor or glow._fruitplatesGlowOutside ~= outside then
        SetOutside(glow, anchor, outside, outside)
        glow._fruitplatesGlowAnchor = anchor
        glow._fruitplatesGlowOutside = outside
    end

    -- The real state, not the flag: the totem path can hide a glow directly.
    if not glow:IsShown() then glow:Show() end
    glow._fruitplatesGlowShown = true

    return true
end

function NP:Construct_Highlight(parent)
    local hl = CreateFrame("Frame", nil, parent)
    hl:Hide()

    hl.HealthGlow = CreateFrame("Frame", "$parentFruitTargetHealthGlow", parent)
    hl.HealthGlow:SetBackdrop({
        edgeFile = FP:FetchMedia("border", "GlowBorder"),
        edgeSize = 6,
        insets = {left = 0, right = 0, top = 0, bottom = 0},
    })
    hl.HealthGlow:Hide()

    hl.IconGlow = CreateFrame("Frame", "$parentFruitTargetIconGlow", parent)
    hl.IconGlow:SetBackdrop({
        edgeFile = FP:FetchMedia("border", "GlowBorder"),
        edgeSize = 6,
        insets = {left = 0, right = 0, top = 0, bottom = 0},
    })
    hl.IconGlow:Hide()

    -- Hover needs its own glow frames so it can sit on your current target
    -- without the two fighting over one backdrop.
    hl.HoverHealthGlow = CreateFrame("Frame", "$parentFruitHoverHealthGlow", parent)
    hl.HoverHealthGlow:SetBackdrop({
        edgeFile = FP:FetchMedia("border", "GlowBorder"),
        edgeSize = 6,
        insets = {left = 0, right = 0, top = 0, bottom = 0},
    })
    hl.HoverHealthGlow:Hide()

    hl.HoverIconGlow = CreateFrame("Frame", "$parentFruitHoverIconGlow", parent)
    hl.HoverIconGlow:SetBackdrop({
        edgeFile = FP:FetchMedia("border", "GlowBorder"),
        edgeSize = 6,
        insets = {left = 0, right = 0, top = 0, bottom = 0},
    })
    hl.HoverIconGlow:Hide()

    hl.HoverHealthBox = CreateHoverBox(parent, "$parentFruitHoverHealthBox")
    hl.HoverIconBox = CreateHoverBox(parent, "$parentFruitHoverIconBox")

    return hl
end

function NP:GetHighlightDBForFrame(frame)
    local root = self.db or {}

    if frame and frame.UnitType and root.units and root.units[frame.UnitType] and root.units[frame.UnitType].highlight then
        return root.units[frame.UnitType].highlight
    end

    local db = root.highlight or {}
    return db.target or {}
end

function NP:GetMouseoverHighlightDB()
    local root = self.db or {}
    local highlight = root.highlight or {}
    return highlight.mouseover or {}
end

function NP:Update_MouseoverHighlight(frame)
    local db = self:GetMouseoverHighlightDB()

    if db.enable == false or frame.isTotemPlate or frame.showTotemIcon then
        ClearHoverVisuals(frame)
        frame.isHovered = nil
        if hoverFrame == frame then hoverFrame = nil end
        return
    end

    local hovered = ResolveHoverFrame(self) == frame
    frame.isHovered = hovered or nil

    if not hovered then
        ClearHoverVisuals(frame)
        return
    end

    -- Set before anything is drawn, so ClearHoverVisuals always has the full
    -- set to take down whichever style ends up showing.
    frame._fruitplatesHoverShown = true

    local health = frame.Health
    local icon = frame.ClassIcon
    local hl = frame.Highlight

    local alpha = tonumber(db.alpha) or 0.4
    if alpha < 0.05 then alpha = 0.05 end
    if alpha > 1 then alpha = 1 end

    local color = db.color or {}
    local r = tonumber(color.r) or 1
    local g = tonumber(color.g) or 1
    local b = tonumber(color.b) or 1

    local mode = db.mode or "BLIZZARD"

    local edge = tonumber(db.padding) or 5
    if edge < 0 then edge = 0 end
    if edge > 14 then edge = 14 end

    -- Selection box: a crisp rectangle around each element, the ThreatPlates
    -- look. The bar art itself is left untouched.
    if mode == "BOX" and hl then
        HideHoverTexture(health)
        HideHoverTexture(icon)
        HideGlow(hl.HoverHealthGlow)
        HideGlow(hl.HoverIconGlow)

        local thickness = tonumber(db.boxThickness) or 1
        if thickness < 1 then thickness = 1 end
        if thickness > 6 then thickness = 6 end

        if RegionVisible(health) then
            ShowHoverBox(hl.HoverHealthBox, health, edge, thickness, alpha, r, g, b)
        else
            HideHoverBox(hl.HoverHealthBox)
        end

        if RegionVisible(icon) then
            ShowHoverBox(hl.HoverIconBox, icon, edge, thickness, alpha, r, g, b)
        else
            HideHoverBox(hl.HoverIconBox)
        end

        return
    end

    if hl then
        HideHoverBox(hl.HoverHealthBox)
        HideHoverBox(hl.HoverIconBox)
    end

    -- Outline glow: leaves the bar art completely alone and only draws a soft
    -- edge around it, reusing the same backdrop machinery as the target glow.
    if mode == "BORDER" and hl and health then
        HideHoverTexture(health)
        HideHoverTexture(icon)

        -- The glow art needs room to fade; flush against the bar it disappears.
        local size = edge
        if size < 2 then size = 2 end

        if RegionVisible(health) then
            ShowGlow(hl.HoverHealthGlow, health, frame, size, alpha, color)
        else
            HideGlow(hl.HoverHealthGlow)
        end

        if RegionVisible(icon) then
            ShowGlow(hl.HoverIconGlow, icon, frame, size, alpha, color)
        else
            HideGlow(hl.HoverIconGlow)
        end

        return
    end

    if hl then
        HideGlow(hl.HoverHealthGlow)
        HideGlow(hl.HoverIconGlow)
    end

    -- BLIZZARD borrows the client's own highlight art and stretches it over the
    -- custom bar. BRIGHTEN keeps the old flat wash, which needs no texture file.
    local path
    if mode ~= "BRIGHTEN" then
        path = GetNativeHighlightTexture(frame) or (FP.media and FP.media.highlight)
    end

    -- ARTWORK sits above the statusbar fill but below the outline and text.
    if RegionVisible(health) then
        ShowHoverTexture(health, "ARTWORK", path, r, g, b, alpha)
    else
        HideHoverTexture(health)
    end

    -- The class icon draws its art on ARTWORK, so the hover goes one layer up.
    if RegionVisible(icon) then
        ShowHoverTexture(icon, "OVERLAY", path, r, g, b, alpha)
    else
        HideHoverTexture(icon)
    end
end

function NP:Update_Highlight(frame)
    if not frame then return end

    self:Update_MouseoverHighlight(frame)

    local hl = frame.Highlight
    if not hl or not frame.Health then return end

    local targetDB = self:GetHighlightDBForFrame(frame) or {}

    if frame.isTotemPlate or frame.showTotemIcon then
        HideHighlightFrame(hl)
        return
    end

    if targetDB.enable == false or not frame.isTarget then
        HideHighlightFrame(hl)
        return
    end

    -- NPC-only hard render gate: never draw FruitPlates target highlight from
    -- name-only target state. Same-name world NPCs can briefly inherit isTarget
    -- during old-client target churn, so require the NPC path to have promoted
    -- the actual physical native target plate to frame.unit == "target".
    -- Player/arena/group target highlighting is intentionally untouched.
    if IsNPCUnitType(frame.UnitType) then
        local confirmedNPC = frame.unit == "target" and UnitExists("target")
        if confirmedNPC and self.IsNativeTargetNPCPlate then
            confirmedNPC = self:IsNativeTargetNPCPlate(frame)
        end
        if not confirmedNPC then
            HideHighlightFrame(hl)
            return
        end
    end

    local healthShown = frame.Health and frame.Health:IsShown()
    local mode = targetDB.mode or "HEALTHBAR_ICON"
    local size = tonumber(targetDB.padding) or 8
    if size < 2 then size = 2 end
    if size > 14 then size = 14 end

    local alpha = tonumber(targetDB.alpha) or 0.85
    if alpha < 0.05 then alpha = 0.05 end
    if alpha > 1 then alpha = 1 end
    local color = targetDB.color or {}

    local icon = PickHighlightIcon(frame)
    local shown = false

    if mode == "HEALTHBAR" then
        if healthShown then
            shown = ShowGlow(hl.HealthGlow, frame.Health, frame, size, alpha, color)
        else
            HideGlow(hl.HealthGlow)
        end
        HideGlow(hl.IconGlow)

    elseif mode == "ICON" then
        HideGlow(hl.HealthGlow)
        if icon then
            shown = ShowGlow(hl.IconGlow, icon, frame, size, alpha, color)
        else
            HideGlow(hl.IconGlow)
        end

    else
        -- Healthbar + Class Icon:
        -- don't use one big anchor. The icon is taller than the bar and makes
        -- empty glow boxes, so draw two glows instead.
        if healthShown then
            shown = ShowGlow(hl.HealthGlow, frame.Health, frame, size, alpha, color)
        else
            HideGlow(hl.HealthGlow)
        end
        if icon then
            shown = ShowGlow(hl.IconGlow, icon, frame, size, alpha, color) or shown
        else
            HideGlow(hl.IconGlow)
        end
    end

    if shown then
        if not hl:IsShown() then hl:Show() end
        hl._fruitplatesShown = true
    elseif hl._fruitplatesShown then
        hl:Hide()
        hl._fruitplatesShown = nil
    end
end
