local FP = _G.FruitPlates
local NP = FP:GetModule("NamePlates")

-- Tick data adapted from Asuri's TotemSwipe. Periods and lifetimes are predictions.
local pulseTotems = {
    {key = "MAGMA", slot = 1, duration = 21, period = 2,
        ticks = {8187, 10579, 10580, 10581, 25550, 58732, 58735},
        summons = {8190, 5929, 10585, 7464, 10586, 7465, 10587, 7466, 25552, 15484, 58731, 31166, 58734, 31167}},
    {key = "EARTHBIND", slot = 2, duration = 45, period = 3,
        ticks = {3600}, summons = {2484, 2630}},
    {key = "STONECLAW", slot = 2, duration = 15, period = 2,
        ticks = {5729, 6393, 6394, 6395, 10423, 10424, 25512},
        summons = {5730, 3579, 6390, 3911, 6391, 3912, 6392, 3913, 10427, 7398, 10428, 7399, 25525, 15478, 58580, 31120, 58581, 31121, 58582, 31122}},
    {key = "TREMOR", slot = 2, duration = 300, period = 3,
        ticks = {8146}, summons = {8143, 5913}},
    {key = "CLEANSING", slot = 3, duration = 300, period = 3,
        ticks = {8171}, summons = {8170, 5924}},
    {key = "HEALING_STREAM", slot = 3, duration = 300, period = 2,
        ticks = {52041, 52046, 52047, 52048, 52049, 52050, 58759, 58760, 58761, 52042},
        summons = {5394, 3527, 6375, 3906, 6377, 3907, 10462, 3908, 10463, 3909, 25567, 15488, 58755, 31181, 58756, 31182, 58757, 31185}},
    {key = "MANA_TIDE", slot = 3, duration = 13, period = 3,
        ticks = {39610, 39609}, summons = {16190, 10467}},
}

local slotByKey = {
    MAGMA = 1, SEARING = 1, FLAMETONGUE = 1, FROST_RESISTANCE = 1, TOTEM_OF_WRATH = 1, FIRE_ELEMENTAL = 1,
    EARTHBIND = 2, STONECLAW = 2, TREMOR = 2, STONESKIN = 2, STRENGTH_OF_EARTH = 2, EARTH_ELEMENTAL = 2,
    CLEANSING = 3, HEALING_STREAM = 3, MANA_TIDE = 3, MANA_SPRING = 3, FIRE_RESISTANCE = 3,
    GROUNDING = 4, NATURE_RESISTANCE = 4, SENTRY = 4, WINDFURY = 4, WRATH_OF_AIR = 4,
}
local bySpell, byEntry, byKey, tickSpells = {}, {}, {}, {}
for _, data in ipairs(pulseTotems) do
    byKey[data.key] = data
    data.tickSet = {}
    for _, id in ipairs(data.ticks) do
        data.tickSet[id], tickSpells[id] = true, true
    end
    for i = 1, #data.summons, 2 do
        bySpell[data.summons[i]] = data
        byEntry[data.summons[i + 1]] = data
    end
end

local tickEvents = {
    SPELL_CAST_SUCCESS = true, SPELL_DAMAGE = true, SPELL_MISSED = true,
    SPELL_HEAL = true, SPELL_ENERGIZE = true, SPELL_AURA_APPLIED = true,
    SPELL_AURA_REFRESH = true, SPELL_DISPEL = true,
    SPELL_PERIODIC_DAMAGE = true, SPELL_PERIODIC_HEAL = true, SPELL_PERIODIC_ENERGIZE = true,
}
local floor, ceil, min, max, abs = math.floor, math.ceil, math.min, math.max, math.abs
local band = bit.band
local SWIPE = [[Interface\AddOns\FruitPlates\Media\Auras\swipe]]
local ANIM_TIME, POP_TIME, POP_SCALE = 0.55, 0.30, 0.40
local FLASH_TIME, FLASH_ALPHA = 0.35, 0.85
local RING_START, RING_END, RING_ALPHA = 1.7, 2.8, 0.9
local MATCH_INTERVAL = 0.10
local records, ownerSlots, retired, tracked = {}, {}, {}, {}
local slotBySpell, slotByName = {}, {}
local nextMatch = 0
local db
local driver = CreateFrame("Frame")
local logFrame = CreateFrame("Frame")
driver:Hide()

