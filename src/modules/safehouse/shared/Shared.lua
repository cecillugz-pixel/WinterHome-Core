require 'MewrenTrading/settings'
MewrenSafehouse=MewrenSafehouse or {}
local S=MewrenSafehouse
if S.loaded then return S end
S.loaded=true
S.Protocol={Module='MewrenSafehouse',C2S={PreviewSafehousePurchase='PreviewSafehousePurchase',BuySafehouse='BuySafehouse',ExpandSafehouse='ExpandSafehouse',ShrinkSafehouse='ShrinkSafehouse',RedrawSafehouse='RedrawSafehouse'},S2C={SafehousePurchasePreview='SafehousePurchasePreview',SafehouseSync='SafehouseSync'}}
S.Config={SAFEHOUSE_PURCHASE_ENABLED=true,SAFEHOUSE_TILE_PRICE=4,SAFEHOUSE_MAX_WIDTH=100,SAFEHOUSE_MAX_HEIGHT=100,SAFEHOUSE_MIN_WIDTH=3,SAFEHOUSE_MIN_HEIGHT=3}
-- These legacy keys are compatibility inputs, not market-owned housing services.
local options={SAFEHOUSE_PURCHASE_ENABLED='SafehousePurchaseEnabled',SAFEHOUSE_TILE_PRICE='SafehouseTilePrice',SAFEHOUSE_MAX_WIDTH='SafehouseMaxWidth',SAFEHOUSE_MAX_HEIGHT='SafehouseMaxHeight',SAFEHOUSE_MIN_WIDTH='SafehouseMinWidth',SAFEHOUSE_MIN_HEIGHT='SafehouseMinHeight'}
function S.ApplyConfig()
    local old=(SandboxVars and SandboxVars.YeseMarket) or {}
    local new=(SandboxVars and SandboxVars.MewrenSafehouse) or {}
    for key,name in pairs(options) do
        local raw=new[name]
        if raw==nil then raw=old[name] end
        if raw==nil and SandboxVars then raw=SandboxVars['YeseMarket.'..name] end
        if raw~=nil then
            if key=='SAFEHOUSE_PURCHASE_ENABLED' then S.Config[key]=raw==true or raw==1 or raw=='true'
            else local n=tonumber(raw);if n and n==n then S.Config[key]=math.max(1,math.min(key=='SAFEHOUSE_TILE_PRICE' and 999999 or 1000,math.floor(n))) end end
        end
    end
end
function S.int(v,min,max)
    if type(v)~='number' or v~=v or v==math.huge or v==-math.huge or v~=math.floor(v) then return nil end
    if min and v<min or max and v>max then return nil end
    return v
end
function S.name(v,max)
    if type(v)~='string' or #v>(max or 128) or v:find('[%z\1-\31\127]') then return nil end
    v=v:match('^%s*(.-)%s*$');if v=='' then return nil end
    return v
end
function S.copy(v)
    if type(v)~='table' then return v end
    local t={};for k,x in pairs(v) do t[k]=S.copy(x) end;return t
end
function S.list(java)
    local t={};if java then for i=0,java:size()-1 do t[#t+1]=tostring(java:get(i)) end end;return t
end
function S.contains(t,name) for _,v in ipairs(t or {}) do if v==name then return true end end;return false end
function S.engineVersion()
    if SafeHouse~=nil and SafeHouse.whVersion~=nil then
        local ok,v=pcall(SafeHouse.whVersion)
        if ok and type(v)=='number' and v>=1 then return v end
    end
    return 0
end
function S.engine()
    return S.engineVersion()>=1
end
S.ClientAPI=setmetatable({Const=S.Config,Protocol=S.Protocol,ApplySandboxOptions=S.ApplyConfig},{__index=function(_,k)return YeseMarket and YeseMarket[k] end})
-- Port of VCMShared.PUBLIC_PERMISSION_KEYS / isVehiclePermissionField.
-- Vehicle IDs and identity/account binding are deliberately not imported.
S.PERMISSION_KEYS={membersInvite=true,protectAnimals=true,memberBuild=true,memberUse=true,memberMove=true,memberFarm=true}
function S.isPermissionField(field)return S.PERMISSION_KEYS[field]==true end
S.ApplyConfig()
return S
