local FP = _G.FruitPlates
local D = { spells = {}, specSpells = {}, specAuras = {}, profiles = {} }
FP.AbsorptionData = D

-- Season 8 Armory medians. PWSTracker coefficients and the arena modifier still need live validation.
D.profiles = {
    DISC = 3177, SHADOW = 3108, FROST = 3021, MAGE = 3000,
    HOLY = 3418, RET = 2395, PALADIN = 2900,
}
D.pvp = 0.90
D.aegisFraction = 0.20
D.aegisCap = 10000

local function Add(family, priority, visible, duration, ids, school)
    for i = 1, #ids do
        D.spells[ids[i]] = { family = family, priority = priority, visible = visible,
            duration = duration, school = school }
    end
end

-- Lower priority absorbs first; ties use application order. Unknown ranks block without a numeric estimate.
Add("PWS", 60, true, 30, {17,592,600,3747,6065,6066,10898,10899,10900,10901,25217,25218,48065,48066})
Add("ICE", 40, true, 60, {11426,13031,13032,13033,27134,33405,43038,43039})
Add("MANA", 60, true, 60, {1463,8494,8495,10191,10192,10193,27131,43019,43020})
Add("SACRED", 20, true, 6, {58597})
Add("AEGIS", 30, true, 12, {47753})
Add("SACRIFICE", 45, true, 30, {7812,19438,19440,19441,19442,19443,27273,47985,47986})
Add("STONECLAW", 60, true, 15, {55277})
Add("KEY", 60, true, 10, {71586})
Add("FIREWARD", 10, false, 30, {543,8457,8458,10223,10225,27128,27218,43010}, 4)
Add("FROSTWARD", 10, false, 30, {6143,8461,8462,10177,28609,32796,43012}, 16)
Add("SHADOWWARD", 10, false, 30, {6229,11739,11740,28610,47890,47891}, 32)
Add("AMS", 0, false, 7, {48707}, 126)
Add("AMZ", 0, false, 10, {50461,51052}, 126)
Add("SAVAGE", 5, false, 10, {62606}, 1)
Add("ASTRAL", 0, false, 6, {52179})
Add("VALANYR", 60, false, 8, {64413}) -- not in the initial visible set
Add("FELBLOSSOM", 25, false, 15, {28527})
Add("ILLUSION", 60, false, 6, {57350})
Add("GOSSAMER", 0, false, 10, {60218})
Add("HOLYPOT", 10, false, 120, {28538}, 2)
Add("SHADOWPOT", 10, false, 120, {28537,7242,53915}, 32)
Add("ARCANEPOT", 10, false, 120, {28536,53910}, 64)
Add("NATUREPOT", 10, false, 120, {28513,7254,53914}, 8)
Add("FROSTPOT", 10, false, 120, {28512,7239,53913}, 16)
Add("FIREPOT", 10, false, 120, {28511,7233,53911}, 4)
Add("OTHERABSORB", 60, false, 30, {29674,29719,29701,23506,31771,42137,26470,54808,55019,40322})

-- Spec evidence for shield estimates only. Ret uses the Preg profile.
local function Evidence(t, class, spec, strength, ids)
    for i = 1, #ids do t[ids[i]] = {class = class, spec = spec, strength = strength} end
end
local S, A = D.specSpells, D.specAuras
Evidence(S,"PRIEST","DISC",2,{53005,53006,53007,47540,47666,47750,10060,33206})
Evidence(A,"PRIEST","DISC",2,{52800,59887,59888,63944,47753})
Evidence(S,"PRIEST","SHADOW",3,{15487,34914,34916,34917,48159,48160,47585})
Evidence(A,"PRIEST","SHADOW",3,{15473,15286,47585})
Evidence(S,"PRIEST","HOLYPRIEST",3,{34861,34863,34864,34865,34866,48088,48089,47788})
Evidence(A,"PRIEST","HOLYPRIEST",3,{47788})
Evidence(S,"PALADIN","HOLY",3,{20473,20929,20930,27174,33072,48824,48825,25914,25913,25903,27175,33074,48820,48821,53563})
Evidence(A,"PALADIN","HOLY",3,{31836,53563,54149})
Evidence(S,"PALADIN","RET",3,{35395,53385,66006,20066})
Evidence(A,"PALADIN","RET",3,{20375,59578,59579})
Evidence(S,"PALADIN","RET",1,{31935,32699,32700,48826,48827})
Evidence(A,"PALADIN","RET",1,{63529})
Evidence(S,"MAGE","FROST",3,{44572,11426,13031,13032,13033,27134,33405,43038,43039})
Evidence(A,"MAGE","FROST",3,{43038,43039,74396,57761})

function D.Capacity(id, spec)
    local p, floor = D.profiles, math.floor
    if id == 48066 then
        local disc = floor((2230 + p.DISC * 1.2068) * 1.15 * 1.04 * D.pvp)
        -- The Shadow estimate uses the observed non-Disc profile, not Disc talents.
        local shadow = 4550
        if spec == "DISC" then return disc end
        if spec == "SHADOW" or spec == "HOLYPRIEST" then return shadow end
        return floor((disc + shadow) / 2)
    elseif id == 43039 then return floor((3300 + p.FROST * .8068) * 1.3)
    elseif id == 43020 then return floor(1330 + (spec == "FROST" and p.FROST or p.MAGE) * .8053)
    elseif id == 58597 then
        local sp = spec == "HOLY" and p.HOLY or spec == "RET" and p.RET or p.PALADIN
        return floor((500 + .75 * sp) * 1.2 * D.pvp)
    elseif id == 47986 then return 8365
    elseif id == 55277 then return 4340
    elseif id == 71586 then return 6400
    elseif id == 43010 or id == 43012 then return floor(1950 + p.MAGE * .8068)
    elseif id == 47891 then return floor(3300 + p.MAGE * .8068)
    elseif id == 28527 then return 1000
    elseif id == 57350 then return 1500 end
end
