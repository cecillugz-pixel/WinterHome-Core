local op,user,id,raw = ...
local amount = tonumber(raw)
if not isServer() then return "FAIL server only" end
local list = getOnlinePlayers()
if not list then return "FAIL players unavailable" end
local p
for i=0,list:size()-1 do
    local v=list:get(i)
    if v and v:getUsername()==user then
        if p then return "FAIL ambiguous username" end
        p=v
    end
end
if not p or p:isDead() then return "FAIL player offline or dead" end
local C=WH_Currency
if not C then return "FAIL currency unavailable" end
if C.isRecoveryLocked(p) then return "FAIL account locked or unavailable" end
local market=YeseMarketServer
if op=="car" then
    if not market or not market.GetVehicleScript then return "FAIL unknown vehicle" end
    local script=market.GetVehicleScript(id)
    if not script then return "FAIL unknown vehicle" end
    local full=script.getFullName and script:getFullName()
    if full~=id then return "FAIL vehicle mismatch: "..tostring(full) end
    if not market.SyncInventoryAdd and not sendAddItemToContainer then return "FAIL sync unavailable" end
    local reqOk,G=pcall(require,"MewrenActivity/MAC_RewardGrant")
    if not reqOk or type(G)~="table" or type(G.grantItem)~="function" then return "FAIL reward grant unavailable" end
    local entry={key="admin_vehicle",item="YeseMarket.VehicleTicket",amount=amount,vehicleScript=id}
    local called,ok,err=pcall(G.grantItem,p,entry)
    if not called or ok~=true then return "REVIEW check inventory before retry: "..tostring(called and err or ok) end
    return "OK server granted ticket x"..raw.." (client sync unverified)"
end
local b,why=C.getAllBalances(p)
if not b or why then return "FAIL "..tostring(why) end
local coins=tonumber(b.coins)
local mew=tonumber(b.mew_coins)
if not coins or not mew then return "FAIL invalid balance" end
local pending=(C.getPendingCoins and tonumber(C.getPendingCoins(p))) or 0
if op=="balance" then
    return "OK coins="..tostring(coins+pending).." (pending="..tostring(pending)..") mew_coins="..tostring(mew)
end
if op~="money" or (id~="coins" and id~="mew_coins") then return "FAIL arguments" end
local before=(id=="coins") and (coins+pending) or mew
if before+amount<0 then return "FAIL insufficient_balance current="..tostring(before) end
if before+amount>2147483647 then return "FAIL balance_full" end
local mutate=C.credit
if amount<0 then mutate=C.debit end
local called,ok,err,status=pcall(mutate,p,id,math.abs(amount),"admin_console")
if not called then return "REVIEW do not retry: "..tostring(ok) end
if status=="failed" and ok==false then return "FAIL "..tostring(err) end
if ok~=true or status~="ok" then return "REVIEW do not retry: "..tostring(err) end
local synced=false
if market and market.SendPlayerState then synced=pcall(market.SendPlayerState,p) end
local afterBase,e=C.getBalance(p,id)
local afterPending=(id=="coins") and ((C.getPendingCoins and tonumber(C.getPendingCoins(p))) or 0) or 0
local after=tonumber(afterBase) and (tonumber(afterBase)+afterPending) or nil
if e or after~=before+amount then return "COMMITTED verify balance, do not retry" end
return "OK "..tostring(before).." -> "..tostring(after)..(synced and "" or " (market refresh unavailable)")
