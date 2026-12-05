local FP = _G.FruitPlates

-- Split the border into end caps and a stretchable center to preserve the corners.
local function NewStrip(bar, layer, sublevel)
    local strip = {}
    for i = 1, 3 do
        local tex = bar:CreateTexture(nil, layer)
        if tex.SetDrawLayer then tex:SetDrawLayer(layer, sublevel) end
        strip[i] = tex
    end
    return strip
end

local function SetClassicBorder(bar, shown)
    local method = shown and "Show" or "Hide"
    bar.bordertop[method](bar.bordertop)
    bar.borderbottom[method](bar.borderbottom)
    bar.borderleft[method](bar.borderleft)
    bar.borderright[method](bar.borderright)
end

-- Keep the original saved key for the shadowed style.
function FP:GetBarStyle(style)
    if style == "ROUNDED" or style == "ROUNDED_CLEAN" then return style end
    return "CLASSIC"
end

function FP:ApplyBarStyle(bar, style, castbar)
    style = self:GetBarStyle(style)
    if style == "CLASSIC" then
        if not bar._fruitplatesRounded then return end
        for i = 1, 3 do bar._fruitplatesRoundedBorder[i]:Hide() end
        SetClassicBorder(bar, true)
        bar._fruitplatesRounded = nil
        bar._fruitplatesBarStyle = nil
        return
    end

    -- The supplied castbar artwork has no outer shadow. Use it for the
    -- clean variant, and the healthbar artwork for the shadowed variant.
    local clean = style == "ROUNDED_CLEAN"
    local path, l, a, b, r, top, bottom, inset
    if clean then
        path = self.media.roundedCastBorder
        l, a, b, r, top, bottom, inset = 21, 29, 117, 125, 18, 30, 0.75
    else
        path = self.media.roundedHealthBorder
        l, a, b, r, top, bottom, inset = 2, 10, 102, 110, 17, 32, 2.75
    end

    local strip = bar._fruitplatesRoundedBorder
    if not strip then
        strip = NewStrip(bar, "OVERLAY", 1)
        bar._fruitplatesRoundedBorder = strip
    end
    if bar._fruitplatesBarStyle ~= style then
        strip[1]:SetTexture(path)
        strip[1]:SetTexCoord(l / 128, a / 128, top / 32, bottom / 32)
        strip[2]:SetTexture(path)
        strip[2]:SetTexCoord(a / 128, b / 128, top / 32, bottom / 32)
        strip[3]:SetTexture(path)
        strip[3]:SetTexCoord(b / 128, r / 128, top / 32, bottom / 32)
    end

    local w, h = bar:GetWidth(), bar:GetHeight()
    local scale = math.min(1.6, math.max(0.5, h / (castbar and 8 or 9)))
    -- Align the gold stroke to the fill edges, not the transparent padding.
    -- Bound the cap width so the middle remains positive even on tiny bars.
    local cap = math.min(8 * scale, (w - 0.5) / (2 * (1 - inset / 8)))
    local x = inset * cap / 8
    local y = h * inset / (bottom - top - 2 * inset)

    local left, middle, right = strip[1], strip[2], strip[3]
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", bar, "TOPLEFT", -x, y)
    left:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", -x, -y)
    left:SetWidth(cap)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", bar, "TOPRIGHT", x, y)
    right:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", x, -y)
    right:SetWidth(cap)
    middle:ClearAllPoints()
    middle:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
    middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", 0, 0)

    if not bar._fruitplatesRounded then
        SetClassicBorder(bar, false)
        if bar.OutlineTop then
            bar.OutlineTop:Hide()
            bar.OutlineBottom:Hide()
            bar.OutlineLeft:Hide()
            bar.OutlineRight:Hide()
        end
        for i = 1, 3 do strip[i]:Show() end
    end
    bar._fruitplatesRounded = true
    bar._fruitplatesBarStyle = style
end

-- 3.3.5 has no texture masks. Crop the icon into seven horizontal strips
-- over an alpha-edged backing. Keep the original texture loaded for Classic.
local ICON_BANDS = {
    {0.135, 0, 0.025},
    {0.075, 0.025, 0.065},
    {0.035, 0.065, 0.12},
    {0, 0.12, 0.88},
    {0.035, 0.88, 0.935},
    {0.075, 0.935, 0.975},
    {0.135, 0.975, 1},
}
local ICON_BACKING = [[Interface\AddOns\FruitPlates\Media\Textures\RoundedIconBacking.tga]]

function FP:SetIconSquareBorder(icon, shown)
    SetClassicBorder(icon, shown)
    if shown then icon.backdrop:Show() else icon.backdrop:Hide() end
end

function FP:ApplyRoundedIcon(icon, source, rounded, path, left, right, top, bottom)
    local skin = icon._fruitplatesRoundedIconSkin
    if not rounded then
        if not icon._fruitplatesRoundedIcon then return end
        skin.backing:Hide()
        for i = 1, #ICON_BANDS do skin[i]:Hide() end
        source:Show()
        icon._fruitplatesRoundedIcon = nil
        return
    end

    if not skin then
        skin = {}
        local backing = icon:CreateTexture(nil, "BACKGROUND")
        backing:SetTexture(ICON_BACKING)
        local m = self.mult or 1
        backing:SetPoint("TOPLEFT", icon, "TOPLEFT", -m, m)
        backing:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", m, -m)
        skin.backing = backing
        for i = 1, #ICON_BANDS do
            skin[i] = icon:CreateTexture(nil, "ARTWORK")
        end
        icon._fruitplatesRoundedIconSkin = skin
    end

    local wasRounded = icon._fruitplatesRoundedIcon
    if not wasRounded then
        source:Hide()
        skin.backing:Show()
        icon._fruitplatesRoundedIcon = true
    end

    local w, h = icon:GetWidth(), icon:GetHeight()
    if skin.width ~= w or skin.height ~= h then
        for i, band in ipairs(ICON_BANDS) do
            local tex = skin[i]
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", icon, "TOPLEFT", w * band[1], -h * band[2])
            tex:SetPoint("BOTTOMRIGHT", icon, "TOPLEFT", w * (1 - band[1]), -h * band[3])
        end
        skin.width, skin.height = w, h
    end

    if not path then
        if not wasRounded or skin.hasTexture then
            for i = 1, #ICON_BANDS do skin[i]:Hide() end
        end
        skin.hasTexture = nil
        return
    end

    if skin.texture ~= path then
        for i = 1, #ICON_BANDS do skin[i]:SetTexture(path) end
        skin.texture = path
    end
    if skin.left ~= left or skin.right ~= right or skin.top ~= top or skin.bottom ~= bottom then
        local dx, dy = right - left, bottom - top
        for i, band in ipairs(ICON_BANDS) do
            skin[i]:SetTexCoord(left + dx * band[1], right - dx * band[1],
                top + dy * band[2], top + dy * band[3])
        end
        skin.left, skin.right, skin.top, skin.bottom = left, right, top, bottom
    end
    if not wasRounded or not skin.hasTexture then
        for i = 1, #ICON_BANDS do skin[i]:Show() end
        skin.hasTexture = true
    end
end