local function Clear(t)
    for k in pairs(t) do t[k] = nil end
end

local function CreatureEntry(guid)
    if type(guid) == "string" and guid:sub(3, 5):upper() == "F13" then
        return tonumber(guid:sub(7, 12), 16)
    end
end

local function LogSide(flags)
    if type(flags) ~= "number" then return nil end
    if band(flags, COMBATLOG_OBJECT_REACTION_HOSTILE or 0x40) ~= 0 then return "H" end
    if band(flags, COMBATLOG_OBJECT_REACTION_FRIENDLY or 0x10) ~= 0 then return "F" end
end

local function PlateSide(frame)
    local reaction = frame.UnitReaction
    if not reaction then return nil end
    if reaction > 4 then return "F" end
    if reaction < 4 then return "H" end
end

-- Only used for visual matching, never as proof of unit identity in NP.
local function MatchKey(name, side)
    if name and name ~= "" and side then return side .. "\031" .. name end
end

local function NativeName(frame)
    return NP:GetNativePlateName(frame)
end

local function IconSize()
    local current = FP.db and FP.db.nameplates and FP.db.nameplates.totems
    return current and tonumber(current.size) or 36
end

local function SetIconSize(icon, size)
    if icon:GetWidth() ~= size then icon:SetWidth(size) end
    if icon:GetHeight() ~= size then icon:SetHeight(size) end
end

local function StopPulse(state)
    if state.animStart then
        state.animStart = nil
        SetIconSize(state.icon, IconSize())
    end
    local fx = state.icon._fruitplatesTickFX
    if fx then
        fx.flash:Hide()
        fx.ring:Hide()
    end
end

local function ClearBinding(state)
    StopPulse(state)
    state.record, state.lastCycle, state.lastAnimation, state.swipeIndex = nil, nil, nil, nil
    state.countdownTenths = nil
    local fx = state.icon._fruitplatesTickFX
    if fx then
        fx.swipe:Hide()
        if fx.countdown then fx.countdown:Hide() end
        fx:Hide()
    end
end

function NP:ReleaseTotemSwipe(icon)
    local state = icon and icon._fruitplatesTickState
    if not state then return end
    ClearBinding(state)
    tracked[state.frame] = nil
    icon._fruitplatesTickState = nil
    nextMatch = 0
    if not next(tracked) then driver:Hide() end
end

local function EnsureFX(state)
    local icon = state.icon
    local fx = icon._fruitplatesTickFX
    if fx then return fx end

    -- Passive child; do not move, resize or change strata/level on the native plate.
    fx = CreateFrame("Frame", nil, state.frame:GetParent() or state.frame)
    fx:EnableMouse(false)
    fx:SetAllPoints(icon)
    fx:SetFrameStrata(fx:GetParent():GetFrameStrata())
    fx:SetFrameLevel(fx:GetParent():GetFrameLevel() + 1)
    fx.swipe = fx:CreateTexture(nil, "ARTWORK")
    fx.swipe:SetTexture(SWIPE)
    fx.swipe:SetVertexColor(0, 0, 0, 1)
    fx.swipe:Hide()
    fx.flash = fx:CreateTexture(nil, "OVERLAY")
    fx.flash:SetTexture([[Interface\Buttons\WHITE8X8]])
    fx.flash:SetBlendMode("ADD")
    fx.flash:Hide()
    fx.ring = fx:CreateTexture(nil, "OVERLAY")
    fx.ring:SetTexture([[Interface\Buttons\UI-ActionButton-Border]])
    fx.ring:SetBlendMode("ADD")
    fx.ring:SetPoint("CENTER", icon, "CENTER", 0, 0)
    fx.ring:Hide()
    fx:Hide()
    icon._fruitplatesTickFX = fx
    return fx
