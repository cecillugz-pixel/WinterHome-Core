-- Exercise the real account command against the shared Gunsmith/Market bucket.
package.preload["MewrenTrading/server_runtime"]=function() return true end
package.preload["MewrenTrading/protocol"]=function() return true end
local key="YeseMarketPlayer_Alice"
local otherKey="YeseMarketPlayer_Bob"
local corruptKey="YeseMarketPlayer_Corrupt"
local originalReceipt={boss1=true}
local originalRecipe={star=2}
local account={coins=300,mewCoins=10,winterHomeGunsmith={
    schemaVersion=1,accountKey="Alice",revision=4,workbenchLevel=2,
    recipePages=5,researchData=16,recipes={gun=originalRecipe},rewardReceipts=originalReceipt,
},accountFlowLedger={{kind="admin_balance_add",coins=300}}}
local online=false
local pushed, synced, packets=0,0,{}
WHG_R1Service={send=function(p) assert(p=="Alice"); synced=synced+1 end}
local S={
    Const={PLAYER_KEY_PREFIX="YeseMarketPlayer_"},
    AuthoritativeBuckets={[key]=account,[otherKey]={coins=0},[corruptKey]={coins=0,winterHomeGunsmith="bad"}},
    SafeString=function(value,max) return type(value)=="string" and value:sub(1,max) or "" end,
    SafeTrimmedString=function(value,max) return type(value)=="string" and value:sub(1,max) or "" end,
    SafeInt=function(value,default,minimum,maximum)
        return math.max(minimum,math.min(maximum,math.floor(tonumber(value) or default)))
    end,
    ClampCoins=function(value) return tonumber(value) or 0 end,
    IsFullAdmin=function(p) return p=="admin" end,
    PlayerName=function(p) return p end,
    CommandArgs=function(args) return args or {} end,
    Transmit=function() pushed=pushed+1 end,
    SendPlayerStateByPlayerKey=function() end,
    GetOnlinePlayerByKey=function(k) if k==key and online then return "Alice" end end,
    SendToPlayer=function(_,cmd,args) packets[#packets+1]={cmd=cmd,args=args} end,
    SendNotice=function() end,
    Reply=function(_,reason) packets[#packets+1]={cmd="Reply",args={messageKey=reason}} end,
}
function S.HasExistingPlayerAccount(k) return S.AuthoritativeBuckets[k]~=nil end
function S.PlayerDataByKey(k) return assert(S.AuthoritativeBuckets[k]) end
function S.RecordPlayerFlowByKey(k,direction,kind,item,amount,coins,extra)
    local row=S.PlayerDataByKey(k)
    row.accountFlowLedger=row.accountFlowLedger or {}
    table.insert(row.accountFlowLedger,1,{kind=kind,item=item,amount=amount,coins=coins,
        direction=direction,peer=extra.peer,label=extra.label})
end
YeseMarketServer=S
dofile("src/modules/market/server/admin_commands.lua")
local function last() return packets[#packets].args end
S.RequestAdminAccounts("ordinary",{})
assert(last().messageKey=="AdminOnly")
S.RequestAdminAccounts("admin",{})
assert(last().accounts[1].recipePages==5 and last().accounts[1].researchData==16)
assert(last().accounts[2].gunsmithRevision==0 and last().accounts[2].researchData==0)
assert(last().accounts[3].recipePages==nil)

local credit={accountKey=key,currency="recipePages",operation="add",amount=7,
    expectedBalance=5,expectedRevision=4,reason="Boss reward adjustment"}
S.AdjustAdminBalance("ordinary",credit)
assert(last().messageKey=="AdminOnly" and pushed==0)
S.AdjustAdminBalance("admin",credit)
assert(last().ok and last().newBalance==12 and last().gunsmithRevision==5 and synced==0)
assert(account.winterHomeGunsmith.recipePages==12 and account.winterHomeGunsmith.researchData==16)
S.AdjustAdminBalance("admin",credit)
assert(last().messageKey=="GrowthBalanceChanged")
local debit={accountKey=key,currency="researchData",operation="subtract",amount=2,
    expectedBalance=16,expectedRevision=4}
S.AdjustAdminBalance("admin",debit)
assert(last().messageKey=="GrowthBalanceChanged")
debit.expectedRevision=5
online=true
S.AdjustAdminBalance("admin",debit)
assert(last().ok and last().newBalance==14 and synced==1)
assert(account.coins==300 and account.mewCoins==10)
assert(account.winterHomeGunsmith.recipes.gun==originalRecipe)
assert(account.winterHomeGunsmith.rewardReceipts==originalReceipt)
assert(account.winterHomeGunsmith.workbenchLevel==2)

S.RequestAdminAccountFlowPage("admin",{accountKey=key,currency="recipePages"})
assert(last().total==1 and last().rows[1].coins==7 and last().rows[1].peer=="admin")
assert(last().rows[1].label=="Boss reward adjustment")
S.RequestAdminAccountFlowPage("admin",{accountKey=key,currency="researchData"})
assert(last().total==1 and last().rows[1].coins==2 and last().rows[1].direction=="out")
S.RequestAdminAccountFlowPage("admin",{accountKey=key})
assert(last().total==1 and last().rows[1].coins==300)

local firstCredit={accountKey=otherKey,currency="researchData",operation="add",amount=8,
    expectedBalance=0,expectedRevision=0}
S.AdjustAdminBalance("admin",firstCredit)
local newAccount=S.AuthoritativeBuckets[otherKey].winterHomeGunsmith
assert(last().ok and newAccount.researchData==8 and newAccount.recipePages==0)
assert(newAccount.accountKey=="Bob" and newAccount.rewardReceipts and newAccount.recipes)
firstCredit.accountKey=corruptKey
S.AdjustAdminBalance("admin",firstCredit)
assert(last().messageKey=="GrowthBalanceUnavailable" and S.AuthoritativeBuckets[corruptKey].winterHomeGunsmith=="bad")
firstCredit.accountKey="YeseMarketPlayer_Unknown"
S.AdjustAdminBalance("admin",firstCredit)
assert(last().messageKey=="AdminAccountMissing" and not S.AuthoritativeBuckets[firstCredit.accountKey])

S.AdjustAdminBalance("admin",{accountKey=key,operation="add",amount=5,expectedBalance=300})
assert(last().ok and account.coins==305 and account.winterHomeGunsmith.recipePages==12)
print("PASS growth account admin: permissions, offline credit, online sync, stale balance, audit and legacy market")
