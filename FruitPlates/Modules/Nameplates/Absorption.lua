local FP = _G.FruitPlates
local NP = FP:GetModule("NamePlates")
local D = FP.AbsorptionData
local A = {}
FP.Absorption = A
local eventFrame = CreateFrame("Frame")
local driver = CreateFrame("Frame")
driver:Hide()
local units, states, specs, pending = {}, {}, {}, {}
local now, floor, min, max = GetTime, math.floor, math.min, math.max
local band = bit.band
local serial = 0
-- Allow overlapping CLEU events to settle. Single known shields update immediately.
local SETTLE, GRACE, HEAL_WINDOW = .20, .20, 1.0
local debugEnabled = false
local active = false

local function Log(...)
    if debugEnabled then FP:Print("[absorb]", ...) end
end
local function State(guid)
    local s = states[guid]
    if not s then s = {records = {}, retired = {}, heals = {}}; states[guid] = s end
    return s
end
local function Spec(guid)
    return specs[guid] and specs[guid].spec
end
local function Changed(s)
    s.total = nil
end
local function Reprice(guid)
    for _, s in pairs(states) do
        for _, r in pairs(s.records) do
            if r.caster == guid and r.capacity and (r.family == "PWS" or r.family == "SACRED" or r.family == "MANA") then
                local capacity = D.Capacity(r.id, Spec(guid))
                if capacity and capacity ~= r.capacity then
                    r.capacity = capacity
                    r.remaining = max(0, capacity - r.spent)
                    Changed(s)
                    Log("spec adjustment", r.id, capacity, "remaining", r.remaining)
                end
            end
        end
    end
end
local function Detect(guid, evidence)
    local u = units[guid]
    if not u or not evidence or u.class ~= evidence.class then return end
    local old = specs[guid]
    if old and (old.spec == evidence.spec or old.strength >= evidence.strength) then
        if old.spec == evidence.spec and evidence.strength > old.strength then old.strength = evidence.strength end
        return
    end
    -- Keep private strength data; never mutate the shared evidence table.
    specs[guid] = {spec = evidence.spec, strength = evidence.strength}
    Log("spec", u.unit, evidence.spec)
    Reprice(guid)
end
local function Prune(s, t)
    for i = #s.retired, 1, -1 do
        if t - s.retired[i].removed > GRACE then table.remove(s.retired, i) end
    end
    for i = #s.heals, 1, -1 do
        if t - s.heals[i].at > HEAL_WINDOW then table.remove(s.heals, i) end
    end
