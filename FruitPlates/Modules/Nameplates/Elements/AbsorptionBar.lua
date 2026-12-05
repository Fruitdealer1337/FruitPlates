local FP = _G.FruitPlates
local NP = FP:GetModule("NamePlates")
local A = FP.Absorption
local min, max = math.min, math.max
local TEXTURE = [[Interface\AddOns\FruitPlates\Media\Textures\Statusbars\AbsorptionStripe.tga]]
local TINT_TEXTURE = [[Interface\AddOns\FruitPlates\Media\Textures\Statusbars\AbsorptionStripeNeutral.tga]]
local function Hide(bar)
    local fx=bar and bar._fruitplatesAbsorption
    if not fx then return end
    if fx.shown then fx.stripe:Hide(); fx.shown=nil end
    if fx.overflowShown then fx.overflow:Hide(); fx.overflowShown=nil end
end
function NP:HideAbsorption(frame)
    if frame then Hide(frame.Health) end
end
function NP:HideAllAbsorption()
    for plate in pairs(self.CreatedPlates or {}) do
        if plate.UnitFrame then Hide(plate.UnitFrame.Health) end
    end
end
local function Build(bar)
    local stripe=bar:CreateTexture(nil,"ARTWORK")
    stripe:SetTexture(TEXTURE)
    if stripe.SetDrawLayer then stripe:SetDrawLayer("ARTWORK",1) end
    stripe:Hide()
    local overflow=bar:CreateTexture(nil,"ARTWORK")
    overflow:SetTexture([[Interface\Buttons\WHITE8x8]])
    if overflow.SetDrawLayer then overflow:SetDrawLayer("ARTWORK",2) end
    overflow:SetVertexColor(.75,.92,1,1)
    overflow:Hide()
    local fx={stripe=stripe,overflow=overflow,customColor=false,r=.81,g=.90,b=.95}
    bar._fruitplatesAbsorption=fx
    return fx
end
local function Config(frame)
    local db=FP.db and FP.db.nameplates
    local cfg=db and db.absorption
    if not cfg or db.enable==false then return end
    if frame.UnitType=="ENEMY_PLAYER" then return cfg.enemy,true end
    if frame.UnitType=="FRIENDLY_PLAYER" then return cfg.friendly,false end
end
function NP:UpdateAbsorptionBar(frame,health,maximum)
    local bar=frame.Health
    if not self.AbsorptionActive or not bar:IsShown() or not frame:IsShown() then Hide(bar); return end
    local cfg,enemy=Config(frame)
    if not cfg or not cfg.enable or not frame.guid or maximum<=0 then Hide(bar); return end
    local total,maxHP,u=A:Get(frame.guid)
    if not total or total<=0 or type(maxHP)~="number" or maxHP<=100 or not u or u.enemy~=enemy then Hide(bar); return end
    -- Consume existing resolver output only. Require the current roster token,
    -- trusted frame GUID, player identity and the native name to agree.
    -- Never promote a plate or bind a token here.
    local unit=self:GetAuraUnit(frame)
    if not unit or not UnitIsPlayer(unit) or UnitGUID(unit)~=frame.guid or UnitGUID(u.unit)~=frame.guid then Hide(bar); return end
    local name,realm=UnitName(u.unit)
    local native=self:GetNativePlateName(frame)
    if not name or not native or (native~=name and (not realm or realm=="" or native~=name.."-"..realm)) then Hide(bar); return end
    -- Preserve the existing arena duplicate-name safeguards without assigning
    -- new identities. Reject ambiguous same-name plates rather than guess.
    if enemy and self.ArenaPetNameToUnit and self.ArenaPetNameToUnit[name] and self.ArenaPlayerNameToUnit and self.ArenaPlayerNameToUnit[name] then
        local matched=self:GetArenaSameNameUnitForPlate(frame)
        if not matched or UnitGUID(matched)~=frame.guid then Hide(bar); return end
    end
    if enemy and u.class=="MAGE" and maximum<10000 and self:IsMageMirrorImagePlate(frame,u.unit) then Hide(bar); return end
    local w,h=bar:GetWidth(),bar:GetHeight()
    if w<=0 or h<=0 then Hide(bar); return end
    local hp=max(0,min(1,health/maximum))
    local absorb=total/maxHP
    local x=hp*w
    local span=min(w-x,absorb*w)
    local showOverflow=cfg.overflow~=false and hp+absorb>1
    if span<=.01 and not showOverflow then Hide(bar); return end
    local fx=bar._fruitplatesAbsorption or Build(bar)
    local alpha=max(0,min(1,tonumber(cfg.alpha) or .75))
    if fx.alpha~=alpha then fx.stripe:SetAlpha(alpha); fx.overflow:SetAlpha(alpha); fx.alpha=alpha end
    local color=cfg.color
    local r=max(0,min(1,tonumber(color and color.r) or .81))
    local g=max(0,min(1,tonumber(color and color.g) or .90))
    local b=max(0,min(1,tonumber(color and color.b) or .95))
    if fx.r~=r or fx.g~=g or fx.b~=b then
        -- Keep the original blue artwork exactly as shipped at the default color.
        local custom=r~=.81 or g~=.90 or b~=.95
        if fx.customColor~=custom then
            fx.stripe:SetTexture(custom and TINT_TEXTURE or TEXTURE)
            fx.customColor=custom
        end
        if custom then
            fx.stripe:SetVertexColor(r,g,b,1)
            fx.overflow:SetVertexColor(r,g,b,1)
        else
            fx.stripe:SetVertexColor(1,1,1,1)
            fx.overflow:SetVertexColor(.75,.92,1,1)
        end
        fx.r,fx.g,fx.b=r,g,b
    end
    -- The overlay uses the bar's current coordinate system, not a new health
    -- value or native plate geometry. The existing border/text remain above it.
    if span>.01 then
        if fx.x~=x or fx.span~=span or fx.h~=h or fx.w~=w then
            fx.stripe:ClearAllPoints()
            fx.stripe:SetPoint("TOPLEFT",bar,"TOPLEFT",x,0)
            fx.stripe:SetPoint("BOTTOMLEFT",bar,"BOTTOMLEFT",x,0)
            fx.stripe:SetWidth(span)
            -- Crop the stripes instead of stretching them as absorption falls.
            fx.stripe:SetTexCoord(x/w,(x+span)/w,0,1)
            fx.x,fx.span,fx.h,fx.w=x,span,h,w
        end
        if not fx.shown then fx.stripe:Show(); fx.shown=true end
    elseif fx.shown then fx.stripe:Hide(); fx.shown=nil end
    if showOverflow then
        if fx.overflowWidth~=w then
            fx.overflow:ClearAllPoints()
            fx.overflow:SetPoint("TOPRIGHT",bar,"TOPRIGHT",0,0)
            fx.overflow:SetPoint("BOTTOMRIGHT",bar,"BOTTOMRIGHT",0,0)
            fx.overflow:SetWidth(min(3,w*.12))
            fx.overflowWidth=w
        end
        if not fx.overflowShown then fx.overflow:Show(); fx.overflowShown=true end
    elseif fx.overflowShown then fx.overflow:Hide(); fx.overflowShown=nil end
end
