local FP = _G.FruitPlates
local Config = FP.Config
local M = {}
FP.AuraManager = M
local WHITE = [[Interface\Buttons\WHITE8x8]]
local QUESTION = [[Interface\Icons\INV_Misc_QuestionMark]]
local names = {center="Center",left="Left",right="Right",bottom="Bottom",blacklist="Blacklist",hidden="Hidden",friendly="Friendly",friendlyBlacklist="Friendly Blacklist"}
local groups = {"center","left","right","bottom","blacklist"}
local function db() local _, d=FP:GetAuraManagerDB(); return d end
local function friendlyDB() return Config:EnsureFriendlyAurasDB() end
local function isFriendlyGroup(g) return g=="friendly" or g=="friendlyBlacklist" end
local function isBlacklistGroup(g) return g=="blacklist" or g=="friendlyBlacklist" end
local function layoutDB() return M.group=="friendly" and friendlyDB().row or Config:GetAuraPrioritySlotDB(M.group) end
local function activeDB() return M.group=="friendly" and friendlyDB() or db() end
local function text(p,v,size,green)
    local t=p:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    local font,_,flags=t:GetFont(); t:SetFont(font,size or 11,flags)
    t:SetText(v or ""); t:SetJustifyH("LEFT")
    if green then t:SetTextColor(.2,.95,.65) end
    return t
end
local function panel(p)
    local f=CreateFrame("Frame",nil,p)
    f:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1,insets={left=1,right=1,top=1,bottom=1}})
    f:SetBackdropColor(.045,.045,.045,.98); f:SetBackdropBorderColor(.23,.23,.23,1)
    return f
end
local function paintButton(b, hover)
    if b._fpSelected then
        b:SetBackdropColor(.10,.28,.22,.95); b:SetBackdropBorderColor(.20,.55,.42,1)
    elseif hover then
        b:SetBackdropColor(.12,.12,.12,1); b:SetBackdropBorderColor(.20,.95,.65,.85)
    else
        b:SetBackdropColor(.075,.075,.075,1); b:SetBackdropBorderColor(.23,.23,.23,1)
    end
end
local function buttonEnter(self) paintButton(self,true) end
local function buttonLeave(self) paintButton(self,false) end

function M:StyleButton(b)
    if not b._fpAuraStyled then
        b:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1,insets={left=1,right=1,top=1,bottom=1}})
        local label=text(b,"",11); label:SetPoint("CENTER",b,"CENTER"); label:SetJustifyH("CENTER")
        b:SetFontString(label)
        b:SetNormalFontObject(GameFontHighlightSmall); b:SetDisabledFontObject(GameFontDisableSmall)
        b._fpAuraStyled=true
    end
    b._fpSelected=false
    b:SetScript("OnEnter",buttonEnter)
    b:SetScript("OnLeave",buttonLeave)
    paintButton(b,false)
end
local function button(p,v,w,h,fn)
    local b=CreateFrame("Button",nil,p)
    M:StyleButton(b)
    b:SetWidth(w); b:SetHeight(h or 22); b:SetText(v); b:SetScript("OnClick",fn); return b
end
local function edit(p,w)
    local e=CreateFrame("EditBox",nil,p)
    e:SetBackdrop({bgFile=WHITE,edgeFile=WHITE,edgeSize=1,insets={left=1,right=1,top=1,bottom=1}})
    e:SetBackdropColor(.075,.075,.075,1); e:SetBackdropBorderColor(.32,.32,.32,1)
    e:SetFontObject(GameFontHighlightSmall); e:SetTextInsets(7,7,0,0)
    e:SetWidth(w); e:SetHeight(24); e:SetAutoFocus(false); e:SetJustifyH("LEFT"); e:EnableMouse(true)
    e:SetScript("OnEditFocusGained",function(self) M:CloseMenu(); self:SetBackdropBorderColor(.20,.95,.65,.9) end)
    e:SetScript("OnEditFocusLost",function(self) self:SetBackdropBorderColor(.32,.32,.32,1) end)
    e:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    return e
end
local function point(f,p,x,y) f:SetPoint("TOPLEFT",p,"TOPLEFT",x,y) end
local function validSpellID(id)
    return id > 0 and id <= 2147483647 and id == math.floor(id)
end
local function spell(id)
    local n,r,i=GetSpellInfo(id); return n or ("Spell "..id),r or "",i or QUESTION
end
local function priorityLabel(value)
    value=tonumber(value) or 50
    if value<=3 then return "MAX" end
    if value<=8 then return "High" end
    if value<=15 then return "Medium" end
    return "Low"
end
local function effectSize(value)
    return math.max(.1,math.min(2.5,math.floor((tonumber(value) or 1)*10+.5)/10))
end
local function effectKey(e)
    if not e then return "" end
    local c=e.color or {}; return table.concat({e.kind or "none",e.size or 1,c[1] or 1,c[2] or 1,c[3] or 1},":")
end
local function oldEffect(r)
    local h=r.highlight
    local d=db().priority
    if h==1 or h==2 then
        if d.useGlow~=false then return {kind="glow",size=d.glowScale or 1,color=h==1 and {1,.9,.5} or {.35,.2,.75}} end
    end
    local c=h==1 and {1,.9,.35} or (h==2 or h==4) and {.7,.2,1} or h==3 and {1,.6,0} or h==5 and {0,.35,1}
    return {kind=c and "outline" or "none",size=1,color=c or {1,1,1}}