end
local function Remove(s, family, id, caster, keep)
    local r = s.records[family]
    if not r or (id and r.id ~= id) or (caster and r.source and r.source ~= caster) then return end
    s.records[family] = nil
    if keep then
        r.removed = now()
        -- A damage event already observed just before the removal can be the
        -- breaking hit. Do not feed this tombstone to another later hit.
        if r.lastHit and r.removed - r.lastHit <= GRACE then r.retiredUsed = true end
        s.retired[#s.retired+1] = r
    end
    Changed(s)
    Log("remove", r.id, "remaining", r.remaining or "unknown")
end
local function NewRecord(s, id, source, caster, capacity, t)
    local def = D.spells[id]
    serial = serial + 1
    local r = {id = id, family = def.family, def = def, source = source, caster = caster,
        at = t, order = serial, expires = t + def.duration, capacity = capacity,
        remaining = capacity, spent = 0}
    s.records[def.family] = r
    Changed(s)
    return r
end
local function Matches(r, school)
    return not r.def.school or not school or band(r.def.school, school) ~= 0
end
local function Sort(a,b)
    if a.def.priority ~= b.def.priority then return a.def.priority < b.def.priority end
    return a.order < b.order
end
local function Candidates(s, school, t)
    Prune(s,t)
    local out = {}
    for _, r in pairs(s.records) do
        if r.expires >= t and Matches(r, school) then out[#out+1] = r end
    end
    for i = 1, #s.retired do
        local r = s.retired[i]
        if not r.retiredUsed and not r.dispelled and (r.remaining == nil or r.remaining > 0) and Matches(r, school) then
            out[#out+1] = r
            r.retiredUsed = true
        end
    end
    if #out > 1 then table.sort(out, Sort) end
    return out
end
local function Consume(s, list, amount)
    -- An unknown or depleted-but-still-active preceding shield is a blocker.
    -- Never subtract the same unassignable damage from every visible shield.
    for i = 1, #list do
        if amount <= 0 then break end
        local r = list[i]
        if not r.dispelled then
            if r.remaining == nil or (r.remaining <= 0 and not r.removed) then
                -- If an unknown preceding shield could take the hit, remaining
                -- downstream capacities cannot be determined. Withhold them.
                r.waitHeal = nil
                for j = i+1, #list do
                    local q = list[j]
                    if q.remaining ~= nil then q.remaining = nil; q.capacity = nil end
                    q.waitHeal = nil
                end
                Log("unassignable overlap", r.id, amount)
                break
            end
            local consumed = min(amount, r.remaining)
            r.remaining = r.remaining - consumed
            r.spent = r.spent + consumed
            amount = amount - consumed
            Log("hit", r.id, consumed, "left", r.remaining)
        end
    end
    Changed(s)
end
local function Flush(forceState)
    local t = now()
    -- FIFO: preserve damage ordering even when several events share a timestamp.
    local i = 1
    while i <= #pending do
        local hit = pending[i]
        if (forceState and hit.state == forceState) or (not forceState and t - hit.at >= SETTLE) then
            table.remove(pending, i)
            Consume(hit.state, hit.list, hit.amount)
        else i = i + 1 end
    end
    if #pending == 0 then driver:Hide() end
end
local function Damage(s, amount, school)
    local t = now()
    local list = Candidates(s,school,t)
    if #list == 0 then return end
    for i=1,#list do list[i].lastHit=t end
    if type(amount) ~= "number" or amount <= 0 then
        -- Some fully absorbed misses omit the numeric amount. Do not invent it.
        Flush(s)
        for i = 1, #list do list[i].remaining = nil; list[i].capacity = nil; list[i].waitHeal = nil end
        Changed(s)
        Log("ABSORB without amount")
        return
    end
    if #list > 1 then
        pending[#pending+1] = {state=s, list=list, amount=amount, at=t}
        driver:Show()
    else
        -- Earlier overlapping hits must settle before a later unambiguous hit.
        Flush(s)
        Consume(s,list,amount)
    end
end
local function PopHeal(s, caster, t)
    Prune(s,t)
    for i = 1, #s.heals do
        local h = s.heals[i]
        if h.caster == caster then table.remove(s.heals,i); return h.amount end
    end
end
local function Apply(guid, id, source, refresh)
    local s, t = State(guid), now()
    local def = D.spells[id]
    Prune(s,t)
    local caster = source
    if id == 58597 and s.sacredCaster then caster = s.sacredCaster end
    local old = s.records[def.family]
    if def.family == "AEGIS" then
        -- Aegis adds a charge, rather than resetting to a full fixed shield.
        -- Flush preceding damage before copying the remaining value into a new stack.
        Flush(s)
        local charge = PopHeal(s,source,t)
        local base = refresh and old and old.remaining or nil
        if not refresh then base = 0 end
        local capacity = charge and base and min(D.aegisCap,base+charge) or nil
        local r = NewRecord(s,id,source,caster,capacity,t)
        if not charge then r.waitHeal = t; r.aegisBase = base end
        Log("aegis", capacity or "unknown")
        return
    end
    -- A refresh is a new application; queued hits retain the old record object.
    local capacity = D.Capacity(id,Spec(caster))
    NewRecord(s,id,source,caster,capacity,t)
    Log(refresh and "refresh" or "apply", id, units[guid] and units[guid].unit or guid, capacity or "unknown", Spec(caster) or "fallback")
end
local function Heal(guid, source, amount)
    if not units[source] or units[source].class ~= "PRIEST" or type(amount) ~= "number" or amount <= 0 then return end
    local s, t = State(guid), now()
    Prune(s,t)
    local charge = floor(amount * D.aegisFraction)
    local r = s.records.AEGIS
    if r and r.source == source and r.waitHeal and t-r.waitHeal <= HEAL_WINDOW then
        if r.aegisBase ~= nil then
            r.capacity = min(D.aegisCap,r.aegisBase+charge)
            r.remaining = max(0,r.capacity-r.spent)
        end
        r.waitHeal, r.aegisBase = nil,nil
        Changed(s)
    else
        s.heals[#s.heals+1] = {caster=source, amount=charge, at=t}
    end
end
local function Scan(unit, guid)
    if not guid or not units[guid] then return end
    local s, t = State(guid), now()
    local seen, complete, sacredSeen = {}, true, false
    for i = 1,40 do
        local name, _, _, _, _, _, expires, casterUnit, _, _, id = UnitBuff(unit,i)
        if not name then break end
        if not id then complete = false end
        local source = casterUnit and UnitGUID(casterUnit) or nil
        if source and D.specAuras[id] then Detect(source,D.specAuras[id]) end
        if id == 53601 then sacredSeen=true; if source then s.sacredCaster=source end end
        local def = id and D.spells[id]
        if def then
            seen[def.family] = true
            local r = s.records[def.family]
            if r and (r.id ~= id or (source and r.source and source~=r.source and def.family~="SACRED" and def.family~="AEGIS")) and t-r.at>GRACE then
                Remove(s,def.family,nil,nil,false)
                r=nil
            end
            if not r then
                -- Auras observed without their application event may be partly spent.
                r = NewRecord(s,id,source,source,nil,t)
            end
            if r.id == id and (not source or not r.source or source == r.source) then
                if type(expires)=="number" and expires > t and r.expires~=expires then r.expires=expires; Changed(s) end
            end
        end
    end
    if complete then
        if not sacredSeen then s.sacredCaster=nil end
        for family,r in pairs(s.records) do
            if not seen[family] and t-r.at > GRACE then Remove(s,family,nil,nil,true) end
        end
    end
    Prune(s,t)
end
local function AddUnit(unit, fresh, enemy)
    if not UnitExists(unit) or not UnitIsPlayer(unit) then return end
    local guid = UnitGUID(unit)
    if not guid then return end
    local _, class = UnitClass(unit)
    fresh[guid] = {unit=unit, class=class, maxHP=UnitHealthMax(unit), enemy=enemy == true}
end
local function Roster()
    local fresh = {}
    AddUnit("player",fresh)
    for i=1,5 do AddUnit("arena"..i,fresh,true) end
    for i=1,4 do AddUnit("party"..i,fresh) end
    if GetNumRaidMembers() > 0 then for i=1,min(5,GetNumRaidMembers()) do AddUnit("raid"..i,fresh) end end
    units = fresh
    for guid in pairs(states) do if not units[guid] then states[guid]=nil; specs[guid]=nil end end
    for i=#pending,1,-1 do
        local found=false
        for _,s in pairs(states) do if s==pending[i].state then found=true; break end end
        if not found then table.remove(pending,i) end
    end
    if #pending==0 then driver:Hide() end
    for guid,u in pairs(units) do Scan(u.unit,guid) end
end
local function CombatLog(timestamp,event,source,sourceName,sourceFlags,dest,destName,destFlags,...)
    local id = ...
    if units[source] then
        if event=="SPELL_CAST_SUCCESS" or event=="SPELL_CAST_START" or event=="SPELL_HEAL" or event=="SPELL_DAMAGE" or event=="SPELL_PERIODIC_DAMAGE" or event=="SPELL_MISSED" then
            Detect(source,D.specSpells[id])
        elseif event=="SPELL_AURA_APPLIED" or event=="SPELL_AURA_REFRESH" then
            Detect(source,D.specAuras[id])
        end
    end
    if not units[dest] then return end
    local s=states[dest]
    if event=="SPELL_AURA_APPLIED" or event=="SPELL_AURA_REFRESH" then
        if id==53601 then State(dest).sacredCaster=source end
        if D.spells[id] then Apply(dest,id,source,event=="SPELL_AURA_REFRESH") end
        return
    end
    if event=="SPELL_HEAL" or event=="SPELL_PERIODIC_HEAL" then
        local _,_,_,amount,_,_,critical=...
        if critical and critical~=0 then Heal(dest,source,amount) end
        return
    end
    if not s then return end
    if event=="SPELL_AURA_REMOVED" or event=="SPELL_AURA_BROKEN" or event=="SPELL_AURA_BROKEN_SPELL" then
        if id==53601 and (not source or s.sacredCaster==source) then s.sacredCaster=nil end
        if D.spells[id] then
            local caster = event == "SPELL_AURA_REMOVED" and source or nil
            Remove(s,D.spells[id].family,id,caster,true)
        end
        return
    end
    if event=="SPELL_DISPEL" or event=="SPELL_STOLEN" then
        local removedID=select(4,...)
        local def=D.spells[removedID]
        if def then
            Flush(s)
            local r=s.records[def.family]
            if r and r.id==removedID then r.dispelled=true; Remove(s,def.family,removedID,nil,false) end
            for i=1,#s.retired do if s.retired[i].id==removedID then s.retired[i].dispelled=true end end
        end
        return
    end
    if event=="UNIT_DIED" or event=="UNIT_DESTROYED" then
        for i=#pending,1,-1 do if pending[i].state==s then table.remove(pending,i) end end
        if #pending==0 then driver:Hide() end
        states[dest]=nil; return
    end
    local amount,school,absorbedMiss
    if event=="SWING_DAMAGE" then amount,school=select(6,...),select(3,...)
    elseif event=="SPELL_DAMAGE" or event=="SPELL_PERIODIC_DAMAGE" or event=="RANGE_DAMAGE" or event=="DAMAGE_SHIELD" or event=="DAMAGE_SPLIT" then
        amount,school=select(9,...),select(6,...)
        if type(school)~="number" then school=select(3,...) end
    elseif event=="ENVIRONMENTAL_DAMAGE" then amount,school=select(7,...),select(4,...)
    elseif event=="SWING_MISSED" then
        if id=="ABSORB" then absorbedMiss=true; amount,school=select(2,...),1 end
    elseif event=="SPELL_MISSED" or event=="SPELL_PERIODIC_MISSED" or event=="RANGE_MISSED" or event=="DAMAGE_SHIELD_MISSED" then
        if select(4,...)=="ABSORB" then absorbedMiss=true; amount,school=select(5,...),select(3,...) end
    end
    if absorbedMiss or (type(amount)=="number" and amount>0) then Damage(s,amount,school) end
end

function A:Get(guid)
    local u,s=units[guid],states[guid]
    if not active or not u or not s then return end
    -- The state set is tiny; expiration is checked even when an aura removal
    -- event was missed. No extra unit or nameplate scan is required.
    local t=now()
    if s.total==nil or (s.nextExpiry and t>=s.nextExpiry) then
        local total, expiry=0,nil
        for _,r in pairs(s.records) do
            if r.def.visible and r.remaining and r.expires>t then
                total=total+r.remaining
                if not expiry or r.expires<expiry then expiry=r.expires end
            end
        end
        s.total,s.nextExpiry=total,expiry
    end
    return s.total,u.maxHP,u
end
function A:IsActive() return active end
function A:Debug()
    debugEnabled=not debugEnabled
    FP:Print("absorption debug",debugEnabled and "enabled" or "disabled",active and "(arena active)" or "(inactive)")
    for guid,u in pairs(units) do
        local total=self:Get(guid)
        FP:Print(u.unit,Spec(guid) or "unknown spec","estimated absorb",total or 0)
        local s=states[guid]
        if s then for _,r in pairs(s.records) do FP:Print("  ",r.id,r.remaining or "unknown","/",r.capacity or "unknown",r.def.visible and "visible" or "internal") end end
    end
end
local function Reset()
    units,states,specs,pending={},{},{},{}
    driver:Hide(); serial=0
    if NP.HideAllAbsorption then NP:HideAllAbsorption() end
end
local events={"COMBAT_LOG_EVENT_UNFILTERED","UNIT_AURA","UNIT_MAXHEALTH","ARENA_OPPONENT_UPDATE","PARTY_MEMBERS_CHANGED","RAID_ROSTER_UPDATE"}
function NP:RefreshAbsorption(reset)
    local db=FP.db and FP.db.nameplates
    local cfg=db and db.absorption
    local inside,kind=IsInInstance()
    local enabled=cfg and db.enable~=false and inside and kind=="arena" and (cfg.enemy.enable or cfg.friendly.enable)
    if not enabled then
        if active then eventFrame:UnregisterAllEvents(); active=false; self.AbsorptionActive=nil; Reset() end
        return
    end
    if reset then Reset() end
    if not active then
        active=true
        self.AbsorptionActive=true
        for i=1,#events do eventFrame:RegisterEvent(events[i]) end
        Roster()
    elseif reset then Roster() end
end

eventFrame:SetScript("OnEvent",function(_,event,...)
    if not active then return end
    if event=="COMBAT_LOG_EVENT_UNFILTERED" then CombatLog(...)
    elseif event=="UNIT_AURA" or event=="UNIT_MAXHEALTH" then
        local unit=...
        local guid=unit and UnitGUID(unit)
        if guid and units[guid] then
            if event=="UNIT_AURA" then Scan(unit,guid) else units[guid].maxHP=UnitHealthMax(unit) end
        end
    else Roster() end
end)
driver:SetScript("OnUpdate",function() Flush() end)
FP:RegisterEvent("ADDON_LOADED",function(_,name) if name==FP.name then NP:RefreshAbsorption(true) end end)
FP:RegisterEvent("PLAYER_ENTERING_WORLD",function() NP:RefreshAbsorption(true) end)
FP:RegisterEvent("ZONE_CHANGED_NEW_AREA",function() NP:RefreshAbsorption() end)
