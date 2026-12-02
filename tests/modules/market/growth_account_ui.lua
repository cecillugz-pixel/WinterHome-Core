local noop=function() end
local function widget()
    return {
        initialise=noop,instantiate=noop,addChild=noop,setClearButton=noop,setVisible=noop,
        setEnable=noop,setOnlyNumbers=noop,setError=noop,setYScroll=noop,setOnMouseDownFunction=noop,
        setTitle=function(self,title) self.title=title end,
        getText=function(self) return self.text or "" end,
        clear=function(self) self.items={} end,
        addItem=function(self,_,item) self.items[#self.items+1]={item=item} end,
        height=160,
    }
end
ISPanel={new=widget}
YeseMarket={UIPageRegistry={Register=noop},NewMarketRequestToken=function() return "token" end}
for _,path in ipairs({"ISUI/ISPanel","MewrenTrading/ui/page_registry","MewrenTrading/ui/account_theme"}) do
    package.preload[path]=function() return true end
end
package.preload["MewrenTrading/ui/flow_format"]=function() return {} end
isClient=function() return true end
getPlayerScreenWidth=function() return 1280 end
getPlayerScreenHeight=function() return 720 end
getPlayerScreenLeft=function() return 0 end
getPlayerScreenTop=function() return 0 end
local create=dofile("src/modules/market/client/ui/pages/account_management.lua")
local sent={}
local context={
    primitives={
        CreateTextEntry=widget,CreateCard=widget,CreateList=widget,CreateModal=widget,
        CreateButton=function(_,_,_,_,title,target,callback)
            local w=widget(); w.title,w.callback,w.target=title,callback,target; return w
        end,
    },
    theme={
        Colors={},Metrics=setmetatable({},{__index=function() return 20 end}),
        fitWindow=function() return 480 end,layoutFor=function() return {pad=12,gap=12} end,
    },
    text=function(key,value) return key..(value or "") end,
    player={getAccessLevel=function() return "admin" end},
    actions={Send=function(command,args) sent[#sent+1]={command=command,args=args}; return true end},
    modalLayer={Open=noop,Close=noop},
    store={Snapshot=function()
        return {adminAccounts={rows={{accountKey="key",playerName="Alice",balance=20,mewCoins=10,
            recipePages=5,researchData=2,gunsmithRevision=7}}}}
    end},
}
local p=create(context,"winter")
p:activate({})
assert(p.accountList.items[1].item.balance==20)
local tab=p.currencyButtons[2]
tab.callback(tab.target)
assert(p.currency=="recipePages" and p.accountList.items[1].item.balance==5)
assert(p:openAdjustmentModal(p.accountList.items[1].item,"add"))
p.adjustmentModal.amountEntry.text="7"
p.adjustmentModal.reasonEntry.text="Boss rewards"
p.adjustmentModal:submit()
local req=sent[#sent]
assert(req.command=="AdjustAdminBalance" and req.args.currency=="recipePages")
assert(req.args.expectedRevision==7 and req.args.expectedBalance==5 and req.args.amount==7)
p:refresh({adminAccounts=true})
tab=p.currencyButtons[3]
tab.callback(tab.target)
assert(p.currency=="researchData" and p.accountList.items[1].item.balance==2)
p:requestExport()
assert(sent[#sent].args.currency=="researchData")
tab=p.currencyButtons[1]
tab.callback(tab.target)
assert(p.currency=="winter" and p.accountList.items[1].item.balance==20)
local mew=create(context,"mew")
mew:activate({})
assert(mew.currency=="mew" and not mew.currencyButtons and mew.accountList.items[1].item.balance==10)
print("PASS growth admin UI: existing pages, currency navigation, real modal payload and export")