end

local function ConfigureFX(fx)
    local outline = db.outline or {}
    local inset = 0
    if outline.enable ~= false and outline.growth ~= "OUT" then
        inset = min(IconSize() * 0.4, max(0.25, min(8, tonumber(outline.thickness) or 1)))
    end
    if fx.inset ~= inset then
        fx.inset = inset
        fx.swipe:ClearAllPoints()
        fx.swipe:SetPoint("TOPLEFT", fx, "TOPLEFT", inset, -inset)
        fx.swipe:SetPoint("BOTTOMRIGHT", fx, "BOTTOMRIGHT", -inset, inset)
        fx.flash:ClearAllPoints()
        fx.flash:SetPoint("TOPLEFT", fx, "TOPLEFT", inset, -inset)
        fx.flash:SetPoint("BOTTOMRIGHT", fx, "BOTTOMRIGHT", -inset, inset)
    end
    local alpha = max(0.1, min(1, tonumber(db.tickSwipeAlpha) or 0.75))
    if fx.swipeAlpha ~= alpha then
        fx.swipeAlpha = alpha
        fx.swipe:SetAlpha(alpha)
    end
end

local function HideCountdown(state, fx)
    state.countdownTenths = nil
    if fx.countdown then fx.countdown:Hide() end
end

local function UpdateCountdown(state, fx, remaining)
    if db.tickCountdown ~= true then
        if fx.countdown and fx.countdown:IsShown() then HideCountdown(state, fx) end
        return
    end
    if not fx.countdown then
        local text = fx:CreateFontString(nil, "OVERLAY")
        text:SetPoint("CENTER", fx, "CENTER", 0, 0)
        text:SetTextColor(1, 1, 1)
        if text.SetDrawLayer then text:SetDrawLayer("OVERLAY", 7) end
        text:Hide()
        fx.countdown = text
    end
    -- Keep the font stable during the icon pop; resize only with the configured icon size.
    local size = max(6, min(26, floor(IconSize() * 0.42 + 0.5)))
    if fx.countdownSize ~= size then
        FP:FontTemplate(fx.countdown, nil, size, "OUTLINE")
        fx.countdownSize = size
    end
    local tenths = max(1, ceil(remaining * 10 - 0.000001))
    if state.countdownTenths ~= tenths then
        state.countdownTenths = tenths
        fx.countdown:SetText(string.format("%d.%d", floor(tenths / 10), tenths % 10))
    end
    if not fx.countdown:IsShown() then fx.countdown:Show() end
end

local function StartPulse(state, now, fx)
    local outline = db.outline or {}
    local color = PlateSide(state.frame) == "F" and outline.friendlyColor or outline.enemyColor
    color = color or {}
    local r, g, b = color.r or 1, color.g or 1, color.b or 1
    if r + g + b < 0.6 then r, g, b = 1, 1, 1 end
    fx.ring:SetVertexColor(r, g, b)
    state.animStart, state.lastAnimation = now, now
    fx.flash:Show()
    fx.ring:Show()
end

local function StepPulse(state, now, fx)
    if not state.animStart then return end
    local t = now - state.animStart
    if t >= ANIM_TIME then
        StopPulse(state)
        return
    end
    local p = max(0, 1 - t / POP_TIME)
    SetIconSize(state.icon, IconSize() * (1 + POP_SCALE * p * p))
    if t < FLASH_TIME then
        fx.flash:SetAlpha(FLASH_ALPHA * (1 - t / FLASH_TIME))
    else
        fx.flash:Hide()
    end
    local rp = t / ANIM_TIME
    local size = IconSize() * (RING_START + (RING_END - RING_START) * (1 - (1 - rp) ^ 2))
    fx.ring:SetWidth(size)
    fx.ring:SetHeight(size)
    fx.ring:SetAlpha(RING_ALPHA * (1 - rp))
