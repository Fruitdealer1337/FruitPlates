local FP = _G.FruitPlates
local Config = FP.Config
local WHITE = [[Interface\Buttons\WHITE8x8]]
local ICONS = [[Interface\Icons\]]
local MEDIA = [[Interface\AddOns\FruitPlates\Media\]]
local STYLE = {CLASSIC = "Classic", ROUNDED_CLEAN = "Rounded", ROUNDED = "Rounded with Shadow"}
local PAGE = {enemy=true, friendly=true, npc=true, castbar=true, auras=true, friendlyAuras=true, totems=true}
local NPC_TYPES = {"ENEMY_NPC", "FRIENDLY_NPC", "ENEMY_PET", "FRIENDLY_PET", "NEUTRAL_NPC"}
local NPC_LABELS = {"Enemy NPC", "Friendly NPC", "Enemy Pet", "Friendly Pet", "Neutral NPC"}
local CAST_STATES = {"CASTING", "PROTECTED", "INTERRUPTED", "CANCELED"}
local CAST_LABELS = {"Casting", "Protected", "Interrupted", "Canceled"}
local HEALTH, MAXIMUM, ABSORB = 20800, 32000, 6500

local function SetShown(object, shown)
    if shown then object:Show() else object:Hide() end
end

local function Text(parent, font, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    local path, _, flags = fs:GetFont()
    fs:SetFont(path, size or 10, flags)
    fs:SetTextColor(r or .75, g or .75, b or .75)
    return fs
end

local function Button(parent, width, click)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(width)
    b:SetHeight(20)
    b:SetScript("OnClick", click)
    return b
end

-- Preview frames never enter the live plate registry or bind to real units.
local function NewRenderer()
    local live = FP:GetModule("NamePlates")
    return setmetatable({
        AbsorptionActive = false, TotemSwipeActive = false,
        GetTotemInfoByName = function(self) return self.sampleTotem end,
        BumpPerf = function() end,
        UnitLevel = function() return 80, 1, 1, 0 end,
        GetHighlightDBForFrame = function(self, f)
            if f.isTotemPlate then return live.GetHighlightDBForFrame(self, f) end
            return self.db.units[f.previewType or f.UnitType].highlight
        end,
    }, {__index = live})
end

local function CreatePlate(parent, renderer)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetWidth(120); frame:SetHeight(1)
    frame:SetPoint("CENTER", parent, "CENTER")
    frame:EnableMouse(false)
    frame.Health = renderer:Construct_HealthBar(frame)
    frame.TextLayer = CreateFrame("Frame", nil, frame)
    frame.TextLayer:SetAllPoints(frame)
    frame.TextLayer:SetFrameLevel(frame:GetFrameLevel() + 20)
    frame.Name = renderer:Construct_Name(frame)
    frame.Level = renderer:Construct_Level(frame)
    FP:FontTemplate(frame.Name, nil, 11, "OUTLINE")
    FP:FontTemplate(frame.Level, nil, 10, "OUTLINE")
    FP:FontTemplate(frame.Health.Text, nil, 10, "")
    frame.ClassIcon = renderer:Construct_ClassIcon(frame)
    frame.CastBar = renderer:Construct_CastBar(frame)
    frame.CastBar:SetScript("OnUpdate", nil)
    frame.Auras = renderer:Construct_Auras(frame)
    frame.RaidIcon = frame:CreateTexture(nil, "OVERLAY")
    frame.RaidIcon:SetTexture(FP.media.raidIcons)
    if SetRaidTargetIconTexture then SetRaidTargetIconTexture(frame.RaidIcon, 8)
    else frame.RaidIcon:SetTexCoord(.75, 1, .25, .5) end
    -- Use anonymous children here; live highlight frames have global names.
    frame.Highlight = CreateFrame("Frame", nil, frame)
    frame.Highlight.HealthGlow = CreateFrame("Frame", nil, frame)
    frame.Highlight.IconGlow = CreateFrame("Frame", nil, frame)
    frame.Highlight.HealthGlow:Hide(); frame.Highlight.IconGlow:Hide()
    frame.oldHealthBar = {
        GetValue = function() return frame.previewHealth or HEALTH end,
        GetMinMaxValues = function() return 0, MAXIMUM end,
    }
    frame.UnitClassTrusted = true
    frame.isGroupUnit = true
    frame.isTarget = true
    frame:Hide()
    return frame
end

local function HideAbsorb(frame)
    if frame.previewAbsorb then
        frame.previewAbsorb.stripe:Hide()
        frame.previewAbsorb.overflow:Hide()
    end
end

local function RenderAbsorb(frame, cfg)
    HideAbsorb(frame)
    if not cfg or cfg.enable ~= true or not frame.Health:IsShown() then return end
    local bar = frame.Health
    local fx = frame.previewAbsorb
    if not fx then
        fx = {stripe = bar:CreateTexture(nil, "ARTWORK"), overflow = bar:CreateTexture(nil, "ARTWORK")}
        if fx.stripe.SetDrawLayer then
            fx.stripe:SetDrawLayer("ARTWORK", 1)
            fx.overflow:SetDrawLayer("ARTWORK", 2)
        end
        fx.overflow:SetTexture(WHITE)
        frame.previewAbsorb = fx
    end
    local c = cfg.color or {}
    local r, g, b = c.r or .81, c.g or .90, c.b or .95
    local custom = r ~= .81 or g ~= .90 or b ~= .95
    fx.stripe:SetTexture(MEDIA .. (custom and [[Textures\Statusbars\AbsorptionStripeNeutral.tga]] or [[Textures\Statusbars\AbsorptionStripe.tga]]))
    if custom then
        fx.stripe:SetVertexColor(r,g,b,1); fx.overflow:SetVertexColor(r,g,b,1)
    else
        fx.stripe:SetVertexColor(1,1,1,1); fx.overflow:SetVertexColor(.75,.92,1,1)
    end
    local hp = (frame.previewHealth or HEALTH) / MAXIMUM
    local w = bar:GetWidth()
    local span = math.min(1-hp, ABSORB/MAXIMUM)
    fx.stripe:ClearAllPoints()
    fx.stripe:SetPoint("TOPLEFT",bar,"TOPLEFT",hp*w,0)
    fx.stripe:SetPoint("BOTTOMLEFT",bar,"BOTTOMLEFT",hp*w,0)
    fx.stripe:SetWidth(span*w)
    fx.stripe:SetTexCoord(hp,hp+span,0,1)
    fx.stripe:SetAlpha(cfg.alpha or .75)
    fx.stripe:Show()
    fx.overflow:ClearAllPoints()
    fx.overflow:SetPoint("TOPRIGHT",bar,"TOPRIGHT",0,0)
    fx.overflow:SetPoint("BOTTOMRIGHT",bar,"BOTTOMRIGHT",0,0)
    fx.overflow:SetWidth(math.min(3,w*.12))
    fx.overflow:SetAlpha(cfg.alpha or .75)
    SetShown(fx.overflow, cfg.overflow ~= false and hp + ABSORB/MAXIMUM > 1)
end

local function RenderCast(frame, renderer, unitDB, mode, state)
    local bar = frame.CastBar
    local t = frame.UnitType
    local pet = t == "ENEMY_PET" or t == "FRIENDLY_PET"
    local friendly = t == "FRIENDLY_PLAYER" or t == "FRIENDLY_NPC" or t == "FRIENDLY_PET"
    local db = unitDB.castbar
    if pet then db = renderer.db.units[friendly and "FRIENDLY_PLAYER" or "ENEMY_PLAYER"].castbar end
    if not db or db.enable == false or (pet and renderer.db.petCastBars and renderer.db.petCastBars.enable == false)
        or (not pet and mode ~= "BOTH" and ((mode == "FRIENDLY") ~= friendly)) then
        bar:Hide(); return
    end
    renderer:Configure_CastBar(frame)
    local name, _, tex = GetSpellInfo(pet and 19647 or 42842)
    tex = tex or ICONS .. "Spell_Frost_FrostBolt02"
    bar.Icon._fruitplatesCastIconTexture = tex
    bar.Icon.texture:SetTexture(tex)
    if bar.Icon._fruitplatesRoundedIcon then FP:ApplyRoundedIcon(bar.Icon, bar.Icon.texture, true, tex, unpack(FP.TexCoords)) end
    SetShown(bar.Icon, db.showIcon == true)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(.58)
    renderer:SetCastBarColor(bar, state)
    bar.Name:SetText(name or (pet and "Spell Lock" or "Frostbolt"))
    bar.Time:SetText("0.8")
    local held = state == "INTERRUPTED" or state == "CANCELED"
    bar.holdState, bar.holdTime = nil, 0
    SetShown(bar.Name, not db.hideSpellName)
    SetShown(bar.Time, not db.hideTime)
    bar.StateText:Hide()
    bar.Spark:Show()
    if held then
        bar.value, bar.max = .58, 1
        renderer:BeginCastHold(bar, state, db)
    else
        bar:Show()
    end
end

-- Sample auras use configured priorities. Friendly samples bypass the whitelist, like Test Mode.
local ENEMY_SAMPLES = {
    {33786,"cc",.7,0,3}, {6552,"lockout",2.2,0,3},
    {51690,"immunities",4,0,1}, {6346,"buffs_other",8,0,2},
    {47486,"other",8,0,3}, {47465,"other",12,3,3}, {1715,"other",6,0,5}, {12323,"other",4,0,5},
    {48125,"other",14,0}, {47813,"other",10,0}, {49233,"other",8,0}, {48672,"other",16,0},
    {48676,"other",12,5}, {49001,"other",11,0}, {48468,"other",9,0}, {47864,"other",7,0},
}
local FRIENDLY_SAMPLES = {
    {53563,"friendly",25,0}, {48066,"friendly",18,0}, {774,"friendly",12,0}, {6788,"friendly",8,0},
    {48451,"friendly",.7,3}, {53251,"friendly",6,0}, {48990,"friendly",20,0}, {48113,"friendly",10,2},
    {48443,"friendly",18,0}, {58597,"friendly",5,0}, {49284,"friendly",14,2}, {57960,"friendly",30,3},
}

local function AddAuraSamples(panel, samples, db, friendly)
    local records, pool = panel.records, panel.recordPool
    for i = #records, 1, -1 do pool[#pool+1] = records[i]; records[i] = nil end
    local now = GetTime()
    for i, sample in ipairs(samples) do
        local id = sample[1]
        local name, _, texture = GetSpellInfo(id)
        local blocked
        if friendly then blocked=FP:IsFriendlyAuraBlacklisted(db,id,name or (type(id)=="string" and id))
        else blocked=FP:IsEnemyAuraBlacklisted(db,id,name) end
        if not blocked then
            local info = friendly and FP:GetFriendlyAuraRule(db,id,name or (type(id)=="string" and id)) or (not friendly and FP.AuraRules[id]) or nil
            local record = table.remove(pool) or {}
            record.spellID, record.name = id, name or tostring(id)
            record.icon = texture or ICONS .. "INV_Misc_QuestionMark"
            record.priorityType = sample[2]
            record.group = not friendly and (sample[2]=="lockout" and "left" or info and info.group or "bottom") or nil
            record.effect = info and info.effect or (not friendly and not info and db.manager and db.manager.autoEffect) or nil
            record.priority = friendly and (id==Config.auraPreviewSpell and 0 or info and info.priority or 9) or (sample[2]=="lockout" and 1 or info and info.priority or 200)
            record.highlight = sample[2]=="lockout" and 3 or info and info.highlight or nil
            record.type = friendly and "HELPFUL" or (i == 3 or i == 4) and "HELPFUL" or "HARMFUL"
            record.index, record.count, record.duration = i, sample[4], 30
            record.expiration = now + sample[3]
            records[#records+1] = record
        end
    end
    return records
end

local function FreezeAura(icon)
    if not icon then return end
    icon:SetScript("OnUpdate", nil)
    icon.expiration = nil
    icon._fruitplatesAuraDB = nil
    if icon.Glow then
        icon.Glow:SetScript("OnUpdate", nil)
        if icon.Glow.ants then icon.Glow.ants:SetTexCoord(0,48/256,0,48/256) end
    end
end

local function RenderAuras(panel, frame, renderer, friendly)
    local db = friendly and renderer.db.friendlyAuras or renderer.db.auras
    local unit = db and db.units and db.units[friendly and "friendlyPlayer" or "enemyPlayer"]
    if not db or db.enable == false or not unit or unit.enable == false then
        renderer:Clear_Auras(frame); return
    end
    renderer:Configure_Auras(frame)
    local samples = friendly and FRIENDLY_SAMPLES or ENEMY_SAMPLES
    if friendly then
        local list, seen = {}, {}
        local whitelist = db.whitelist or {}
        local function add(id)
            if not id or seen[id] then return end
            local name = GetSpellInfo(id)
            if not name and type(id)~="string" then return end
            if FP:IsFriendlyAuraBlacklisted(db,id,name or (type(id)=="string" and id)) then return end
            seen[id]=true; list[#list+1]={id,"friendly",8+(#list%8)*2,0}; return true
        end
        local selected=Config.auraPreviewSpell
        local namesSeen={}
        if selected then
            local n=GetSpellInfo(selected) or (type(selected)=="string" and selected)
            if whitelist.spells and whitelist.spells[selected] or n and whitelist.names and whitelist.names[string.lower(n)] then
                if add(selected) and n then namesSeen[string.lower(n)]=true end
            end
        end
        local ids={}
        for id,enabled in pairs(whitelist.spells or {}) do if enabled and type(id)=="number" then ids[#ids+1]=id end end
        table.sort(ids)
        for _,id in ipairs(ids) do
            local n=GetSpellInfo(id)
            local key=n and string.lower(n)
            if key and not namesSeen[key] and add(id) then namesSeen[key]=true end
        end
        for _,v in ipairs(FRIENDLY_SAMPLES) do
            local n=GetSpellInfo(v[1]); local key=n and string.lower(n)
            if key and whitelist.names and whitelist.names[key] and not namesSeen[key] and add(v[1]) then namesSeen[key]=true end
        end
        local legacyNames={}
        for n,enabled in pairs(whitelist.names or {}) do if enabled then legacyNames[#legacyNames+1]=n end end
        table.sort(legacyNames)
        for _,n in ipairs(legacyNames) do
            if not namesSeen[n] then add(n) end
        end
        -- Keep a usable layout preview even with an empty whitelist.
        if #list>0 or #ids>0 or #legacyNames>0 then samples=list end
    else
        samples = {}
        local candidates, seen = {}, {}
        for id,r in pairs(FP.AuraRules or {}) do
            if r.group~="hidden" and r.group~="blacklist" then candidates[#candidates+1]={id=id,rule=r} end
        end
        local selected=Config.auraPreviewSpell
        table.sort(candidates,function(a,b)
            if a.id==selected then return b.id~=selected elseif b.id==selected then return false end
            if a.rule.priority~=b.rule.priority then return a.rule.priority<b.rule.priority end; return a.id<b.id
        end)
        local counts={}
        for _,v in ipairs(candidates) do
            local group = v.rule.group
            local slot = db.priority[group] or {}
            local count = counts[group] or 0
            local limit = slot.maxIcons or (group=="bottom" and 6 or group=="right" and 2 or 1)
            if count < math.min(10,limit) then
                local name = GetSpellInfo(v.id) or tostring(v.id)
                local key = group .. name
                if not seen[key] and not FP:IsEnemyAuraBlacklisted(db,v.id,name) then
                    seen[key] = true
                    counts[group] = count + 1
                    samples[#samples+1] = {v.id,group,8+count*2,0}
                end
            end
        end
        if not db.manager or db.manager.autoMine~=false then
            for _,v in ipairs(ENEMY_SAMPLES) do if v[2]=="other" and not FP.AuraRules[v[1]] then samples[#samples+1]=v end end
        end
    end
    local records = AddAuraSamples(panel, samples, db, friendly)
    if friendly then renderer:Update_Auras_Friendly(frame, records, db, unit, nil)
    else renderer:Update_Auras_Priority(frame, records, db, unit, nil) end
    local a = frame.Auras
    for _, list in ipairs({a.priorityCenterIcons,a.priorityLeftIcons,a.priorityRightIcons,a.priorityBottomIcons,a.friendlyIcons}) do
        for i = 1, #list do FreezeAura(list[i]) end
    end
end

-- GUI-only clock. Keep it separate from the arena tracker and its GUID state.
local TICK_PERIOD = {TREMOR=3, CLEANSING=3, EARTHBIND=3, MAGMA=2,
    STONECLAW=2, HEALING_STREAM=2, MANA_TIDE=3}
local min, max, floor, ceil = math.min, math.max, math.floor, math.ceil

local function SizeIcon(icon, size)
    if icon:GetWidth() ~= size then icon:SetWidth(size) end
    if icon:GetHeight() ~= size then icon:SetHeight(size) end
end

local function ShowFX(region, shown)
    if shown and not region:IsShown() then region:Show()
    elseif not shown and region:IsShown() then region:Hide() end
end

local function StopTotemPreview(panel, keepRoot)
    local fx = panel.totemFX
    if not fx then return end
    fx:SetScript("OnUpdate", nil)
    fx:Hide(); fx.swipe:Hide(); fx.flash:Hide(); fx.ring:Hide(); fx.text:Hide()
    fx.start, fx.period, fx.index, fx.tenths, fx.key = nil, nil, nil, nil, nil
    fx.settings = nil
    if panel.totemBaseSize then SizeIcon(panel.totem.TotemIcon, panel.totemBaseSize) end
    if not keepRoot then panel.totemRaw:Hide() end
end

local function CreateTotem(panel, renderer)
    local raw = CreateFrame("Frame", nil, panel.anchor)
    raw:SetWidth(120); raw:SetHeight(1)
    raw:SetPoint("CENTER", panel.anchor, "CENTER")
    local f = CreateFrame("Frame", nil, raw)
    f:SetAllPoints(raw); f:EnableMouse(false)
    f.Health = renderer:Construct_HealthBar(f)
    f.Name = renderer:Construct_Name(f)
    f.Highlight = CreateFrame("Frame", nil, f)
    f.Highlight.HealthGlow = CreateFrame("Frame", nil, f)
    f.Highlight.IconGlow = CreateFrame("Frame", nil, f)
    f.Highlight.HealthGlow:Hide(); f.Highlight.IconGlow:Hide()
    f.TotemIcon = renderer:Construct_TotemIcon(f)
    f.TotemIcon.TargetGlow:Hide()
    f.isTarget = false
    local fx = CreateFrame("Frame", nil, f.TotemIcon.IconLayer)
    fx:EnableMouse(false)
    fx:SetAllPoints(f.TotemIcon)
    renderer:ConfigureTotemOverlay(fx, f.TotemIcon.IconLayer, 2)
    fx.swipe = fx:CreateTexture(nil, "ARTWORK")
    fx.swipe:SetTexture(MEDIA .. [[Auras\swipe]])
    fx.swipe:SetVertexColor(0,0,0,1)
    fx.flash = fx:CreateTexture(nil, "OVERLAY")
    fx.flash:SetTexture(WHITE); fx.flash:SetBlendMode("ADD")
    fx.ring = fx:CreateTexture(nil, "OVERLAY")
    fx.ring:SetTexture([[Interface\Buttons\UI-ActionButton-Border]])
    fx.ring:SetBlendMode("ADD"); fx.ring:SetPoint("CENTER", fx, "CENTER")
    fx.text = Text(fx, nil, 12, 1,1,1)
    fx.text:SetPoint("CENTER", fx, "CENTER")
    if fx.text.SetDrawLayer then fx.text:SetDrawLayer("OVERLAY", 7) end
    panel.totemRaw, panel.totem, panel.totemFX = raw, f, fx
    fx.panel = panel
    StopTotemPreview(panel)
end

-- Same timing and visual curves as TotemSwipe.lua, without arena tracking.
local function AnimateTotem(fx)
    local panel, db = fx.panel, fx.settings
    if not db or Config.selectedKey ~= "totems" or not panel:IsVisible() then
        StopTotemPreview(panel)
        return
    end
    if db.enable == false or (db.displayMode and db.displayMode ~= "ICONS") or not panel.totem.TotemIcon:IsShown() then
        StopTotemPreview(panel, true)
        return
    end
    local elapsed = max(0, GetTime() - fx.start)
    local phase = elapsed % fx.period
    local size = panel.totemBaseSize
    if db.tickSwipe == true then
        local index = min(63, max(0, floor((1-phase/fx.period)*63)))
        if index ~= fx.index then
            fx.index = index
            local row, col = floor(index/8), index%8
            fx.swipe:SetTexCoord((col+1)/8, col/8, row/8, (row+1)/8)
        end
        ShowFX(fx.swipe,true)
    else ShowFX(fx.swipe,false) end
    if db.tickCountdown == true then
        local tenths = max(1, ceil((fx.period-phase)*10-0.000001))
        if tenths ~= fx.tenths then
            fx.tenths = tenths
            fx.text:SetText(string.format("%d.%d",floor(tenths/10),tenths%10))
        end
        ShowFX(fx.text,true)
    else ShowFX(fx.text,false) end
    local pulse = db.tickPulse == true and elapsed >= fx.period and phase < .55
    if pulse then
        local p = max(0,1-phase/.30)
        SizeIcon(panel.totem.TotemIcon,size*(1+.40*p*p))
        if phase < .35 then
            fx.flash:SetAlpha(.85*(1-phase/.35)); ShowFX(fx.flash,true)
        else ShowFX(fx.flash,false) end
        local rp = phase/.55
        local ring = size*(1.7+(2.8-1.7)*(1-(1-rp)^2))
        fx.ring:SetWidth(ring); fx.ring:SetHeight(ring)
        fx.ring:SetAlpha(.9*(1-rp)); ShowFX(fx.ring,true)
    else
        SizeIcon(panel.totem.TotemIcon,size)
        ShowFX(fx.flash,false); ShowFX(fx.ring,false)
    end
end

local function RenderTotem(panel, renderer)
    if not panel.totem then CreateTotem(panel, renderer) end
    local f, raw, fx = panel.totem, panel.totemRaw, panel.totemFX
    local db = renderer.db.totems
    local info = renderer.TotemList[panel.totemIndex or 4]
    local friendly = panel.totemFriendly == true
    local iconMode = db.enable ~= false and (db.displayMode or "ICONS") == "ICONS"
    -- Clear the old icon effects before rendering a different display mode.
    if not iconMode or renderer.db.enable == false then StopTotemPreview(panel) end
    panel.totemBaseSize = tonumber(db.size) or 36
    raw:Show(); f:Show()
    f.UnitType = friendly and "FRIENDLY_NPC" or "ENEMY_NPC"
    f.UnitReaction = friendly and 5 or 3
    f.UnitName = info.name or info.fallback
    renderer.sampleTotem = info
    -- Use the live mini-nameplate and icon styling on GUI-owned frames only.
    f.Health.Text:Hide()
    f._fruitplatesTotemKey = nil
    local originalDB = renderer.db
    if db.displayMode == "NAMEPLATES" then
        renderer.db = setmetatable({totems=FP:CopyTable(db,{})}, {__index=originalDB})
    end
    local sampleState = panel.totemTargetState or 1
    f.isTarget = db.displayMode == "NAMEPLATES" and sampleState == 1
    renderer:Update_TotemIcon(f)
    renderer:Update_Highlight(f, sampleState ~= 3)
    renderer.db, renderer.sampleTotem = originalDB, nil
    local visible = f.TotemIcon:IsShown()
    local period = TICK_PERIOD[info.key]
    local active = renderer.db.enable ~= false and iconMode and visible and period and
        (db.tickSwipe == true or db.tickPulse == true or db.tickCountdown == true)
    if active then
        local key = info.key .. (friendly and ":F" or ":H")
        if fx.key ~= key or not fx.start then
            fx.start, fx.key, fx.index, fx.tenths = GetTime(), key, nil, nil
        end
        fx.period, fx.settings = period, db
        local outline = db.outline or {}
        local inset = outline.enable ~= false and outline.growth ~= "OUT" and
            min(panel.totemBaseSize*.4,max(.25,min(8,tonumber(outline.thickness) or 1))) or 0
        for _,region in ipairs({fx.swipe,fx.flash}) do
            region:ClearAllPoints()
            region:SetPoint("TOPLEFT",fx,"TOPLEFT",inset,-inset)
            region:SetPoint("BOTTOMRIGHT",fx,"BOTTOMRIGHT",-inset,inset)
        end
        fx.swipe:SetAlpha(max(.1,min(1,tonumber(db.tickSwipeAlpha) or .75)))
        local c = outline[friendly and "friendlyColor" or "enemyColor"] or {}
        local r,g,b = c.r or 1,c.g or 1,c.b or 1
        if r+g+b < .6 then r,g,b = 1,1,1 end
        fx.ring:SetVertexColor(r,g,b)
        FP:FontTemplate(fx.text,nil,max(6,min(26,floor(panel.totemBaseSize*.42+.5))),"OUTLINE")
        fx:Show(); fx:SetScript("OnUpdate",AnimateTotem)
        AnimateTotem(fx)
    else
        StopTotemPreview(panel, renderer.db.enable ~= false)
    end
    return info, visible or f.Health:IsShown(), active
end

-- Match WorldFrame scale, not panel size. Keep the center anchor fixed.
local function Fit(panel, root)
    local cs = panel.canvas:GetEffectiveScale()
    local ws = WorldFrame and WorldFrame:GetEffectiveScale() or cs
    if cs <= 0 or ws <= 0 then return end
    local scale = ws / cs
    if math.abs(root:GetScale() - scale) > .001 then root:SetScale(scale) end
    panel.scaleText:SetText("Actual size")
end

-- Defer resize work until the layout settles; run once per UI frame.
local function RunQueuedFit(panel)
    panel:SetScript("OnUpdate",nil)
    if not panel:IsVisible() or not PAGE[Config.selectedKey] then return end
    local root = Config.selectedKey=="totems" and panel.totemRaw or panel.plate
    if not root or not root:IsShown() then return end
    Fit(panel,root)
end

function Config:CreatePreviewPanel()
    if self.previewPanel then return self.previewPanel end
    local p=CreateFrame("Frame",nil,self.content)
    p:SetPoint("TOPLEFT",self.content,"TOPLEFT",18,-72)
    p:SetPoint("TOPRIGHT",self.content,"TOPRIGHT",-30,-72)
    p:SetHeight(168)
    p:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1,insets={left=1,right=1,top=1,bottom=1}})
    p:SetBackdropColor(.045,.045,.045,.98); p:SetBackdropBorderColor(.19,.19,.19,.9)
    p:EnableMouse(false)
    p.title=Text(p,"GameFontNormal",11,.20,.95,.65)
    p.title:SetPoint("TOPLEFT",p,"TOPLEFT",12,-10)
    p.style=Text(p,nil,10,.78,.78,.78)
    p.style:SetPoint("TOPLEFT",p.title,"TOPRIGHT",9,0)
    p.note=Text(p,nil,9,.62,.62,.62)
    p.note:SetPoint("BOTTOMLEFT",p,"BOTTOMLEFT",12,7)
    p.scaleText=Text(p,nil,9,.62,.62,.62)
    p.scaleText:SetPoint("BOTTOMRIGHT",p,"BOTTOMRIGHT",-12,7)
    p.canvas=CreateFrame("Frame",nil,p)
    p.canvas:SetPoint("TOPLEFT",p,"TOPLEFT",5,-33)
    p.canvas:SetPoint("BOTTOMRIGHT",p,"BOTTOMRIGHT",-5,21)
    p.canvas:EnableMouse(false)
    p.anchor=CreateFrame("Frame",nil,p.canvas)
    p.anchor:SetWidth(1); p.anchor:SetHeight(1)
    p.anchor:SetPoint("CENTER",p.canvas,"CENTER")
    p.canvas:SetScript("OnSizeChanged",function() Config:RefitPreview() end)
    p.switch=Button(p,116,function()
        local key=Config.selectedKey
        if key=="npc" then p.npcIndex=(p.npcIndex or 1)%#NPC_TYPES+1
        elseif key=="castbar" then p.castFriendly=not p.castFriendly
        elseif key=="totems" then p.totemFriendly=not p.totemFriendly
        else p.overflowSample=not p.overflowSample end
        Config:UpdatePreview()
    end)
    p.switch:SetPoint("TOPRIGHT",p,"TOPRIGHT",-10,-5)
    p.extra=Button(p,104,function()
        if Config.selectedKey=="castbar" then p.castState=(p.castState or 1)%#CAST_STATES+1
        elseif Config.selectedKey=="totems" then p.totemIndex=(p.totemIndex or 4)%#p.renderer.TotemList+1 end
        Config:UpdatePreview()
    end)
    p.extra:SetPoint("RIGHT",p.switch,"LEFT",-5,0)
    p.targetSample=Button(p,116,function()
        if Config.selectedKey=="totems" then
            p.totemTargetState=(p.totemTargetState or 1)%3+1
        else
            p.targetSampleState=(p.targetSampleState or 1)%3+1
        end
        Config:UpdatePreview()
    end)
    p.targetSample:SetPoint("RIGHT",p.switch,"LEFT",-5,0)
    p.targetSample:Hide()
    p.renderer=NewRenderer()
    p.records={}; p.recordPool={}
    p:SetScript("OnHide", function(self) StopTotemPreview(self) end)
    p:Hide()
    self.previewPanel=p
    return p
end

function Config:HidePreview(reset)
    local p=self.previewPanel
    if p then
        StopTotemPreview(p)
        if p.plate then p.renderer:Clear_Auras(p.plate); p.renderer:ResetTargetOpacity(p.plate); p.plate:Hide() end
        p:SetScript("OnUpdate",nil)
        p:Hide()
        p.renderer.db=nil
        for i=#p.records,1,-1 do p.recordPool[#p.recordPool+1]=p.records[i]; p.records[i]=nil end
        if reset then
            p.npcIndex,p.castFriendly,p.castState,p.overflowSample,p.targetSampleState=nil,nil,nil,nil,nil
            p.totemIndex,p.totemFriendly,p.totemTargetState=nil,nil,nil
        end
    end
    if self.scrollFrame then
        self.scrollFrame:SetPoint("TOPLEFT",self.content,"TOPLEFT",18,-90)
    end
end

local function IsAuraPage(key)
    return key=="auras" or key=="friendlyAuras"
end

local function SetPreviewHeight(config,p)
    local height=IsAuraPage(config.selectedKey) and 260 or config.selectedKey=="totems" and 240 or 168
    if p:GetHeight()~=height then p:SetHeight(height) end
    config.scrollFrame:SetPoint("TOPLEFT",config.content,"TOPLEFT",18,-72-height-12)
end

function Config:RefitPreview()
    local p=self.previewPanel
    if not p or not p:IsVisible() or not PAGE[self.selectedKey] then return end
    local root = self.selectedKey=="totems" and p.totemRaw or p.plate
    if not root or not root:IsShown() then return end
    p:SetScript("OnUpdate",RunQueuedFit)
end

function Config:ResizePreview()
    self:RefitPreview()
end

function Config:UpdatePreview()
    local key=self.selectedKey
    if not self.window or not self.window:IsShown() then return end
    if not PAGE[key] then self:HidePreview(); return end
    local p=self:CreatePreviewPanel()
    local renderer=p.renderer
    renderer.db=FP.db.nameplates
    local aura=IsAuraPage(key)
    SetPreviewHeight(self,p)
    p:Show(); p.switch:Hide(); p.extra:Hide(); p.targetSample:Hide(); p.scaleText:SetText("")
    p.title:SetText(aura and "Current Layout" or "Current Style")
    -- Make the clickable aura layout discoverable without changing other previews.
    local noteFont, _, noteFlags = p.note:GetFont()
    p.note:SetFont(noteFont, aura and 13 or 9, noteFlags)
    if aura then
        p.note:SetTextColor(.22,.95,.70,1)
    else
        p.note:SetTextColor(.62,.62,.62,1)
    end
    if key=="totems" then
        if p.plate then
            renderer:Clear_Auras(p.plate); renderer:ResetTargetOpacity(p.plate)
            if self.UpdateAuraPreviewButtons then self:UpdateAuraPreviewButtons(p.plate,nil) end
            p.plate:Hide()
        end
        local info,shown,animated=RenderTotem(p,renderer)
        local mode=renderer.db.totems.displayMode
        p.style:SetText(mode=="NAMEPLATES" and ("Nameplates - " .. STYLE[FP:GetBarStyle(renderer.db.totems.nameplate.style)]) or mode=="HIDDEN" and "Hidden" or "Icons")
        p.switch:SetText(p.totemFriendly and "Friendly Totem" or "Enemy Totem"); p.switch:Show()
        p.extra:SetText("Next Totem"); p.extra:Show()
        if mode=="NAMEPLATES" and renderer.db.totems.enable~=false then
            local state=p.totemTargetState or 1
            p.targetSample:ClearAllPoints()
            p.targetSample:SetPoint("RIGHT",p.extra,"LEFT",-5,0)
            p.targetSample:SetText(state==1 and "Current Target" or state==2 and "Other Plate" or "No Target")
            p.targetSample:Show()
        end
        local label=info.name or info.fallback
        if renderer.db.enable==false then label="FruitPlates is disabled"
        elseif not shown then label=label.."  |  Hidden by current settings"
        elseif animated then label=label.."  |  Simulated tick cycle"
        elseif mode~="NAMEPLATES" and not TICK_PERIOD[info.key] then label=label.."  |  No supported tick"
        end
        p.note:SetText(label)
        self:RefitPreview()
        return
    end
    StopTotemPreview(p)
    if not p.plate then p.plate=CreatePlate(p.anchor,renderer) end
    local f=p.plate
    f:Show()
    local friendly=key=="friendly" or key=="friendlyAuras" or (key=="castbar" and p.castFriendly)
    local unitType=friendly and "FRIENDLY_PLAYER" or "ENEMY_PLAYER"
    local label=friendly and "Friendly player" or "Enemy player"
    local neutral=false
    if key=="npc" then
        local i=p.npcIndex or 1
        unitType=NPC_TYPES[i]; label=NPC_LABELS[i]; neutral=unitType=="NEUTRAL_NPC"
        if neutral then unitType="ENEMY_NPC" end
        p.switch:SetText(label); p.switch:Show()
    elseif key=="castbar" then
        p.switch:SetText(label); p.switch:Show()
        p.extra:SetText(CAST_LABELS[p.castState or 1]); p.extra:Show()
    end
    f.UnitType=unitType
    -- Show NPC settings directly, without live hostile-NPC inheritance.
    if neutral then f.UnitReaction=4
    elseif unitType=="FRIENDLY_NPC" or unitType=="FRIENDLY_PET" or unitType=="FRIENDLY_PLAYER" then f.UnitReaction=5
    elseif unitType=="ENEMY_NPC" then f.UnitReaction=nil
    else f.UnitReaction=3 end
    local unitDB=renderer:GetLayoutUnitDB(f)
    local isPlayer=unitType=="ENEMY_PLAYER" or unitType=="FRIENDLY_PLAYER"
    f.UnitClass=isPlayer and (friendly and "PALADIN" or "MAGE") or nil
    f.UnitName=isPlayer and (friendly and "Paladin" or "Mage") or (unitType:find("PET") and "Felhunter" or "Training Dummy")
    local cfg=isPlayer and renderer.db.absorption and renderer.db.absorption[friendly and "friendly" or "enemy"]
    local absorptionTab=(key=="enemy" or key=="friendly") and self.plateTabs and self.plateTabs[key]=="absorption"
    -- Resolve the sample target before rendering HP text as well as highlights.
    local group=key=="npc" and "npcpet" or key
    local plateTab=self.plateTabs and self.plateTabs[group]
    local platePage=key=="enemy" or key=="friendly" or key=="npc"
    local highlightTab=platePage and plateTab=="highlight"
    local textTab=platePage and plateTab=="text"
    local targetSampleTab=highlightTab or textTab
    local sampleState=targetSampleTab and (p.targetSampleState or 1) or 1
    f.isTarget=sampleState==1
    local targetExists=sampleState~=3
    f.previewHealth = absorptionTab and p.overflowSample and cfg and cfg.enable and 28800 or HEALTH
    f:SetWidth(unitDB.health.width or 120)
    SetShown(f.Health,unitDB.health.enable==true)
    renderer:Configure_HealthBar(f)
    renderer:Update_Health(f)
    renderer:Update_HealthColor(f)
    renderer:Configure_Name(f)
    -- Fake arena label for the name renderer only; never query an arena unit.
    if unitType=="ENEMY_PLAYER" and unitDB.name.arenaNumber then f.castbarUnit="arena1" end
    renderer:Update_Name(f); f.castbarUnit=nil
    renderer:Configure_Level(f); renderer:Update_Level(f)
    renderer:Update_ClassIcon(f); renderer:Configure_RaidIcon(f)
    renderer:Configure_Auras(f)
    if aura then RenderAuras(p,f,renderer,key=="friendlyAuras") else renderer:Clear_Auras(f) end
    if self.UpdateAuraPreviewButtons then self:UpdateAuraPreviewButtons(f,key=="auras" and "enemy" or key=="friendlyAuras" and "friendly" or nil) end
    if aura then f.CastBar:Hide() else RenderCast(f,renderer,unitDB,renderer.db.castbarMode or "ENEMY",CAST_STATES[key=="castbar" and (p.castState or 1) or 1]) end
    if absorptionTab then p.switch:SetText(p.overflowSample and "Overflow Sample" or "Normal Sample"); p.switch:Show() end
    RenderAbsorb(f,cfg)
    -- Fake target state without querying the world or changing the resolver.
    if targetSampleTab then
        p.targetSample:ClearAllPoints()
        if key=="npc" then p.targetSample:SetPoint("RIGHT",p.switch,"LEFT",-5,0)
        else p.targetSample:SetPoint("TOPRIGHT",p,"TOPRIGHT",-10,-5) end
        p.targetSample:SetText(sampleState==1 and "Current Target" or sampleState==2 and "Other Plate" or "No Target")
        p.targetSample:Show()
    end
    if unitType=="ENEMY_NPC" or unitType=="FRIENDLY_NPC" then
        f.previewType=unitType; f.UnitType="ENEMY_PET"
        renderer:Update_Highlight(f,targetExists)
        f.UnitType=unitType; f.previewType=nil
    else renderer:Update_Highlight(f,targetExists) end
    p.style:SetText(STYLE[FP:GetBarStyle(unitDB.health.style)] or "Classic")
    local note=aura and (key=="friendlyAuras" and "Sample auras  |  layout only (whitelist bypassed)" or "Sample auras  |  layout only") or label.."  |  sample target"
    if key=="npc" then note=label.."  |  configured style (not live NPC inheritance)" end
    if key=="castbar" and not f.CastBar:IsShown() then note=label.."  |  cast bar disabled by current settings" end
    if targetSampleTab then note=label.."  |  click the target sample to switch states" end
    if key=="auras" then note="Click an aura group to customize it" end
    if key=="friendlyAuras" then note="Click the aura row to customize it" end
    if renderer.db.enable==false then f:Hide(); note="FruitPlates is disabled" end
    p.note:SetText(note)
    self:RefitPreview()
end
