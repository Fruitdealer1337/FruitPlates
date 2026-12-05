local FP = _G.FruitPlates
local groups = {center=true,left=true,right=true,bottom=true}
local source = FP.PriorityAuraData
local factory, ranks = {}, {}
local function groupOf(t)
    if source.centerTypes[t] then return "center" end
    if source.leftTypes[t] then return "left" end
    if source.rightTypes[t] then return "right" end
    if source.otherTypes[t] then return "bottom" end
end
-- Leave priority 1 for synthetic interrupts. Equal old weights stay equal.
for id, rule in pairs(source.spells) do
    local group = groupOf(rule.type)
    if group then
        local weight = (100 - (source.typePriority[rule.type] or 0))*100 + (rule.priority or 100)
        ranks[group] = ranks[group] or {}
        ranks[group][weight] = true
        factory[id] = {group=group, weight=weight, highlight=rule.highlight, onlyMine=rule.onlyMine}
    end
end
for group, weights in pairs(ranks) do
    local sorted, lookup = {}, {}
    for weight in pairs(weights) do sorted[#sorted+1] = weight end
    table.sort(sorted)
    for i, weight in ipairs(sorted) do lookup[weight] = i+1 end
    for _, rule in pairs(factory) do
        if rule.group == group then rule.priority=lookup[rule.weight]; rule.weight=nil end
    end
end
-- Apply the stock profile's spell edits once, not as saved user overrides.
for id, changes in pairs(source.factoryOverrides or {}) do
    local rule = factory[id] or {group="bottom", priority=50}
    for key, value in pairs(changes) do
        rule[key] = type(value)=="table" and FP:CopyTable(value) or value
    end
    factory[id] = rule
end
FP.AuraFactory = factory
local function database()
    local db = FP.db.nameplates.auras
    db.manager = db.manager or {}
    db.manager.overrides = db.manager.overrides or {}
    return db.manager, db
end
function FP:CompileAuraRules()
    local manager = database()
    local result = {}
    local removed = type(manager.removed) == "table" and manager.removed or {}
    for id, rule in pairs(factory) do
        if not removed[id] then result[id] = self:CopyTable(rule) end
    end
    for id, rule in pairs(manager.overrides) do
        if type(id)=="number" and type(rule)=="table" and (not removed[id] or rule.group=="blacklist") then
            local dest = result[id] or {group="bottom", priority=50}
            local group = rule.group
            if group == nil then group = dest.group end
            if groups[group] or group == "blacklist" or group == "hidden" then
                for key, value in pairs(rule) do
                    dest[key] = type(value) == "table" and self:CopyTable(value) or value
                end
                dest.priority = math.max(1, math.min(100, math.floor(tonumber(dest.priority) or 50)))
                result[id] = dest
            end
        end
    end
    self.AuraRules = result
end
function FP:EditAuraRules(ids, changes)
    local manager, db = database()
    for _, id in ipairs(ids) do
        local override = manager.overrides[id]
        if type(override) ~= "table" then override = {} end
        manager.overrides[id]=override
        local current = self.AuraRules and self.AuraRules[id]
        if changes.group=="blacklist" then
            if current and groups[current.group] then override.previousGroup=current.group end
            if db.blacklist.nameExceptions then db.blacklist.nameExceptions[id]=nil end
        end
        for k,v in pairs(changes) do override[k]=type(v)=="table" and self:CopyTable(v) or v end
        if changes.group and changes.group~="blacklist" then
            db.blacklist.spells[id]=false
            if groups[changes.group] and type(manager.removed)=="table" then manager.removed[id]=nil end
        end
    end
    self:CompileAuraRules()
end
-- Keep deleted factory assignments absent until explicitly added or reset.
function FP:RemoveAuraRules(ids)
    local manager = database()
    if type(manager.removed) ~= "table" then manager.removed = {} end
    for _, id in ipairs(ids) do
        manager.overrides[id] = nil
        manager.removed[id] = factory[id] and true or nil
    end
    self:CompileAuraRules()
end
function FP:ResetAuraRules(ids)
    local manager = database()
    for _, id in ipairs(ids) do
        manager.overrides[id]=nil
        if type(manager.removed)=="table" then manager.removed[id]=nil end
    end
    self:CompileAuraRules()
end
function FP:GetAuraManagerDB() return database() end

-- A name blocks every rank unless that exact ID was explicitly unblocked.
-- Older profiles also store false ID flags for ordinary group edits.
function FP:IsEnemyAuraBlacklisted(db, id, name)
    local black = db and db.blacklist
    if not black then return false end
    if id and black.spells and black.spells[id] then return true end
    if not name or not black.names then return false end
    local key = string.lower(name)
    return black.names[key] and (not black.nameExceptions or black.nameExceptions[id] ~= key) or false
end

-- The friendly blacklist overrides both ID and legacy name whitelist entries.
function FP:IsFriendlyAuraBlacklisted(db, id, name)
    local black = db and db.blacklist
    if not black then return false end
    return (id and black.spells and black.spells[id]) or (name and black.names and black.names[string.lower(name)]) or false
end

function FP:SetFriendlyAuraBlocked(ids, nameRule, blocked)
    local d = self.db.nameplates.friendlyAuras
    d.blacklist = d.blacklist or {spells={},names={}}
    local b = d.blacklist
    b.spells = b.spells or {}; b.names = b.names or {}
    for _,id in ipairs(ids) do b.spells[id] = blocked and true or nil end
    if nameRule then b.names[string.lower(nameRule)] = blocked and true or nil end
end

-- Numeric rules take precedence; legacy name whitelist entries remain valid.
function FP:GetFriendlyAuraRule(db, id, name)
    local rules = db and db.rules
    if not rules then return end
    return (id and rules[id]) or (name and rules[string.lower(name)])
end

function FP:EditFriendlyAuraRules(ids, nameRule, changes)
    local d = self.db.nameplates.friendlyAuras
    d.rules = d.rules or {}
    local function edit(key)
        local r = d.rules[key]
        if not r then
            local name = type(key)=="number" and GetSpellInfo(key)
            local inherited = name and d.rules[string.lower(name)]
            r = inherited and self:CopyTable(inherited) or {}
            d.rules[key] = r
        end
        for k,v in pairs(changes) do r[k] = type(v)=="table" and self:CopyTable(v) or v end
    end
    for _,id in ipairs(ids) do edit(id) end
    if nameRule then edit(nameRule) end
end

function FP:UnblockAuraRules(ids)
    local manager, db = database()
    for _,id in ipairs(ids) do
        local black = db.blacklist
        black.spells[id] = false
        local name = GetSpellInfo(id)
        local key = name and string.lower(name)
        if key and black.names[key] then
            black.nameExceptions = black.nameExceptions or {}
            black.nameExceptions[id] = key
        elseif black.nameExceptions then
            black.nameExceptions[id] = nil
        end
        local override=manager.overrides[id]
        if type(override)=="table" and override.group=="blacklist" then
            if override.previousGroup then override.group=override.previousGroup; override.previousGroup=nil
            else manager.overrides[id]=nil end
        end
    end
    self:CompileAuraRules()
end