end
function M:Entries()
    local out, buckets={},{}
    local d=db(); local black=d.blacklist
    local query=string.lower(self.search:GetText() or "")
    local numeric=tonumber(query)
    if numeric and not validSpellID(numeric) then return out end
    local function include(id,name)
        if numeric then return id==numeric end
        return query=="" or string.find(string.lower(name),query,1,true)
    end
    local function add(id,r,g,n,icon)
        if not include(id,n) then return end
        local key=n.."\001"..g
        local e=buckets[key]
        if not e then
            e={name=n,icon=icon,ids={},rule=r,rules={},representative=id}; buckets[key]=e; out[#out+1]=e
        else
            if priorityLabel(e.rule.priority)~=priorityLabel(r.priority) then e.mixedPriority=true end
            local oldKey=e.rule.effect and effectKey(e.rule.effect) or tostring(e.rule.highlight)
            local newKey=r.effect and effectKey(r.effect) or tostring(r.highlight)
            if oldKey~=newKey then e.mixedEffect=true end
            if r.priority<e.rule.priority or (r.priority==e.rule.priority and id<e.representative) then e.rule=r; e.representative=id; e.icon=icon end
        end
        e.ids[#e.ids+1]=id; e.rules[id]=r
    end
    if isFriendlyGroup(self.group) then
        local d=friendlyDB(); local blocked=self.group=="friendlyBlacklist"
        local whitelist=blocked and d.blacklist or d.whitelist
        for id,enabled in pairs(whitelist.spells) do
            if enabled and type(id)=="number" and (not numeric or numeric==id) then
                local n,_,icon=spell(id)
                if blocked or not FP:IsFriendlyAuraBlacklisted(d,id,n) then
                    local r=not blocked and FP:GetFriendlyAuraRule(d,id,n) or {}
                    add(id,{priority=r.priority or 9,effect=r.effect},self.group,n,icon)
                end
            end
        end
        for name,enabled in pairs(whitelist.names) do
            if enabled and not numeric and include(nil,name) and (blocked or not FP:IsFriendlyAuraBlacklisted(d,nil,name)) then
                local match
                for _,e in ipairs(out) do if string.lower(e.name)==name then match=e; break end end
                local r=not blocked and FP:GetFriendlyAuraRule(d,nil,name) or {}
                local rule={priority=r.priority or 9,effect=r.effect}
                if match then
                    match.nameRule=name
                    if priorityLabel(match.rule.priority)~=priorityLabel(rule.priority) then match.mixedPriority=true end
                    if effectKey(match.rule.effect)~=effectKey(rule.effect) then match.mixedEffect=true end
                else
                    out[#out+1]={name=name,icon=QUESTION,ids={},nameRule=name,rule=rule}
                end
            end
        end
    else
        local function addRule(id, rule)
            if self.group ~= "blacklist" and rule.group ~= self.group then return end
            local name, _, icon = spell(id)
            local group = FP:IsEnemyAuraBlacklisted(d,id,name) and "blacklist" or rule.group
            if group == self.group then add(id,rule,group,name,icon) end
        end
        if numeric then
            local rule = FP.AuraRules[numeric]
            if rule then addRule(numeric,rule) end
        else
            for id,rule in pairs(FP.AuraRules) do addRule(id,rule) end
        end
        if self.group == "blacklist" then
            local function addBlocked(id, name, icon)
                add(id,{priority=50,group="blacklist"},"blacklist",name,icon)
            end
            if numeric then
                if not FP.AuraRules[numeric] then
                    local name, _, icon = spell(numeric)
                    if FP:IsEnemyAuraBlacklisted(d,numeric,name) then addBlocked(numeric,name,icon) end
                end
            else
                for id,active in pairs(black.spells) do
                    if active and type(id)=="number" and not FP.AuraRules[id] then
                        local name, _, icon = spell(id)
                        addBlocked(id,name,icon)
                    end
                end
                for name,active in pairs(black.names) do
                    if active and include(nil,name) then
                        local match
                        for _,entry in ipairs(out) do
                            if string.lower(entry.name)==name then match=entry; break end
                        end
                        if match then match.nameRule=name
                        else out[#out+1]={name=name,icon=QUESTION,ids={},nameRule=name,rule={priority=50,group="blacklist"}} end
                    end
                end
            end
        end
    end
    for _,e in ipairs(out) do table.sort(e.ids) end
    table.sort(out,function(a,b) if a.rule.priority~=b.rule.priority then return a.rule.priority<b.rule.priority end; if a.name~=b.name then return a.name<b.name end; return (a.ids[1] or 0)<(b.ids[1] or 0) end)
    return out
end
function M:RefreshAuras()
    self:CloseMenu()
    local np=FP:GetModule("NamePlates")
    if np and np.VisiblePlates then
        for frame in pairs(np.VisiblePlates) do
            local friendly=frame.UnitType=="FRIENDLY_PLAYER" or frame.UnitType=="FRIENDLY_PET"
            if frame.Auras and friendly==isFriendlyGroup(self.group) then np:Update_Auras(frame,"aura-settings") end
        end
    end
    Config:UpdatePreview()
end
function M:Changed(ids,change,nameRule)
    if self.group=="friendly" then FP:EditFriendlyAuraRules(ids,nameRule,change)
    else FP:EditAuraRules(ids,change) end
    Config.auraPreviewSpell=ids[1] or (self.group=="friendly" and nameRule) or nil
    self:RefreshAuras(); self:Refresh()
end
-- Own the popup and its lifetime. Native dropdown lists can outlive their owner.
function M:CloseMenu()
    if self.menu then self.menu:Hide(); self.menu:SetScript("OnUpdate",nil) end
    self.menuAnchor=nil; self.menuChoose=nil
end
function M:Menu(anchor, choices, choose, owner)
    if not self.menu then
        local f=panel(UIParent); self.menu=f
        f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetClampedToScreen(true); f:EnableMouse(true); f:Hide()
    end
    local same=self.menuAnchor==anchor and self.menu:IsShown()
    self:CloseMenu()
    if same then return end
    CloseDropDownMenus()
    local f=self.menu
    self.menuAnchor,self.menuChoose=anchor,choose
    f:ClearAllPoints(); f:SetPoint("TOPLEFT",anchor,"BOTTOMLEFT",0,-2)
    f:SetWidth(math.max(112,anchor:GetWidth())); f:SetHeight(#choices*23+6)
    f.rows=f.rows or {}
    for i,v in ipairs(choices) do
        local b=f.rows[i]
        if not b then
            b=button(f,"",100,22,function(self)
                local callback,value=M.menuChoose,self.value
                M:CloseMenu()
                if callback then callback(value) end
            end)
            point(b,f,3,-3-(i-1)*23); f.rows[i]=b
        end
        b:SetWidth(f:GetWidth()-6); b.value=v.value; b:SetText(v.label); b:Show()
    end
    for i=#choices+1,#f.rows do f.rows[i]:Hide(); f.rows[i].value=nil end
    f:Show(); if f.Raise then f:Raise() end
    owner=owner or self.window
    local wasDown=IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")
    f:SetScript("OnUpdate",function()
        if not owner or not owner:IsVisible() or not anchor:IsVisible() then M:CloseMenu(); return end
        local down=IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton")
        if down and not wasDown and not MouseIsOver(f) and not MouseIsOver(anchor) then M:CloseMenu(); return end
        wasDown=down
    end)
end
local priorities={{label="Low",value=16},{label="Medium",value=9},{label="High",value=4},{label="MAX",value=2}}
local groupChoices={}
for _,g in ipairs(groups) do groupChoices[#groupChoices+1]={label=names[g],value=g} end
local effectChoices={{label="None",value="none"},{label="Outline",value="outline"},{label="Glow",value="glow"}}
function M:OpenEffect(entry)
    self:CloseMenu(); self.addWindow:Hide()
    self.effectEntry=entry
    Config.auraPreviewSpell=entry.ids and entry.ids[1] or (self.group=="friendly" and entry.nameRule) or nil
    Config:UpdatePreview()
    local e=entry.rule.effect or oldEffect(entry.rule)
    self.effectValue=FP:CopyTable(e)
    self.effectWindow.title:SetText(entry.name.." - "..e.kind)
    local size=self.effectWindow.size
    size.sync=true; size:SetValue(effectSize(e.size)); size.sync=nil
    self.effectWindow.sizeLabel:SetText(string.format("Size: %.1f",size:GetValue()))
    self.effectWindow.swatch:SetTexture(unpack(e.color or {1,1,1}))
    self.effectWindow:Show()
end
function M:ApplyEffect()
    if not self.effectEntry or not self.effectValue then return end
    if self.effectEntry.auto then
        db().manager.autoEffect=FP:CopyTable(self.effectValue)
        self:RefreshAuras()
    else self:Changed(self.effectEntry.ids,{effect=self.effectValue},self.effectEntry.nameRule) end
end
function M:MakeRow(i)
    local p=self.list
    local row=panel(p); row:SetHeight(36); point(row,p,0,-(i-1)*38); row:SetPoint("TOPRIGHT",p,"TOPRIGHT",0,-(i-1)*38)
    row.icon=row:CreateTexture(nil,"ARTWORK"); row.icon:SetWidth(28); row.icon:SetHeight(28); point(row.icon,row,5,-4)
    row.name=text(row,"",11); point(row.name,row,39,-5); row.name:SetWidth(195)
    row.ids=text(row,"",9); point(row.ids,row,39,-20); row.ids:SetTextColor(.6,.6,.6)
    row.group=button(row,"",92,24,function(b)
        local e=row.entry; if not e then return end
        if M.group=="friendly" then
            FP:SetFriendlyAuraBlocked(e.ids,e.nameRule,true)
            Config.auraPreviewSpell=nil; M:RefreshAuras(); M:Refresh()
        else
            M:Menu(b,groupChoices,function(v) M:Changed(e.ids,{group=v}) end)
        end
    end); row.group:SetPoint("RIGHT",row,"RIGHT",-232,0)
    row.prio=button(row,"",60,24,function(b)
        local e=row.entry; if not e then return end
        M:Menu(b,priorities,function(v) M:Changed(e.ids,{priority=v},e.nameRule) end)
    end); row.prio:SetPoint("RIGHT",row,"RIGHT",-166,0)
    row.effect=button(row,"",81,24,function(b)
        local e=row.entry; if not e then return end
        M:Menu(b,effectChoices,function(v)
            local effect=FP:CopyTable(e.rule.effect or oldEffect(e.rule)); effect.kind=v
            M:Changed(e.ids,{effect=effect},e.nameRule)
            if M.group=="friendly" then e.rule.effect=effect else e.rule=FP.AuraRules[e.ids[1]] or e.rule end
            if v~="none" then M:OpenEffect(e) end
        end)
    end); row.effect:SetPoint("RIGHT",row,"RIGHT",-79,0)
    row.settings=button(row,"Edit",38,24,function() if row.entry then M:OpenEffect(row.entry) end end); row.settings:SetPoint("RIGHT",row,"RIGHT",-37,0)
    row.remove=button(row,"X",30,24,function()
        local e=row.entry; if not e then return end
        if M.effectWindow and M.effectWindow:IsShown() then M.effectWindow:Hide() end
        if M.group=="friendlyBlacklist" then
            FP:SetFriendlyAuraBlocked(e.ids,e.nameRule,false)
            Config.auraPreviewSpell=nil; M:RefreshAuras(); M:Refresh()
        elseif M.group=="friendly" then
            local d=friendlyDB()
            for _,id in ipairs(e.ids) do d.whitelist.spells[id]=nil; if d.rules then d.rules[id]=nil end end
            if e.nameRule then d.whitelist.names[e.nameRule]=nil; if d.rules then d.rules[e.nameRule]=nil end end
            Config.auraPreviewSpell=nil; M:RefreshAuras(); M:Refresh()
        elseif e.nameRule then db().blacklist.names[e.nameRule]=false; FP:UnblockAuraRules(e.ids); M:RefreshAuras(); M:Refresh()
        elseif M.group=="blacklist" then
            FP:UnblockAuraRules(e.ids); M:RefreshAuras(); M:Refresh()
        else
            FP:RemoveAuraRules(e.ids)
            Config.auraPreviewSpell=nil; M:RefreshAuras(); M:Refresh()
        end
    end); row.remove:SetPoint("RIGHT",row,"RIGHT",-3,0)
    row:EnableMouseWheel(true); row:SetScript("OnMouseWheel",function(_,d) M.offset=(M.offset or 0)-d*3; M:ShowRows() end)
    row:EnableMouse(true); row:SetScript("OnEnter",function()
        local e=row.entry; if not e then return end
        GameTooltip:SetOwner(row,"ANCHOR_TOPLEFT"); GameTooltip:SetText(e.name)
        for i,id in ipairs(e.ids) do
            if i>30 then GameTooltip:AddLine("... and "..(#e.ids-30).." more IDs",.75,.75,.75); break end
            local _,rank=spell(id); local r=e.rules and e.rules[id] or e.rule
            local detail=(e.mixedPriority or e.mixedEffect) and (" | Priority "..priorityLabel(r.priority).." | "..(r.effect and r.effect.kind or (r.highlight and ("highlight "..r.highlight) or "none"))) or ""
            GameTooltip:AddLine(tostring(id).." "..rank..detail,.75,.75,.75)
        end
        if #e.ids>1 then GameTooltip:AddLine("Edits apply to all listed IDs. Search an exact ID to edit it alone.",.2,.95,.65,true) end
        if M.group=="friendly" then
            GameTooltip:AddLine("Block hides this entry without deleting its settings.",.2,.95,.65,true)
            if e.nameRule then GameTooltip:AddLine("Legacy name whitelist: all matching names are allowed.",.75,.75,.75,true) end
        elseif M.group=="friendlyBlacklist" then
            GameTooltip:AddLine("X unblocks this entry. Only whitelisted auras can show.",.2,.95,.65,true)
        elseif M.group=="blacklist" then
            GameTooltip:AddLine("X unblocks this entry.",.2,.95,.65,true)
        else
            GameTooltip:AddLine("X removes the assignment. Use Group > Blacklist to block.",.2,.95,.65,true)
        end
        GameTooltip:Show()
    end); row:SetScript("OnLeave",function() GameTooltip:Hide() end)
    return row
end
function M:ShowRows()
    self:CloseMenu()
    local list=self.entries or {}; local count=math.max(1,math.min(24,math.floor(self.list:GetHeight()/38)))
    self.offset=math.max(0,math.min(self.offset or 0,math.max(0,#list-count)))
    self.scroll:SetMinMaxValues(0,math.max(0,#list-count)); self.scroll:SetValue(self.offset)
    for i=1,count do
        local row=self.rows[i] or self:MakeRow(i); self.rows[i]=row
        local e=list[self.offset+i]; row.entry=e
        if e then
            row.name:SetText(e.name); row.ids:SetText(e.nameRule and (#e.ids>0 and (#e.ids.." spell IDs + name") or "All matching names") or #e.ids==1 and ("Spell ID: "..e.ids[1]) or #e.ids>1 and (#e.ids.." spell IDs") or "All matching names")
            row.icon:SetTexture(e.icon); row.group:SetText(self.group=="friendly" and "Block" or names[self.group]); row.prio:SetText(e.mixedPriority and "Mixed" or priorityLabel(e.rule.priority))
            local effect=e.rule.effect or oldEffect(e.rule); row.effect:SetText(e.mixedEffect and "Mixed" or effect.kind=="none" and "None" or effect.kind=="glow" and "Glow" or "Outline")
            if isBlacklistGroup(self.group) then row.group:Hide(); row.prio:Hide(); row.effect:Hide(); row.settings:Hide(); row.remove:SetText("X")
            else row.group:Show(); row.prio:Show(); row.effect:Show(); if not e.mixedEffect and effect.kind~="none" then row.settings:Show() else row.settings:Hide() end end
            row:Show()
        else row:Hide() end
    end
    for i=count+1,#self.rows do self.rows[i].entry=nil; self.rows[i]:Hide() end
    self.status:SetText(#list.." entries"..(isBlacklistGroup(self.group) and "  |  X unblocks an entry" or self.group=="friendly" and "  |  Block hides  |  X removes from whitelist" or "  |  MAX is highest  |  X removes a spell"))
end
local layoutFields={{"size","Icon size",8,80,1},{"maxIcons","Maximum icons",1,10,1},{"spacing","Icon spacing",0,20,1},{"xOffset","Horizontal offset",-200,200,0.1},{"yOffset","Vertical offset",-150,200,0.1},{"durationSize","Duration font size",6,30,1},{"stackSize","Stack font size",1,30,1},{"textX","Timer X",-40,40,0.1},{"textY","Timer Y",-40,40,0.1}}
local function layoutValue(v, value)
    if v[5] == 0.1 then return string.format("%.1f", value) end
    return tostring(value)
end
function M:RefreshLayout()
    local slot=layoutDB()
    self.layoutSliders[2].sync=true; self.layoutSliders[2]:SetMinMaxValues(1,self.group=="friendly" and 12 or 10); self.layoutSliders[2].sync=nil
    self.layoutEnable:SetChecked(slot.enable~=false)
    for i,v in ipairs(layoutFields) do local s=self.layoutSliders[i]; s.sync=true; s:SetValue(slot[v[1]] or (v[1]=="maxIcons" and 1 or v[1]=="spacing" and 2 or v[1]=="durationSize" and 10 or v[1]=="stackSize" and 10 or 0)); s.sync=nil; s.label:SetText(v[2]..": "..layoutValue(v,s:GetValue())) end
    self.textAnchor:SetText(slot.textAnchor or "CENTER")
    self.growth:SetText(slot.growth or (self.group=="left" and "LEFT" or self.group=="right" and "RIGHT" or "CENTER"))
    if self.autoEffect then if self.group=="bottom" then self.autoEffect:Show() else self.autoEffect:Hide() end end
    if self.layoutChecks then
        for _,c in ipairs(self.layoutChecks) do
            local value=slot[c.field]; if value==nil then value=activeDB()[c.field] end
            c:SetChecked(value~=false)
        end
    end
end
function M:Refresh()
    if not self.window or not self.window:IsShown() then return end
    self:CloseMenu()
    self.title:SetText(self.group=="friendlyBlacklist" and "FruitPlates - Friendly Aura Blacklist" or "FruitPlates - "..names[self.group].." Auras")
    local blacklist=isBlacklistGroup(self.group) or self.group=="hidden"
    if blacklist then self.tab="spells"; self.layoutTab:Hide() else self.layoutTab:Show() end
    self.spellsTab._fpSelected=self.tab=="spells"; paintButton(self.spellsTab,false)
    self.layoutTab._fpSelected=self.tab=="layout"; paintButton(self.layoutTab,false)
    if self.tab=="layout" then self.spells:Hide(); self.layout:Show(); self.status:SetText("Layout changes are saved immediately"); self:RefreshLayout()
    else
        self.layout:Hide(); self.spells:Show()
        if self.group=="bottom" then self.mine:Show(); self.mineText:Show(); self.mine:SetChecked(db().manager.autoMine~=false) else self.mine:Hide(); self.mineText:Hide() end
        if self.group=="friendly" or blacklist then self.groupHeader:Hide() else self.groupHeader:Show() end
        if blacklist then self.priorityHeader:Hide(); self.effectHeader:Hide() else self.priorityHeader:Show(); self.effectHeader:Show() end
        self.entries=self:Entries(); self:ShowRows()
    end
end
function M:Open(group)
    self:Create(); self.group=group; self.tab="spells"; self.offset=0
    Config.auraPreviewSpell=nil
    self.effectWindow:Hide(); self.addWindow:Hide(); self:CloseMenu(); CloseDropDownMenus()
    self.search:SetText(""); self.window:Show(); if self.window.Raise then self.window:Raise() end; self:Refresh(); Config:UpdatePreview()
end
function M:Close()
    self:CloseMenu()
    if not self.window then return end
    Config.auraPreviewSpell=nil
    self.window:Hide(); self.addWindow:Hide(); self.effectWindow:Hide(); self:CloseMenu(); CloseDropDownMenus()
end
local function movable(f,title,strata)
    f:SetFrameStrata(strata or "FULLSCREEN"); f:SetClampedToScreen(true); f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnMouseDown",function() M:CloseMenu() end)
    f:SetScript("OnDragStart",function(self) M:CloseMenu(); self:StartMoving() end); f:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
    local t=text(f,title,14,true); point(t,f,12,-12)
    local c=button(f,"X",22,22,function() f:Hide() end); c:SetPoint("TOPRIGHT",f,"TOPRIGHT",-7,-7)
    return t
end
function M:Create()
    if self.window then return end
    local f=panel(UIParent); self.window=f; f:SetWidth(640); f:SetHeight(540); f:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",-20,-100); self.title=movable(f,""); f:Hide()
    self.spellsTab=button(f,"Spells",100,24,function() M.addWindow:Hide(); M.effectWindow:Hide(); M.tab="spells"; M:Refresh() end); point(self.spellsTab,f,12,-42)
    self.layoutTab=button(f,"Layout",100,24,function() M.addWindow:Hide(); M.effectWindow:Hide(); M.tab="layout"; M:Refresh() end); point(self.layoutTab,f,116,-42)
    self.spells=CreateFrame("Frame",nil,f); point(self.spells,f,12,-74); self.spells:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-12,30)
    local p=self.spells
    self.search=edit(p,250); point(self.search,p,5,0); self.search:SetScript("OnTextChanged",function() if M.group then M.offset=0; M:Refresh() end end)
    local add=button(p,"+ Add Spell",112,24,function() M:OpenAdd() end); add:SetPoint("TOPRIGHT",p,"TOPRIGHT",0,0)
    local mine=CreateFrame("CheckButton",nil,p,"UICheckButtonTemplate"); self.mine=mine; mine:SetWidth(22); mine:SetHeight(22); point(mine,p,0,-26)
    self.mineText=text(p,"Show only my buffs and debuffs (except assigned spells)",11); self.mineText:SetPoint("LEFT",mine,"RIGHT",4,0)
    mine:SetScript("OnClick",function(b) db().manager.autoMine=b:GetChecked() and true or false; M:RefreshAuras() end)
    local h=text(p,"Spell (search by name or ID)",10); point(h,p,5,-55)
    for _,v in ipairs({{"Group",-298},{"Priority",-210},{"Effect",-143}}) do local t=text(p,v[1],10); t:SetPoint("TOPRIGHT",p,"TOPRIGHT",v[2],-55); if v[1]=="Group" then self.groupHeader=t elseif v[1]=="Priority" then self.priorityHeader=t else self.effectHeader=t end end
    self.list=CreateFrame("Frame",nil,p); point(self.list,p,0,-70); self.list:SetPoint("BOTTOMRIGHT",p,"BOTTOMRIGHT",-20,0)
    self.rows={}; self.offset=0
    self.scroll=CreateFrame("Slider","FruitPlatesAuraEditorScrollBar",p,"UIPanelScrollBarTemplate"); self.scroll:SetPoint("TOPRIGHT",p,"TOPRIGHT",-1,-70); self.scroll:SetPoint("BOTTOMRIGHT",p,"BOTTOMRIGHT",-1,16); self.scroll:SetWidth(16); self.scroll:SetValueStep(1)
    self.scroll:SetScript("OnValueChanged",function(_,v) v=math.floor(v+.5); if M.offset~=v then M.offset=v; M:ShowRows() end end)
    self.list:SetScript("OnSizeChanged",function() if M.window:IsShown() and M.tab=="spells" and M.entries then M:ShowRows() end end)
    self.list:EnableMouseWheel(true); self.list:SetScript("OnMouseWheel",function(_,d) M.offset=(M.offset or 0)-d*3; M:ShowRows() end)
    self.status=text(f,"",10); self.status:SetPoint("BOTTOMLEFT",f,"BOTTOMLEFT",12,10)
    self.layout=CreateFrame("Frame",nil,f); point(self.layout,f,12,-74); self.layout:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-12,25); self.layout:Hide()
    local l=self.layout; self.layoutEnable=CreateFrame("CheckButton",nil,l,"UICheckButtonTemplate"); point(self.layoutEnable,l,0,0); self.layoutEnable:SetWidth(24); self.layoutEnable:SetHeight(24)
    local enableLabel=text(l,"Enable group",11); enableLabel:SetPoint("LEFT",self.layoutEnable,"RIGHT",4,0)
    self.layoutEnable:SetScript("OnClick",function(b) layoutDB().enable=b:GetChecked() and true or false; M:RefreshAuras() end)
    self.layoutSliders={}
    for i,v in ipairs(layoutFields) do
        local field=v[1]; local x=(i-1)%2*292; local y=-40-math.floor((i-1)/2)*55
        local s=CreateFrame("Slider","FruitPlatesAuraLayoutSlider"..i,l,"OptionsSliderTemplate"); point(s,l,x+12,y-18); s:SetWidth(245); s:SetHeight(16); s:SetMinMaxValues(v[3],v[4]); s:SetValueStep(v[5]); s.label=text(l,v[2],11); point(s.label,l,x+12,y)
        s:SetScript("OnValueChanged", function(self, value)
            if self.sync or not M.group then return end
            value = math.floor(value / v[5] + .5) * v[5]
            if v[5] == 0.1 then value = tonumber(string.format("%.1f", value)) end
            layoutDB()[field] = value
            self.label:SetText(v[2] .. ": " .. layoutValue(v, value))
            M:RefreshAuras()
        end)
        self.layoutSliders[i]=s
    end
    self.growth=button(l,"",130,24,function(b) local opts={}; for _,v in ipairs({"LEFT","RIGHT","CENTER","UP","DOWN"}) do opts[#opts+1]={label=v,value=v} end; M:Menu(b,opts,function(v) layoutDB().growth=v; M.growth:SetText(v); M:RefreshAuras() end) end); point(self.growth,l,304,-282)
    local gl=text(l,"Growth direction",11); point(gl,l,304,-266)
    self.layoutChecks={}
    for i,v in ipairs({{"showDuration","Duration"},{"showStacks","Stacks"},{"showSwipe","Swipe"}}) do
        local c=CreateFrame("CheckButton",nil,l,"UICheckButtonTemplate"); c:SetWidth(22); c:SetHeight(22); point(c,l,12+(i-1)*100,-316); c.field=v[1]
        local t=text(l,v[2],10); t:SetPoint("LEFT",c,"RIGHT",2,0)
        c:SetScript("OnClick",function(b) layoutDB()[b.field]=b:GetChecked() and true or false; M:RefreshAuras() end)
        self.layoutChecks[i]=c
    end
    self.autoEffect=button(l,"Personal aura effect",160,24,function(b)
        M:Menu(b,effectChoices,function(kind)
            local effect=FP:CopyTable(db().manager.autoEffect or {size=1,color={1,1,1}}); effect.kind=kind; db().manager.autoEffect=effect
            Config.auraPreviewSpell=nil; M:RefreshAuras()
            if kind~="none" then M:OpenEffect({name="Personal auras",rule={effect=effect},auto=true}) end
        end)
    end); point(self.autoEffect,l,304,-318)
    self.textAnchor=button(l,"",130,24,function(b)
        local opts={}; for _,v in ipairs({"CENTER","TOP","BOTTOM","LEFT","RIGHT"}) do opts[#opts+1]={label=v,value=v} end
        M:Menu(b,opts,function(v) layoutDB().textAnchor=v; M.textAnchor:SetText(v); M:RefreshAuras() end)
    end); point(self.textAnchor,l,304,-365)
    local al=text(l,"Text anchor",11); point(al,l,304,-350)
    local reset=button(l,"Reset row layout",140,24,function()
        if M.group=="friendly" then friendlyDB().row=FP:CopyTable(FP.Defaults.nameplates.friendlyAuras.row)
        else db().priority[M.group]=FP:CopyTable(FP.Defaults.nameplates.auras.priority[M.group]) end
        M:RefreshLayout(); M:RefreshAuras()
    end); point(reset,l,12,-360)
    -- Cursor-relative resizing, matching the main window.
    local grip=CreateFrame("Button",nil,f); grip:SetWidth(18); grip:SetHeight(18); grip:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-4,4); grip:SetNormalTexture([[Interface\ChatFrame\UI-ChatIM-SizeGrabber-Up]])
    local hint=text(grip,"Drag to resize",10); hint:SetPoint("RIGHT",grip,"LEFT",-4,0)
    local resize
    local function stopResize() resize=nil; grip:SetScript("OnUpdate",nil) end
    local function updateResize()
        if not resize or not IsMouseButtonDown("LeftButton") then stopResize(); return end
        local x,y=GetCursorPosition()
        local w=math.max(640,math.min(resize.maxWidth,resize.width+(x-resize.x)/resize.scale))
        local h=math.max(540,math.min(resize.maxHeight,resize.height+(resize.y-y)/resize.scale))
        if w==f:GetWidth() and h==f:GetHeight() then return end
        if not resize.anchored then
            f:ClearAllPoints(); f:SetPoint("TOPLEFT",UIParent,"TOPLEFT",resize.left,resize.top); resize.anchored=true
        end
        f:SetWidth(w); f:SetHeight(h)
    end
    grip:SetScript("OnMouseDown",function(_,key)
        if key~="LeftButton" or resize then return end
        local left,top=f:GetLeft(),f:GetTop()
        local parentLeft,parentTop=UIParent:GetLeft(),UIParent:GetTop()
        local scale=f:GetEffectiveScale()
        if not left or not top or not parentLeft or not parentTop or not scale or scale<=0 then return end
        local ratio=UIParent:GetEffectiveScale()/scale
        local x,y=GetCursorPosition()
        left=left-parentLeft*ratio; top=top-parentTop*ratio
        local w,h=f:GetWidth(),f:GetHeight()
        resize={x=x,y=y,width=w,height=h,scale=scale,left=left,top=top,
            maxWidth=math.max(640,w,UIParent:GetWidth()*ratio-left),maxHeight=math.max(540,h,UIParent:GetHeight()*ratio+top)}
        grip:SetScript("OnUpdate",updateResize)
    end)
    grip:SetScript("OnMouseUp",function(_,key) if key=="LeftButton" then stopResize() end end)
    f:SetScript("OnSizeChanged",function() if f:IsShown() and M.tab=="spells" then M:ShowRows() end end)
    f:SetScript("OnHide",function() stopResize(); M.search:ClearFocus(); M.addWindow:Hide(); M.effectWindow:Hide(); M:CloseMenu(); CloseDropDownMenus(); M.entries=nil; M.menuChoose=nil; Config.auraPreviewSpell=nil; for _,r in ipairs(M.rows) do r.entry=nil; r:Hide() end end)
    self:CreateEffect(); self:CreateAdd()
end
function M:CreateEffect()
    local f=panel(UIParent); self.effectWindow=f; f:SetWidth(270); f:SetHeight(132); f:SetPoint("CENTER",self.window,"CENTER",0,0); f.title=movable(f,"Effect","FULLSCREEN_DIALOG")
    local b=button(f,"Color",80,24,function()
        local e=M.effectValue; if not e then return end; ColorPickerFrame:Hide(); local old=FP:CopyTable(e.color or {1,1,1})
        ColorPickerFrame.func=function() if not f:IsShown() or M.effectValue~=e then return end; e.color={ColorPickerFrame:GetColorRGB()}; f.swatch:SetTexture(unpack(e.color)); M:ApplyEffect() end
        M.pickerFunc=ColorPickerFrame.func
        ColorPickerFrame.cancelFunc=function() if f:IsShown() and M.effectValue==e then e.color=old; f.swatch:SetTexture(unpack(old)); M:ApplyEffect() end end
        ColorPickerFrame.opacityFunc=nil
        ColorPickerFrame.hasOpacity=false; ColorPickerFrame.previousValues={r=old[1],g=old[2],b=old[3]}; ColorPickerFrame:SetColorRGB(unpack(old))
        local picker=ColorPickerFrame
        M.pickerStrata=picker:GetFrameStrata()
        picker:SetFrameStrata("TOOLTIP")
        if not M.pickerHooked then
            picker:HookScript("OnHide",function(self)
                if M.pickerStrata then self:SetFrameStrata(M.pickerStrata); M.pickerStrata=nil end
            end)
            M.pickerHooked=true
        end
        picker:Show()
    end); point(b,f,12,-42); f.swatch=f:CreateTexture(nil,"ARTWORK"); f.swatch:SetWidth(24); f.swatch:SetHeight(24); f.swatch:SetPoint("LEFT",b,"RIGHT",6,0)
    f.sizeLabel=text(f,"Size: 1.0",11); point(f.sizeLabel,f,12,-78)
    f.size=CreateFrame("Slider","FruitPlatesAuraEffectSize",f,"OptionsSliderTemplate")
    point(f.size,f,12,-97); f.size:SetWidth(244); f.size:SetHeight(16)
    f.size:SetMinMaxValues(.1,2.5); f.size:SetValueStep(.1)
    for _,suffix in ipairs({"Text","Low","High"}) do local t=_G["FruitPlatesAuraEffectSize"..suffix]; if t then t:SetText("") end end
    f.size:SetScript("OnValueChanged",function(self,value)
        value=effectSize(value); f.sizeLabel:SetText(string.format("Size: %.1f",value))
        if self.sync or not M.effectValue or M.effectValue.size==value then return end
        M.effectValue.size=value; M:ApplyEffect()
    end)
    f:SetScript("OnHide",function()
        M.effectEntry=nil; M.effectValue=nil
        if M.pickerFunc and ColorPickerFrame.func==M.pickerFunc then
            ColorPickerFrame:Hide()
            ColorPickerFrame.func, ColorPickerFrame.cancelFunc, ColorPickerFrame.previousValues = nil, nil, nil
        end
        M.pickerFunc=nil
    end); f:Hide()
end
-- Search only on request, and keep only matching records. Numeric IDs are immediate.
function M:OpenAdd()
    self:CloseMenu(); self.effectWindow:Hide()
    self.addWindow.note:SetText(self.group=="friendly" and "Blocked spells remain hidden until unblocked in Manage Blacklist." or "Choose specific IDs or all matches. Same names may have different effects.")
    self.addWindow.query:SetText(""); self:ClearSearch()
    self.addWindow:Show(); self.addWindow.query:SetFocus()
end
function M:ShowAddRows()
    local f=self.addWindow; local results=self.addResults or {}; local count=#f.rows
    self.addOffset=math.max(0,math.min(self.addOffset or 0,math.max(0,#results-count)))
    for i,r in ipairs(f.rows) do
        local item=results[self.addOffset+i]; r.item=item
        if item then r.icon:SetTexture(item.icon); r.label:SetText(item.name..(item.rank~="" and (" - "..item.rank) or "").."  ["..item.id.."]"); r.check:SetChecked(self.addSelected[item.id] and true or false); r:Show() else r:Hide() end
    end
    if f.all then if self.searchCursor then f.all:Disable(); f.add:Disable() else f.all:Enable(); f.add:Enable() end end
    local n=0; for _,active in pairs(self.addSelected or {}) do if active then n=n+1 end end
    f.status:SetText((self.searchCursor and ("Searching "..math.floor(self.searchCursor/1000).."%  |  ") or "")..#results.." matches  |  "..n.." selected")
end
function M:ClearSearch()
    self.addWindow:SetScript("OnUpdate", nil)
    self.searchCursor = nil
    self.addResults, self.addSelected, self.addOffset = {}, {}, 0
    self:ShowAddRows()
end

function M:StartSearch()
    local f=self.addWindow; local q=string.lower((f.query:GetText() or ""):gsub("^%s+",""):gsub("%s+$","")); f.query:ClearFocus()
    self:ClearSearch()
    if q=="" then return end
    local id=tonumber(q)
    if id then
        if validSpellID(id) then
            local name, rank, icon = GetSpellInfo(id)
            if name then
                self.addResults[1] = {id=id, name=name, rank=rank or "", icon=icon or QUESTION}
                self.addSelected[id] = true
            end
        end
        self:ShowAddRows(); return
    end
    if #q<2 then f.status:SetText("Enter at least two characters."); return end
    if InCombatLockdown and InCombatLockdown() then f.status:SetText("Spell name search is available out of combat."); return end
    self.searchCursor=1
    f:SetScript("OnUpdate",function()
        if InCombatLockdown and InCombatLockdown() then f:SetScript("OnUpdate",nil); M.searchCursor=nil; M:ShowAddRows(); f.status:SetText("Search stopped by combat. Search again to retry."); return end
        local last=math.min(100000,M.searchCursor+399)
        local started=debugprofilestop and debugprofilestop()
        local nextID=M.searchCursor
        for id=M.searchCursor,last do
            local n,rank,icon=GetSpellInfo(id)
            if n and string.find(string.lower(n),q,1,true) then
                local item={id=id,name=n,rank=rank or "",icon=icon or QUESTION}
                M.addResults[#M.addResults+1]=item
            end
            nextID=id+1
            if started and id%20==0 and debugprofilestop()-started>=2 then break end
        end
        M.searchCursor=nextID
        if nextID>100000 then
            f:SetScript("OnUpdate",nil); M.searchCursor=nil
            table.sort(M.addResults,function(a,b) local ae,be=string.lower(a.name)==q,string.lower(b.name)==q; if ae~=be then return ae end; if a.name~=b.name then return a.name<b.name end; return a.id<b.id end)
        end
        M:ShowAddRows()
    end)
    self:ShowAddRows()
end
function M:CreateAdd()
    local f=panel(UIParent); self.addWindow=f; f:SetWidth(470); f:SetHeight(454); f:SetPoint("CENTER",self.window,"CENTER",0,0); movable(f,"FruitPlates - Add Spell","FULLSCREEN_DIALOG")
    f.query=edit(f,285); point(f.query,f,16,-45)
    f.query:SetScript("OnEnterPressed",function() M:StartSearch() end)
    f.query:SetScript("OnTextChanged",function(_,userInput)
        if userInput then M:ClearSearch() end
    end)
    local search=button(f,"Search name / ID",138,24,function() M:StartSearch() end); point(search,f,313,-44)
    local note=text(f,"Choose specific IDs or all matches. Same names may have different effects.",10); point(note,f,15,-74); note:SetTextColor(.65,.65,.65); f.note=note
    local all=button(f,"Select all matches",135,22,function() for _,v in ipairs(M.addResults) do M.addSelected[v.id]=true end; M:ShowAddRows() end); point(all,f,15,-94); f.all=all
    local clear=button(f,"Clear selection",120,22,function() M.addSelected={}; M:ShowAddRows() end); point(clear,f,155,-94)
    f.rows={}
    for i=1,8 do
        local r=panel(f); r:SetWidth(438); r:SetHeight(32); point(r,f,15,-120-(i-1)*34)
        r.check=CreateFrame("CheckButton",nil,r,"UICheckButtonTemplate"); r.check:SetWidth(24); r.check:SetHeight(24); point(r.check,r,3,-4)
        r.icon=r:CreateTexture(nil,"ARTWORK"); r.icon:SetWidth(24); r.icon:SetHeight(24); point(r.icon,r,31,-4)
        r.label=text(r,"",11); point(r.label,r,61,-10); r.label:SetWidth(372)
        r.check:SetScript("OnClick",function(b) if r.item then M.addSelected[r.item.id]=b:GetChecked() and true or nil; M:ShowAddRows() end end)
        r:EnableMouse(true); r:SetScript("OnEnter",function() if r.item then GameTooltip:SetOwner(r,"ANCHOR_RIGHT"); GameTooltip:SetHyperlink("spell:"..r.item.id); GameTooltip:Show() end end); r:SetScript("OnLeave",function() GameTooltip:Hide() end)
        f.rows[i]=r
    end
    f:EnableMouseWheel(true); f:SetScript("OnMouseWheel",function(_,d) M.addOffset=M.addOffset-d*3; M:ShowAddRows() end)
    local up=button(f,"Previous",80,22,function() M.addOffset=M.addOffset-8; M:ShowAddRows() end); point(up,f,15,-395)
    local down=button(f,"Next",80,22,function() M.addOffset=M.addOffset+8; M:ShowAddRows() end); point(down,f,100,-395)
    local add=button(f,"Add selected",130,24,function()
        local ids={}; for id,active in pairs(M.addSelected) do if active then ids[#ids+1]=id end end
        if #ids==0 or M.searchCursor then return end
        table.sort(ids)
        if M.group=="blacklist" then
            M:Changed(ids,{group="blacklist"})
            f:Hide()
            return
        elseif M.group=="friendlyBlacklist" then
            FP:SetFriendlyAuraBlocked(ids,nil,true)
            Config.auraPreviewSpell=nil; M:RefreshAuras(); M:Refresh(); f:Hide(); return
        elseif M.group=="friendly" then
            local d=friendlyDB()
            for _,id in ipairs(ids) do d.whitelist.spells[id]=true end
            Config.auraPreviewSpell=ids[1]; M:RefreshAuras(); M:Refresh(); f:Hide(); return
        end
        -- Keep the current row's existing appearance when adding more ranks.
        local existing
        for _,id in ipairs(ids) do local r=FP.AuraRules[id]; if r and r.group==M.group then existing=r; break end end
        local priority=existing and existing.priority or 9
        local effect=existing and (existing.effect or oldEffect(existing)) or {kind="none",size=1,color={1,1,1}}
        M:Changed(ids,{group=M.group,priority=priority,effect=effect,onlyMine=false,highlight=false})
        f:Hide()
    end); add:SetPoint("BOTTOMRIGHT",f,"BOTTOMRIGHT",-15,12); f.add=add
    f.status=text(f,"",10); f.status:SetPoint("BOTTOMLEFT",f,"BOTTOMLEFT",15,16)
    f:SetScript("OnHide",function()
        f.query:ClearFocus()
        M:ClearSearch()
    end)
    f:Hide()
end

-- Buttons live exclusively on the preview plate. Empty groups still have a target.
local function previewButton(parent,group)
    local b=CreateFrame("Button",nil,parent); b:SetFrameLevel(parent:GetFrameLevel()+8); b:EnableMouse(true)
    b:SetScript("OnClick",function() M:Open(group) end)
    local glow=b:CreateTexture(nil,"OVERLAY"); glow:SetAllPoints(b); glow:SetTexture(0.2,.95,.65,.18); glow:Hide()
    b:SetScript("OnEnter",function() glow:Show(); GameTooltip:SetOwner(b,"ANCHOR_TOP"); GameTooltip:SetText("Customize "..names[group].." auras"); GameTooltip:Show() end)
    b:SetScript("OnLeave",function() glow:Hide(); GameTooltip:Hide() end)
    b.label=text(b,names[group],10,true); b.label:SetPoint("CENTER"); b.label:Hide()
    return b
end
function Config:UpdateAuraPreviewButtons(f,active)
    if not f then return end
    if not active and not f.auraEditorButtons then return end
    local a=f.Auras; local map={center=a.priorityCenterIcons,left=a.priorityLeftIcons,right=a.priorityRightIcons,bottom=a.priorityBottomIcons,friendly=a.friendlyIcons}
    f.auraEditorButtons=f.auraEditorButtons or {}
    for _,g in ipairs({"center","left","right","bottom","friendly"}) do
        local buttons=f.auraEditorButtons[g] or {}; f.auraEditorButtons[g]=buttons
        for _,b in ipairs(buttons) do b:Hide() end
        if (active=="friendly" and g=="friendly") or (active=="enemy" and g~="friendly") then
            local slot=g=="friendly" and friendlyDB().row or self:GetAuraPrioritySlotDB(g); local visible=0
            for _,icon in ipairs(map[g]) do
                if icon:IsVisible() then
                    visible=visible+1; local b=buttons[visible] or previewButton(f,g); buttons[visible]=b
                    b:ClearAllPoints(); b:SetAllPoints(icon); b:SetFrameLevel(icon:GetFrameLevel()+15); b.label:Hide(); b:Show()
                end
            end
            if visible==0 then
                local b=buttons[1] or previewButton(f,g); buttons[1]=b; b:ClearAllPoints(); b:SetWidth(math.max(38,slot.size or 20)); b:SetHeight(math.max(20,slot.size or 20))
                local a1=g=="left" and "RIGHT" or g=="right" and "LEFT" or "CENTER"; local a2=g=="left" and "LEFT" or g=="right" and "RIGHT" or "TOP"
                b:SetPoint(a1,f.Health,a2,slot.xOffset or 0,slot.yOffset or 0); b.label:Show(); b:Show()
            end
        end
    end
end
