local FP = _G.FruitPlates
local NP = FP:GetModule("NamePlates")

local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitAffectingCombat = UnitAffectingCombat
local UnitBuff = UnitBuff
local UnitDebuff = UnitDebuff
local UnitExists = UnitExists
local UnitGUID = UnitGUID
local UnitName = UnitName
local UnitIsUnit = UnitIsUnit

local swipePath = [[Interface\AddOns\FruitPlates\Media\Auras\swipe]]

local timeMinute = 60
local timeHour = 3600
local timeDay = 86400
local aboutMinute = 59.5
local aboutHour = 60 * 59.5
local aboutDay = 3600 * 23.5

local INTERRUPT_LOCKOUT_DURATIONS = {
    [57994] = 2, -- Wind Shear
    [6552] = 4, -- Pummel
    [1766] = 5, -- Kick
    [72] = 6, -- Shield Bash
    [47528] = 4, -- Mind Freeze
    [2139] = 8, -- Counterspell
    [19647] = 6, -- Spell Lock
    [19675] = 4, -- Feral Charge - Bear interrupt effect
}

local function NormalizeGUID(guid)
    if not guid then return nil end
    return string.lower(tostring(guid))
end

local function NormalizeName(name)
    if not name or name == "" then return nil end
    return string.lower(tostring(name))
end

local function ClearTable(tbl)
    if wipe then return wipe(tbl) end
    for k in pairs(tbl) do tbl[k] = nil end
end

local function Round(value)
    return math.floor((tonumber(value) or 0) + 0.5)
end

local function FormatTime(seconds, showDecimals)
    seconds = tonumber(seconds) or 0
    if seconds < 1 and showDecimals then
        return string.format("%.1f", seconds)
    elseif seconds < aboutMinute then
        local rounded = Round(seconds)
        if rounded ~= 0 then return tostring(rounded) end
        return ""
    elseif seconds < aboutHour then
        return tostring(Round(seconds / timeMinute)) .. "m"
    elseif seconds < aboutDay then
        return tostring(Round(seconds / timeHour)) .. "h"
    end
    return tostring(Round(seconds / timeDay)) .. "d"
end

local function TimeColor(seconds)
    seconds = tonumber(seconds) or 0
    if seconds <= 1 then
        return 1, seconds, seconds
    end
    return 1, 1, 1
end

local function IsNPCUnitType(unitType)
    return unitType == "ENEMY_NPC" or unitType == "FRIENDLY_NPC"
end

local function UnitGroup(unitType)
    if unitType == "ENEMY_PLAYER" then return "enemyPlayer" end
    if unitType == "ENEMY_PET" then return "enemyPet" end
    if IsNPCUnitType(unitType) then return "npcTarget" end
    return nil
end

local function GetUnitDB(db, unitType)
    local group = UnitGroup(unitType)
    return group and db and db.units and db.units[group] or nil
end

local function FriendlyUnitGroup(unitType)
    if unitType == "FRIENDLY_PLAYER" then return "friendlyPlayer" end
    if unitType == "FRIENDLY_PET" then return "friendlyPet" end
    return nil
end

local function GetFriendlyUnitDB(db, unitType)
    local group = FriendlyUnitGroup(unitType)
    return group and db and db.units and db.units[group] or nil
end

local function IsFriendlyAuraWhitelisted(db, name, spellID)
    local whitelist = db and db.whitelist
    if not whitelist then return false end

    if spellID and whitelist.spells and whitelist.spells[spellID] then
        return true
    end

    if name and whitelist.names then
        local key = string.lower(tostring(name))
        if whitelist.names[key] then return true end
    end

    return false
end

local function AuraAllowed(frame, unit, unitDB, db)
    if not frame or not unit or not unitDB or unitDB.enable == false then return false end
    if UnitIsUnit(unit, "player") then return false end

    if IsNPCUnitType(frame.UnitType) then
        -- NPC auras are hard-target only. Reuse the same physical target proof
        -- used by NPC castbars, so same-name mob clusters do not inherit target auras.
        if unit ~= "target" then return false end
        if not NP.IsNativeTargetNPCPlate or not NP:IsNativeTargetNPCPlate(frame) then return false end
        local targetType = NP.GetUnitTypeFromUnit and NP:GetUnitTypeFromUnit("target") or nil
        if not IsNPCUnitType(targetType) then return false end
    elseif frame.UnitType ~= "ENEMY_PLAYER" and frame.UnitType ~= "ENEMY_PET" then
        return false
    end

    if db.showOnlyInCombat and not UnitAffectingCombat("player") then return false end
    if db.showUnitInCombat and not UnitAffectingCombat(unit) then return false end
    return true
end

local function FriendlyAuraAllowed(frame, unit, unitDB, db)
    if not frame or not unit or not unitDB or unitDB.enable == false then return false end
    if frame.UnitType ~= "FRIENDLY_PLAYER" and frame.UnitType ~= "FRIENDLY_PET" then return false end
    if UnitIsUnit(unit, "player") then return false end
    return db and db.enable ~= false
end