end

local function Dismiss(guid, now, allowRecovery)
    local record = records[guid]
    if not record then return end
    records[guid] = nil
    -- Late events from an expired/replaced totem must not revive it.
    if not allowRecovery then retired[guid] = now + 300 end
    local slots = record.owner and ownerSlots[record.owner]
    if slots and slots[record.data.slot] == guid then
        slots[record.data.slot] = nil
        if not next(slots) then ownerSlots[record.owner] = nil end
    end
    for _, state in pairs(tracked) do
        if state.record == record then ClearBinding(state) end
    end
    nextMatch = 0
end

local function Prune(now)
    for guid, record in pairs(records) do
        if record.expires <= now then
            Dismiss(guid, now, record.recovered and record.deadline > now)
        end
    end
    for guid, expires in pairs(retired) do
        if expires <= now then retired[guid] = nil end
    end
end

local function BuildSlots()
    Clear(slotBySpell)
    Clear(slotByName)
    for _, info in ipairs(NP.TotemList or {}) do
        local slot = slotByKey[info.key]
        if slot then
            slotBySpell[info.spellID] = slot
            local name = GetSpellInfo(info.spellID)
            if name then slotByName[name] = slot end
        end
    end
end

local function OnSummon(owner, guid, name, flags, spellID, spellName, now)
    if not owner or owner == "" or not CreatureEntry(guid) then return end
    local data = bySpell[spellID]
    local slot = data and data.slot or slotBySpell[spellID] or slotByName[spellName]
    if not slot then return end
    Prune(now)
    if records[guid] or retired[guid] then return end
    local slots = ownerSlots[owner]
    local previous = slots and slots[slot]
    if previous and previous ~= guid then Dismiss(previous, now) end
    -- Non-pulsing summons also replace old totems of the same element.
    local side = LogSide(flags)
    if not data or not side or not name or name == "" then return end
    if not ownerSlots[owner] then ownerSlots[owner] = {} end
    ownerSlots[owner][slot] = guid
    records[guid] = {data = data, owner = owner, name = name, side = side,
        lastTick = now, expires = now + data.duration}
    nextMatch = 0
end

local function OwnerRecord(guid, spellID)
    local slots = ownerSlots[guid]
    if not slots then return end
    local found
    for _, totemGUID in pairs(slots) do
        local record = records[totemGUID]
        if record and record.data.tickSet[spellID] then
            if found then return end
            found = record
        end
    end
    return found
end

local function OnTick(guid, name, flags, spellID, now)
    if not guid or guid == "" or retired[guid] then return end
    local record = records[guid] or OwnerRecord(guid, spellID)
    if records[guid] and records[guid].expires <= now then
        Prune(now)
        if retired[guid] then return end
        record = records[guid]
    end
    if record then
        if record.expires <= now or not record.data.tickSet[spellID] then return end
        -- An AoE pulse can generate several log events; treat them as one tick.
        if record.lastObserved and now - record.lastObserved < record.data.period * 0.35 then return end
        record.lastObserved, record.lastTick = now, now
        if record.recovered then
            record.expires = min(record.deadline, now + record.data.period * 2 + 1)
        end
        return
    end
    local entry = CreatureEntry(guid)
    local data = entry and byEntry[entry]
    local side = LogSide(flags)
    if not data or not data.tickSet[spellID] or not name or name == "" or not side then return end
    Prune(now)
    -- Missed summon: recover only from a matching creature GUID and tick spell.
    -- Short lease because the age/owner of a recovered totem is unknown.
    records[guid] = {data = data, name = name, side = side, lastTick = now,
        lastObserved = now, recovered = true, deadline = now + data.duration,
        expires = now + min(data.duration, data.period * 2 + 1)}
    nextMatch = 0