local function RecycleAuraRecords(records, pool)
    if not records then return end
    pool = pool or {}
    for i = #records, 1, -1 do
        local record = records[i]
        records[i] = nil
        if record then
            ClearTable(record)
            pool[#pool + 1] = record
        end
    end
    return pool
end

local function AcquireAuraRecord(records, pool)
    local record = pool and pool[#pool] or nil
    if record then
        pool[#pool] = nil
    else
        record = {}
    end
    records[#records + 1] = record
    return record
end

local function AddAuraRecord(records, pool, frame, unit, db, auraType, index)
    local name, rank, icon, count, debuffType, duration, expiration, caster, isStealable, shouldConsolidate, spellID
    if auraType == "HARMFUL" then
        name, rank, icon, count, debuffType, duration, expiration, caster, isStealable, shouldConsolidate, spellID = UnitDebuff(unit, index)
    else
        name, rank, icon, count, debuffType, duration, expiration, caster, isStealable, shouldConsolidate, spellID = UnitBuff(unit, index)
    end
    if not name then return false end

    if FP:IsEnemyAuraBlacklisted(db, spellID, name) then return true end
    duration = tonumber(duration) or 0
    expiration = tonumber(expiration) or 0
    if db.hidePermanent ~= false and duration == 0 then return true end

    local mine = caster == "player"
    local priorityEntry = FP.AuraRules[spellID]

    if priorityEntry and (priorityEntry.group == "blacklist" or priorityEntry.group == "hidden") then return true end
    if priorityEntry and priorityEntry.onlyMine == true and not mine then return true end

    -- Only personal, unassigned auras can fall through to the bottom row.
    if not priorityEntry and (not mine or (db.manager and db.manager.autoMine == false)) then return true end

    local record = AcquireAuraRecord(records, pool)
    record.name = name
    record.spellID = spellID
    record.type = auraType
    record.icon = icon
    record.count = tonumber(count) or 0
    record.debuffType = debuffType
    record.duration = duration
    record.expiration = expiration
    record.mine = mine
    record.index = index
    record.group = priorityEntry and priorityEntry.group or "bottom"
    record.priority = priorityEntry and (priorityEntry.priority or 100) or 200
    record.highlight = priorityEntry and priorityEntry.highlight or nil
    record.effect = priorityEntry and priorityEntry.effect or (not priorityEntry and db.manager and db.manager.autoEffect)

    return true
end

local function ScanAuras(frame, unit, db, records, pool)
    RecycleAuraRecords(records, pool)

    local index = 1
    while AddAuraRecord(records, pool, frame, unit, db, "HARMFUL", index) do
        index = index + 1
    end

    index = 1
    while AddAuraRecord(records, pool, frame, unit, db, "HELPFUL", index) do
        index = index + 1
    end
end

local function AddFriendlyAuraRecord(records, pool, frame, unit, db, auraType, index)
    local name, rank, icon, count, debuffType, duration, expiration, caster, isStealable, shouldConsolidate, spellID
    if auraType == "HARMFUL" then
        name, rank, icon, count, debuffType, duration, expiration, caster, isStealable, shouldConsolidate, spellID = UnitDebuff(unit, index)
    else
        name, rank, icon, count, debuffType, duration, expiration, caster, isStealable, shouldConsolidate, spellID = UnitBuff(unit, index)
    end
    if not name then return false end

    if FP:IsFriendlyAuraBlacklisted(db, spellID, name) then return true end
    if not IsFriendlyAuraWhitelisted(db, name, spellID) then return true end
    duration = tonumber(duration) or 0
    expiration = tonumber(expiration) or 0
    if db.hidePermanent ~= false and duration == 0 then return true end

    local record = AcquireAuraRecord(records, pool)
    record.name = name
    record.spellID = spellID
    record.type = auraType
    record.icon = icon
    record.count = tonumber(count) or 0
    record.debuffType = debuffType
    record.duration = duration
    record.expiration = expiration
    record.mine = caster == "player"
    record.index = index
    local rule = FP:GetFriendlyAuraRule(db, spellID, name)
    record.priority = rule and rule.priority or 9
    record.effect = rule and rule.effect or nil

    return true
end

local function ScanFriendlyAuras(frame, unit, db, records, pool)
    RecycleAuraRecords(records, pool)

    local index = 1
    while AddFriendlyAuraRecord(records, pool, frame, unit, db, "HARMFUL", index) do
        index = index + 1
    end

    index = 1
    while AddFriendlyAuraRecord(records, pool, frame, unit, db, "HELPFUL", index) do
        index = index + 1
    end
end

local function ConfigureIcon(icon, db)
    if icon._fruitplatesAuraConfigured then return end
    icon._fruitplatesAuraConfigured = true

    icon.Icon:SetAllPoints(icon)
    icon.Icon:SetTexCoord(unpack(FP.TexCoords))
    icon.Icon:SetVertexColor(1, 1, 1, 1)

    icon.Swipe:SetAllPoints(icon)
    icon.Swipe:SetTexture(swipePath)
    icon.Swipe:SetVertexColor(0, 0, 0, 1)
    icon.Swipe:Hide()

    FP:CreateBorder(icon)

    icon.Duration:SetPoint("TOP", icon, "BOTTOM", 0, -1)
    icon.Duration:SetTextColor(1, 1, 1, 1)

    icon.Count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
    icon.Count:SetTextColor(0.20, 0.95, 0.70, 1)

    icon:EnableMouse(false)
end

local function ResetIconVisuals(icon)
    if not icon then return end
    if FP.HideAuraGlow then FP:HideAuraGlow(icon) end
    icon.Icon:SetVertexColor(1, 1, 1, 1)
    if icon.Swipe then icon.Swipe:Hide() end

    local border = FP.media and FP.media.bordercolor or {0, 0, 0, 1}
    FP:SetBorderColor(icon, border[1] or 0, border[2] or 0, border[3] or 0, border[4] or 1)
    if icon.customOutline then icon.customOutline:Hide() end
end

local function AuraOption(db, slot, key)
    if slot and slot[key]~=nil then return slot[key]~=false end
    return db[key]~=false
end

local function UpdateAuraSwipe(icon, remaining, db)
    if not icon or not icon.Swipe then return end

    if not db or not AuraOption(db,icon._fruitplatesAuraSlot,"showSwipe") or not icon.duration or icon.duration <= 0 or not remaining or remaining <= 0 then
        icon.Swipe:Hide()
        return
    end

    local progress = remaining / math.max(icon.duration, 0.001)
    if progress < 0 then progress = 0 elseif progress > 1 then progress = 1 end

    -- 8x8 swipe spritesheet. Higher remaining time uses later frames;
    -- horizontal coords are flipped so the sweep matches the bundled texture.
    if db.swipeDirection == "REVERSE" then progress = 1 - progress end
    local frameIndex = math.floor(progress * 63)
    if icon._fruitplatesSwipeIndex ~= frameIndex then
        local row = math.floor(frameIndex / 8)
        local col = frameIndex - row * 8
        icon.Swipe:SetTexCoord((col + 1) / 8, col / 8, row / 8, (row + 1) / 8)
        icon._fruitplatesSwipeIndex = frameIndex
    end
    local alpha = tonumber(db.swipeAlpha) or 0.55
    if icon._fruitplatesSwipeAlpha ~= alpha then
        icon.Swipe:SetAlpha(alpha)
        icon._fruitplatesSwipeAlpha = alpha
    end
    icon.Swipe:Show()
end

local function IconOnUpdate(self, elapsed)
    if not self.expiration or self.expiration <= 0 then return end
    self.elapsed = (self.elapsed or 0) + elapsed
    if self.elapsed < 0.07 then return end
    self.elapsed = 0

    local remaining = self.expiration - GetTime()
    if remaining <= 0 then
        self:Hide()
        local container = self:GetParent()
        if container and container.Owner then
            NP:Update_Auras(container.Owner, "expired")
        end
        return
    end

    local db = self._fruitplatesAuraDB or NP.db and NP.db.auras or {}
    UpdateAuraSwipe(self, remaining, db)

    if AuraOption(db,self._fruitplatesAuraSlot,"showDuration") and self.Duration then
        self.Duration:SetText(FormatTime(remaining, db.showDecimals ~= false))
        if db.colorTransition ~= false then
            self.Duration:SetTextColor(TimeColor(remaining))
        end
    end
end

local function ConstructIcon(parent)
    local icon = CreateFrame("Frame", nil, parent)
    icon.Icon = icon:CreateTexture(nil, "ARTWORK")
    icon.Swipe = icon:CreateTexture(nil, "OVERLAY")
    -- Keep duration legible when it overlaps the stack count.
    icon.Count = icon:CreateFontString(nil, "ARTWORK")
    icon.Duration = icon:CreateFontString(nil, "OVERLAY")

    -- On 3.3.5a even clearing text requires a font.
    FP:FontTemplate(icon.Duration, nil, 10, "OUTLINE")
    FP:FontTemplate(icon.Count, nil, 10, "OUTLINE")
    icon._fruitplatesDurationFontKey = "10|OUTLINE"
    icon._fruitplatesStackFontKey = "10|OUTLINE"

    if icon.Count.SetDrawLayer then icon.Count:SetDrawLayer("ARTWORK", 7) end
    if icon.Duration.SetDrawLayer then icon.Duration:SetDrawLayer("OVERLAY", 7) end

    if icon.Swipe.SetDrawLayer then icon.Swipe:SetDrawLayer("OVERLAY", 1) end

    icon:SetScript("OnUpdate", IconOnUpdate)
    icon:SetScript("OnHide", function(self)
        if FP.HideAuraGlow then FP:HideAuraGlow(self) end
        self.expiration = nil
        self.duration = nil
        self.elapsed = nil
        self.Duration:SetText("")
        self.Count:SetText("")
        self._fruitplatesAuraDB = nil
        self._fruitplatesAuraSlot = nil
        if self.Swipe then self.Swipe:Hide() end
    end)
    icon:Hide()
    return icon
end

function NP:Construct_Auras(frame)
    local auras = CreateFrame("Frame", nil, frame)
    auras.Owner = frame
    auras.priorityRightIcons = {}
    auras.priorityBottomIcons = {}
    auras.friendlyIcons = {}
    auras.records = {}
    auras.recordPool = {}
    auras.priorityRightRecords = {}
    auras.priorityCenterRecords = {}
    auras.priorityLeftRecords = {}
    auras.priorityCenterIcons = {}
    auras.priorityLeftIcons = {}
    auras.priorityOther = {}
    auras:SetWidth(1)
    auras:SetHeight(1)
    auras:Hide()
    return auras
end

function NP:Configure_Auras(frame)
    if frame and frame.isTotemPlate then return end
    if not frame or not frame.Auras then return end

    local db
    local unitDB
    if frame.UnitType == "FRIENDLY_PLAYER" or frame.UnitType == "FRIENDLY_PET" then
        db = self.db and self.db.friendlyAuras
        unitDB = db and GetFriendlyUnitDB(db, frame.UnitType)
    else
        db = self.db and self.db.auras
        unitDB = db and GetUnitDB(db, frame.UnitType)
    end
    if not db or db.enable == false or not unitDB or unitDB.enable == false then
        frame.Auras:Hide()
        return
    end

    local auras = frame.Auras
    local parent = frame.Health or frame
    local baseLevel = (parent.GetFrameLevel and parent:GetFrameLevel()) or frame:GetFrameLevel() or 1
    local auraLevel = baseLevel + 24
    if frame.UnitType == "FRIENDLY_PLAYER" or frame.UnitType == "FRIENDLY_PET" then
        auraLevel = baseLevel + 90
    end

    if auras._fruitplatesAnchor ~= "PRIORITY"
        or auras._fruitplatesParent ~= parent
        or auras._fruitplatesLevel ~= auraLevel then
        auras:SetParent(frame)
        auras:ClearAllPoints()
        auras:SetPoint("CENTER", parent, "CENTER", 0, 0)
        if auras.SetFrameLevel then auras:SetFrameLevel(auraLevel) end
        auras._fruitplatesAnchor = "PRIORITY"
        auras._fruitplatesParent = parent
        auras._fruitplatesLevel = auraLevel
    end
end

function NP:GetAuraUnit(frame)
    if not frame or not frame.UnitType then return nil end

    -- 3.3.5 recycles nameplate frames, so visible name alone is not enough.
    -- No trusted token means no aura. Missing an aura is safer than showing it on the wrong plate.
    local unit = frame.unit
    if unit and UnitExists(unit) then
        if unit == "target" then
            local targetType = self.GetUnitTypeFromUnit and self:GetUnitTypeFromUnit("target") or nil
            if IsNPCUnitType(targetType) or IsNPCUnitType(frame.UnitType) then
                if self.IsNativeTargetNPCPlate and self:IsNativeTargetNPCPlate(frame) then return unit end
                return nil
            end
            if self:IsUnitPlate(frame, unit) then return unit end
            return nil
        elseif unit == "mouseover" then
            if self:IsUnitPlate(frame, unit) then return unit end
            return nil
        end
        return unit
    end

    unit = frame.castbarUnit
    if unit and UnitExists(unit) then
        return unit
    end

    -- Do not bind target or mouseover from here.
    -- Aura rendering only consumes tokens the resolver has already trusted.
    return nil
end

local function HidePriorityAuraIcons(auras)
    for _, icon in ipairs(auras.priorityCenterIcons) do icon:Hide() end
    for _, icon in ipairs(auras.priorityLeftIcons) do icon:Hide() end
    for i = 1, #auras.priorityRightIcons do
        auras.priorityRightIcons[i]:Hide()
    end
    for i = 1, #auras.priorityBottomIcons do
        auras.priorityBottomIcons[i]:Hide()
    end
end

local function HideFriendlyAuraIcons(auras)
    for i = 1, #auras.friendlyIcons do
        auras.friendlyIcons[i]:Hide()
    end
end

function NP:Clear_Auras(frame)
    local auras = frame and frame.Auras
    if not auras then return end

    HidePriorityAuraIcons(auras)
    HideFriendlyAuraIcons(auras)
    if auras.records then RecycleAuraRecords(auras.records, auras.recordPool) end
    if auras.priorityRightRecords then ClearTable(auras.priorityRightRecords) end
    ClearTable(auras.priorityCenterRecords)
    ClearTable(auras.priorityLeftRecords)
    if auras.priorityOther then ClearTable(auras.priorityOther) end
    auras._fruitplatesAuraUnit = nil
    auras._fruitplatesAuraUnitType = nil
    auras._fruitplatesTestMode = nil
    auras._fruitplatesTestEnd = nil
    auras._fruitplatesFriendlyTestMode = nil
    auras._fruitplatesFriendlyTestEnd = nil
    auras:Hide()
end

local function AddTestAuraRecord(records, pool, spellID, icon, auraType, priorityType, priority, highlight, duration, count)
    local now = GetTime()
    local record = AcquireAuraRecord(records, pool)
    record.name = GetSpellInfo and GetSpellInfo(spellID) or ("Test " .. tostring(spellID))
    record.spellID = spellID
    record.icon = icon
    record.count = count or 0
    record.debuffType = nil
    record.duration = duration or 30
    record.expiration = now + (duration or 30)
    record.caster = "player"
    record.mine = true
    record.type = auraType or "HARMFUL"
    record.priorityType = priorityType
    record.priority = priority or 1
    record.highlight = highlight
    record.index = spellID or 0
end

local function BuildAuraTestRecords(auras)
    local records = auras and auras.records
    if not records then return end
    RecycleAuraRecords(records, auras.recordPool)

    -- Test records cover each enemy aura area: center, left lockout,
    -- right priority icons, and the bottom row.
    AddTestAuraRecord(records, auras.recordPool, 33786, [[Interface\Icons\Spell_Nature_EarthBind]], "HARMFUL", "cc", 1, 3, 30, 0) -- Cyclone-style center
    local _, _, pummelIcon = GetSpellInfo and GetSpellInfo(6552)
    AddTestAuraRecord(records, auras.recordPool, 6552, pummelIcon or [[Interface\Icons\INV_Gauntlets_04]], "HARMFUL", "lockout", 1, 3, 4, 0) -- Pummel-style left lockout
    AddTestAuraRecord(records, auras.recordPool, 48707, [[Interface\Icons\Spell_Shadow_AntiMagicShell]], "HELPFUL", "immunities", 1, 1, 30, 1) -- AMS-style right
    AddTestAuraRecord(records, auras.recordPool, 642, [[Interface\Icons\spell_holy_divineintervention]], "HELPFUL", "immunities", 2, nil, 30, 1) -- Divine Shield-style second right icon
    AddTestAuraRecord(records, auras.recordPool, 47486, [[Interface\Icons\Ability_Warrior_SavageBlow]], "HARMFUL", "other", 1, 4, 30, 0) -- Mortal Strike-style bottom
    AddTestAuraRecord(records, auras.recordPool, 772, [[Interface\Icons\Ability_Gouge]], "HARMFUL", "other", 2, nil, 30, 0) -- Rend-style bottom
    AddTestAuraRecord(records, auras.recordPool, 1715, [[Interface\Icons\Ability_ShockWave]], "HARMFUL", "other", 3, nil, 30, 0) -- Hamstring-style bottom
end

local function BuildFriendlyAuraTestRecords(auras)
    local records = auras and auras.records
    if not records then return end
    RecycleAuraRecords(records, auras.recordPool)

    -- Friendly preview uses the real single-row renderer.
    -- Skip the whitelist for test mode so a fresh profile still has a visible preview.
    AddTestAuraRecord(records, auras.recordPool, 53563, [[Interface\Icons\Ability_Paladin_BeaconofLight]], "HELPFUL", "friendly", 1, nil, 30, 0)
    AddTestAuraRecord(records, auras.recordPool, 48066, [[Interface\Icons\Spell_Holy_PowerWordShield]], "HELPFUL", "friendly", 2, nil, 18, 0)
    AddTestAuraRecord(records, auras.recordPool, 774, [[Interface\Icons\Spell_Nature_Rejuvenation]], "HELPFUL", "friendly", 3, nil, 12, 0)
    AddTestAuraRecord(records, auras.recordPool, 6788, [[Interface\Icons\Spell_Holy_AshesToAshes]], "HARMFUL", "friendly", 4, nil, 8, 0)
end


function NP:RegisterInterruptLockout(destGUID, destName, spellID, spellName)
    local duration = INTERRUPT_LOCKOUT_DURATIONS[tonumber(spellID)]
    if not duration or duration <= 0 then return end

    local now = GetTime()
    local info = {
        time = now,
        duration = duration,
        expiration = now + duration,
        spellID = tonumber(spellID),
        spellName = spellName,
        destGUID = destGUID,
        destName = destName,
    }

    self.AuraLockouts = self.AuraLockouts or {}
    self.AuraLockoutsByName = self.AuraLockoutsByName or {}

    local guidKey = NormalizeGUID(destGUID)
    local nameKey = NormalizeName(destName)
    if guidKey then self.AuraLockouts[guidKey] = info end
    if nameKey then self.AuraLockoutsByName[nameKey] = info end

    for frame in pairs(self.VisiblePlates or {}) do
        local unit = frame and (frame.unit or frame.castbarUnit)
        local unitGUID = unit and UnitExists(unit) and UnitGUID(unit) or nil
        local unitName = unit and UnitExists(unit) and UnitName(unit) or nil
        local frameGUID = NormalizeGUID(unitGUID or frame.guid)
        local frameName = NormalizeName(unitName or frame.UnitName)

        if (guidKey and frameGUID == guidKey) or (not guidKey and nameKey and frameName == nameKey) then
            self:Update_Auras(frame, "interrupt-lockout", unit)
        end
    end
end

function NP:GetActiveInterruptLockout(unit)
    if not self.AuraLockouts or not unit or not UnitExists(unit) then return nil end
    local info = self:FindInterruptRecord(self.AuraLockouts, self.AuraLockoutsByName, UnitGUID(unit), UnitName(unit))
    if info and info.expiration <= GetTime() then
        self:ForgetInterruptRecord(self.AuraLockouts, self.AuraLockoutsByName, info)
        return nil
    end
    return info
end

function NP:ClearInterruptLockout(unit)
    if not self.AuraLockouts or not unit or not UnitExists(unit) then return false end
    local info = self:FindInterruptRecord(self.AuraLockouts, self.AuraLockoutsByName, UnitGUID(unit), UnitName(unit))
    if not info then return false end
    self:ForgetInterruptRecord(self.AuraLockouts, self.AuraLockoutsByName, info)
    return true
end

local function AddLockoutRecord(records, pool, info)
    if not info then return false end
    local name, _, icon = GetSpellInfo(info.spellID)
    local record = AcquireAuraRecord(records, pool)
    record.name = name or info.spellName or "Interrupt"
    record.spellID = info.spellID
    record.icon = icon or [[Interface\Icons\INV_Misc_QuestionMark]]
    record.count = 0
    record.debuffType = nil
    record.duration = info.duration
    record.expiration = info.expiration
    record.caster = nil
    record.mine = false
    record.type = "HARMFUL"
    record.priorityType = "lockout"
    record.group = "left"
    record.priority = 1
    record.highlight = 3
    record.index = info.spellID or 0
    record.syntheticLockout = true
    return true
end

local function GetPrioritySlotDB(db, key)
    local priority = db and db.priority or {}
    local slot = priority[key] or {}
    return slot
end

local function SortPriorityAuras(a, b)
    if (a.syntheticLockout==true) ~= (b.syntheticLockout==true) then return a.syntheticLockout==true end
    if (a.priority or 100) ~= (b.priority or 100) then return (a.priority or 100) < (b.priority or 100) end
    local ae = a.expiration and a.expiration > 0 and a.expiration or 5000000
    local be = b.expiration and b.expiration > 0 and b.expiration or 5000000
    if ae ~= be then return ae < be end
    return (a.index or 0) < (b.index or 0)
end

local function SelectPriorityAuras(records, auras)
    local center, left, right, bottom = auras.priorityCenterRecords, auras.priorityLeftRecords, auras.priorityRightRecords, auras.priorityOther
    ClearTable(center); ClearTable(left); ClearTable(right); ClearTable(bottom)
    for i = 1, #records do
        local record = records[i]
        local group = record.group
        if not group then -- Existing test records are synthetic.
            local rule = FP.AuraRules and FP.AuraRules[record.spellID]
            if record.priorityType == "lockout" then group="left"; record.priority=1
            elseif rule then group=rule.group; record.priority=rule.priority; record.highlight=rule.highlight; record.effect=rule.effect
            else group="bottom" end
        end
        local list = group=="center" and center or group=="left" and left or group=="right" and right or group=="bottom" and bottom
        if list then list[#list+1]=record end
    end
    if #center > 1 then table.sort(center,SortPriorityAuras) end
    if #left > 1 then table.sort(left,SortPriorityAuras) end
    if #right > 1 then table.sort(right,SortPriorityAuras) end
    if #bottom > 1 then table.sort(bottom,SortPriorityAuras) end
    return center,left,right,bottom
end

local function ApplyIconFont(icon, objectKey, cacheKey, size, flags)
    size = tonumber(size) or 10
    flags = flags or "OUTLINE"
    local key = tostring(size) .. "|" .. flags
    if icon[cacheKey] ~= key then
        FP:FontTemplate(icon[objectKey], nil, size, flags)
        icon[cacheKey] = key
    end
end

local function ConfigurePriorityText(icon, slotDB, db)
    ApplyIconFont(icon, "Duration", "_fruitplatesDurationFontKey", slotDB.durationSize or db.durationSize or 10, "OUTLINE")
    ApplyIconFont(icon, "Count", "_fruitplatesStackFontKey", slotDB.stackSize or db.stackSize or 10, "OUTLINE")
    icon.Duration:ClearAllPoints()
    icon.Duration:SetPoint(slotDB.textAnchor or "CENTER", icon, slotDB.textAnchor or "CENTER", tonumber(slotDB.textX) or 0, tonumber(slotDB.textY) or 0)
    icon.Duration:SetTextColor(1, 1, 1, 1)
    icon.Count:ClearAllPoints()
    icon.Count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
end

local function ApplyRecordToIcon(icon, record, db, size, slotDB)
    ConfigureIcon(icon, db)
    ResetIconVisuals(icon)
    icon:SetWidth(size)
    icon:SetHeight(size)
    icon.Icon:SetTexture(record.icon)

    ConfigurePriorityText(icon, slotDB, db)

    icon.Duration:SetText("")
    icon.Count:SetText("")
    icon.type = record.type
    icon.duration = record.duration
    icon.expiration = record.expiration
    icon.elapsed = 1
    icon._fruitplatesAuraDB = db
    icon._fruitplatesAuraSlot = slotDB

    if AuraOption(db,slotDB,"showDuration") and record.expiration and record.expiration > 0 then
        local remaining = record.expiration - GetTime()
        if remaining > 0 then
            icon.Duration:SetText(FormatTime(remaining, db.showDecimals ~= false))
            if db.colorTransition ~= false then icon.Duration:SetTextColor(TimeColor(remaining)) end
        end
    end
    if AuraOption(db,slotDB,"showStacks") and record.count and record.count > 1 then
        icon.Count:SetText(tostring(record.count))
    end

    if record.expiration and record.expiration > 0 and record.duration and record.duration > 0 then
        UpdateAuraSwipe(icon, record.expiration - GetTime(), db)
    elseif icon.Swipe then
        icon.Swipe:Hide()
    end
end

local function ApplyPriorityHighlight(icon, highlight, db, effect)
    if effect then
        local c = effect.color or {1,1,1}
        local size = math.max(.1,math.min(2.5,tonumber(effect.size) or 1))
        if effect.kind=="glow" then
            FP:ShowAuraGlow(icon, 1, c, size)
        elseif effect.kind=="outline" then
            if not icon.customOutline then
                icon.customOutline=CreateFrame("Frame",nil,icon)
                icon.customOutline:SetFrameLevel(icon:GetFrameLevel()+1)
            end
            local f=icon.customOutline
            if f._size~=size then
                f._size=size
                f:ClearAllPoints(); f:SetPoint("TOPLEFT",icon,"TOPLEFT",-size,size); f:SetPoint("BOTTOMRIGHT",icon,"BOTTOMRIGHT",size,-size)
                f:SetBackdrop({edgeFile=[[Interface\Buttons\WHITE8x8]],edgeSize=size})
            end
            f:SetBackdropBorderColor(c[1],c[2],c[3],c[4] or 1); f:Show()
        end
        return
    end
    if not highlight then return end

    if (highlight == 1 or highlight == 2) and db.priority and db.priority.useGlow ~= false and FP.ShowAuraGlow then
        FP:ShowAuraGlow(icon, highlight)
        return
    end

    local color
    if highlight == 1 then
        color = {1, 0.90, 0.35, 1}
    elseif highlight == 2 or highlight == 4 then
        color = {0.70, 0.20, 1, 1}
    elseif highlight == 3 then
        color = {1, 0.60, 0, 1}
    elseif highlight == 5 then
        color = {0, 0.35, 1, 1}
    end
    if color then FP:SetBorderColor(icon, color[1], color[2], color[3], color[4]) end
end

local function RenderGroup(auras, parent, records, db, key, icons)
    local slot=GetPrioritySlotDB(db,key)
    local maxIcons=math.max(1,math.min(10,math.floor(tonumber(slot.maxIcons) or (key=="bottom" and 6 or key=="right" and 2 or 1))))
    local shown=slot.enable~=false and math.min(#records,maxIcons) or 0
    local size,spacing=tonumber(slot.size) or 20,tonumber(slot.spacing) or 2
    local x,y=tonumber(slot.xOffset) or 0,tonumber(slot.yOffset) or 0
    local growth=slot.growth or (key=="left" and "LEFT" or key=="right" and "RIGHT" or "CENTER")
    local anchor=key=="left" and "RIGHT" or key=="right" and "LEFT" or "CENTER"
    local relative=key=="left" and "LEFT" or key=="right" and "RIGHT" or "TOP"
    for i=1,shown do
        local icon=icons[i]
        if not icon then icon=ConstructIcon(auras); icons[i]=icon end
        local record=records[i]
        ApplyRecordToIcon(icon,record,db,size,slot)
        ApplyPriorityHighlight(icon,record.highlight,db,record.effect)
        local dx,dy=0,0
        local step=(i-1)*(size+spacing)
        if growth=="LEFT" then dx=-step elseif growth=="RIGHT" then dx=step
        elseif growth=="UP" then dy=step elseif growth=="DOWN" then dy=-step
        else dx=(i-(shown+1)/2)*(size+spacing) end
        icon:ClearAllPoints(); icon:SetPoint(anchor,parent,relative,x+dx,y+dy); icon:Show()
    end
    for i=shown+1,#icons do icons[i]:Hide() end
    return shown
end

local function SortFriendlyAuras(a, b)
    local ap,bp = a.priority or 9,b.priority or 9
    if ap ~= bp then return ap < bp end
    local ae = a.expiration and a.expiration > 0 and a.expiration or 5000000
    local be = b.expiration and b.expiration > 0 and b.expiration or 5000000
    if ae ~= be then return ae < be end
    return (a.index or 0) < (b.index or 0)
end

local function RenderFriendlyRow(auras, parent, records, db)
    local row = db and db.row or {}
    if row.enable == false then
        HideFriendlyAuraIcons(auras)
        return 0
    end

    if #records > 1 then table.sort(records, SortFriendlyAuras) end

    local maxIcons = tonumber(row.maxIcons) or 6
    local size = tonumber(row.size) or 30
    local spacing = tonumber(row.spacing) or 2
    local shown = math.min(#records, maxIcons)
    local growth = row.growth or "CENTER"

    for i = 1, shown do
        local icon = auras.friendlyIcons[i]
        if not icon then
            icon = ConstructIcon(auras)
            auras.friendlyIcons[i] = icon
        end

        ApplyRecordToIcon(icon, records[i], db, size, row)
        ApplyPriorityHighlight(icon, nil, db, records[i].effect)
        local dx,dy = 0,0
        local step = (i-1)*(size+spacing)
        if growth=="LEFT" then dx=-step elseif growth=="RIGHT" then dx=step
        elseif growth=="UP" then dy=step elseif growth=="DOWN" then dy=-step
        else dx=(i-(shown+1)/2)*(size+spacing) end
        icon:ClearAllPoints()
        icon:SetPoint("CENTER", parent, "TOP", dx + (tonumber(row.xOffset) or 0), dy + (tonumber(row.yOffset) or 18))
        icon:Show()
    end

    for i = shown + 1, #auras.friendlyIcons do
        auras.friendlyIcons[i]:Hide()
    end

    return shown
end

function NP:Update_Auras_Friendly(frame, records, db, unitDB, unit)
    local auras = frame.Auras
    HidePriorityAuraIcons(auras)

    local parent = frame.Health or frame
    local shown = RenderFriendlyRow(auras, parent, records, db)
    if shown == 0 then
        self:Clear_Auras(frame)
        return
    end

    auras:SetWidth(1)
    auras:SetHeight(1)
    auras._fruitplatesAuraUnit = unit
    auras._fruitplatesAuraUnitType = frame.UnitType
    auras:Show()
end

function NP:Update_Auras_Priority(frame, records, db, unitDB, unit)
    local auras = frame.Auras
    HideFriendlyAuraIcons(auras)

    -- Enemy auras use the priority PvP renderer only.
    local center, left, right, other = SelectPriorityAuras(records, auras)
    local parent = frame.Health or frame
    local shown = 0
    shown = shown + RenderGroup(auras,parent,center,db,"center",auras.priorityCenterIcons)
    shown = shown + RenderGroup(auras,parent,left,db,"left",auras.priorityLeftIcons)
    shown = shown + RenderGroup(auras,parent,right,db,"right",auras.priorityRightIcons)
    shown = shown + RenderGroup(auras,parent,other,db,"bottom",auras.priorityBottomIcons)

    if shown == 0 then
        self:Clear_Auras(frame)
        return
    end

    auras:SetWidth(1)
    auras:SetHeight(1)
    auras._fruitplatesAuraUnit = unit
    auras._fruitplatesAuraUnitType = frame.UnitType
    auras:Show()
end

function NP:Update_Auras(frame, reason, eventUnit)
    if frame and frame.isTotemPlate then return end
    if not frame or not frame.Auras then return end

    if self.AuraTestEnabled and self.AuraTestFrame == frame then
        self:UpdateAuraTest()
        return
    end
    if self.FriendlyAuraTestEnabled and self.FriendlyAuraTestFrame == frame then
        self:UpdateFriendlyAuraTest()
        return
    end

    local isFriendlyAuraPlate = frame.UnitType == "FRIENDLY_PLAYER" or frame.UnitType == "FRIENDLY_PET"
    local db = isFriendlyAuraPlate and self.db and self.db.friendlyAuras or self.db and self.db.auras
    if not db or db.enable == false then
        self:Clear_Auras(frame)
        return
    end

    local unitDB = isFriendlyAuraPlate and GetFriendlyUnitDB(db, frame.UnitType) or GetUnitDB(db, frame.UnitType)
    local unit = self:GetAuraUnit(frame)
    local allowed = isFriendlyAuraPlate and FriendlyAuraAllowed(frame, unit, unitDB, db) or AuraAllowed(frame, unit, unitDB, db)
    if not unit or not allowed then
        self:Clear_Auras(frame)
        return
    end

    if eventUnit and UnitExists(eventUnit) and not UnitIsUnit(unit, eventUnit) then
        return
    end

    local auras = frame.Auras
    if auras._fruitplatesAuraUnit and not UnitIsUnit(auras._fruitplatesAuraUnit, unit) then
        self:Clear_Auras(frame)
    end
    if auras._fruitplatesAuraUnitType and auras._fruitplatesAuraUnitType ~= frame.UnitType then
        self:Clear_Auras(frame)
    end

    self:Configure_Auras(frame)
    if isFriendlyAuraPlate then
        ScanFriendlyAuras(frame, unit, db, auras.records, auras.recordPool)
        local lockout = self:GetActiveInterruptLockout(unit)
        if lockout then
            local name = GetSpellInfo(lockout.spellID) or lockout.spellName
            if IsFriendlyAuraWhitelisted(db, name, lockout.spellID)
                and not FP:IsFriendlyAuraBlacklisted(db, lockout.spellID, name) then
                for i = #auras.records, 1, -1 do
                    if auras.records[i].spellID == lockout.spellID then
                        local old = table.remove(auras.records, i)
                        ClearTable(old)
                        auras.recordPool[#auras.recordPool + 1] = old
                    end
                end
                AddLockoutRecord(auras.records, auras.recordPool, lockout)
                local record = auras.records[#auras.records]
                local rule = FP:GetFriendlyAuraRule(db, record.spellID, record.name)
                record.priority = rule and rule.priority or 9
                record.effect = rule and rule.effect or nil
            end
        end
    else
        ScanAuras(frame, unit, db, auras.records, auras.recordPool)
        AddLockoutRecord(auras.records, auras.recordPool, self:GetActiveInterruptLockout(unit))
    end

    local records = auras.records
    if #records == 0 then
        self:Clear_Auras(frame)
        return
    end

    if isFriendlyAuraPlate then
        self:Update_Auras_Friendly(frame, records, db, unitDB, unit)
    else
        self:Update_Auras_Priority(frame, records, db, unitDB, unit)
    end
end

function NP:RenderTestAuras(frame)
    if not frame or not frame.Auras then return false end

    local db = self.db and self.db.auras
    if not db or db.enable == false then return false end

    local auras = frame.Auras
    local parent = frame.Health or frame
    local baseLevel = (parent.GetFrameLevel and parent:GetFrameLevel()) or frame:GetFrameLevel() or 1

    -- Test mode bypasses unit-type checks so any visible plate can host the preview.
    -- This keeps layout tuning possible on dummies, neutral NPCs, or city plates.
    auras:SetParent(frame)
    auras:ClearAllPoints()
    auras:SetPoint("CENTER", parent, "CENTER", 0, 0)
    if auras.SetFrameLevel then auras:SetFrameLevel(baseLevel + 24) end

    BuildAuraTestRecords(auras)

    if #auras.records == 0 then return false end

    local unitDB = GetUnitDB(db, "ENEMY_PLAYER")
    self:Update_Auras_Priority(frame, auras.records, db, unitDB, "fruitplates-test")
    auras._fruitplatesTestMode = true
    auras._fruitplatesTestEnd = GetTime() + 30
    return true
end

function NP:StartAuraTest()
    if self.FriendlyAuraTestEnabled and self.StopFriendlyAuraTest then
        self:StopFriendlyAuraTest()
    end

    self.AuraTestEnabled = true
    self.AuraTestEnd = GetTime() + 30

    -- Run one normal scan first so the preview has a current plate to attach to.
    if self.ScanNameplates then self:ScanNameplates() end

    local preferred
    local fallback

    for frame in pairs(self.VisiblePlates) do
        if frame and frame.Auras then
            fallback = fallback or frame

            if UnitExists("target") and self.IsUnitPlate and self:IsUnitPlate(frame, "target") then
                preferred = frame
                break
            end

            if not preferred and UnitExists("mouseover") and self.IsUnitPlate and self:IsUnitPlate(frame, "mouseover") then
                preferred = frame
            end
        end
    end

    preferred = preferred or fallback

    if preferred then
        self.AuraTestFrame = preferred
        self:RenderTestAuras(preferred)
    end
end

function NP:StopAuraTest()
    self.AuraTestEnabled = nil
    self.AuraTestEnd = nil

    if self.AuraTestFrame then
        self:Clear_Auras(self.AuraTestFrame)
        self.AuraTestFrame = nil
    end

    for frame in pairs(self.VisiblePlates) do
        if frame and frame.Auras and frame.Auras._fruitplatesTestMode then
            self:Clear_Auras(frame)
        end
    end
end

function NP:UpdateAuraTest()
    if not self.AuraTestEnabled then return end

    if self.AuraTestEnd and GetTime() >= self.AuraTestEnd then
        self:StopAuraTest()
        return
    end

    local frame = self.AuraTestFrame
    if not frame or not frame.Auras then
        self:StartAuraTest()
        return
    end

    self:RenderTestAuras(frame)
end

function NP:RenderFriendlyTestAuras(frame)
    if not frame or not frame.Auras then return false end

    local db = self.db and self.db.friendlyAuras
    if not db or db.enable == false then return false end

    local auras = frame.Auras
    local parent = frame.Health or frame
    local baseLevel = (parent.GetFrameLevel and parent:GetFrameLevel()) or frame:GetFrameLevel() or 1

    -- Friendly test mode previews only the Friendly Buffs&Debuffs row.
    -- It bypasses token and whitelist checks so layout tuning works even without a trusted friendly unit.
    auras:SetParent(frame)
    auras:ClearAllPoints()
    auras:SetPoint("CENTER", parent, "CENTER", 0, 0)
    if auras.SetFrameLevel then auras:SetFrameLevel(baseLevel + 90) end

    BuildFriendlyAuraTestRecords(auras)

    if #auras.records == 0 then return false end

    local unitDB = GetFriendlyUnitDB(db, "FRIENDLY_PLAYER")
    self:Update_Auras_Friendly(frame, auras.records, db, unitDB, "fruitplates-friendly-test")
    auras._fruitplatesFriendlyTestMode = true
    auras._fruitplatesFriendlyTestEnd = GetTime() + 30
    return true
end

function NP:StartFriendlyAuraTest()
    if self.AuraTestEnabled and self.StopAuraTest then
        self:StopAuraTest()
    end

    self.FriendlyAuraTestEnabled = true
    self.FriendlyAuraTestEnd = GetTime() + 30

    -- Run one normal scan first so the preview has a current plate to attach to.
    if self.ScanNameplates then self:ScanNameplates() end

    local preferred
    local fallback

    for frame in pairs(self.VisiblePlates) do
        if frame and frame.Auras then
            fallback = fallback or frame

            if UnitExists("target") and self.IsUnitPlate and self:IsUnitPlate(frame, "target") then
                preferred = frame
                break
            end

            if not preferred and UnitExists("mouseover") and self.IsUnitPlate and self:IsUnitPlate(frame, "mouseover") then
                preferred = frame
            end
        end
    end

    preferred = preferred or fallback

    if preferred then
        self.FriendlyAuraTestFrame = preferred
        self:RenderFriendlyTestAuras(preferred)
    end
end

function NP:StopFriendlyAuraTest()
    self.FriendlyAuraTestEnabled = nil
    self.FriendlyAuraTestEnd = nil

    if self.FriendlyAuraTestFrame then
        self:Clear_Auras(self.FriendlyAuraTestFrame)
        self.FriendlyAuraTestFrame = nil
    end

    for frame in pairs(self.VisiblePlates) do
        if frame and frame.Auras and frame.Auras._fruitplatesFriendlyTestMode then
            self:Clear_Auras(frame)
        end
    end
end

function NP:UpdateFriendlyAuraTest()
    if not self.FriendlyAuraTestEnabled then return end

    if self.FriendlyAuraTestEnd and GetTime() >= self.FriendlyAuraTestEnd then
        self:StopFriendlyAuraTest()
        return
    end

    local frame = self.FriendlyAuraTestFrame
    if not frame or not frame.Auras then
        self:StartFriendlyAuraTest()
        return
    end

    self:RenderFriendlyTestAuras(frame)
end


function NP:RefreshAurasForUnit(eventUnit)
    if not eventUnit or not UnitExists(eventUnit) then return end

    for frame in pairs(self.VisiblePlates) do
        local unit = self:GetAuraUnit(frame)
        if unit and UnitExists(unit) and UnitIsUnit(unit, eventUnit) then
            self:Update_Auras(frame, "UNIT_AURA", eventUnit)
        end
    end
end