end

logFrame:SetScript("OnEvent", function(_, _, timestamp, subevent, srcGUID, srcName, srcFlags, dstGUID, dstName, dstFlags, spellID, spellName)
    if not NP.TotemSwipeActive then return end
    if subevent == "SPELL_SUMMON" then
        OnSummon(srcGUID, dstGUID, dstName, dstFlags, spellID, spellName, GetTime())
    elseif tickEvents[subevent] and tickSpells[spellID] then
        OnTick(srcGUID, srcName, srcFlags, spellID, GetTime())
    elseif (subevent == "UNIT_DIED" or subevent == "UNIT_DESTROYED") and records[dstGUID] then
        Dismiss(dstGUID, GetTime())
    end
end)

function NP:ObserveTotemSwipe(frame, info)
    if not self.TotemSwipeActive then return end
    local icon = frame.TotemIcon
    if not icon then return end
    local state = tracked[frame]
    if not info or not byKey[info.key] then
        if state then self:ReleaseTotemSwipe(icon) end
        return
    end
    if state and state.key == info.key then return end
    if state then self:ReleaseTotemSwipe(icon) end
    state = {frame = frame, icon = icon, key = info.key}
    tracked[frame] = state
    icon._fruitplatesTickState = state
    nextMatch = 0
    driver:Show()
end

local function Visible(frame)
    return frame:IsShown() and (not frame.IsVisible or frame:IsVisible())
end

-- Rebuild small arena-only candidate counts at most ten times per second.
-- Never claim one of multiple identical records or duplicate visible plates.
local recordMatches, plateCounts = {}, {}
local function RefreshMatches(now)
    Prune(now)
    Clear(recordMatches)
    Clear(plateCounts)
    if not next(records) then
        nextMatch = now + MATCH_INTERVAL
        return
    end
    for _, record in pairs(records) do
        local key = MatchKey(record.name, record.side)
        if key then
            if recordMatches[key] == nil then recordMatches[key] = record
            else recordMatches[key] = false end
        end
    end
    for frame in pairs(NP.VisiblePlates or {}) do
        if Visible(frame) then
            local name = NativeName(frame)
            local info = NP:GetTotemInfoByName(name)
            if info and byKey[info.key] then
                local side = PlateSide(frame)
                if side then
                    local key = MatchKey(name, side)
                    plateCounts[key] = (plateCounts[key] or 0) + 1
                elseif name then
                    -- An unknown-reaction duplicate can belong to either side.
                    local h, f = MatchKey(name, "H"), MatchKey(name, "F")
                    plateCounts[h] = (plateCounts[h] or 0) + 1
                    plateCounts[f] = (plateCounts[f] or 0) + 1
                end
            end
        end
    end
    for frame, state in pairs(tracked) do
        local key = MatchKey(NativeName(frame), PlateSide(frame))
        local record = key and plateCounts[key] == 1 and recordMatches[key] or nil
        if record and record.data.key ~= state.key then record = nil end
        if record ~= state.record then
            ClearBinding(state)
            state.record = record or nil
        end
    end
    nextMatch = now + MATCH_INTERVAL
end

local function Render(state, now)
    local record = state.record
    if not record then return end
    local fx = EnsureFX(state)
    ConfigureFX(fx)
    local period = record.data.period
    local elapsed = max(0, now - record.lastTick)
    local phase = elapsed % period
    local cycle = now - phase
    if state.lastCycle and abs(cycle - state.lastCycle) > 0.2 and phase < 0.45 then
        if db.tickPulse == true and (not state.lastAnimation or now - state.lastAnimation > 0.65) then
            StartPulse(state, now, fx)
        end
    end
    state.lastCycle = cycle
    if db.tickSwipe == true then
        local index = min(63, max(0, floor((1 - phase / period) * 63)))
        if index ~= state.swipeIndex then
            state.swipeIndex = index
            local row, col = floor(index / 8), index % 8
            fx.swipe:SetTexCoord((col + 1) / 8, col / 8, row / 8, (row + 1) / 8)
        end
        if not fx.swipe:IsShown() then fx.swipe:Show() end
    elseif fx.swipe:IsShown() then
        fx.swipe:Hide()
    end
    if db.tickPulse == true then
        StepPulse(state, now, fx)
    elseif state.animStart then
        StopPulse(state)
    end
    UpdateCountdown(state, fx, period - phase)
    local visible = db.tickSwipe == true or db.tickCountdown == true or state.animStart ~= nil
    if visible and not fx:IsShown() then fx:Show()
    elseif not visible and fx:IsShown() then fx:Hide() end
end

driver:SetScript("OnUpdate", function(self)
    if not NP.TotemSwipeActive then self:Hide(); return end
    local now = GetTime()
    for frame, state in pairs(tracked) do
        if not Visible(frame) or not frame.showTotemIcon or not state.icon:IsShown() then
            NP:ReleaseTotemSwipe(state.icon)
        elseif state.record and (state.record.name ~= NativeName(frame) or state.record.side ~= PlateSide(frame)) then
            ClearBinding(state)
            nextMatch = 0
        end
    end
    if not next(tracked) then self:Hide(); return end
    if now >= nextMatch then RefreshMatches(now) end
    for _, state in pairs(tracked) do
        Render(state, now)
    end
end)

local function ResetTracking()
    for _, state in pairs(tracked) do NP:ReleaseTotemSwipe(state.icon) end
    Clear(records)
    Clear(ownerSlots)
    Clear(retired)
    Clear(recordMatches)
    Clear(plateCounts)
    nextMatch = 0
    driver:Hide()
end

function NP:RefreshTotemSwipe(reset)
    local profile = FP.db and FP.db.nameplates
    local settings = profile and profile.totems
    local inInstance, instanceType = IsInInstance()
    local enabled = settings and profile.enable ~= false and settings.enable ~= false
        and (settings.displayMode or (settings.enable == true and "ICONS" or "NAMEPLATES")) == "ICONS"
        and (settings.tickSwipe == true or settings.tickPulse == true or settings.tickCountdown == true)
        and inInstance and instanceType == "arena"
    -- Keep old db available while restoring an animated icon during teardown.
    if not enabled then
        if self.TotemSwipeActive then
            self.TotemSwipeActive = nil
            logFrame:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
            ResetTracking()
        end
        db = settings
        return
    end
    if reset then ResetTracking() end
    db = settings
    if not self.TotemSwipeActive then
        self.TotemSwipeActive = true
        BuildSlots()
        logFrame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    end
    for _, state in pairs(tracked) do
        if db.tickPulse ~= true then StopPulse(state) end
        local fx = state.icon._fruitplatesTickFX
        if fx then
            if db.tickSwipe ~= true then fx.swipe:Hide() end
            ConfigureFX(fx)
            if db.tickCountdown ~= true then HideCountdown(state, fx) end
            if db.tickSwipe ~= true and db.tickCountdown ~= true and not state.animStart then fx:Hide() end
        end
    end
    -- Covers enabling the feature with icons already visible.
    for frame in pairs(self.VisiblePlates or {}) do
        if Visible(frame) and frame.showTotemIcon and frame.TotemIcon and frame.TotemIcon:IsShown() then
            self:ObserveTotemSwipe(frame, self:GetTotemInfoByName(NativeName(frame)))
        end
    end
    nextMatch = 0
end

FP:RegisterEvent("ADDON_LOADED", function(_, name)
    if name == FP.name then NP:RefreshTotemSwipe(true) end
end)
FP:RegisterEvent("PLAYER_ENTERING_WORLD", function() NP:RefreshTotemSwipe(true) end)
FP:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() NP:RefreshTotemSwipe() end)
